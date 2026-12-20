-- ~/xyj-bot/tasks/duchang.lua
-- 长安乐坊二楼 4 间赌房全自动风控博彩助手（纯平注 + 止盈止损 + 结算后安全停机）
local Duchang = {
  active       = false,
  state        = "IDLE", -- IDLE / GOING / DETECTING / WAITING_OPEN / BET_PLACED
  room_key     = nil,    -- duchang1 / duchang2 / duchang3 / duchang4
  bet_placed   = false,
  pending_stop = false,
  pick_idx     = 0,
  detect_timer = nil,
  cfg          = {
    amount      = 10,
    rounds      = 10,
    take_profit = 0,
    stop_loss   = 0,
    currency    = "silver",
    pick        = nil, -- nil 表示按房间默认稳健项自动轮换
  },
  stats        = {
    rounds   = 0,
    wins     = 0,
    losses   = 0,
    sweeps   = 0,
    net_coin = 0,
  },
}

local MONEY_VAL = {
  coin            = 1,
  silver          = 100,
  gold            = 10000,
  ["thousand-cash"] = 100000,
}

local MONEY_CN = {
  coin            = "铜板",
  silver          = "两银",
  gold            = "两金",
  ["thousand-cash"] = "张银票",
}

local MAX_BET_COIN = 500000 -- 单次限红 50 两黄金

local ROOMS = {
  duchang1 = {
    name          = "押签房",
    cmd           = "qian",
    valid         = { dqq = true, dkq = true, xqq = true, xkq = true, qq = true, kq = true },
    default_picks = { "qq", "kq" },
    route         = "south,south,west,up,west",
  },
  duchang2 = {
    name          = "骨骰房",
    cmd           = "gutou",
    valid         = { tc = true, sd = true, qx = true, sx = true },
    default_picks = { "sx" },
    route         = "south,south,west,up,east",
  },
  duchang3 = {
    name          = "斗鸡房",
    cmd           = "dou",
    valid         = { hg = true, lw = true },
    default_picks = { "hg", "lw" },
    route         = "south,south,west,up,north",
  },
  duchang4 = {
    name          = "赛龟房",
    cmd           = "sai",
    valid         = { cs = true, qn = true, bl = true },
    default_picks = { "cs", "qn", "bl" },
    route         = "south,south,west,up,south",
  },
}

local SHORT_TO_KEY = {
  ["押签房"] = "duchang1",
  ["骨骰房"] = "duchang2",
  ["斗鸡房"] = "duchang3",
  ["赛龟房"] = "duchang4",
}

local NUM_TO_KEY = {
  ["1"] = "duchang1",
  ["2"] = "duchang2",
  ["3"] = "duchang3",
  ["4"] = "duchang4",
}

-- 中文数字转整数（支持零~千万）
local CN_DIGIT = {
  ["零"] = 0, ["一"] = 1, ["二"] = 2, ["两"] = 2, ["三"] = 3, ["四"] = 4,
  ["五"] = 5, ["六"] = 6, ["七"] = 7, ["八"] = 8, ["九"] = 9,
}
local CN_UNIT = { ["十"] = 10, ["百"] = 100, ["千"] = 1000 }

local function cn_to_num(s)
  if type(s) ~= "string" or s == "" then return 0 end
  local direct = tonumber(s)
  if direct then return direct end

  local chars = {}
  local i, len = 1, #s
  while i <= len do
    local b = s:byte(i)
    local step = 1
    if b >= 240 then step = 4
    elseif b >= 224 then step = 3
    elseif b >= 192 then step = 2 end
    if i + step - 1 > len then break end
    table.insert(chars, s:sub(i, i + step - 1))
    i = i + step
  end

  local total, section, cur = 0, 0, 0
  for _, ch in ipairs(chars) do
    if CN_DIGIT[ch] ~= nil then
      cur = CN_DIGIT[ch]
    elseif CN_UNIT[ch] then
      local u = CN_UNIT[ch]
      if cur == 0 and u == 10 then cur = 1 end
      section = section + cur * u
      cur = 0
    elseif ch == "万" then
      section = section + cur
      if section == 0 then section = 1 end
      total = total + section * 10000
      section, cur = 0, 0
    end
  end
  return total + section + cur
end

local function clear_timers()
  if Duchang.detect_timer then
    pcall(killTimer, Duchang.detect_timer)
    Duchang.detect_timer = nil
  end
end

local function fmt_net(coin_val, currency)
  local unit_v = MONEY_VAL[currency] or 100
  local unit_cn = MONEY_CN[currency] or currency
  local val = coin_val / unit_v
  local sign = (val >= 0) and "+" or ""
  if math.floor(val) == val then
    return string.format("%s%d %s", sign, val, unit_cn)
  end
  return string.format("%s%.2f %s", sign, val, unit_cn)
end

function Duchang.format_net()
  return fmt_net(Duchang.stats.net_coin or 0, Duchang.cfg.currency or "silver")
end

local function print_summary(reason)
  local st = Duchang.stats
  local rm = Duchang.room_key and ROOMS[Duchang.room_key] and ROOMS[Duchang.room_key].name or "未知赌房"
  XYJ.log("OK", string.format(
    "[Bet] %s 已结束 (%s) | 局数 %d/%d | 胜 %d · 负 %d (通杀 %d) | 净盈亏 %s (%+d 铜)",
    rm, tostring(reason or "done"),
    st.rounds, Duchang.cfg.rounds,
    st.wins, st.losses, st.sweeps,
    fmt_net(st.net_coin, Duchang.cfg.currency), st.net_coin
  ))
end

local function internal_stop(reason)
  if not Duchang.active then return end
  Duchang.active = false
  Duchang.state = "IDLE"
  Duchang.bet_placed = false
  Duchang.pending_stop = false
  clear_timers()
  if XYJ.walker and XYJ.walker.stop then XYJ.walker.stop() end
  print_summary(reason)
end

local function room_from_path(p)
  if type(p) ~= "string" then return nil end
  for k in pairs(ROOMS) do
    if p:find(k, 1, true) then return k end
  end
  return nil
end

local function choose_pick(rm)
  if Duchang.cfg.pick and rm.valid[Duchang.cfg.pick] then
    return Duchang.cfg.pick
  end
  local list = rm.default_picks
  Duchang.pick_idx = (Duchang.pick_idx % #list) + 1
  return list[Duchang.pick_idx]
end

local function place_bet()
  if not Duchang.active or Duchang.bet_placed or Duchang.pending_stop then return end
  local rm = Duchang.room_key and ROOMS[Duchang.room_key]
  if not rm then return end
  local pick = choose_pick(rm)
  local cmd = string.format("%s %s %d %s", rm.cmd, pick, Duchang.cfg.amount, Duchang.cfg.currency)
  Duchang.bet_placed = true
  Duchang.state = "BET_PLACED"
  XYJ.log("INFO", string.format("[Bet][%s] 第 %d/%d 局下注: %s",
    rm.name, Duchang.stats.rounds + 1, Duchang.cfg.rounds, cmd))
  XYJ.sender.send(cmd)
end

local function on_room_ready(rkey)
  clear_timers()
  Duchang.room_key = rkey
  local rm = ROOMS[rkey]
  if Duchang.cfg.pick and not rm.valid[Duchang.cfg.pick] then
    XYJ.log("WARN", string.format("[Bet] 押项「%s」不适用于%s，已自动切回默认稳健押项", Duchang.cfg.pick, rm.name))
    Duchang.cfg.pick = nil
  end
  Duchang.state = "WAITING_OPEN"
  XYJ.log("OK", string.format(
    "[Bet] 已锁定【%s】| 单注 %d %s · 目标 %d 局 · 止盈 %s · 止损 %s",
    rm.name,
    Duchang.cfg.amount, MONEY_CN[Duchang.cfg.currency],
    Duchang.cfg.rounds,
    Duchang.cfg.take_profit > 0 and (tostring(Duchang.cfg.take_profit) .. MONEY_CN[Duchang.cfg.currency]) or "不限",
    Duchang.cfg.stop_loss > 0 and (tostring(Duchang.cfg.stop_loss) .. MONEY_CN[Duchang.cfg.currency]) or "不限"
  ))
  -- 若进房时已处于开押期，先试探下注一次；若已封盘会被拦截并自动等待下一局开押
  place_bet()
end

local function check_risk_after_round()
  if not Duchang.active then return end
  local st = Duchang.stats
  local cfg = Duchang.cfg
  local unit_v = MONEY_VAL[cfg.currency] or 100
  local net_unit = st.net_coin / unit_v

  if Duchang.pending_stop then
    XYJ.runner.release("本局结算后安全停机")
    return
  end
  if st.rounds >= cfg.rounds then
    XYJ.runner.release("已达设定轮数")
    return
  end
  if cfg.take_profit > 0 and net_unit >= cfg.take_profit then
    XYJ.log("OK", string.format("[Bet] 触发止盈线 (%s >= +%d)！自动收手", fmt_net(st.net_coin, cfg.currency), cfg.take_profit))
    XYJ.runner.release("触发止盈")
    return
  end
  if cfg.stop_loss > 0 and (-net_unit) >= cfg.stop_loss then
    XYJ.log("WARN", string.format("[Bet] 触发止损线 (%s <= -%d)！风控急停", fmt_net(st.net_coin, cfg.currency), cfg.stop_loss))
    XYJ.runner.release("触发止损")
    return
  end
  Duchang.state = "WAITING_OPEN"
end

function Duchang.go(num_str)
  local rkey = NUM_TO_KEY[tostring(num_str or "")]
  if not rkey then
    XYJ.log("INFO", "[Bet] 用法：#bet go <1|2|3|4>（1押签房 / 2骨骰房 / 3斗鸡房 / 4赛龟房）")
    return
  end
  local rm = ROOMS[rkey]
  XYJ.runner.acquire("duchang", internal_stop)
  Duchang.active = true
  Duchang.state = "GOING"
  Duchang.room_key = rkey
  Duchang.bet_placed = false
  Duchang.pending_stop = false
  Duchang.stats = { rounds = 0, wins = 0, losses = 0, sweeps = 0, net_coin = 0 }

  XYJ.log("INFO", string.format("[Bet] 正在前往长安乐坊二楼【%s】...", rm.name))
  XYJ.fly.go("changan", function(ok, reason)
    if not Duchang.active then return end
    if not ok then
      XYJ.log("WARN", "[Bet] 飞长安失败: " .. tostring(reason) .. "，请先移至室外非禁飞区")
      XYJ.runner.release("飞长安失败")
      return
    end
    XYJ.walker.walk(rm.route, function(ok2, r2)
      if not Duchang.active then return end
      if not ok2 then
        XYJ.log("WARN", "[Bet] 前往赌房中断: " .. tostring(r2))
        XYJ.runner.release("寻路失败")
        return
      end
      XYJ.log("OK", string.format("[Bet] 已抵达【%s】！请输入 #bet <单注> <轮数> [止盈] [止损] [币种] [押项] 开玩", rm.name))
      XYJ.runner.release("已抵达赌房")
    end)
  end)
end

-- 解析 #bet <单注> <轮数> [止盈] [止损] [币种] [押项]
function Duchang.start(args_str)
  local tokens = {}
  for tok in tostring(args_str or ""):lower():gmatch("%S+") do
    table.insert(tokens, tok)
  end
  local amount = tonumber(tokens[1])
  local rounds = tonumber(tokens[2])
  if not amount or amount < 1 or not rounds or rounds < 1 then
    XYJ.log("INFO", "[Bet] 用法：#bet <单注> <轮数> [止盈] [止损] [币种] [押项] | #bet go <1~4> | #bet stop")
    XYJ.log("INFO", "[Bet] 示例：#bet 10 20 100 50 silver  (默认币种 silver，支持 coin/silver/gold/thousand-cash)")
    return
  end

  local take_profit, stop_loss = 0, 0
  local currency = "silver"
  local pick = nil

  local num_idx = 0
  for i = 3, #tokens do
    local t = tokens[i]
    if MONEY_VAL[t] then
      currency = t
    elseif tonumber(t) then
      num_idx = num_idx + 1
      if num_idx == 1 then take_profit = math.max(0, tonumber(t))
      elseif num_idx == 2 then stop_loss = math.max(0, tonumber(t)) end
    else
      pick = t
    end
  end

  local bet_coin = amount * MONEY_VAL[currency]
  if bet_coin > MAX_BET_COIN then
    XYJ.log("WARN", string.format("[Bet] 单注 %d %s 超出赌坊限红（50 两黄金），已拒绝启动", amount, MONEY_CN[currency]))
    return
  end

  XYJ.runner.acquire("duchang", internal_stop)
  Duchang.active       = true
  Duchang.bet_placed   = false
  Duchang.pending_stop = false
  Duchang.pick_idx     = 0
  Duchang.cfg = {
    amount      = math.floor(amount),
    rounds      = math.floor(rounds),
    take_profit = take_profit,
    stop_loss   = stop_loss,
    currency    = currency,
    pick        = pick,
  }
  Duchang.stats = { rounds = 0, wins = 0, losses = 0, sweeps = 0, net_coin = 0 }

  local detected = room_from_path(XYJ.walker and XYJ.walker.last_room)
  if detected then
    on_room_ready(detected)
  else
    Duchang.state = "DETECTING"
    XYJ.log("INFO", "[Bet] 正在识别当前所在赌房...")
    XYJ.sender.send("look")
    Duchang.detect_timer = tempTimer(3.0, function()
      Duchang.detect_timer = nil
      if Duchang.active and Duchang.state == "DETECTING" then
        XYJ.log("WARN", "[Bet] 当前似乎不在长安乐坊二楼 4 间赌房内，请先使用 #bet go <1|2|3|4> 前往")
        XYJ.runner.release("未在赌房内")
      end
    end)
  end
end

function Duchang.stop()
  if not Duchang.active then
    XYJ.log("INFO", "[Bet] 当前未在运行博彩任务")
    return
  end
  if Duchang.bet_placed then
    Duchang.pending_stop = true
    XYJ.log("WARN", "[Bet] 本局已押注尚未开奖，已标记「结算后安全停机」（请勿提前离房，否则赌注会被没收！）")
  else
    XYJ.runner.release("用户手动停止")
  end
end

-- === 房间识别（look 回显） ===
XYJ.reg_trigger(tempRegexTrigger("^(押签房|骨骰房|斗鸡房|赛龟房)(?:\\s|$)", function()
  local k = SHORT_TO_KEY[matches[2]]
  if k and Duchang.active and Duchang.state == "DETECTING" then
    on_room_ready(k)
  end
end))

-- === 4 房开押信号 ===
local function on_bet_open(rkey)
  if not Duchang.active then return end
  if Duchang.state == "DETECTING" then
    on_room_ready(rkey)
    return
  end
  if Duchang.room_key == rkey and not Duchang.bet_placed then
    place_bet()
  end
end

XYJ.reg_trigger(tempRegexTrigger("^洗签之后，签客啪地一声将签装入镶金黑盒，叫道：开押！$", function() on_bet_open("duchang1") end))
XYJ.reg_trigger(tempRegexTrigger("^接着庄东麻利地顺手将玉骰从盘中收回：现在开盘押钱！$", function() on_bet_open("duchang2") end))
XYJ.reg_trigger(tempRegexTrigger("^白髯鸡仙说：好，可以押钱了，一赢二。$", function() on_bet_open("duchang3") end))
XYJ.reg_trigger(tempRegexTrigger("^青鬏龟童说：请各位大人赏押，一赢三。$", function() on_bet_open("duchang4") end))

-- === 下注被封盘拦截（等待下轮开押） ===
XYJ.reg_trigger(tempRegexTrigger("^现在正在(?:赌|斗鸡|赛龟)呢，稍等片刻。$", function()
  if not Duchang.active then return end
  Duchang.bet_placed = false
  Duchang.state = "WAITING_OPEN"
  XYJ.log("INFO", "[Bet] 本局已封盘，自动等待下一局开押...")
end))

-- === 赢钱结算 ===
local UNIT_MAP = {
  ["钱"]         = 1,
  ["白银"]       = 100,
  ["黄金"]       = 10000,
  ["一千两银票"] = 100000,
}

XYJ.reg_trigger(tempRegexTrigger("^你赢了(.+?)(?:文|两|张)(钱|白银|黄金|一千两银票)！$", function()
  if not Duchang.active or not Duchang.bet_placed then return end
  local cnt = cn_to_num(matches[2])
  local uval = UNIT_MAP[matches[3]] or (MONEY_VAL[Duchang.cfg.currency] or 100)
  local payout_coin = cnt * uval
  local bet_coin = Duchang.cfg.amount * (MONEY_VAL[Duchang.cfg.currency] or 100)
  local profit_coin = payout_coin - bet_coin

  Duchang.bet_placed = false
  Duchang.stats.rounds = Duchang.stats.rounds + 1
  Duchang.stats.wins   = Duchang.stats.wins + 1
  Duchang.stats.net_coin = Duchang.stats.net_coin + profit_coin

  XYJ.log("OK", string.format("[Bet] 第 %d/%d 局获胜！净赚 %s | 累计净盈亏 %s",
    Duchang.stats.rounds, Duchang.cfg.rounds,
    fmt_net(profit_coin, Duchang.cfg.currency),
    fmt_net(Duchang.stats.net_coin, Duchang.cfg.currency)))
  check_risk_after_round()
end))

-- === 输钱结算 ===
local function on_lose()
  if not Duchang.active or not Duchang.bet_placed then return end
  local bet_coin = Duchang.cfg.amount * (MONEY_VAL[Duchang.cfg.currency] or 100)
  Duchang.bet_placed = false
  Duchang.stats.rounds = Duchang.stats.rounds + 1
  Duchang.stats.losses = Duchang.stats.losses + 1
  Duchang.stats.net_coin = Duchang.stats.net_coin - bet_coin

  XYJ.log("WARN", string.format("[Bet] 第 %d/%d 局未中 (-%d %s) | 累计净盈亏 %s",
    Duchang.stats.rounds, Duchang.cfg.rounds,
    Duchang.cfg.amount, MONEY_CN[Duchang.cfg.currency],
    fmt_net(Duchang.stats.net_coin, Duchang.cfg.currency)))
  check_risk_after_round()
end

XYJ.reg_trigger(tempRegexTrigger("^签客将你押在盘中的.+收走。$", on_lose))
XYJ.reg_trigger(tempRegexTrigger("^庄东将你押在银盘中的.+收走。$", on_lose))
XYJ.reg_trigger(tempRegexTrigger("^白髯鸡仙将你留在玉栏上的.+收走。$", on_lose))
XYJ.reg_trigger(tempRegexTrigger("^青鬏龟童将你放在龟台上的.+收走。$", on_lose))

-- === 通杀统计 ===
local function on_sweep()
  if Duchang.active and Duchang.bet_placed then
    Duchang.stats.sweeps = Duchang.stats.sweeps + 1
  end
end
XYJ.reg_trigger(tempRegexTrigger("^庄东叫道：.+……空盘！$", on_sweep))
XYJ.reg_trigger(tempRegexTrigger("^白髯鸡仙叹息道：双败陪本！$", on_sweep))
XYJ.reg_trigger(tempRegexTrigger("^青鬏龟童叹道：[二三]龟同胜无赢家！$", on_sweep))

-- === 硬风控异常拦截 ===
XYJ.reg_trigger(tempRegexTrigger("^(?:你身上的钱不够押。|你身上没有这种货币。|本赌坊单次限红五十两黄金，请少押一些。)$", function()
  if not Duchang.active then return end
  Duchang.bet_placed = false
  XYJ.log("ERROR", "[Bet] 风控拦截：" .. tostring(line))
  XYJ.runner.release("资金或限红不足")
end))

XYJ.reg_trigger(tempRegexTrigger("^你身上拿不下这么多钱，赢来的钱落在了地上，请尽快拾取！$", function()
  if not Duchang.active then return end
  XYJ.log("ERROR", "[Bet] 背包负重已满，奖金掉地！立即抢救拾取并风控急停！")
  XYJ.sender.send_batch({ "get gold", "get silver", "get coin", "get thousand-cash" })
  XYJ.runner.release("背包负重溢出风控急停")
end))

return Duchang
