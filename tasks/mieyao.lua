-- ~/xyj-bot/tasks/mieyao.lua
-- 袁天罡 / 李靖灭妖模块（复用 mp_routes + mieyao_routes 全覆盖路由，支持双轮复扫、WAIT_MANUAL 保活与起飞自愈）
local Mieyao = {
  state        = "IDLE", -- IDLE / TO_NPC / ASKING / TO_REGION / ENTER_DREAM / SEARCH / WESTWAY_CAVE / WUDIDONG_CAVE / WAIT_MANUAL / FIGHT / WAIT_WAKEUP / RECOVER / WAIT_CD / CANCELING / AUTO_CANCELING
  profile      = nil,    -- "ytg" or "lijing"
  loop_mode    = false,
  round_settled = false,
  consec_aborts = 0,
  target       = nil,    -- { name = "...", id = "...", region = "..." }
  timers       = {},
  search_steps = 0,
  search_pass  = 0,
  last_dir     = nil,
  check_bishui = false,
  has_bishui   = false,
  dream_phase        = nil,
  has_pillow         = false,
  dream_rent_tried   = false,
  dream_sleep_retries = 0,
  cave_phase       = nil,
  cave_break_count = 0,
  cave_on_open     = nil,
  cave_fallback_cb = nil,
  wdd_phase        = nil,
  wdd_push_count   = 0,
  wdd_heal_waits   = 0,
  stats        = { killed = 0, canceled = 0 },
  cfg = {
    max_search_steps = 45,  -- 单区域自动搜图上限，超出暂停交由人工
    search_step_sec  = 1.6, -- 搜图步进间隔
    cd_retry_sec     = 15,  -- 冷却未到时重试询问间隔
  },
}

local MP_ROUTE_ALIASES = {
  ["通天河"] = "陈家庄",
  ["玉华县"] = "玉华府",
}

-- 室内房 -> 1~4 步退至最近室外房（红楼一梦 + 长安城西隐藏山洞 + 无底洞地表/洞内，室外房可直接 fly）
local INDOOR_TO_OUTDOORS = {
  ["/d/ourhome/honglou/cglaem"]        = { "west" },
  ["/d/ourhome/honglou/dream"]         = { "east" },
  ["/d/ourhome/honglou/wow"]           = { "west", "south" },
  ["/d/ourhome/honglou/yard1"]         = { "south" },
  ["/d/ourhome/honglou/village"]       = { "north" },
  ["/d/ourhome/honglou/cottage"]       = { "out", "north" },
  ["/d/ourhome/honglou/yard2"]         = { "south" },
  ["/d/ourhome/honglou/lihuashu"]      = { "west", "south" },
  ["/d/ourhome/honglou/miner"]         = { "east", "south" },
  ["/d/ourhome/honglou/none"]          = { "down" },
  ["/d/ourhome/honglou/main"]          = { "north" },
  ["/d/ourhome/honglou/maineast"]      = { "west", "north" },
  ["/d/ourhome/honglou/mainwest"]      = { "east", "north" },
  ["/d/ourhome/honglou/fairyplace"]    = { "down", "north" },
  ["/d/ourhome/honglou/cool"]          = { "up" },
  ["/d/westway/lu1"]                   = { "south" },
  ["/d/westway/lu2"]                   = { "south", "south" },
  ["/d/westway/lu3"]                   = { "south", "south", "south" },
  -- 无底洞地表 7 间室内房
  ["/d/qujing/wudidong/dibaohouse"]    = { "south" },
  ["/d/qujing/wudidong/shop"]          = { "north" },
  ["/d/qujing/wudidong/smithy"]        = { "south" },
  ["/d/qujing/wudidong/xuetang"]       = { "south" },
  ["/d/qujing/wudidong/zhanghome"]     = { "north" },
  ["/d/qujing/wudidong/temple-qiandian"] = { "north" },
  ["/d/qujing/wudidong/temple-houdian"]  = { "north", "north" },
  -- 无底洞洞内 8 间室内房
  ["/d/qujing/wudidong/shanlu1"]       = { "southwest", "southup" },
  ["/d/qujing/wudidong/shanlu2"]       = { "southup" },
  ["/d/qujing/wudidong/dong1"]         = { "up" },
  ["/d/qujing/wudidong/dong2"]         = { "south", "up" },
  ["/d/qujing/wudidong/kitchen"]       = { "east", "south", "up" },
  ["/d/qujing/wudidong/square2"]       = { "south", "south", "up" },
  ["/d/qujing/wudidong/guanjia"]       = { "east", "south", "south", "up" },
  ["/d/qujing/wudidong/houdong"]       = { "south", "south", "south", "up" },
}

local function resolve_route(region_name)
  if not region_name then return nil, nil end
  if XYJ.mp_routes then
    local r = XYJ.mp_routes[region_name] or XYJ.mp_routes[MP_ROUTE_ALIASES[region_name]]
    if r then return r, "mp_routes" end
  end
  if XYJ.mieyao_routes and XYJ.mieyao_routes[region_name] then
    return XYJ.mieyao_routes[region_name], "mieyao_routes"
  end
  local reg = XYJ.regions and XYJ.regions.get(region_name) or nil
  if reg then return reg, "regions" end
  return nil, nil
end

local PROFILES = {
  ytg = {
    key         = "ytg",
    label       = "袁天罡灭妖",
    fly_hub     = "changan",
    walk_to_npc = { "north", "north", "west" },
    npc_id      = "yuan",
    cooldown    = 300,
  },
  lijing = {
    key         = "lijing",
    label       = "李靖灭妖",
    fly_hub     = "sky",
    walk_to_npc = {
      "east", "east", "east", "east",
      "north", "north", "north", "north", "north",
      "west", "west", "south", "south", "east", "east", "north", "up",
    },
    npc_id      = "li",
    cooldown    = 90,
  },
}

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

local function clear_timers()
  for k, id in pairs(Mieyao.timers) do
    if id then killTimer(id) end
    Mieyao.timers[k] = nil
  end
end

local function set_timer(name, sec, fn)
  if Mieyao.timers[name] then
    killTimer(Mieyao.timers[name])
    Mieyao.timers[name] = nil
  end
  Mieyao.timers[name] = XYJ.reg_timer(tempTimer(sec, function()
    Mieyao.timers[name] = nil
    fn()
  end))
end

local function active_profile()
  return Mieyao.profile and PROFILES[Mieyao.profile] or nil
end

local function is_active()
  return Mieyao.profile ~= nil and XYJ.runner.is_running(Mieyao.profile)
end

local function shutdown(reason)
  clear_timers()
  local p = active_profile()
  Mieyao.state       = "IDLE"
  Mieyao.loop_mode   = false
  Mieyao.profile     = nil
  Mieyao.dream_phase = nil
  Mieyao.has_pillow  = false
  Mieyao.dream_rent_tried    = false
  Mieyao.dream_sleep_retries = 0
  Mieyao.cave_phase          = nil
  Mieyao.cave_break_count    = 0
  Mieyao.cave_on_open        = nil
  Mieyao.cave_fallback_cb    = nil
  Mieyao.wdd_phase           = nil
  Mieyao.wdd_push_count      = 0
  Mieyao.wdd_heal_waits      = 0
  if XYJ.fly      then XYJ.fly.cancel() end
  if XYJ.walker   then XYJ.walker.stop() end
  if XYJ.combat   and XYJ.combat.active then XYJ.combat.stop("灭妖模块退出") end
  if XYJ.recovery and XYJ.recovery.active then XYJ.recovery.stop() end
  XYJ.log("INFO", string.format("[Mieyao] %s已关闭（累计击杀 %d，取消 %d，原因：%s）",
    p and p.label or "灭妖", Mieyao.stats.killed, Mieyao.stats.canceled, tostring(reason or "done")))
end

-- 前向声明
local goto_npc, ask_quest, goto_region, enter_dream, start_search, enter_westway_cave, start_break_tielong, enter_wudidong_cave, try_push_statue, enter_wait_manual, engage_target, enter_recover
local enter_recover_and_requeue, auto_cancel_and_reask, enter_wait_wakeup

-- 起飞状态自愈重试（最多 2 次）：覆盖 low_sen / low_kee / low_mana / busy / 战斗中
local function safe_fly_go(hub, on_done, attempt)
  attempt = attempt or 0
  if not is_active() then return end

  XYJ.fly.go(hub, function(ok, reason)
    if not is_active() then return end
    if ok then
      on_done(true, reason)
      return
    end

    local r = tostring(reason or "")
    if attempt < 2 then
      if r:find("low_sen", 1, true) or r:find("精神", 1, true) then
        XYJ.log("INFO", string.format("[Mieyao] 起飞精神不足，瞬发 exert refresh 并于 1.0s 后重试 (%d/2)", attempt + 1))
        XYJ.sender.send("exert refresh")
        set_timer("fly_retry", 1.0, function() safe_fly_go(hub, on_done, attempt + 1) end)
        return
      elseif r:find("low_kee", 1, true) or r:find("气血", 1, true) then
        XYJ.log("INFO", string.format("[Mieyao] 起飞气血不足，瞬发 exert recover 并于 1.0s 后重试 (%d/2)", attempt + 1))
        XYJ.sender.send("exert recover")
        set_timer("fly_retry", 1.0, function() safe_fly_go(hub, on_done, attempt + 1) end)
        return
      elseif r:find("low_mana", 1, true) or r:find("法力", 1, true) then
        XYJ.log("INFO", string.format("[Mieyao] 起飞法力不足，快速补法力后重试 (%d/2)", attempt + 1))
        if XYJ.recovery then
          XYJ.recovery.start(function()
            if is_active() then safe_fly_go(hub, on_done, attempt + 1) end
          end)
          return
        end
      elseif r:find("busy", 1, true) or r:find("战斗", 1, true) or r:find("忙", 1, true) then
        XYJ.log("INFO", string.format("[Mieyao] 起飞遇忙乱/战斗残留，2.0s 后重试 (%d/2)", attempt + 1))
        set_timer("fly_retry", 2.0, function() safe_fly_go(hub, on_done, attempt + 1) end)
        return
      end
    end

    on_done(false, reason)
  end)
end

goto_npc = function(after_fn)
  local p = active_profile()
  if not p or not is_active() then return end
  clear_timers()
  Mieyao.state = "TO_NPC"

  local function do_fly_npc()
    if not is_active() then return end
    XYJ.log("INFO", string.format("[Mieyao] 前往 %s 处 (fly %s)...", p.label, p.fly_hub))
    safe_fly_go(p.fly_hub, function(ok, reason)
      if not is_active() then return end
      if not ok then
        XYJ.log("WARN", "[Mieyao] 飞行失败：" .. tostring(reason) .. "，请走出室外或先 #rec")
        XYJ.runner.release("飞行失败")
        return
      end
      XYJ.walker.walk(p.walk_to_npc, function(ok2, reason2)
        if not is_active() then return end
        if not ok2 then
          XYJ.log("WARN", "[Mieyao] 前往 NPC 路径受阻：" .. tostring(reason2))
          XYJ.runner.release("寻路受阻")
          return
        end
        after_fn()
      end)
    end)
  end

  -- 若当前位于龙宫水下入口 under1，先上浮至东海海岸（室外）再起飞
  local cur_room = XYJ.walker and XYJ.walker.last_room or ""
  if cur_room == "/d/sea/under1" then
    XYJ.log("INFO", "[Mieyao] 处于东海海底入口，先上浮至海岸再起飞...")
    XYJ.walker.walk({ "up" }, function() do_fly_npc() end)
    return
  end

  -- 若当前位于长安城西铁笼内，先 break 开笼并退至石栈道（室外）再起飞
  if cur_room == "/d/westway/tielong" then
    XYJ.log("INFO", "[Mieyao] 处于长安城西铁笼内，先自动 break 开笼并退至石栈道再起飞...")
    start_break_tielong(function()
      if not is_active() then return end
      XYJ.walker.walk({ "out", "south" }, function() do_fly_npc() end)
    end)
    return
  end

  -- 若当前位于红楼一梦或长安城西隐藏洞室内房，先自动走 1~3 步到室外房再起飞
  local out_steps = INDOOR_TO_OUTDOORS[cur_room]
  if out_steps then
    XYJ.log("INFO", string.format("[Mieyao] 处于室内房 (%s)，先走 %d 步至室外再起飞...", cur_room, #out_steps))
    XYJ.walker.walk(out_steps, function() do_fly_npc() end)
    return
  end

  do_fly_npc()
end

ask_quest = function()
  local p = active_profile()
  if not p or not is_active() then return end
  clear_timers()
  Mieyao.state = "ASKING"
  XYJ.log("INFO", string.format("[Mieyao] 正在领取任务 -> ask %s about kill", p.npc_id))
  XYJ.sender.send("ask " .. p.npc_id .. " about kill")

  set_timer("ask_timeout", 6, function()
    if Mieyao.state == "ASKING" then
      XYJ.log("WARN", "[Mieyao] 领取任务超时未收到播报，已暂停，请确认 NPC 是否在场")
      XYJ.runner.release("领任务超时")
    end
  end)
end

enter_wait_manual = function(reason)
  if not is_active() or not Mieyao.target then return end
  clear_timers()
  if XYJ.walker then XYJ.walker.stop() end
  Mieyao.state = "WAIT_MANUAL"
  local t = Mieyao.target
  XYJ.log("WARN", string.format("[Mieyao] %s -> 切入【等待人工寻怪】保活态：目标 %s(%s) @ %s",
    tostring(reason or "巡逻未遇目标"), t.name, t.id, t.region))
  XYJ.log("INFO", string.format("[Mieyao] 请手动寻找目标：进房遇怪自动开杀，手动击杀后自动恢复续跑（#stop 或 #%s cancel 可取消）",
    tostring(Mieyao.profile or "lijing")))
  if XYJ.ui and XYJ.ui.refresh then XYJ.ui.refresh() end
end

enter_dream = function()
  local t = Mieyao.target
  if not t or not is_active() then return end
  clear_timers()
  Mieyao.state               = "ENTER_DREAM"
  Mieyao.dream_phase         = "TO_KEZHAN"
  Mieyao.has_pillow          = false
  Mieyao.dream_rent_tried    = false
  Mieyao.dream_sleep_retries = 0

  -- 整体入梦安全超时兜底（180 秒，覆盖 90s 冷却 + 15s 睡眠 + 步行）
  set_timer("dream_overall_timeout", 180, function()
    if is_active() and Mieyao.state == "ENTER_DREAM" then
      Mieyao.dream_phase = nil
      enter_wait_manual("红楼一梦入梦流程超时（180秒）")
    end
  end)

  local function do_enter_sleep_room()
    if not is_active() or Mieyao.state ~= "ENTER_DREAM" then return end
    Mieyao.dream_phase = "ENTER_SLEEP"
    XYJ.log("INFO", "[Mieyao] 正在进入南城客栈睡房 (east)...")
    XYJ.walker.walk({ "east" }, function(ok_e, reason_e)
      if not is_active() or Mieyao.state ~= "ENTER_DREAM" then return end
      if not ok_e then
        -- 若因店小二拦路触发了自动付房钱流程，由触发器接管重入，此处不提前退出
        if Mieyao.dream_phase == "PAYING_RENT" then return end
        Mieyao.dream_phase = nil
        enter_wait_manual("进入客栈睡房失败: " .. tostring(reason_e))
        return
      end
      Mieyao.dream_phase = "SLEEPING"
      XYJ.log("INFO", "[Mieyao] 已进入客栈睡房，执行 sleep 等待黄粱枕入梦...")
      XYJ.sender.send("sleep")
    end)
  end

  -- 若当前已在红楼一梦内，无需重复买枕入梦
  local cur_room = XYJ.walker and XYJ.walker.last_room or ""
  if cur_room == "/d/ourhome/honglou/kat" then
    XYJ.log("OK", "[Mieyao] 已身处红楼一梦起点 (kat)，直接启动全区巡逻")
    Mieyao.dream_phase = nil
    start_search()
    return
  end

  local function arrive_kezhan()
    if not is_active() or Mieyao.state ~= "ENTER_DREAM" then return end
    Mieyao.dream_phase = "CHECK_PILLOW"
    Mieyao.has_pillow  = false
    XYJ.log("INFO", "[Mieyao] 已抵南城客栈，检查背包是否已有黄粱枕...")
    XYJ.sender.send("i")
    set_timer("dream_check_pillow", 1.5, function()
      if not is_active() or Mieyao.state ~= "ENTER_DREAM" or Mieyao.dream_phase ~= "CHECK_PILLOW" then return end
      if Mieyao.has_pillow then
        XYJ.log("OK", "[Mieyao] 检测到随身已有黄粱枕，直接进睡房入梦")
        do_enter_sleep_room()
      else
        Mieyao.dream_phase = "BUYING"
        XYJ.log("INFO", "[Mieyao] 未检测到黄粱枕，向店小二购买 -> buy pillow")
        XYJ.sender.send("buy pillow")
        set_timer("dream_after_buy", 1.5, function()
          if is_active() and Mieyao.state == "ENTER_DREAM" and Mieyao.dream_phase == "BUYING" then
            do_enter_sleep_room()
          end
        end)
      end
    end)
  end

  XYJ.log("INFO", string.format("[Mieyao] 目标【%s(%s)】位于【红楼一梦】-> 飞长安前往南城客栈买枕入梦", t.name, t.id))
  safe_fly_go("changan", function(ok, reason)
    if not is_active() or Mieyao.state ~= "ENTER_DREAM" then return end
    if not ok then
      Mieyao.dream_phase = nil
      enter_wait_manual("飞往长安准备入梦失败: " .. tostring(reason))
      return
    end
    XYJ.walker.walk({ "south", "east" }, function(ok2, r2)
      if not is_active() or Mieyao.state ~= "ENTER_DREAM" then return end
      if not ok2 then
        Mieyao.dream_phase = nil
        enter_wait_manual("前往南城客栈受阻: " .. tostring(r2))
        return
      end
      arrive_kezhan()
    end)
  end)
end

goto_region = function()
  local t = Mieyao.target
  if not t or not is_active() then return end
  clear_timers()

  local route, src = resolve_route(t.region)
  if route and route.entry_mode == "honglou_dream" then
    enter_dream()
    return
  end
  if not route or not route.hub then
    enter_wait_manual("目标区域【" .. tostring(t.region) .. "】无常规直飞枢纽")
    return
  end

  local function proceed_fly()
    if not is_active() then return end
    Mieyao.state = "TO_REGION"
    XYJ.log("INFO", string.format("[Mieyao] 目标【%s(%s)】位于【%s】(%s) -> fly %s",
      t.name, t.id, t.region, tostring(src), route.hub))

    safe_fly_go(route.hub, function(ok, reason)
      if not is_active() then return end
      if not ok then
        enter_wait_manual("飞往区域失败: " .. tostring(reason))
        return
      end
      if route.entry and #route.entry > 0 then
        XYJ.log("INFO", string.format("[Mieyao] 正在沿固定路径进入【%s】(%d 步)...", t.region, #route.entry))
        XYJ.walker.walk(route.entry, function(ok2, r2)
          if not is_active() then return end
          if not ok2 then
            enter_wait_manual("进区路径受阻: " .. tostring(r2))
            return
          end
          if Mieyao.state == "TO_REGION" then start_search() end
        end)
      else
        set_timer("post_fly_search", 0.8, function()
          if Mieyao.state == "TO_REGION" then start_search() end
        end)
      end
    end)
  end

  -- 龙宫需核验随身是否携带避水咒，无则直接切入人工保活避免白走 19 步
  if route.require_bishui then
    Mieyao.check_bishui = true
    Mieyao.has_bishui   = false
    XYJ.log("INFO", "[Mieyao] 目标位于龙宫，先核验是否随身携带避水咒...")
    XYJ.sender.send("i")
    set_timer("bishui_check", 1.8, function()
      Mieyao.check_bishui = false
      if not is_active() then return end
      if Mieyao.has_bishui then
        XYJ.log("OK", "[Mieyao] 检测到避水咒，开始前往东海潜入龙宫")
        proceed_fly()
      else
        enter_wait_manual("龙宫需随身携带避水咒，未检测到避水咒")
      end
    end)
    return
  end

  proceed_fly()
end

start_break_tielong = function(on_open_cb)
  if not is_active() then return end
  Mieyao.cave_phase       = "BREAKING"
  Mieyao.cave_break_count = 0
  Mieyao.cave_on_open     = on_open_cb

  local function tick_break()
    if not is_active() or Mieyao.cave_phase ~= "BREAKING" or Mieyao.state == "FIGHT" then return end
    Mieyao.cave_break_count = (Mieyao.cave_break_count or 0) + 1
    if Mieyao.cave_break_count > 60 then
      Mieyao.cave_phase   = nil
      Mieyao.cave_on_open = nil
      if Mieyao.state == "WESTWAY_CAVE" then
        enter_wait_manual("铁笼连续 break 超过 60 次仍未打开")
      else
        XYJ.log("WARN", "[Mieyao] 铁笼连续 break 超过 60 次仍未打开，已暂停交还人工")
        XYJ.runner.release("铁笼破拆超时")
      end
      return
    end
    local d = XYJ.status and XYJ.status.data or nil
    if d and d.eff_kee and d.eff_kee > 0 and d.kee < d.eff_kee * 0.5 and (d.force or 0) >= 50 then
      XYJ.sender.send("exert recover")
      set_timer("cave_break_tick", 1.2, tick_break)
      return
    end
    XYJ.sender.send("break")
    set_timer("cave_break_tick", 0.6, tick_break)
  end

  XYJ.log("INFO", "[Mieyao] 开始循环破拆铁笼 (break，最多 60 次)...")
  tick_break()
end

enter_westway_cave = function(on_fallback_pass2)
  if not is_active() or not Mieyao.target then return end
  clear_timers()
  Mieyao.state            = "WESTWAY_CAVE"
  Mieyao.cave_phase       = "WAIT_DROP"
  Mieyao.cave_break_count = 0
  Mieyao.cave_on_open     = nil
  Mieyao.cave_fallback_cb = on_fallback_pass2

  XYJ.log("INFO", "[Mieyao] 长安城西常规 14 房未遇目标，在石栈道等待 25 秒机关掉落铁笼（30 秒超时兜底）...")
  set_timer("cave_drop_timeout", 30, function()
    if is_active() and Mieyao.state == "WESTWAY_CAVE" and Mieyao.cave_phase == "WAIT_DROP" then
      local fb = Mieyao.cave_fallback_cb
      Mieyao.state            = "SEARCH"
      Mieyao.cave_phase       = nil
      Mieyao.cave_fallback_cb = nil
      XYJ.log("WARN", "[Mieyao] 石栈道等待 30 秒未触发掉落（可能处于 300 秒冷却），转入常规第 2 轮折返复扫")
      if fb then fb() else enter_wait_manual("石栈道未触发掉落") end
    end
  end)
end

try_push_statue = function()
  if not is_active() or Mieyao.state ~= "WUDIDONG_CAVE" or Mieyao.wdd_phase ~= "PUSHING" then return end

  -- 气血 / 精神 / 内力安全护栏：绝不残血硬推
  local d = XYJ.status and XYJ.status.data or nil
  if d and d.max_kee and d.max_kee > 0 then
    local force = d.force or 0
    local low_kee = (d.kee or 0) < d.max_kee * 0.55 or (d.eff_kee or d.max_kee) < d.max_kee * 0.65
    local low_sen = d.max_sen and d.max_sen > 0 and ((d.sen or 0) < d.max_sen * 0.55)
    if force < 150 then
      Mieyao.wdd_phase = nil
      enter_wait_manual("无底洞后殿推像前内力低于 150，停止硬推以防砸晕")
      return
    end
    if low_kee or low_sen then
      Mieyao.wdd_heal_waits = (Mieyao.wdd_heal_waits or 0) + 1
      if Mieyao.wdd_heal_waits > 6 then
        Mieyao.wdd_phase = nil
        enter_wait_manual("无底洞后殿推像前气血/精神持续偏低，停止硬推")
        return
      end
      XYJ.log("INFO", "[Mieyao] 推像前气血/精神偏低，先执行疗伤与恢复...")
      XYJ.sender.send("exert heal")
      XYJ.sender.send("exert recover")
      XYJ.sender.send("exert refresh")
      XYJ.sender.send("hp")
      set_timer("wdd_push_tick", 2.5, try_push_statue)
      return
    end
  end

  Mieyao.wdd_heal_waits = 0
  Mieyao.wdd_push_count = (Mieyao.wdd_push_count or 0) + 1
  if Mieyao.wdd_push_count > 12 then
    Mieyao.wdd_phase = nil
    enter_wait_manual("无底洞后殿连续 push statue 12 次均未推开")
    return
  end

  XYJ.log("INFO", string.format("[Mieyao] 无底洞后殿尝试 push statue（第 %d/12 次）...", Mieyao.wdd_push_count))
  XYJ.sender.send("push statue")
  set_timer("wdd_push_timeout", 4.5, function()
    if is_active() and Mieyao.state == "WUDIDONG_CAVE" and Mieyao.wdd_phase == "PUSHING" then
      try_push_statue()
    end
  end)
end

enter_wudidong_cave = function()
  if not is_active() or not Mieyao.target then return end
  clear_timers()
  Mieyao.state          = "WUDIDONG_CAVE"
  Mieyao.wdd_phase      = "PUSHING"
  Mieyao.wdd_push_count = 0
  Mieyao.wdd_heal_waits = 0
  XYJ.log("INFO", "[Mieyao] 无底洞地表 15 房未遇目标，在后殿启动 push statue 自动疗伤进洞搜怪（上限 12 次）...")
  XYJ.sender.send("hp")
  set_timer("wdd_push_tick", 0.6, try_push_statue)
end

start_search = function()
  if not is_active() or not Mieyao.target then return end
  clear_timers()
  Mieyao.state = "SEARCH"
  Mieyao.search_steps = 0
  Mieyao.search_pass  = 1
  Mieyao.last_dir = nil

  local t = Mieyao.target
  local route, src = resolve_route(t.region)

  -- 1. 优先使用 mp_routes / mieyao_routes（支持随机落点归位 + 双轮折返复扫）
  if route and (src == "mp_routes" or src == "mieyao_routes") and route.patrol and #route.patrol > 0 then
    local function run_pass2()
      if not is_active() or Mieyao.state ~= "SEARCH" then return end
      if route.reverse and #route.reverse > 0 then
        Mieyao.search_pass = 2
        XYJ.log("INFO", string.format("[Mieyao] 第 1 轮未见 %s，启动第 2 轮逆向折返复扫（%d 步）...",
          t.id, #route.reverse))
        XYJ.walker.walk(route.reverse, function(ok2, r2)
          if not is_active() or Mieyao.state ~= "SEARCH" then return end
          if ok2 then
            enter_wait_manual("双轮全覆盖巡逻均未遇目标")
          else
            enter_wait_manual("第 2 轮折返巡逻中断: " .. tostring(r2))
          end
        end)
      else
        enter_wait_manual("第 1 轮巡逻未遇目标")
      end
    end

    local function run_pass1()
      if not is_active() or Mieyao.state ~= "SEARCH" then return end
      XYJ.log("INFO", string.format("[Mieyao] 启动【%s】全覆盖第 1 轮巡逻（%s，%d 步）...",
        t.region, src, #route.patrol))
      XYJ.walker.walk(route.patrol, function(ok1, r1)
        if not is_active() or Mieyao.state ~= "SEARCH" then return end
        if ok1 then
          if route.cave_fallback == "westway_tielong" then
            enter_westway_cave(run_pass2)
          elseif route.cave_fallback == "wudidong_statue" then
            enter_wudidong_cave()
          else
            run_pass2()
          end
        else
          enter_wait_manual("第 1 轮巡逻中断: " .. tostring(r1))
        end
      end)
    end

    local need_homing = not (route.entry and #route.entry > 0)
    local hm = need_homing and XYJ.fly_homing and (XYJ.fly_homing[route.hub] or XYJ.fly_homing[t.region]) or nil
    local cur_room = XYJ.walker and XYJ.walker.last_room or nil
    local home_steps = (hm and hm.homing and cur_room) and (hm.homing[cur_room] or hm.homing[cur_room .. ".c"]) or nil
    if home_steps and #home_steps > 0 then
      XYJ.log("INFO", string.format("[Mieyao] 【%s】检测到随机落点 %s，先归位（%d 步）再全覆盖巡逻",
        t.region, cur_room, #home_steps))
      XYJ.walker.walk(home_steps, function(okh, rh)
        if not is_active() or Mieyao.state ~= "SEARCH" then return end
        if not okh then
          enter_wait_manual("归位受阻: " .. tostring(rh))
          return
        end
        run_pass1()
      end)
    else
      run_pass1()
    end
    return
  end

  -- 2. 次选统一区域巡逻入口（如荆棘岭 @push_jingji）
  if XYJ.regions and XYJ.regions.start_patrol(t.region, function(ok, reason)
    if not is_active() or Mieyao.state ~= "SEARCH" then return end
    enter_wait_manual(ok and "区域巡逻未遇目标" or ("巡逻中断: " .. tostring(reason)))
  end) then
    return
  end

  -- 3. 兜底防回头搜索
  local empty_exits = 0
  XYJ.log("INFO", string.format("[Mieyao] 开始在【%s】受控搜寻 %s（最多 %d 步）",
    t.region, t.id, Mieyao.cfg.max_search_steps))

  local function step()
    if Mieyao.state ~= "SEARCH" then return end
    if Mieyao.search_steps >= Mieyao.cfg.max_search_steps then
      enter_wait_manual(string.format("已搜寻 %d 步未找到目标", Mieyao.search_steps))
      return
    end

    local exits = XYJ.walker and XYJ.walker.last_exits or {}
    if #exits == 0 then
      empty_exits = empty_exits + 1
      if empty_exits >= 2 then
        enter_wait_manual("当前房间无明显出口")
        return
      end
      XYJ.sender.send("look")
      set_timer("search", 2.0, step)
      return
    end
    empty_exits = 0

    local back = Mieyao.last_dir and OPPOSITE[Mieyao.last_dir] or nil
    local pool = {}
    for _, d in ipairs(exits) do
      if d ~= back then table.insert(pool, d) end
    end
    if #pool == 0 then pool = exits end

    local dir = pool[math.random(1, #pool)]
    Mieyao.last_dir = dir
    Mieyao.search_steps = Mieyao.search_steps + 1
    XYJ.sender.send(dir)
    set_timer("search", Mieyao.cfg.search_step_sec, step)
  end

  set_timer("search", 0.8, step)
end

engage_target = function()
  if not is_active() or not Mieyao.target or Mieyao.state == "FIGHT" then return end
  clear_timers()
  XYJ.sender.clear()
  if XYJ.walker then XYJ.walker.stop() end

  Mieyao.cave_phase       = nil
  Mieyao.cave_on_open     = nil
  Mieyao.cave_fallback_cb = nil
  Mieyao.wdd_phase        = nil
  Mieyao.wdd_push_count   = 0
  Mieyao.wdd_heal_waits   = 0
  Mieyao.state            = "FIGHT"
  Mieyao.round_settled    = false
  local t = Mieyao.target
  XYJ.log("OK", string.format("[Mieyao] 锁定目标 %s(%s)！转交战斗引擎开杀", t.name, t.id))

  XYJ.combat.engage(t.id, { kill_mode = true, follow = true }, function(ok, reason)
    if not is_active() then return end
    if ok then
      Mieyao.consec_aborts = 0
      if not Mieyao.round_settled and Mieyao.state == "FIGHT" then
        Mieyao.round_settled = true
        set_timer("post_kill_rec", 1.0, function()
          if is_active() and Mieyao.state == "FIGHT" then enter_recover() end
        end)
      end
    else
      if Mieyao.state ~= "FIGHT" then return end
      local r = tostring(reason or "")
      local is_unconscious = (r == "自身昏迷")
      local is_escaped = (r == "目标已逃遁离场" or r == "目标已超时逃遁消失" or r == "目标无效或无法攻击")
      if Mieyao.loop_mode and (is_unconscious or is_escaped) then
        Mieyao.consec_aborts = (Mieyao.consec_aborts or 0) + 1
        if Mieyao.consec_aborts >= 3 then
          XYJ.log("WARN", string.format("[Mieyao] 连续异常中止已达 %d 次（最新：%s），触发熔断停机并交还人工",
            Mieyao.consec_aborts, r))
          XYJ.runner.release("连续异常熔断: " .. r)
          return
        end
        if is_unconscious then
          enter_wait_wakeup()
        else
          XYJ.log("WARN", string.format("[Mieyao] 检测到目标离场/失效（%s，连续异常 %d/3），准备先疗伤再回 NPC 清旧单续跑...",
            r, Mieyao.consec_aborts))
          set_timer("abort_rec", 1.2, function()
            if is_active() then enter_recover_and_requeue(r) end
          end)
        end
        return
      end
      XYJ.log("WARN", "[Mieyao] 战斗中止 (" .. r .. ")，已暂停交还人工")
      XYJ.runner.release("战斗中止: " .. r)
    end
  end)
end

auto_cancel_and_reask = function()
  local p = active_profile()
  if not p or not is_active() then return end
  goto_npc(function()
    if not is_active() then return end
    clear_timers()
    Mieyao.state = "AUTO_CANCELING"
    XYJ.log("INFO", string.format("[Mieyao] 已返回 NPC，自动清理旧单 -> ask %s about cancel", p.npc_id))
    XYJ.sender.send("ask " .. p.npc_id .. " about cancel")
    set_timer("auto_cancel_timeout", 5, function()
      if is_active() and Mieyao.state == "AUTO_CANCELING" then
        XYJ.log("WARN", "[Mieyao] 自动取消超时未收到预期回执，直接尝试重新领取任务...")
        ask_quest()
      end
    end)
  end)
end

enter_recover_and_requeue = function(reason_label)
  if not is_active() then return end
  clear_timers()
  Mieyao.state = "RECOVER"
  Mieyao.target = nil
  XYJ.log("INFO", string.format("[Mieyao] %s -> 强制先执行状态恢复与疗伤...", tostring(reason_label or "异常恢复")))
  XYJ.recovery.start(function()
    if not is_active() then return end
    if Mieyao.loop_mode then
      auto_cancel_and_reask()
    else
      XYJ.runner.release("恢复完成")
    end
  end)
end

enter_wait_wakeup = function()
  if not is_active() then return end
  clear_timers()
  if XYJ.walker then XYJ.walker.stop() end
  Mieyao.state = "WAIT_WAKEUP"
  Mieyao.target = nil
  XYJ.log("WARN", string.format("[Mieyao] 自身昏迷（连续异常 %d/3），切入【等待苏醒】挂起态（最长等待 120 秒）...",
    Mieyao.consec_aborts or 1))
  set_timer("wakeup_timeout", 120, function()
    if is_active() and Mieyao.state == "WAIT_WAKEUP" then
      XYJ.log("WARN", "[Mieyao] 等待昏迷苏醒超时（120 秒），已熔断停机交还人工")
      XYJ.runner.release("等待昏迷苏醒超时")
    end
  end)
end

-- 允许在 SEARCH/TO_REGION/WAIT_MANUAL 人工寻到怪后执行 #fight 接管战斗而不打断循环
function Mieyao.manual_engage(target_id)
  if not is_active() then return false end
  if Mieyao.state ~= "SEARCH" and Mieyao.state ~= "TO_REGION" and Mieyao.state ~= "WAIT_MANUAL" then return false end
  if not Mieyao.target then
    Mieyao.target = { name = target_id or "目标", id = (target_id or ""):lower() }
  elseif target_id and target_id ~= "" then
    Mieyao.target.id = target_id:lower()
  end
  engage_target()
  return true
end

enter_recover = function()
  if not is_active() then return end
  clear_timers()
  Mieyao.state = "RECOVER"
  Mieyao.target = nil
  XYJ.log("INFO", "[Mieyao] 目标已清除，开始恢复状态...")

  XYJ.recovery.start(function()
    if not is_active() then return end
    if Mieyao.loop_mode then
      XYJ.log("OK", "[Mieyao] 状态已满，返回领取下一轮任务")
      goto_npc(ask_quest)
    else
      XYJ.log("OK", "[Mieyao] 单次灭妖任务完成")
      XYJ.runner.release("单次灭妖完成")
    end
  end)
end

-- ======================== 公开控制接口 ========================

function Mieyao.start(profile_key, mode)
  local p = PROFILES[profile_key]
  if not p then
    XYJ.log("WARN", "[Mieyao] 未知任务类型: " .. tostring(profile_key))
    return
  end
  if not XYJ.status or XYJ.status.data.updated_at == 0 then
    XYJ.log("WARN", "[Mieyao] 请先执行 #sync 同步角色技能与状态")
    return
  end

  XYJ.runner.acquire(profile_key, shutdown)
  Mieyao.profile            = profile_key
  Mieyao.loop_mode          = (mode == "loop")
  Mieyao.target             = nil
  Mieyao.spawn_fail_retries = 0
  Mieyao.consec_aborts      = 0

  XYJ.log("OK", string.format("[Mieyao] 启动 %s（模式：%s）",
    p.label, Mieyao.loop_mode and "循环" or "单次"))

  goto_npc(ask_quest)
end

function Mieyao.cancel(profile_key)
  local p = PROFILES[profile_key]
  if not p then return end
  XYJ.runner.acquire(profile_key, shutdown)
  Mieyao.profile   = profile_key
  Mieyao.loop_mode = false
  Mieyao.target    = nil

  goto_npc(function()
    Mieyao.state = "CANCELING"
    XYJ.sender.send("ask " .. p.npc_id .. " about cancel")
    set_timer("cancel_done", 3, function()
      if is_active() then XYJ.runner.release("取消指令已发送") end
    end)
  end)
end

function Mieyao.stop()
  if Mieyao.profile and XYJ.runner.is_running(Mieyao.profile) then
    XYJ.runner.release("手动停止")
  else
    shutdown("手动停止")
  end
end

function Mieyao.resume_search()
  if not is_active() or not Mieyao.target then
    XYJ.log("WARN", "[Mieyao] 当前无进行中的灭妖目标")
    return
  end
  start_search()
end

-- ======================== 精确触发器 ========================

-- 1. 袁天罡派发任务
XYJ.reg_trigger(tempRegexTrigger("近有(.+)\\(([A-Za-z0-9_ -]+)\\)在(.+)出没，为害不小，请速去收服！", function()
  if not is_active() then return end
  clear_timers()
  Mieyao.spawn_fail_retries = 0
  Mieyao.target = {
    name   = matches[2]:gsub("^%s+", ""):gsub("%s+$", ""),
    id     = matches[3]:lower():gsub("^%s+", ""):gsub("%s+$", ""),
    region = matches[4]:gsub("^%s+", ""):gsub("%s+$", ""),
  }
  goto_region()
end))

-- 2. 李靖派发任务（首字母大写 ID 自动转小写）
XYJ.reg_trigger(tempRegexTrigger("李靖对你说道：近有(.+)\\(([A-Za-z0-9_ -]+)\\)在(.+)为非作歹，请速去降服！", function()
  if not is_active() then return end
  clear_timers()
  Mieyao.spawn_fail_retries = 0
  Mieyao.target = {
    name   = matches[2]:gsub("^%s+", ""):gsub("%s+$", ""),
    id     = matches[3]:lower():gsub("^%s+", ""):gsub("%s+$", ""),
    region = matches[4]:gsub("^%s+", ""):gsub("%s+$", ""),
  }
  goto_region()
end))

-- 3. 袁天罡高阶门槛拦截 -> 引导改用 #lijing
XYJ.reg_trigger(tempRegexTrigger("袁天罡对你一拱手：这位.+请速去天廷协助灭妖！", function()
  if is_active() and Mieyao.profile == "ytg" then
    XYJ.log("WARN", "[Mieyao] 当前道行/武学已超出袁天罡上限，请改用 #lijing 或 #lijing loop")
    XYJ.runner.release("超出袁天罡上限")
  end
end))

-- 4. 冷却未到（循环模式下自动原位等待重试，单次模式停止）
XYJ.reg_trigger(tempRegexTrigger("(?:袁天罡将手中桃木剑缓缓放下，说：多谢.+,妖魔已经除尽了。|李靖对手中照妖镜一看，说：这位.+,妖魔已除尽,不妨先去歇息。)", function()
  if not is_active() or Mieyao.state ~= "ASKING" then return end
  clear_timers()
  if Mieyao.loop_mode then
    Mieyao.state = "WAIT_CD"
    XYJ.log("INFO", string.format("[Mieyao] 灭妖冷却中，%d 秒后自动重试领取...", Mieyao.cfg.cd_retry_sec))
    set_timer("cd_wait", Mieyao.cfg.cd_retry_sec, ask_quest)
  else
    XYJ.log("WARN", "[Mieyao] 灭妖冷却尚未结束，请稍后再试")
    XYJ.runner.release("任务冷却中")
  end
end))

-- 4b. 2026 安全房刷怪失败回滚兜底（兼容袁天罡“请稍后再试”与李靖“你过会再来问我吧”）
XYJ.reg_trigger(tempRegexTrigger("眼下四海升平，暂未发现妖魔踪迹，(?:请稍后再试|你过会再来问我吧)", function()
  if not is_active() or Mieyao.state ~= "ASKING" then return end
  clear_timers()
  if Mieyao.loop_mode then
    Mieyao.spawn_fail_retries = (Mieyao.spawn_fail_retries or 0) + 1
    if Mieyao.spawn_fail_retries <= 3 then
      XYJ.log("INFO", string.format("[Mieyao] 服务端暂未刷出安全房目标，6 秒后重试 (%d/3)...", Mieyao.spawn_fail_retries))
      set_timer("spawn_retry", 6, ask_quest)
    else
      XYJ.log("WARN", "[Mieyao] 连续 3 次未能刷出安全房目标，已暂停并交还人工")
      XYJ.runner.release("连续刷怪失败超限")
    end
  else
    XYJ.log("WARN", "[Mieyao] 服务端暂未发现妖魔踪迹，请稍后再试")
    XYJ.runner.release("暂未刷出目标")
  end
end))

-- 5. 已有未完成任务提醒
XYJ.reg_trigger(tempRegexTrigger("(?:袁天罡说道：在下不是请您去收服(.+)吗？|李靖说道：老夫不是派你去降服(.+)吗？)", function()
  if not is_active() or Mieyao.state ~= "ASKING" then return end
  local mob = (matches[2] ~= "" and matches[2]) or matches[3] or "目标妖怪"
  XYJ.log("WARN", string.format("[Mieyao] 身上已有未完成任务（%s），请前往击杀或输入 #%s cancel 放弃", mob, Mieyao.profile))
  XYJ.runner.release("存在未完成任务")
end))

-- 6. 取消任务确认（兼容人工取消与自动离场/昏迷清旧单续跑）
XYJ.reg_trigger(tempRegexTrigger("(?:袁天罡说道：既然力有未逮，这次便作罢吧|李靖说道：你既然无力收服|李靖说道：那个畜生已经跑了，这次就算了。|李靖说道：你没有在杀妖，来凑什么热闹！|你并没有领)", function()
  if not is_active() then return end
  if Mieyao.state == "AUTO_CANCELING" then
    clear_timers()
    Mieyao.stats.canceled = Mieyao.stats.canceled + 1
    XYJ.log("OK", "[Mieyao] 旧单已自动清理，1.2 秒后继续领取下一轮任务...")
    set_timer("reask_after_cancel", 1.2, ask_quest)
  else
    Mieyao.stats.canceled = Mieyao.stats.canceled + 1
    XYJ.log("OK", "[Mieyao] 灭妖任务已取消")
    XYJ.runner.release("任务已取消")
  end
end))

-- 6c. 昏迷苏醒自动恢复续跑 + 死亡/进入阴阳界熔断
XYJ.reg_trigger(tempRegexTrigger("慢慢地你终于又有了知觉", function()
  if not is_active() or Mieyao.state ~= "WAIT_WAKEUP" then return end
  clear_timers()
  XYJ.log("OK", "[Mieyao] 检测到昏迷已苏醒，2 秒后强制疗伤恢复并续跑...")
  set_timer("wakeup_recover", 2.0, function()
    if is_active() and Mieyao.state == "WAIT_WAKEUP" then
      enter_recover_and_requeue("昏迷已苏醒")
    end
  end)
end))

XYJ.reg_trigger(tempRegexTrigger("(?:挣扎着抽动了几下就死了|阴阳界)", function()
  if not is_active() or Mieyao.state ~= "WAIT_WAKEUP" then return end
  clear_timers()
  XYJ.log("WARN", "[Mieyao] 昏迷期间检测到角色死亡/进入阴阳界，立即熔断停机并交还人工！")
  XYJ.runner.release("检测到角色死亡/阴阳界")
end))

-- 6b. 龙宫避水咒 & 红楼黄粱枕背包探测
XYJ.reg_trigger(tempRegexTrigger("(?:避水咒|Bishui zhou|bishui zhou)", function()
  if Mieyao.check_bishui then
    Mieyao.has_bishui = true
  end
end))

XYJ.reg_trigger(tempRegexTrigger("(?:黄粱枕|Huangliang zhen|huangliang zhen)", function()
  if is_active() and Mieyao.state == "ENTER_DREAM" and Mieyao.dream_phase == "CHECK_PILLOW" then
    Mieyao.has_pillow = true
  end
end))

-- 6d. 红楼一梦入梦闭环触发器（买枕失败 / 客栈付房钱 / 睡眠冷却重试 / 成功入梦 / 普通醒来防卡死）
XYJ.reg_trigger(tempRegexTrigger("(?:你身上没有那么多钱|你买不起|没有这样东西卖|你身上负重太高)", function()
  if is_active() and Mieyao.state == "ENTER_DREAM" and Mieyao.dream_phase == "BUYING" then
    clear_timers()
    Mieyao.dream_phase = nil
    enter_wait_manual("购买黄粱枕失败（现金不足、负重已满或无货）")
  end
end))

XYJ.reg_trigger(tempRegexTrigger("后面是客人的卧房，不是本店的客人，不便打扰。", function()
  if not is_active() or Mieyao.state ~= "ENTER_DREAM" or Mieyao.dream_phase ~= "ENTER_SLEEP" then return end
  if Mieyao.dream_rent_tried then
    clear_timers()
    Mieyao.dream_phase = nil
    enter_wait_manual("支付客栈房钱后仍被店小二拦阻（可能银两不足）")
    return
  end
  Mieyao.dream_rent_tried = true
  Mieyao.dream_phase = "PAYING_RENT"
  if XYJ.walker then XYJ.walker.stop() end
  XYJ.log("INFO", "[Mieyao] 被店小二拦阻，自动付 3 两银子住宿 -> give 3 silver to xiao er")
  XYJ.sender.send("give 3 silver to xiao er")
  set_timer("dream_reenter_sleep", 1.0, function()
    if not is_active() or Mieyao.state ~= "ENTER_DREAM" then return end
    Mieyao.dream_phase = "ENTER_SLEEP"
    XYJ.walker.walk({ "east" }, function(ok_e, reason_e)
      if not is_active() or Mieyao.state ~= "ENTER_DREAM" then return end
      if not ok_e then
        Mieyao.dream_phase = nil
        enter_wait_manual("付房钱后仍无法进入客栈睡房: " .. tostring(reason_e))
        return
      end
      Mieyao.dream_phase = "SLEEPING"
      XYJ.log("INFO", "[Mieyao] 已进入客栈睡房，执行 sleep 等待黄粱枕入梦...")
      XYJ.sender.send("sleep")
    end)
  end)
end))

XYJ.reg_trigger(tempRegexTrigger("^你刚睡过一觉", function()
  if not is_active() or Mieyao.state ~= "ENTER_DREAM" or Mieyao.dream_phase ~= "SLEEPING" then return end
  Mieyao.dream_sleep_retries = (Mieyao.dream_sleep_retries or 0) + 1
  if Mieyao.dream_sleep_retries <= 7 then
    XYJ.log("INFO", string.format("[Mieyao] 睡眠冷却中，15 秒后重试 sleep (%d/7)...", Mieyao.dream_sleep_retries))
    set_timer("dream_sleep_retry", 15, function()
      if is_active() and Mieyao.state == "ENTER_DREAM" and Mieyao.dream_phase == "SLEEPING" then
        XYJ.sender.send("sleep")
      end
    end)
  else
    clear_timers()
    Mieyao.dream_phase = nil
    enter_wait_manual("等待睡眠冷却超时，未能入梦")
  end
end))

XYJ.reg_trigger(tempRegexTrigger("(?:拥着黄粱枕，进入了梦的世界|荡悠悠三更梦\\s+-\\s+/d/ourhome/honglou/kat)", function()
  if not is_active() or Mieyao.state ~= "ENTER_DREAM" then return end
  clear_timers()
  Mieyao.dream_phase = nil
  XYJ.log("OK", "[Mieyao] 已借黄粱枕入梦抵达红楼一梦 (/d/ourhome/honglou/kat)，启动全区 35 步巡逻！")
  set_timer("dream_start_search", 0.8, function()
    if is_active() and Mieyao.state == "ENTER_DREAM" then
      start_search()
    end
  end)
end))

XYJ.reg_trigger(tempRegexTrigger("^你一觉醒来，只觉精力充沛。", function()
  if not is_active() or Mieyao.state ~= "ENTER_DREAM" or Mieyao.dream_phase ~= "SLEEPING" then return end
  local cur_room = XYJ.walker and XYJ.walker.last_room or ""
  if cur_room ~= "/d/ourhome/honglou/kat" then
    clear_timers()
    Mieyao.dream_phase = nil
    XYJ.log("WARN", string.format("[Mieyao] 普通醒来但未能进入红楼一梦（当前房间：%s，可能未买到黄粱枕），立即切入人工寻怪", cur_room))
    enter_wait_manual("睡眠结束但未触发黄粱枕入梦")
  end
end))

-- 6e. 长安城西石栈道掉落铁笼与自动 break 搜洞闭环
XYJ.reg_trigger(tempRegexTrigger("(?:从机关掉到了铁笼中|铁笼中\\s+-\\s+/d/westway/tielong)", function()
  if not is_active() or Mieyao.state ~= "WESTWAY_CAVE" or Mieyao.cave_phase ~= "WAIT_DROP" then return end
  clear_timers()
  Mieyao.cave_phase = "DROPPED"
  XYJ.log("OK", "[Mieyao] 已触发石栈道机关掉入铁笼，0.8 秒后检查目标并开始 break 开笼...")
  set_timer("cave_post_drop", 0.8, function()
    if not is_active() or Mieyao.state ~= "WESTWAY_CAVE" or Mieyao.cave_phase ~= "DROPPED" then return end
    start_break_tielong(function()
      if not is_active() or Mieyao.state ~= "WESTWAY_CAVE" then return end
      Mieyao.cave_phase = "SEARCH_CAVE"
      XYJ.log("OK", "[Mieyao] 铁笼已掰开，依次搜索隐藏山洞 lu1 -> lu2 -> lu3 并返回石栈道...")
      XYJ.walker.walk({ "out", "north", "north", "south", "south", "south" }, function(okc, rc)
        if not is_active() or Mieyao.state ~= "WESTWAY_CAVE" then return end
        local fb = Mieyao.cave_fallback_cb
        Mieyao.state            = "SEARCH"
        Mieyao.cave_phase       = nil
        Mieyao.cave_fallback_cb = nil
        if okc then
          XYJ.log("INFO", "[Mieyao] 隐藏山洞 lu1/lu2/lu3 搜索完毕未遇目标，转入常规第 2 轮折返复扫")
          if fb then fb() else enter_wait_manual("隐藏山洞未遇目标") end
        else
          enter_wait_manual("隐藏山洞巡逻中断: " .. tostring(rc))
        end
      end)
    end)
  end)
end))

XYJ.reg_trigger(tempRegexTrigger("(?:铁栏杆的缝隙足够一个人钻出去了。|铁笼已经打开了，别费劲了。)", function()
  if not is_active() or Mieyao.cave_phase ~= "BREAKING" then return end
  if Mieyao.timers["cave_break_tick"] then
    killTimer(Mieyao.timers["cave_break_tick"])
    Mieyao.timers["cave_break_tick"] = nil
  end
  local cb = Mieyao.cave_on_open
  Mieyao.cave_phase   = nil
  Mieyao.cave_on_open = nil
  if cb then
    set_timer("cave_after_open", 0.4, cb)
  end
end))

-- 6f. 无底洞后殿 push statue 自动疗伤重试与洞内 11 房安全搜怪闭环
XYJ.reg_trigger(tempRegexTrigger("房顶落下一堆砖瓦，正砸在你的头顶", function()
  if not is_active() or Mieyao.state ~= "WUDIDONG_CAVE" or Mieyao.wdd_phase ~= "PUSHING" then return end
  clear_timers()
  Mieyao.wdd_phase = "HEALING"
  XYJ.log("WARN", string.format("[Mieyao] 后殿 push statue 被砖瓦砸伤（第 %d/12 次），执行疗伤与恢复，2.5 秒后重试...",
    Mieyao.wdd_push_count or 0))
  XYJ.sender.send("exert heal")
  XYJ.sender.send("exert heal")
  XYJ.sender.send("exert recover")
  XYJ.sender.send("exert refresh")
  XYJ.sender.send("hp")
  set_timer("wdd_push_tick", 2.5, function()
    if is_active() and Mieyao.state == "WUDIDONG_CAVE" and Mieyao.wdd_phase == "HEALING" then
      Mieyao.wdd_phase = "PUSHING"
      try_push_statue()
    end
  end)
end))

XYJ.reg_trigger(tempRegexTrigger("费尽九牛二虎之力，也动不得分毫", function()
  if not is_active() or Mieyao.state ~= "WUDIDONG_CAVE" or Mieyao.wdd_phase ~= "PUSHING" then return end
  clear_timers()
  Mieyao.wdd_phase = nil
  enter_wait_manual("臂力不足，无法推动无底洞后殿菩萨像")
end))

XYJ.reg_trigger(tempRegexTrigger("(?:纵身一跃，跳了进去，大洞随即又合上了|掐指念句咒语，借土遁走了|山腹\\s+-\\s+/d/qujing/wudidong/shanlu1)", function()
  if not is_active() or Mieyao.state ~= "WUDIDONG_CAVE" then return end
  if Mieyao.wdd_phase ~= "PUSHING" and Mieyao.wdd_phase ~= "HEALING" then return end
  clear_timers()
  Mieyao.wdd_phase = "SEARCH_CAVE"
  XYJ.log("OK", "[Mieyao] 已进入无底洞山腹 (shanlu1)，0.8 秒后开始巡逻洞内 11 间安全房...")
  set_timer("wdd_post_enter", 0.8, function()
    if not is_active() or Mieyao.state ~= "WUDIDONG_CAVE" or Mieyao.wdd_phase ~= "SEARCH_CAVE" then return end
    local cave_steps = {
      "southwest", "southup", "southup", "westup",
      "dive dong",
      "north", "west", "east", "north", "west", "east", "north",
      -- 止步于 houdong（严禁北进 tang-gate 招惹护殿妖），未遇目标则顺路退回 dong 室外
      "south", "south", "south", "up",
    }
    XYJ.walker.walk(cave_steps, function(okc, rc)
      if not is_active() or Mieyao.state ~= "WUDIDONG_CAVE" then return end
      Mieyao.wdd_phase = nil
      if okc then
        enter_wait_manual("无底洞地表 15 房 + 洞内 11 房均未遇目标（已退回山顶室外）")
      else
        enter_wait_manual("无底洞洞内巡逻中断: " .. tostring(rc))
      end
    end)
  end)
end))

-- 7. 房间物件栏实时侦测目标妖怪（自动搜图、隐藏洞或 WAIT_MANUAL 人工寻怪均自动接管）
XYJ.reg_trigger(tempRegexTrigger("^  .+\\(([A-Za-z0-9_ -]+)\\)", function()
  if not is_active() or not Mieyao.target then return end
  if Mieyao.state ~= "SEARCH" and Mieyao.state ~= "TO_REGION" and Mieyao.state ~= "WESTWAY_CAVE" and Mieyao.state ~= "WUDIDONG_CAVE" and Mieyao.state ~= "WAIT_MANUAL" then return end
  local seen_id = matches[2]:lower():gsub("^%s+", ""):gsub("%s+$", "")
  if seen_id == Mieyao.target.id then
    if Mieyao.state == "WAIT_MANUAL" then
      XYJ.log("OK", string.format("[Mieyao] 人工寻怪命中目标 %s(%s)，自动接管开杀！", Mieyao.target.name, Mieyao.target.id))
    end
    engage_target()
  end
end))

-- 8. 击杀结算奖励（不依赖黄金文案，兼容 WAIT_MANUAL 手动直接击杀后自动续跑）
XYJ.reg_trigger(tempRegexTrigger("你得到了(.+)点武学经验和(.+)点潜能(?:、(.+)道行)?[!！]", function()
  if not is_active() then return end
  if Mieyao.state ~= "FIGHT" and Mieyao.state ~= "SEARCH" and Mieyao.state ~= "WAIT_MANUAL" then return end
  Mieyao.round_settled = true
  Mieyao.consec_aborts = 0
  Mieyao.state = "RECOVER"
  if XYJ.combat and XYJ.combat.active then XYJ.combat.stop("任务已结算") end
  Mieyao.stats.killed = Mieyao.stats.killed + 1
  local dx_msg = (matches[4] and matches[4] ~= "") and ("，道行 +" .. matches[4]) or ""
  XYJ.log("OK", string.format("[Mieyao] 第 %d 轮灭妖完成！武学 +%s，潜能 +%s%s",
    Mieyao.stats.killed, matches[2], matches[3], dx_msg))
  set_timer("reward_rec", 0.8, enter_recover)
end))

return Mieyao