-- ~/xyj-bot/tasks/rulai.lua
-- 灵山如来任务模块（#rulai [loop|cancel|chan|stop]，已接入随机落点自动归位）
local Rulai = {
  state         = "IDLE", -- IDLE / TO_DAXIONG / ASKING / LEAVE_DAXIONG / TO_REGION / SEARCH / FIGHT / PERSUADE / DELIVER / TO_CHAN / ZUOCHAN / RECOVER
  loop_mode     = false,
  at_daxiong    = false,
  need_reask    = false,  -- 禅房参悟结束后是否回大雄宝殿继续领任务
  target        = nil,    -- { name = "...", id = "...", region = "...", kind = "kill|capture|subdue|persuade" }
  timers        = {},
  search_steps  = 0,
  last_dir      = nil,
  stats         = { done = 0, canceled = 0 },
  cfg = {
    max_search_steps = 45,
    search_step_sec  = 1.6,
  },
}

local PATH_TO_DAXIONG = {
  "south", "westup", "southwest", "northup", "westup",
  "northwest", "north", "northwest", "westup",
  "south", "south", "south", "south", "south",
}
local PATH_TO_CHAN    = { "east", "1" }
local PATH_FROM_CHAN  = { "south", "west" }

local KIND_LABEL = {
  kill     = "杀",
  capture  = "擒",
  subdue   = "降",
  persuade = "劝",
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
  for k, id in pairs(Rulai.timers) do
    if id then killTimer(id) end
    Rulai.timers[k] = nil
  end
end

local function set_timer(name, sec, fn)
  if Rulai.timers[name] then
    killTimer(Rulai.timers[name])
    Rulai.timers[name] = nil
  end
  Rulai.timers[name] = XYJ.reg_timer(tempTimer(sec, function()
    Rulai.timers[name] = nil
    fn()
  end))
end

local function is_active()
  return XYJ.runner and XYJ.runner.is_running("rulai")
end

local function shutdown(reason)
  clear_timers()
  Rulai.state      = "IDLE"
  Rulai.loop_mode  = false
  Rulai.at_daxiong = false
  Rulai.need_reask = false
  if XYJ.fly      then XYJ.fly.cancel() end
  if XYJ.walker   then XYJ.walker.stop() end
  if XYJ.combat   and XYJ.combat.active then XYJ.combat.stop("如来模块退出") end
  if XYJ.recovery and XYJ.recovery.active then XYJ.recovery.stop() end
  XYJ.log("INFO", string.format("[Rulai] 如来任务已关闭（累计完成 %d，取消 %d，原因：%s）",
    Rulai.stats.done, Rulai.stats.canceled, tostring(reason or "done")))
end

local goto_daxiong, ask_task, goto_chanfang, goto_region, start_search, engage_target, deliver_capture, complete_task

goto_daxiong = function(after_fn)
  if not is_active() then return end
  clear_timers()
  if Rulai.at_daxiong then
    after_fn()
    return
  end
  Rulai.state = "TO_DAXIONG"
  XYJ.log("INFO", "[Rulai] 前往灵山大雄宝殿 (fly lingshan -> 14 步登殿)...")

  XYJ.fly.go("lingshan", function(ok, reason)
    if not is_active() then return end
    if not ok then
      XYJ.log("WARN", "[Rulai] 飞往灵山失败：" .. tostring(reason))
      XYJ.runner.release("飞往灵山失败")
      return
    end
    XYJ.walker.walk(PATH_TO_DAXIONG, function(ok2, r2)
      if not is_active() then return end
      if not ok2 then
        XYJ.log("WARN", "[Rulai] 登大雄宝殿受阻：" .. tostring(r2))
        XYJ.runner.release("登殿受阻")
        return
      end
      Rulai.at_daxiong = true
      after_fn()
    end)
  end)
end

ask_task = function()
  if not is_active() then return end
  clear_timers()
  Rulai.state = "ASKING"
  XYJ.log("INFO", "[Rulai] 在大雄宝殿领取如来任务 -> task")
  XYJ.sender.send("task")

  set_timer("ask_timeout", 6, function()
    if Rulai.state == "ASKING" then
      XYJ.log("WARN", "[Rulai] 领取如来任务超时，请确认是否已在大雄宝殿")
      XYJ.runner.release("领任务超时")
    end
  end)
end

goto_chanfang = function(reask_after)
  if not is_active() then return end
  clear_timers()
  Rulai.need_reask = (reask_after == true)

  local function enter_and_sit()
    if not is_active() then return end
    Rulai.state = "TO_CHAN"
    XYJ.log("INFO", "[Rulai] 前往灵山禅房参悟 (east;1 -> zuochan)...")
    XYJ.walker.walk(PATH_TO_CHAN, function(ok, reason)
      if not is_active() then return end
      if not ok then
        XYJ.log("WARN", "[Rulai] 进入禅房失败：" .. tostring(reason))
        XYJ.runner.release("进禅房失败")
        return
      end
      Rulai.at_daxiong = false
      Rulai.state = "ZUOCHAN"
      XYJ.sender.send("zuochan")
      XYJ.log("INFO", "[Rulai] 已开始坐禅参悟（成功约 20~40 秒，取消/失败约 40~80 秒）...")
    end)
  end

  if Rulai.at_daxiong then
    enter_and_sit()
  else
    goto_daxiong(enter_and_sit)
  end
end

goto_region = function()
  local t = Rulai.target
  if not t or not is_active() then return end
  clear_timers()

  local reg = XYJ.regions and XYJ.regions.get(t.region) or nil
  if not reg or not reg.hub then
    Rulai.state = "SEARCH"
    XYJ.log("WARN", string.format("[Rulai] 目标区域【%s】无直飞枢纽！请手动前往（%s：%s）",
      t.region, KIND_LABEL[t.kind] or t.kind, t.id))
    return
  end

  local function do_fly()
    if not is_active() then return end
    Rulai.state = "TO_REGION"
    XYJ.log("INFO", string.format("[Rulai] [%s] 目标【%s(%s)】位于【%s】-> fly %s",
      KIND_LABEL[t.kind] or t.kind, t.name, t.id, t.region, reg.hub))

    XYJ.fly.go(reg.hub, function(ok, reason)
      if not is_active() then return end
      if not ok then
        XYJ.log("WARN", "[Rulai] 飞往目标区域失败：" .. tostring(reason))
        XYJ.runner.release("飞往区域失败")
        return
      end
      if reg.entry and #reg.entry > 0 then
        XYJ.walker.walk(reg.entry, function(ok2, r2)
          if not is_active() then return end
          if not ok2 then
            XYJ.log("WARN", "[Rulai] 进区路径受阻：" .. tostring(r2))
            return
          end
          if Rulai.state == "TO_REGION" then start_search() end
        end)
      else
        set_timer("post_fly_search", 0.8, function()
          if Rulai.state == "TO_REGION" then start_search() end
        end)
      end
    end)
  end

  -- 大雄宝殿内通过 back -> west 回到长安室外大街再起飞，防止室内禁飞
  if Rulai.at_daxiong then
    Rulai.state = "LEAVE_DAXIONG"
    Rulai.at_daxiong = false
    XYJ.log("INFO", "[Rulai] 从大雄宝殿传送回长安并走出室外起飞 (back -> west)...")
    XYJ.sender.send("back")
    set_timer("leave_kz", 1.0, function()
      if not is_active() then return end
      XYJ.walker.walk({ "west" }, function()
        if is_active() then do_fly() end
      end)
    end)
  else
    do_fly()
  end
end

start_search = function()
  if not is_active() or not Rulai.target then return end
  clear_timers()
  Rulai.state = "SEARCH"
  Rulai.search_steps = 0
  Rulai.last_dir = nil

  -- 优先使用统一巡逻入口（自动处理随机落点归位 + 锚点安全 DFS 巡逻）
  if XYJ.regions and XYJ.regions.start_patrol(Rulai.target.region, function(ok, reason)
    if not is_active() or Rulai.state ~= "SEARCH" then return end
    if ok then
      XYJ.log("WARN", string.format("[Rulai] 已巡逻完【%s】未见 %s，请手动寻找或 #rulai cancel",
        Rulai.target.region, Rulai.target.id))
    else
      XYJ.log("WARN", "[Rulai] 巡逻中断 (" .. tostring(reason) .. ")，保持遇怪侦测")
    end
  end) then
    return
  end

  local empty_exits = 0
  local function step()
    if Rulai.state ~= "SEARCH" then return end
    if Rulai.search_steps >= Rulai.cfg.max_search_steps then
      XYJ.log("WARN", "[Rulai] 搜寻步数达上限，暂停漫步，请人工接管")
      return
    end
    local exits = XYJ.walker and XYJ.walker.last_exits or {}
    if #exits == 0 then
      empty_exits = empty_exits + 1
      if empty_exits >= 2 then return end
      XYJ.sender.send("look")
      set_timer("search", 2.0, step)
      return
    end
    empty_exits = 0
    local back = Rulai.last_dir and OPPOSITE[Rulai.last_dir] or nil
    local pool = {}
    for _, d in ipairs(exits) do if d ~= back then table.insert(pool, d) end end
    if #pool == 0 then pool = exits end
    local dir = pool[math.random(1, #pool)]
    Rulai.last_dir = dir
    Rulai.search_steps = Rulai.search_steps + 1
    XYJ.sender.send(dir)
    set_timer("search", Rulai.cfg.search_step_sec, step)
  end
  set_timer("search", 0.8, step)
end

deliver_capture = function()
  local t = Rulai.target
  if not is_active() or not t then return end
  clear_timers()
  Rulai.state = "DELIVER"
  XYJ.log("OK", "[Rulai] 目标已打晕！背起目标返回大雄宝殿交差 -> get " .. t.id)
  XYJ.sender.send("get " .. t.id, true)

  set_timer("capture_fly", 1.2, function()
    if not is_active() then return end
    goto_daxiong(function()
      XYJ.log("OK", "[Rulai] 已返抵大雄宝殿，放下生擒目标 -> drop " .. t.id)
      XYJ.sender.send("drop " .. t.id)
      set_timer("post_drop", 1.5, function()
        if is_active() and Rulai.state == "DELIVER" then
          complete_task("生擒交付完成")
        end
      end)
    end)
  end)
end

complete_task = function(note)
  if not is_active() then return end
  clear_timers()
  if XYJ.combat and XYJ.combat.active then XYJ.combat.stop("如来任务目标已达成") end
  Rulai.state = "RECOVER"
  Rulai.target = nil
  XYJ.log("OK", "[Rulai] 任务达成（" .. tostring(note) .. "），先恢复状态再进禅房参悟...")

  XYJ.recovery.start(function()
    if not is_active() then return end
    goto_chanfang(Rulai.loop_mode)
  end)
end

engage_target = function()
  if not is_active() or not Rulai.target then return end
  if Rulai.state == "FIGHT" or Rulai.state == "PERSUADE" then return end
  clear_timers()
  XYJ.sender.clear()
  if XYJ.walker then XYJ.walker.stop() end

  local t = Rulai.target
  Rulai.state = "FIGHT"
  XYJ.log("OK", string.format("[Rulai] 锁定目标 %s(%s)！任务类型：【%s】",
    t.name, t.id, KIND_LABEL[t.kind] or t.kind))

  if t.kind == "kill" then
    XYJ.combat.engage(t.id, { kill_mode = true, follow = true }, function(ok, reason)
      if not is_active() or Rulai.state ~= "FIGHT" then return end
      if ok then
        complete_task("已除掉妖怪")
      else
        XYJ.log("WARN", "[Rulai] 战斗中止：" .. tostring(reason))
        XYJ.runner.release("战斗中止")
      end
    end)
  elseif t.kind == "capture" then
    XYJ.combat.engage(t.id, { kill_mode = true, follow = true, stop_on_stun = true }, function(ok, reason)
      if not is_active() or Rulai.state ~= "FIGHT" then return end
      if ok and reason == "目标已昏迷" then
        deliver_capture()
      else
        XYJ.log("WARN", "[Rulai] 生擒未打晕即结束 (" .. tostring(reason) .. ")，请人工核查或去禅房参悟")
        XYJ.runner.release("生擒异常: " .. tostring(reason))
      end
    end)
  elseif t.kind == "subdue" then
    XYJ.combat.engage(t.id, { kill_mode = false, follow = true, stop_on_stun = true }, function(ok, reason)
      if not is_active() or Rulai.state ~= "FIGHT" then return end
      if not ok then
        XYJ.log("WARN", "[Rulai] 降服切磋中止：" .. tostring(reason))
        XYJ.runner.release("降服中止")
      end
    end)
  elseif t.kind == "persuade" then
    XYJ.combat.engage(t.id, { kill_mode = true, follow = true, stop_on_stun = true }, function(ok, reason)
      if not is_active() or (Rulai.state ~= "FIGHT" and Rulai.state ~= "PERSUADE") then return end
      if ok and reason == "目标已昏迷" then
        XYJ.log("WARN", "[Rulai] 劝化目标意外昏迷，等待其苏醒后再劝化或请人工接管")
      elseif not ok then
        XYJ.log("WARN", "[Rulai] 劝化战斗中止：" .. tostring(reason))
        XYJ.runner.release("劝化中止")
      end
    end)
  end
end

-- ======================== 公开控制接口 ========================

function Rulai.start(mode)
  if not XYJ.status or XYJ.status.data.updated_at == 0 then
    XYJ.log("WARN", "[Rulai] 请先执行 #sync 同步角色状态")
    return
  end
  XYJ.runner.acquire("rulai", shutdown)
  Rulai.loop_mode         = (mode == "loop")
  Rulai.at_daxiong        = false
  Rulai.target            = nil
  Rulai.spawn_fail_retries = 0
  XYJ.log("OK", string.format("[Rulai] 启动如来任务（模式：%s）", Rulai.loop_mode and "循环" or "单次"))
  goto_daxiong(ask_task)
end

function Rulai.cancel()
  XYJ.runner.acquire("rulai", shutdown)
  Rulai.loop_mode  = false
  Rulai.at_daxiong = false
  Rulai.target     = nil
  goto_daxiong(function()
    XYJ.log("INFO", "[Rulai] 在大雄宝殿取消当前如来任务 -> cancel，随后自动进禅房参悟")
    XYJ.sender.send("cancel")
    set_timer("cancel_to_chan", 1.5, function()
      if is_active() then goto_chanfang(false) end
    end)
  end)
end

function Rulai.chan()
  XYJ.runner.acquire("rulai", shutdown)
  Rulai.loop_mode  = false
  Rulai.at_daxiong = false
  goto_chanfang(false)
end

function Rulai.stop()
  if is_active() then
    XYJ.runner.release("手动停止")
  else
    shutdown("手动停止")
  end
end

-- ======================== 精确触发器 ========================

-- 1. 4 类如来任务派发解析
XYJ.reg_trigger(tempRegexTrigger("如来佛说道：现在有一个(.+)\\(([A-Za-z0-9_ -]+)\\)在(.+)附近出没，(.+)", function()
  if not is_active() then return end
  clear_timers()
  Rulai.spawn_fail_retries = 0
  local tail = matches[5] or ""
  local kind = "kill"
  if tail:find("生擒", 1, true) then
    kind = "capture"
  elseif tail:find("教训", 1, true) then
    kind = "subdue"
  elseif tail:find("点化", 1, true) then
    kind = "persuade"
  end

  Rulai.target = {
    name   = matches[2]:gsub("^%s+", ""):gsub("%s+$", ""),
    id     = matches[3]:lower():gsub("^%s+", ""):gsub("%s+$", ""),
    region = matches[4]:gsub("^%s+", ""):gsub("%s+$", ""),
    kind   = kind,
  }
  goto_region()
end))

-- 2. 如来提醒必须先去禅房参悟 -> 自动转入禅房，参悟完回殿重领
XYJ.reg_trigger(tempRegexTrigger("(?:你这就去禅房好好参悟刚才的战斗去吧。|你先到禅房参悟，以提高自身的修行，再来拿任务吧。)", function()
  if is_active() and Rulai.state == "ASKING" then
    XYJ.log("INFO", "[Rulai] 检测到待参悟状态，先前往禅房坐禅，完成后自动回殿领任务")
    goto_chanfang(true)
  end
end))

-- 3. 前置未过取经 / 今日 60 次上限
XYJ.reg_trigger(tempRegexTrigger("(?:你尚未取得真经，得成正果，如何能降魔除怪。|你今天辛苦了，去休息吧。)", function()
  if is_active() and Rulai.state == "ASKING" then
    XYJ.log("WARN", "[Rulai] 无法领取如来任务：" .. line)
    XYJ.runner.release("无法领取如来任务")
  end
end))

-- 3b. 2026 安全房刷怪失败回滚兜底（循环模式延迟重试最多 3 次）
XYJ.reg_trigger(tempRegexTrigger("眼下暂未察觉妖魔踪迹，你稍后再来吧", function()
  if not is_active() or Rulai.state ~= "ASKING" then return end
  clear_timers()
  if Rulai.loop_mode then
    Rulai.spawn_fail_retries = (Rulai.spawn_fail_retries or 0) + 1
    if Rulai.spawn_fail_retries <= 3 then
      XYJ.log("INFO", string.format("[Rulai] 服务端暂未刷出安全房目标，6 秒后重试 (%d/3)...", Rulai.spawn_fail_retries))
      set_timer("spawn_retry", 6, ask_task)
    else
      XYJ.log("WARN", "[Rulai] 连续 3 次未能刷出安全房目标，已暂停并交还人工")
      XYJ.runner.release("连续刷怪失败超限")
    end
  else
    XYJ.log("WARN", "[Rulai] 服务端暂未察觉妖魔踪迹，请稍后再试")
    XYJ.runner.release("暂未刷出目标")
  end
end))

-- 4. 房间物件栏侦测目标
XYJ.reg_trigger(tempRegexTrigger("^  .+\\(([A-Za-z0-9_ -]+)\\)", function()
  if not is_active() or not Rulai.target then return end
  if Rulai.state ~= "SEARCH" and Rulai.state ~= "TO_REGION" then return end
  local seen_id = matches[2]:lower():gsub("^%s+", ""):gsub("%s+$", "")
  if seen_id == Rulai.target.id then
    engage_target()
  end
end))

-- 5. 「降」任务：赖账 / 第一次认输 -> 续战；第二次彻底服输 -> 完成
XYJ.reg_trigger(tempRegexTrigger("(?:我还没准备好，你就开打了，不算数。|我一时大意，也没尽全力，我不服，再比一次。)", function()
  if is_active() and Rulai.state == "FIGHT" and Rulai.target and Rulai.target.kind == "subdue" then
    XYJ.log("INFO", "[Rulai] [降] 目标要求再战，1.2 秒后继续 fight...")
    set_timer("subdue_refight", 1.2, function()
      if is_active() and Rulai.state == "FIGHT" and Rulai.target then
        XYJ.sender.send("fight " .. Rulai.target.id)
      end
    end)
  end
end))

XYJ.reg_trigger(tempRegexTrigger("我现在方知天外有天，人外有人，我还要回山多多修炼，告辞了。", function()
  if is_active() and Rulai.target and Rulai.target.kind == "subdue" then
    complete_task("已降服妖怪")
  end
end))

-- 6. 「劝」任务：检测到目标重伤后停止爆发，循环 persuade 直到点化成功
XYJ.reg_trigger(tempRegexTrigger("^\\( .+(?:已经伤痕累累|已经陷入半昏迷状态|伤重之下已经难以支撑|已经有如风中残烛)", function()
  if not is_active() or Rulai.state ~= "FIGHT" or not Rulai.target or Rulai.target.kind ~= "persuade" then return end
  Rulai.state = "PERSUADE"
  if XYJ.combat and XYJ.combat.active then XYJ.combat.stop("切入劝化阶段") end
  XYJ.log("OK", "[Rulai] [劝] 目标已重伤，停止爆发，开始循环 persuade " .. Rulai.target.id)

  local function try_persuade()
    if not is_active() or Rulai.state ~= "PERSUADE" or not Rulai.target then return end
    XYJ.sender.send("persuade " .. Rulai.target.id)
    set_timer("persuade_loop", 3.2, try_persuade)
  end
  try_persuade()
end))

XYJ.reg_trigger(tempRegexTrigger("你说的有道理，我这就回山去。", function()
  if is_active() and Rulai.target and Rulai.target.kind == "persuade" then
    complete_task("已成功点化妖怪")
  end
end))

-- 7. 禅房参悟完成与发奖
XYJ.reg_trigger(tempRegexTrigger("你得到了(\\d+)点潜能，(\\d+)武学经验，(.+)道行。", function()
  if is_active() then
    Rulai.stats.done = Rulai.stats.done + 1
    XYJ.log("OK", string.format("[Rulai] 第 %d 轮参悟收益：潜能 +%s，武学 +%s，道行 +%s",
      Rulai.stats.done, matches[2], matches[3], matches[4]))
  end
end))

XYJ.reg_trigger(tempRegexTrigger("你只觉灵台一片清明，似乎禅意已尽。", function()
  if not is_active() or Rulai.state ~= "ZUOCHAN" then return end
  clear_timers()
  XYJ.log("OK", "[Rulai] 禅房参悟完毕，等待 busy 结束返回大雄宝殿...")
  set_timer("leave_chan", 2.6, function()
    if not is_active() then return end
    XYJ.walker.walk(PATH_FROM_CHAN, function(ok)
      if not is_active() then return end
      if ok then Rulai.at_daxiong = true end
      if Rulai.need_reask then
        Rulai.need_reask = false
        ask_task()
      else
        XYJ.log("OK", "[Rulai] 单次如来任务及参悟闭环完成")
        XYJ.runner.release("如来任务完成")
      end
    end)
  end)
end))

return Rulai