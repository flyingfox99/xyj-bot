-- ~/xyj-bot/tasks/kaifeng.lua
-- 开封府全 8 槽 Quest（问讯/杀怪/送物/全服商店直购/NPC杀怪掉落 + 开封钱庄 + 三心宫洗牌 + 皇宫请赏）
local Kaifeng = {
  state        = "IDLE",
  loop_mode    = false,
  slot_idx     = 1,
  plan         = nil,    -- 当前执行计划 { kind, npc, topic, item_name, item, shop_or_drop }
  ask_buf      = "",     -- 拼接多行派发文本，防止换行拆断 NPC 与物品/话题
  current_walk = nil,
  current_hub  = nil,
  tried_slots  = {},
  sit_stage    = 0,
  timers       = {},
  stats        = { done = 0, resets = 0 },
  cfg = {
    donate_gold   = 8,
    withdraw_gold = 50,
    retry_wait_s  = 15,
  },
}

-- 全 8 槽按完成成本与覆盖率排序，且相邻 NPC 排在一起减少步行
local SLOTS = {
  { key = "ask",     kind = "ask",  label = "陈光蕊(问讯)", npc = "chen",  ask = "ask",     walk = { "southeast", "south", "eastup", "south", "south" } },
  { key = "kill",    kind = "kill", label = "胡敬德(杀怪)", npc = "hu",    ask = "kill",    walk = { "southeast", "south", "eastup", "south", "southeast" } },
  { key = "give",    kind = "give", label = "殷温娇(送物)", npc = "yin",   ask = "give",    walk = { "southeast", "south", "eastup", "south", "southwest" } },
  { key = "wearing", kind = "item", label = "玉兰(鞋冠)",   npc = "yu",    ask = "wearing", walk = { "northeast", "north", "east", "east", "north" } },
  { key = "cloth",   kind = "item", label = "香兰(杂宝)",   npc = "xiang", ask = "cloth",   walk = { "northeast", "north", "east", "east" } },
  { key = "food",    kind = "item", label = "八戒(美食)",   npc = "zhu",   ask = "food",    walk = { "northeast", "north", "north", "north", "north", "east", "east" } },
  { key = "weapon",  kind = "item", label = "相公(兵器)",   npc = "xiang", ask = "weapon",  walk = { "northwest", "north", "north", "north", "west", "west", "north" } },
  { key = "armor",   kind = "item", label = "相婆(护甲)",   npc = "xiang", ask = "armor",   walk = { "northwest", "north", "north", "north", "west", "west", "south" } },
}

local PATH_PALACE  = { "north", "north", "north", "north", "north", "northup", "north" }
local PATH_KF_BANK = { "northwest", "north", "west" } -- 开封杨记钱庄 (/d/kaifeng/yangji)
local PATH_WANSHOU = { "northeast", "north", "north", "north", "north", "northwest", "north", "north", "northup" }

local OPPOSITE = {
  north = "south", south = "north", east = "west", west = "east",
  up = "down", down = "up", enter = "out", out = "enter",
  northeast = "southwest", southwest = "northeast",
  northwest = "southeast", southeast = "northwest",
  northup = "southdown", southdown = "northup",
  southup = "northdown", northdown = "southup",
  eastup = "westdown", westdown = "eastup",
  westup = "eastdown", eastdown = "westup",
}

-- 预排全服 NPC 与物品名称（按长度降序，避免短词误匹配）
local SORTED_NPCS  = {}
local SORTED_ITEMS = {}

local function init_db_index()
  SORTED_NPCS  = {}
  SORTED_ITEMS = {}
  local db = XYJ.kf_db
  if not db then return end
  if db.npcs then
    for k in pairs(db.npcs) do table.insert(SORTED_NPCS, k) end
    table.sort(SORTED_NPCS, function(a, b) return #a > #b end)
  end
  if db.items then
    for k in pairs(db.items) do table.insert(SORTED_ITEMS, k) end
    table.sort(SORTED_ITEMS, function(a, b) return #a > #b end)
  end
end

init_db_index()

local function reverse_path(steps)
  local rev = {}
  if not steps then return rev end
  for i = #steps, 1, -1 do
    table.insert(rev, OPPOSITE[steps[i]] or steps[i])
  end
  return rev
end

local function clear_timers()
  for k, id in pairs(Kaifeng.timers) do
    if id then killTimer(id) end
    Kaifeng.timers[k] = nil
  end
end

local function set_timer(name, sec, fn)
  if Kaifeng.timers[name] then
    killTimer(Kaifeng.timers[name])
    Kaifeng.timers[name] = nil
  end
  Kaifeng.timers[name] = XYJ.reg_timer(tempTimer(sec, function()
    Kaifeng.timers[name] = nil
    fn()
  end))
end

local function is_active()
  return XYJ.runner and XYJ.runner.is_running("kf")
end

local function shutdown(reason)
  clear_timers()
  Kaifeng.state        = "IDLE"
  Kaifeng.loop_mode    = false
  Kaifeng.plan         = nil
  Kaifeng.ask_buf      = ""
  Kaifeng.current_walk = nil
  Kaifeng.current_hub  = nil
  if XYJ.fly      then XYJ.fly.cancel() end
  if XYJ.walker   then XYJ.walker.stop() end
  if XYJ.combat   and XYJ.combat.active then XYJ.combat.stop("开封模块退出") end
  if XYJ.recovery and XYJ.recovery.active then XYJ.recovery.stop() end
  XYJ.log("INFO", string.format("[KF] 开封任务已关闭（累计完成 %d，三心宫洗牌 %d，原因：%s）",
    Kaifeng.stats.done, Kaifeng.stats.resets, tostring(reason or "done")))
end

-- 智能导航：同城自动做公共前缀消元走最短路径，跨城自动退回室外起飞
local function travel_to(hub, walk_steps, after_fn)
  if not is_active() then return end
  clear_timers()
  walk_steps = walk_steps or {}

  -- 同城邻近直走优化
  if Kaifeng.current_hub == hub and Kaifeng.current_walk then
    local cur = Kaifeng.current_walk
    local common = 0
    local limit = math.min(#cur, #walk_steps)
    while common < limit and cur[common + 1] == walk_steps[common + 1] do
      common = common + 1
    end
    local delta = {}
    for i = #cur, common + 1, -1 do
      table.insert(delta, OPPOSITE[cur[i]] or cur[i])
    end
    for i = common + 1, #walk_steps do
      table.insert(delta, walk_steps[i])
    end

    if #delta == 0 then
      Kaifeng.current_walk = walk_steps
      after_fn()
      return
    end
    XYJ.walker.walk(delta, function(ok, reason)
      if not is_active() then return end
      if not ok then
        XYJ.log("WARN", "[KF] 同城步进受阻：" .. tostring(reason))
        XYJ.runner.release("寻路受阻")
        return
      end
      Kaifeng.current_walk = walk_steps
      after_fn()
    end)
    return
  end

  local function fly_and_walk()
    if not is_active() then return end
    local function do_walk()
      if not is_active() then return end
      Kaifeng.current_hub = hub
      if #walk_steps > 0 then
        XYJ.walker.walk(walk_steps, function(ok, reason)
          if not is_active() then return end
          if not ok then
            XYJ.log("WARN", "[KF] 寻路受阻：" .. tostring(reason))
            XYJ.runner.release("寻路受阻")
            return
          end
          Kaifeng.current_walk = walk_steps
          after_fn()
        end)
      else
        Kaifeng.current_walk = {}
        after_fn()
      end
    end

    if Kaifeng.current_hub == hub and (not Kaifeng.current_walk or #Kaifeng.current_walk == 0) then
      do_walk()
    else
      XYJ.fly.go(hub, function(ok, reason)
        if not is_active() then return end
        if not ok then
          XYJ.log("WARN", "[KF] 飞行失败 (" .. tostring(reason) .. ")，请确认在室外且法力充足")
          XYJ.runner.release("飞行失败")
          return
        end
        Kaifeng.current_hub = hub
        Kaifeng.current_walk = {}
        do_walk()
      end)
    end
  end

  if Kaifeng.current_walk and #Kaifeng.current_walk > 0 then
    local back = reverse_path(Kaifeng.current_walk)
    Kaifeng.current_walk = {}
    XYJ.walker.walk(back, function()
      if is_active() then fly_and_walk() end
    end)
  else
    fly_and_walk()
  end
end

-- 解析陈光蕊(ask)话题词
local function extract_topic(text, npc_name)
  -- 特殊倒装句：就<话题>一事拜访<NPC>
  local t1 = text:match("就([^，。！？]+?)一事拜访")
  if t1 and t1 ~= "" then return t1 end

  -- 常规句：取 NPC 之后的子串提取话题
  local _, pos = text:find(npc_name, 1, true)
  local tail = pos and text:sub(pos + 1) or text
  local raw = tail:match("([^，。！？、]+?)一事")
           or tail:match("([^，。！？、]+?)之事")
           or tail:match("([^，。！？、]+?)的消息")
           or tail:match("([^，。！？、]+?)的情况")
           or tail:match("([^，。！？、]+?)的问题")
  if not raw then return nil end

  -- 剥离常见引导动词前缀
  local prefixes = {
    "并询问有关", "并探问有关", "并打听有关", "询问有关", "探问有关", "打听有关",
    "并询问", "并探问", "并打听", "并告知", "并请教", "并商议", "并问问",
    "询问", "探问", "打听", "告知", "知道", "请教", "有关", "关于", "问问", "问起",
  }
  for _, pfx in ipairs(prefixes) do
    local s, e = raw:find(pfx, 1, true)
    if s then
      raw = raw:sub(e + 1)
      break
    end
  end
  raw = raw:gsub("^%s+", ""):gsub("%s+$", "")
  return (raw ~= "") and raw or nil
end

local function match_npc_in(text)
  local db = XYJ.kf_db
  if not db or not db.npcs then return nil, nil end
  for _, name in ipairs(SORTED_NPCS) do
    if text:find(name, 1, true) then
      return name, db.npcs[name]
    end
  end
  return nil, nil
end

local function match_item_in(text)
  local db = XYJ.kf_db
  if not db or not db.items then return nil, nil end
  for _, name in ipairs(SORTED_ITEMS) do
    if text:find(name, 1, true) then
      return name, db.items[name]
    end
  end
  return nil, nil
end

-- 前向声明
local next_slot, skip_current_slot, acquire_item, exec_ask, exec_kill, exec_give, exec_item, return_to_slot, claim_reward, withdraw_gold, do_cancel_reset

skip_current_slot = function(reason)
  local slot = SLOTS[Kaifeng.slot_idx]
  XYJ.log("INFO", string.format("[KF] 跳过【%s】：%s", slot and slot.label or "?", tostring(reason)))
  Kaifeng.tried_slots[Kaifeng.slot_idx] = true
  Kaifeng.plan = nil
  next_slot()
end

-- 通用取物器（支持全服商店直购 shop + 可击杀 NPC 掉落摸尸 drop）
acquire_item = function(item_name, item_info, on_got)
  if not is_active() then return end
  clear_timers()

  if item_info.mode == "shop" then
    Kaifeng.state = "BUYING"
    Kaifeng._retry_buy = function() acquire_item(item_name, item_info, on_got) end
    XYJ.log("OK", string.format("[KF] [直购] 前往 %s 购买【%s】(%s)", item_info.hub, item_name, item_info.buy_id))
    travel_to(item_info.hub, item_info.walk, function()
      if not is_active() then return end
      XYJ.sender.send("buy " .. item_info.buy_id)
      set_timer("post_buy", 1.2, function()
        if is_active() and Kaifeng.state == "BUYING" then
          on_got(item_info.item_id or item_info.buy_id)
        end
      end)
    end)
  elseif item_info.mode == "drop" then
    local ok_beat, reasons = XYJ.threat and XYJ.threat.can_beat(item_info) or false, { "缺少战力模块" }
    if not ok_beat then
      skip_current_slot(string.format("掉落物【%s】守卫【%s】战力未通过 (%s)",
        item_name, item_info.npc_name or item_info.npc_id, table.concat(reasons, ";")))
      return
    end

    Kaifeng.state = "FARMING"
    XYJ.log("OK", string.format("[KF] [打落] 战力校验通过！前往 %s 击杀【%s(%s)】获取【%s】",
      item_info.hub, item_info.npc_name or "?", item_info.npc_id, item_name))

    travel_to(item_info.hub, item_info.walk, function()
      if not is_active() then return end
      XYJ.combat.engage(item_info.npc_id, { kill_mode = true, follow = true }, function(ok, reason)
        if not is_active() or Kaifeng.state ~= "FARMING" then return end
        if not ok then
          skip_current_slot("击杀取物失败: " .. tostring(reason))
          return
        end
        Kaifeng.state = "LOOTING"
        XYJ.sender.send("get " .. item_info.item_id .. " from corpse")
        XYJ.sender.send("get " .. item_info.item_id)
        set_timer("post_loot", 1.5, function()
          if not is_active() or Kaifeng.state ~= "LOOTING" then return end
          XYJ.recovery.start(function()
            if is_active() then on_got(item_info.item_id) end
          end)
        end)
      end)
    end)
  else
    skip_current_slot("未知取物模式")
  end
end

-- 回开封交差（ask/kill/give 进房自动结算；item 需发 give 指令）
return_to_slot = function(give_item_id)
  Kaifeng._inv_fallback_tried = false; Kaifeng._scanning_inv = false
  if not is_active() then return end
  clear_timers()
  local slot = SLOTS[Kaifeng.slot_idx]
  Kaifeng.state = "DELIVERING"
  Kaifeng._deliver_item_id = give_item_id
  XYJ.log("INFO", string.format("[KF] 返回开封【%s】交付任务...", slot.label))

  travel_to("kaifeng", slot.walk, function()
    if not is_active() then return end
    if give_item_id then
      XYJ.sender.send("give " .. give_item_id .. " to " .. slot.npc)
      set_timer("give_fallback", 4.5, function()
        if is_active() and Kaifeng.state == "DELIVERING" then
          XYJ.sender.send("give " .. give_item_id .. " to " .. slot.npc)
        end
      end)
    else
      -- chen/hu/yin 进房 1 秒后 init() 自动结算；若 5 秒无响应则补一次退出重进
      set_timer("init_fallback", 5.0, function()
        if is_active() and Kaifeng.state == "DELIVERING" then
          local last = slot.walk[#slot.walk]
          local out_dir = OPPOSITE[last] or last
          XYJ.walker.walk({ out_dir, last }, function() end)
        end
      end)
    end
  end)
end

exec_ask = function(npc_name, npc_info, topic)
  Kaifeng.plan = { kind = "ask", desc = string.format("问讯 %s (%s)", npc_name, topic) }
  Kaifeng.state = "DOING_ASK"
  XYJ.log("OK", string.format("[KF] [问讯] 前往 %s 寻找【%s(%s)】询问『%s』",
    npc_info.hub, npc_name, npc_info.id, topic))

  travel_to(npc_info.hub, npc_info.walk, function()
    if not is_active() then return end
    XYJ.sender.send("ask " .. npc_info.id .. " about " .. topic)
    set_timer("ask_target_timeout", 4.0, function()
      if is_active() and Kaifeng.state == "DOING_ASK" then
        skip_current_slot("目标 NPC 未在场或未响应问讯")
      end
    end)
  end)
end

exec_kill = function(npc_name, npc_info)
  local ok_beat, reasons = XYJ.threat and XYJ.threat.can_beat(npc_info) or false, { "缺少战力模块" }
  if not ok_beat then
    skip_current_slot(string.format("击杀目标【%s】战力未通过 (%s)", npc_name, table.concat(reasons, ";")))
    return
  end

  Kaifeng.plan = { kind = "kill", desc = string.format("击杀 %s", npc_name) }
  Kaifeng.state = "DOING_KILL"
  XYJ.log("OK", string.format("[KF] [杀怪] 战力校验通过！前往 %s 击杀【%s(%s)】",
    npc_info.hub, npc_name, npc_info.id))

  travel_to(npc_info.hub, npc_info.walk, function()
    if not is_active() then return end
    XYJ.combat.engage(npc_info.id, { kill_mode = true, follow = true }, function(ok, reason)
      if not is_active() or Kaifeng.state ~= "DOING_KILL" then return end
      if not ok then
        skip_current_slot("击杀任务目标失败: " .. tostring(reason))
        return
      end
      XYJ.recovery.start(function()
        if is_active() then return_to_slot(nil) end
      end)
    end)
  end)
end

exec_give = function(npc_name, npc_info, item_name, item_info)
  Kaifeng.plan = { kind = "give", item_name = item_name, desc = string.format("送 %s 给 %s", item_name, npc_name) }

  local function deliver_to_npc(give_arg)
    if not is_active() then return end
    Kaifeng.state = "DOING_GIVE"
    XYJ.log("OK", string.format("[KF] [送物] 前往 %s 将【%s】送给【%s(%s)】",
      npc_info.hub, item_name, npc_name, npc_info.id))
    travel_to(npc_info.hub, npc_info.walk, function()
      if not is_active() then return end
      XYJ.sender.send("give " .. give_arg .. " to " .. npc_info.id)
      set_timer("post_give_npc", 1.5, function()
        if is_active() and Kaifeng.state == "DOING_GIVE" then
          return_to_slot(nil)
        end
      end)
    end)
  end

  if item_info.mode == "silver" then
    deliver_to_npc("1 silver")
  else
    acquire_item(item_name, item_info, deliver_to_npc)
  end
end

exec_item = function(item_name, item_info)
  Kaifeng.plan = { kind = "item", item_name = item_name, desc = string.format("寻物 %s (%s)", item_name, item_info.mode) }
  acquire_item(item_name, item_info, function(item_id)
    if is_active() then return_to_slot(item_id) end
  end)
end

next_slot = function()
  if not is_active() then return end
  clear_timers()

  local chosen = nil
  for i = 1, #SLOTS do
    if not Kaifeng.tried_slots[i] then
      Kaifeng.slot_idx = i
      chosen = SLOTS[i]
      break
    end
  end

  if not chosen then
    XYJ.log("WARN", "[KF] 全部 8 个开封槽位本轮均不可自动完成，前往三心宫捐款洗牌...")
    do_cancel_reset(true)
    return
  end

  Kaifeng.state   = "TO_NPC"
  Kaifeng.plan    = nil
  Kaifeng.ask_buf = ""
  XYJ.log("INFO", string.format("[KF] 前往开封【%s】查接任务...", chosen.label))

  travel_to("kaifeng", chosen.walk, function()
    if not is_active() then return end
    Kaifeng.state   = "ASKING"
    Kaifeng.ask_buf = ""
    XYJ.sender.send("ask " .. chosen.npc .. " about " .. chosen.ask)

    set_timer("ask_timeout", 3.5, function()
      if is_active() and Kaifeng.state == "ASKING" then
        skip_current_slot("目标 NPC/物品不在全服安全索引库中")
      end
    end)
  end)
end

claim_reward = function(resume_after)
  if not is_active() then return end
  clear_timers()
  Kaifeng.state = "REWARD"
  Kaifeng._resume_after_reward = (resume_after == true)
  XYJ.log("INFO", "[KF] 祥云已升起！前往长安皇宫大殿自动请赏...")

  travel_to("changan", PATH_PALACE, function()
    if not is_active() then return end
    XYJ.log("INFO", "[KF] 已进入皇宫大殿，等待太宗与大臣颁赏...")
    set_timer("reward_timeout", 12, function()
      if is_active() and Kaifeng.state == "REWARD" then
        XYJ.log("WARN", "[KF] 等待皇宫赏赐超时（可能当前无待领祥云）")
        if Kaifeng._resume_after_reward and Kaifeng.loop_mode then
          next_slot()
        else
          XYJ.runner.release("请赏流程结束")
        end
      end
    end)
  end)
end

withdraw_gold = function(after_fn)
  if not is_active() then return end
  clear_timers()
  Kaifeng.state = "BANK"
  XYJ.log("INFO", string.format("[KF] 身上金子不足，就近前往开封杨记钱庄取 %d 两黄金...", Kaifeng.cfg.withdraw_gold))
  travel_to("kaifeng", PATH_KF_BANK, function()
    if not is_active() then return end
    XYJ.sender.send("withdraw " .. Kaifeng.cfg.withdraw_gold .. " gold")
    set_timer("post_withdraw", 1.2, function()
      if is_active() then after_fn() end
    end)
  end)
end

do_cancel_reset = function(resume_after)
  if not is_active() then return end
  clear_timers()
  Kaifeng.state = "CANCEL_DONATE"
  Kaifeng._resume_after_cancel = (resume_after == true)
  XYJ.log("INFO", "[KF] 前往开封万寿宫门捐款并三拜三心宫清空 8 槽...")

  travel_to("kaifeng", PATH_WANSHOU, function()
    if not is_active() then return end
    XYJ.sender.send("donate " .. Kaifeng.cfg.donate_gold .. " gold")
    set_timer("after_donate", 1.2, function()
      if not is_active() or Kaifeng.state ~= "CANCEL_DONATE" then return end
      Kaifeng.state = "CANCEL_SIT"
      Kaifeng.sit_stage = 1
      XYJ.walker.walk({ "north", "north" }, function(ok)
        if not is_active() or not ok then return end
        XYJ.log("INFO", "[KF] [1/3] 宁心宫 -> ning")
        XYJ.sender.send("ning")
      end)
    end)
  end)
end

-- ======================== 公开控制接口 ========================

function Kaifeng.start(mode)
  if not XYJ.status or XYJ.status.data.updated_at == 0 then
    XYJ.log("WARN", "[KF] 请先执行 #sync 同步角色状态")
    return
  end
  if not XYJ.kf_db then
    XYJ.log("WARN", "[KF] 未加载 ~/xyj-bot/nav/kf_db.lua！请先执行 cp /tmp/kf_db.lua ~/xyj-bot/nav/kf_db.lua 并 #reload")
    return
  end
  init_db_index()
  XYJ.runner.acquire("kf", shutdown)
  Kaifeng.loop_mode    = (mode == "loop")
  Kaifeng.tried_slots  = {}
  Kaifeng.current_walk = nil
  Kaifeng.current_hub  = nil
  XYJ.log("OK", string.format("[KF] 启动开封府全 8 槽 Quest（模式：%s，索引 %d NPC / %d 物品）",
    Kaifeng.loop_mode and "循环" or "单次", #SORTED_NPCS, #SORTED_ITEMS))
  next_slot()
end

function Kaifeng.reward()
  XYJ.runner.acquire("kf", shutdown)
  Kaifeng.loop_mode    = false
  Kaifeng.current_walk = nil
  Kaifeng.current_hub  = nil
  claim_reward(false)
end

function Kaifeng.cancel()
  XYJ.runner.acquire("kf", shutdown)
  Kaifeng.loop_mode    = false
  Kaifeng.current_walk = nil
  Kaifeng.current_hub  = nil
  do_cancel_reset(false)
end

function Kaifeng.stop()
  if is_active() then XYJ.runner.release("手动停止") else shutdown("手动停止") end
end

-- ======================== 精确触发器 ========================

-- 1. 身上已有待领祥云 -> 立刻进宫领赏
XYJ.reg_trigger(tempRegexTrigger("身上祥云环绕，何不去从速赴长安进宫请赏？", function()
  if is_active() and Kaifeng.state == "ASKING" then
    claim_reward(true)
  end
end))

-- 2. 全 8 槽派发解析（缓存多行以兼容换行句子）
XYJ.reg_trigger(tempRegexTrigger("^(.+)$", function()
  if not is_active() or Kaifeng.state ~= "ASKING" then return end
  local l = matches[2]
  if l:find("你向.+打听有关") then
    Kaifeng.ask_buf = ""
    return
  end
  Kaifeng.ask_buf = Kaifeng.ask_buf .. l
  local slot = SLOTS[Kaifeng.slot_idx]
  if not slot then return end

  if slot.kind == "ask" then
    local npc_name, npc_info = match_npc_in(Kaifeng.ask_buf)
    if npc_name and npc_info then
      local topic = extract_topic(Kaifeng.ask_buf, npc_name)
      if topic then
        clear_timers()
        exec_ask(npc_name, npc_info, topic)
      end
    end
  elseif slot.kind == "kill" then
    local npc_name, npc_info = match_npc_in(Kaifeng.ask_buf)
    if npc_name and npc_info then
      clear_timers()
      exec_kill(npc_name, npc_info)
    end
  elseif slot.kind == "give" then
    local npc_name, npc_info = match_npc_in(Kaifeng.ask_buf)
    if npc_name and npc_info then
      if Kaifeng.ask_buf:find("银子", 1, true) then
        clear_timers()
        exec_give(npc_name, npc_info, "银子", { mode = "silver" })
        return
      end
      local item_name, item_info = match_item_in(Kaifeng.ask_buf)
      if item_name and item_info then
        clear_timers()
        exec_give(npc_name, npc_info, item_name, item_info)
      end
    end
  elseif slot.kind == "item" then
    local item_name, item_info = match_item_in(Kaifeng.ask_buf)
    if item_name and item_info then
      clear_timers()
      exec_item(item_name, item_info)
    end
  end
end))

-- 3. 问讯(ask)目标回复确认 -> 立刻回陈光蕊处结算
XYJ.reg_trigger(tempRegexTrigger("(?:知道了。|我这就会动身，您请先回吧。|好的。|多谢来访，我这就去办。|好，我马上就去准备。)", function()
  if is_active() and Kaifeng.state == "DOING_ASK" then
    clear_timers()
    XYJ.log("OK", "[KF] [问讯] 目标已应允，返回陈光蕊处自动结算")
    return_to_slot(nil)
  end
end))

-- 4. 交任务过早(35~115s 保护期) -> 等待 15s 重交或退一步重进触发 init()
XYJ.reg_trigger(tempRegexTrigger("(?:不会这么快吧|老夫怕是有假|妾身怕是有假|姑娘想要真货也|俺老猪不要假货)", function()
  if not is_active() or Kaifeng.state ~= "DELIVERING" then return end
  clear_timers()
  local slot = SLOTS[Kaifeng.slot_idx]
  XYJ.log("INFO", string.format("[KF] 交付过早（受冷却保护），%d 秒后自动重试...", Kaifeng.cfg.retry_wait_s))

  set_timer("retry_deliver", Kaifeng.cfg.retry_wait_s, function()
    if not is_active() or Kaifeng.state ~= "DELIVERING" then return end
    if Kaifeng._deliver_item_id then
      XYJ.sender.send("give " .. Kaifeng._deliver_item_id .. " to " .. slot.npc)
    else
      local last = slot.walk[#slot.walk]
      local out_dir = OPPOSITE[last] or last
      XYJ.walker.walk({ out_dir, last }, function() end)
    end
  end)
end))

-- 5. 交付成功升起祥云 -> 前往长安皇宫请赏
XYJ.reg_trigger(tempRegexTrigger("慢慢地一小团.+色祥云在你的身边升起。", function()
  if is_active() and Kaifeng.state == "DELIVERING" then
    clear_timers()
    Kaifeng.stats.done = Kaifeng.stats.done + 1
    Kaifeng.tried_slots[Kaifeng.slot_idx] = nil
    XYJ.log("OK", string.format("[KF] 第 %d 个开封任务完成！前往皇宫领赏", Kaifeng.stats.done))
    set_timer("go_palace", 0.8, function()
      if is_active() then claim_reward(Kaifeng.loop_mode) end
    end)
  end
end))

-- 6. 长安皇宫领赏完毕
XYJ.reg_trigger(tempRegexTrigger("你连忙俯身一拜，小心翼翼地站起来。", function()
  if not is_active() or Kaifeng.state ~= "REWARD" then return end
  clear_timers()
  XYJ.log("OK", "[KF] 皇宫请赏完毕，祥云已结算清零！")
  set_timer("post_reward", 1.0, function()
    if not is_active() then return end
    if Kaifeng._resume_after_reward then
      next_slot()
    else
      XYJ.runner.release("单次开封任务及请赏完成")
    end
  end)
end))

-- 7. 买物或捐款缺钱 -> 开封杨记钱庄取款；交付时 ID 不匹配 -> 查背包纠偏或安全跳过
XYJ.reg_trigger(tempRegexTrigger("(?:你身上没有这样东西。|你没有那么多的|你付不起|你的钱不够)", function()
  if not is_active() then return end
  if Kaifeng.state == "CANCEL_DONATE" then
    clear_timers()
    local resume = Kaifeng._resume_after_cancel
    withdraw_gold(function() do_cancel_reset(resume) end)
  elseif Kaifeng.state == "BUYING" and Kaifeng._retry_buy then
    clear_timers()
    local fn = Kaifeng._retry_buy
    withdraw_gold(fn)
  elseif Kaifeng.state == "DELIVERING" then
    clear_timers()
    if not Kaifeng._inv_fallback_tried and Kaifeng.plan and Kaifeng.plan.item_name then
      Kaifeng._inv_fallback_tried = true
      Kaifeng._scanning_inv = true
      XYJ.log("WARN", string.format("[KF] 交付 ID 不匹配，正在扫描背包查找【%s】的真实 ID...", Kaifeng.plan.item_name))
      XYJ.sender.send("i")
      set_timer("inv_scan_timeout", 2.5, function()
        Kaifeng._scanning_inv = false
        if is_active() and Kaifeng.state == "DELIVERING" then
          Kaifeng._inv_fallback_tried = false
          skip_current_slot("背包中未找到对应交付物品")
        end
      end)
    else
      Kaifeng._inv_fallback_tried = false
      skip_current_slot("交付物品失败（身上没有对应物品）")
    end
  end
end))

-- 7b. 背包纠偏扫描：按中文物品名抓取真实英文 ID 并重新交付
XYJ.reg_trigger(tempRegexTrigger("^\\s*(?:□\\s*)?(.+)\\(([A-Za-z0-9_ -]+)\\)$", function()
  if not is_active() or not Kaifeng._scanning_inv or not Kaifeng.plan or not Kaifeng.plan.item_name then return end
  local line_name = matches[2]
  local real_id   = matches[3]:lower():gsub("^%s+", ""):gsub("%s+$", "")
  if line_name:find(Kaifeng.plan.item_name, 1, true) then
    Kaifeng._scanning_inv = false
    clear_timers()
    local slot = SLOTS[Kaifeng.slot_idx]
    Kaifeng._deliver_item_id = real_id
    XYJ.log("OK", string.format("[KF] 背包定位成功：%s -> %s，重新交付", Kaifeng.plan.item_name, real_id))
    XYJ.sender.send("give " .. real_id .. " to " .. slot.npc)
  end
end))

-- 8. 三心宫三拜流转：宁心 -> 清心 -> 静心 -> 回三心宫清 8 槽
XYJ.reg_trigger(tempRegexTrigger("你深深地吐出一口气，徐徐站了起来。", function()
  if not is_active() or Kaifeng.state ~= "CANCEL_SIT" then return end
  clear_timers()
  if Kaifeng.sit_stage == 1 then
    Kaifeng.sit_stage = 2
    XYJ.walker.walk({ "west" }, function(ok)
      if is_active() and ok then XYJ.log("INFO", "[KF] [2/3] 清心宫 -> qing"); XYJ.sender.send("qing") end
    end)
  elseif Kaifeng.sit_stage == 2 then
    Kaifeng.sit_stage = 3
    XYJ.walker.walk({ "east", "east" }, function(ok)
      if is_active() and ok then XYJ.log("INFO", "[KF] [3/3] 静心宫 -> jing"); XYJ.sender.send("jing") end
    end)
  elseif Kaifeng.sit_stage == 3 then
    Kaifeng.state = "CANCEL_CLEAR"
    XYJ.walker.walk({ "west", "south" }, function(ok)
      if is_active() and ok then XYJ.log("INFO", "[KF] 已返抵三心宫，等待清空 8 槽...") end
    end)
  end
end))

XYJ.reg_trigger(tempRegexTrigger("你走出三心宫，呼出一口气，顿时心境明朗如镜。", function()
  if not is_active() or Kaifeng.state ~= "CANCEL_CLEAR" then return end
  clear_timers()
  Kaifeng.stats.resets = Kaifeng.stats.resets + 1
  Kaifeng.tried_slots = {}
  XYJ.log("OK", "[KF] 三心宫三拜完成，全部 8 个开封任务槽已清空！")

  XYJ.walker.walk({ "south" }, function()
    if not is_active() then return end
    Kaifeng.current_hub  = "kaifeng"
    Kaifeng.current_walk = PATH_WANSHOU
    if Kaifeng._resume_after_cancel and Kaifeng.loop_mode then
      next_slot()
    else
      XYJ.runner.release("三心宫洗牌完成")
    end
  end)
end))

return Kaifeng