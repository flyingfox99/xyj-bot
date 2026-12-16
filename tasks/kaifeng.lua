-- ~/xyj-bot/tasks/kaifeng.lua
-- 开封府 5 类买物 Quest + 三心宫自动洗牌(ning/qing/jing) + 长安皇宫自动请赏
local Kaifeng = {
  state        = "IDLE", -- IDLE / TO_NPC / ASKING / BUYING / DELIVERING / REWARD / BANK / CANCEL_DONATE / CANCEL_SIT / CANCEL_CLEAR
  loop_mode    = false,
  slot_idx     = 1,
  current_item = nil,    -- { name = "...", shop = {...} }
  current_walk = nil,    -- 记录当前进屋路径，用于安全退回室外起飞
  current_hub  = nil,
  tried_slots  = {},     -- 本轮不可直购的槽位集合
  sit_stage    = 0,      -- 1=ning, 2=qing, 3=jing
  timers       = {},
  stats        = { done = 0, resets = 0 },
  cfg = {
    donate_gold   = 8,   -- 捐 8 gold 将三宫打坐压到保底 2 秒
    withdraw_gold = 50,  -- 身上没金子时去长安钱庄取款数额
    retry_give_s  = 15,  -- 交任务过早(35~115s保护期)的重试间隔
  },
}

-- 按长安/开封商店直购覆盖率从高到低排序
local SLOTS = {
  { key = "wearing", label = "玉兰(鞋冠)", npc = "yu",    ask = "wearing", walk = { "northeast", "north", "east", "east", "north" } },
  { key = "cloth",   label = "香兰(杂宝)", npc = "xiang", ask = "cloth",   walk = { "northeast", "north", "east", "east" } },
  { key = "food",    label = "八戒(美食)", npc = "zhu",   ask = "food",    walk = { "northeast", "north", "north", "north", "north", "east", "east" } },
  { key = "weapon",  label = "相公(兵器)", npc = "xiang", ask = "weapon",  walk = { "northwest", "north", "north", "north", "west", "west", "north" } },
  { key = "armor",   label = "相婆(护甲)", npc = "xiang", ask = "armor",   walk = { "northwest", "north", "north", "north", "west", "west", "south" } },
}

local PATH_PALACE  = { "north", "north", "north", "north", "north", "northup", "north" }
local PATH_BANK    = { "west", "south" }
local PATH_WANSHOU = { "northeast", "north", "north", "north", "north", "northwest", "north", "north", "northup" }

-- 长安 + 开封 46 种可直购题库物品映射
local SHOP_ITEMS = {
  -- 长安书店 (/d/city/bookstore)
  ["〖三字经〗"]   = { hub = "changan", walk = { "west", "north" }, buy_id = "san" },
  ["〖刀法入门〗"] = { hub = "changan", walk = { "west", "north" }, buy_id = "blade-book" },
  ["〖拳法入门〗"] = { hub = "changan", walk = { "west", "north" }, buy_id = "unarmed-book" },
  ["〖金刚经〗"]   = { hub = "changan", walk = { "west", "north" }, buy_id = "jingang" },
  -- 长安兵器铺 (/d/city/bingqipu)
  ["牛皮盾"] = { hub = "changan", walk = { "east", "south" }, buy_id = "shield" },
  ["钢叉"]   = { hub = "changan", walk = { "east", "south" }, buy_id = "fork" },
  ["铁斧"]   = { hub = "changan", walk = { "east", "south" }, buy_id = "axe" },
  ["铁链"]   = { hub = "changan", walk = { "east", "south" }, buy_id = "tielian" },
  ["铁锤"]   = { hub = "changan", walk = { "east", "south" }, buy_id = "hammer" },
  ["镔铁棍"] = { hub = "changan", walk = { "east", "south" }, buy_id = "tiegun" },
  ["长剑"]   = { hub = "changan", walk = { "east", "south" }, buy_id = "sword" },
  ["长枪"]   = { hub = "changan", walk = { "east", "south" }, buy_id = "spear" },
  -- 长安鞋帽衣铺 (/d/city/xiemao)
  ["圆口布鞋"] = { hub = "changan", walk = { "south", "south", "south", "east" }, buy_id = "shoes" },
  ["毡帽"]     = { hub = "changan", walk = { "south", "south", "south", "east" }, buy_id = "hat" },
  ["皮袍"]     = { hub = "changan", walk = { "south", "south", "south", "east" }, buy_id = "pipao" },
  ["马褂"]     = { hub = "changan", walk = { "south", "south", "south", "east" }, buy_id = "magua" },
  -- 药铺 / 杂货铺 / 酒馆
  ["猕猴桃干"] = { hub = "changan", walk = { "south", "south", "east" }, buy_id = "taogan" },
  ["布袋"]     = { hub = "changan", walk = { "south", "south", "south", "south", "west", "west" }, buy_id = "bag" },
  ["醋坛子"]   = { hub = "changan", walk = { "south", "south", "south", "south", "west", "west" }, buy_id = "cutan" },
  ["炸鸡腿"]   = { hub = "changan", walk = { "west", "west", "west", "south", "southeast", "east" }, buy_id = "jitui" },
  ["红烧狗肉"] = { hub = "changan", walk = { "west", "west", "west", "south", "southeast", "east" }, buy_id = "gourou" },
  ["蒸酥"]     = { hub = "changan", walk = { "west", "west", "west", "south", "southeast", "east" }, buy_id = "zhengsu" },
  -- 长安乐府
  ["五香茶干"]   = { hub = "changan", walk = { "south", "south", "west", "up", "up" }, buy_id = "cha gan" },
  ["水晶葡萄"]   = { hub = "changan", walk = { "south", "south", "west", "up", "up" }, buy_id = "putao" },
  ["红烧茯苓猪"] = { hub = "changan", walk = { "south", "south", "west", "up", "up" }, buy_id = "pig" },
  ["花生豆"]     = { hub = "changan", walk = { "south", "south", "west", "up", "up" }, buy_id = "huasheng" },
  ["花雕酒袋"]   = { hub = "changan", walk = { "south", "south", "west", "up", "up" }, buy_id = "jiudai" },
  ["葡萄干"]     = { hub = "changan", walk = { "south", "south", "west", "up", "up" }, buy_id = "putao gan" },
  ["桂花酒袋"]   = { hub = "changan", walk = { "south", "south", "west", "up", "up", "up" }, buy_id = "jiudai" },
  -- 长安毛货铺（15 色毫毛）
  ["栗色毫毛"] = { hub = "changan", walk = { "south", "south", "south", "west" }, buy_id = "maroonhair" },
  ["棕色毫毛"] = { hub = "changan", walk = { "south", "south", "south", "west" }, buy_id = "brownhair" },
  ["橙色毫毛"] = { hub = "changan", walk = { "south", "south", "south", "west" }, buy_id = "orangehair" },
  ["琥色毫毛"] = { hub = "changan", walk = { "south", "south", "south", "west" }, buy_id = "amberhair" },
  ["白色毫毛"] = { hub = "changan", walk = { "south", "south", "south", "west" }, buy_id = "whitehair" },
  ["粉色毫毛"] = { hub = "changan", walk = { "south", "south", "south", "west" }, buy_id = "pinkhair" },
  ["紫色毫毛"] = { hub = "changan", walk = { "south", "south", "south", "west" }, buy_id = "violethair" },
  ["绛色毫毛"] = { hub = "changan", walk = { "south", "south", "south", "west" }, buy_id = "magentahair" },
  ["绯色毫毛"] = { hub = "changan", walk = { "south", "south", "south", "west" }, buy_id = "scarlethair" },
  ["绿色毫毛"] = { hub = "changan", walk = { "south", "south", "south", "west" }, buy_id = "greenhair" },
  ["蓝色毫毛"] = { hub = "changan", walk = { "south", "south", "south", "west" }, buy_id = "bluehair" },
  ["赤色毫毛"] = { hub = "changan", walk = { "south", "south", "south", "west" }, buy_id = "redhair" },
  ["靛色毫毛"] = { hub = "changan", walk = { "south", "south", "south", "west" }, buy_id = "indigohair" },
  ["黄色毫毛"] = { hub = "changan", walk = { "south", "south", "south", "west" }, buy_id = "yellowhair" },
  ["黑色毫毛"] = { hub = "changan", walk = { "south", "south", "south", "west" }, buy_id = "blackhair" },
  -- 开封春春茶馆
  ["茶壶"] = { hub = "kaifeng", walk = { "northwest", "west" }, buy_id = "chahu" },
  ["茶干"] = { hub = "kaifeng", walk = { "northwest", "west" }, buy_id = "chagan" },
}

-- 按长度降序预排物品名，避免短词误匹配长词（如 葡萄干 vs 葡萄）
local SORTED_ITEM_NAMES = {}
for k in pairs(SHOP_ITEMS) do table.insert(SORTED_ITEM_NAMES, k) end
table.sort(SORTED_ITEM_NAMES, function(a, b) return #a > #b end)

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
  Kaifeng.current_item = nil
  Kaifeng.current_walk = nil
  Kaifeng.current_hub  = nil
  if XYJ.fly    then XYJ.fly.cancel() end
  if XYJ.walker then XYJ.walker.stop() end
  XYJ.log("INFO", string.format("[KF] 开封任务已关闭（累计完成 %d，三心宫洗牌 %d，原因：%s）",
    Kaifeng.stats.done, Kaifeng.stats.resets, tostring(reason or "done")))
end

-- 安全跨点导航：若当前在室内，先原路退回室外枢纽，再 fly 到目标枢纽并走入目标房
local function travel_to(hub, walk_steps, after_fn)
  if not is_active() then return end
  clear_timers()

  local function fly_and_walk()
    if not is_active() then return end
    local function do_walk()
      if not is_active() then return end
      Kaifeng.current_hub = hub
      if walk_steps and #walk_steps > 0 then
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
        Kaifeng.current_walk = nil
        after_fn()
      end
    end

    if Kaifeng.current_hub == hub and not Kaifeng.current_walk then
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
        Kaifeng.current_walk = nil
        do_walk()
      end)
    end
  end

  if Kaifeng.current_walk and #Kaifeng.current_walk > 0 then
    local back = reverse_path(Kaifeng.current_walk)
    Kaifeng.current_walk = nil
    XYJ.walker.walk(back, function()
      if is_active() then fly_and_walk() end
    end)
  else
    fly_and_walk()
  end
end

-- 前向声明
local next_slot, buy_and_deliver, claim_reward, do_cancel_reset, withdraw_gold

next_slot = function()
  if not is_active() then return end
  clear_timers()

  -- 查找下一个尚未判为不可直购的槽位
  local chosen = nil
  for i = 1, #SLOTS do
    if not Kaifeng.tried_slots[i] then
      Kaifeng.slot_idx = i
      chosen = SLOTS[i]
      break
    end
  end

  if not chosen then
    XYJ.log("WARN", "[KF] 5 个买物槽位均无法在长安/开封直购，前往三心宫捐款洗牌...")
    do_cancel_reset(true)
    return
  end

  Kaifeng.state = "TO_NPC"
  Kaifeng.current_item = nil
  XYJ.log("INFO", string.format("[KF] 前往开封【%s】接取任务...", chosen.label))

  travel_to("kaifeng", chosen.walk, function()
    if not is_active() then return end
    Kaifeng.state = "ASKING"
    XYJ.sender.send("ask " .. chosen.npc .. " about " .. chosen.ask)

    set_timer("ask_timeout", 4.5, function()
      if is_active() and Kaifeng.state == "ASKING" then
        XYJ.log("INFO", string.format("[KF] 【%s】所需物品不在直购表内，跳过并检查下一槽位", chosen.label))
        Kaifeng.tried_slots[Kaifeng.slot_idx] = true
        next_slot()
      end
    end)
  end)
end

buy_and_deliver = function(item_name, shop)
  if not is_active() then return end
  clear_timers()
  local slot = SLOTS[Kaifeng.slot_idx]
  Kaifeng.current_item = { name = item_name, shop = shop }
  Kaifeng.state = "BUYING"
  XYJ.log("OK", string.format("[KF] 命中直购物品【%s】-> 前往 %s 购买 (%s)", item_name, shop.hub, shop.buy_id))

  travel_to(shop.hub, shop.walk, function()
    if not is_active() then return end
    XYJ.sender.send("buy " .. shop.buy_id)
    set_timer("post_buy", 1.2, function()
      if not is_active() or Kaifeng.state ~= "BUYING" then return end
      Kaifeng.state = "DELIVERING"
      XYJ.log("INFO", string.format("[KF] 已购入【%s】，返回开封【%s】交付...", item_name, slot.label))
      travel_to("kaifeng", slot.walk, function()
        if not is_active() then return end
        XYJ.sender.send("give " .. shop.buy_id .. " to " .. slot.npc)
        set_timer("give_check", 4.0, function()
          if is_active() and Kaifeng.state == "DELIVERING" then
            -- 若未收到拒收也未收到祥云，再补交一次兜底
            XYJ.sender.send("give " .. shop.buy_id .. " to " .. slot.npc)
          end
        end)
      end)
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
        XYJ.log("WARN", "[KF] 等待皇宫赏赐超时（可能当前无待领祥云），退出大殿")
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
  XYJ.log("INFO", string.format("[KF] 身上金子不足，前往长安钱庄取 %d 两黄金...", Kaifeng.cfg.withdraw_gold))
  travel_to("changan", PATH_BANK, function()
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
      -- wanshou -> north(sanxin) -> north(ningxin) -> ning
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
  XYJ.runner.acquire("kf", shutdown)
  Kaifeng.loop_mode    = (mode == "loop")
  Kaifeng.tried_slots  = {}
  Kaifeng.current_walk = nil
  Kaifeng.current_hub  = nil
  XYJ.log("OK", string.format("[KF] 启动开封府买物 Quest（模式：%s）", Kaifeng.loop_mode and "循环" or "单次"))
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
  if is_active() then
    XYJ.runner.release("手动停止")
  else
    shutdown("手动停止")
  end
end

-- ======================== 精确触发器 ========================

-- 1. 身上已有待领祥云 -> 立刻转去长安皇宫领赏
XYJ.reg_trigger(tempRegexTrigger("身上祥云环绕，何不去从速赴长安进宫请赏？", function()
  if is_active() and Kaifeng.state == "ASKING" then
    claim_reward(true)
  end
end))

-- 2. 领任务时扫描物品名：命中 SHOP_ITEMS 立刻直购交付
XYJ.reg_trigger(tempRegexTrigger("^(.+)$", function()
  if not is_active() or Kaifeng.state ~= "ASKING" then return end
  local l = matches[2]
  for _, name in ipairs(SORTED_ITEM_NAMES) do
    if l:find(name, 1, true) then
      buy_and_deliver(name, SHOP_ITEMS[name])
      return
    end
  end
end))

-- 3. 交任务过早(35~115s 保护期) -> 自动等待 15 秒后重交
XYJ.reg_trigger(tempRegexTrigger("(?:不会这么快吧|老夫怕是有假|妾身怕是有假|姑娘想要真货也|俺老猪不要假货)", function()
  if not is_active() or Kaifeng.state ~= "DELIVERING" or not Kaifeng.current_item then return end
  clear_timers()
  local slot = SLOTS[Kaifeng.slot_idx]
  local buy_id = Kaifeng.current_item.shop.buy_id
  XYJ.log("INFO", string.format("[KF] 交付过早（受 35~115 秒冷却保护），%d 秒后自动重试交付...", Kaifeng.cfg.retry_give_s))
  set_timer("retry_give", Kaifeng.cfg.retry_give_s, function()
    if is_active() and Kaifeng.state == "DELIVERING" then
      XYJ.sender.send("give " .. buy_id .. " to " .. slot.npc)
    end
  end)
end))

-- 4. 交付成功升起祥云 -> 前往长安皇宫请赏
XYJ.reg_trigger(tempRegexTrigger("慢慢地一小团.+色祥云在你的身边升起。", function()
  if is_active() and Kaifeng.state == "DELIVERING" then
    Kaifeng.stats.done = Kaifeng.stats.done + 1
    Kaifeng.tried_slots[Kaifeng.slot_idx] = nil -- 该槽位已清空可再接
    XYJ.log("OK", string.format("[KF] 第 %d 个开封任务交付成功！前往皇宫领赏", Kaifeng.stats.done))
    set_timer("go_palace", 0.8, function()
      if is_active() then claim_reward(Kaifeng.loop_mode) end
    end)
  end
end))

-- 5. 长安皇宫领赏完毕（清零 quest/reward 并解除 busy）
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

-- 6. 捐款没金子 -> 自动去长安钱庄取款再回来洗牌
XYJ.reg_trigger(tempRegexTrigger("(?:你身上没有这样东西。|你没有那么多的)", function()
  if is_active() and Kaifeng.state == "CANCEL_DONATE" then
    clear_timers()
    local resume = Kaifeng._resume_after_cancel
    withdraw_gold(function()
      do_cancel_reset(resume)
    end)
  end
end))

-- 7. 三心宫三拜流转：宁心(ning) -> 清心(qing) -> 静心(jing) -> 回三心宫自动清 8 槽
XYJ.reg_trigger(tempRegexTrigger("你深深地吐出一口气，徐徐站了起来。", function()
  if not is_active() or Kaifeng.state ~= "CANCEL_SIT" then return end
  clear_timers()

  if Kaifeng.sit_stage == 1 then
    Kaifeng.sit_stage = 2
    XYJ.walker.walk({ "west" }, function(ok)
      if is_active() and ok then
        XYJ.log("INFO", "[KF] [2/3] 清心宫 -> qing")
        XYJ.sender.send("qing")
      end
    end)
  elseif Kaifeng.sit_stage == 2 then
    Kaifeng.sit_stage = 3
    XYJ.walker.walk({ "east", "east" }, function(ok)
      if is_active() and ok then
        XYJ.log("INFO", "[KF] [3/3] 静心宫 -> jing")
        XYJ.sender.send("jing")
      end
    end)
  elseif Kaifeng.sit_stage == 3 then
    Kaifeng.state = "CANCEL_CLEAR"
    -- jingxin -> west(ningxin) -> south(sanxin 触发清空)
    XYJ.walker.walk({ "west", "south" }, function(ok)
      if is_active() and ok then
        XYJ.log("INFO", "[KF] 已返抵三心宫，等待清空 8 槽...")
      end
    end)
  end
end))

XYJ.reg_trigger(tempRegexTrigger("你走出三心宫，呼出一口气，顿时心境明朗如镜。", function()
  if not is_active() or Kaifeng.state ~= "CANCEL_CLEAR" then return end
  clear_timers()
  Kaifeng.stats.resets = Kaifeng.stats.resets + 1
  Kaifeng.tried_slots = {}
  XYJ.log("OK", "[KF] 三心宫三拜完成，全部 8 个开封任务槽已清空！")

  -- 从三心宫退回万寿宫门外，再按需续跑
  XYJ.walker.walk({ "south" }, function()
    if not is_active() then return end
    Kaifeng.current_walk = PATH_WANSHOU
    if Kaifeng._resume_after_cancel and Kaifeng.loop_mode then
      next_slot()
    else
      XYJ.runner.release("三心宫洗牌完成")
    end
  end)
end))

return Kaifeng
