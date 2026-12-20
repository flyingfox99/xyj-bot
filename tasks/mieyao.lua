-- ~/xyj-bot/tasks/mieyao.lua
-- 袁天罡 / 李靖灭妖模块（已接入随机落点自动归位 + 精准界内巡逻）
local Mieyao = {
  state        = "IDLE", -- IDLE / TO_NPC / ASKING / TO_REGION / SEARCH / FIGHT / RECOVER / WAIT_CD / CANCELING
  profile      = nil,    -- "ytg" or "lijing"
  loop_mode    = false,
  round_settled = false,
  target       = nil,    -- { name = "...", id = "...", region = "..." }
  timers       = {},
  search_steps = 0,
  last_dir     = nil,
  stats        = { killed = 0, canceled = 0 },
  cfg = {
    max_search_steps = 45,  -- 单区域自动搜图上限，超出暂停交由人工
    search_step_sec  = 1.6, -- 搜图步进间隔
    cd_retry_sec     = 15,  -- 冷却未到时重试询问间隔
  },
}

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
  Mieyao.state     = "IDLE"
  Mieyao.loop_mode = false
  Mieyao.profile   = nil
  if XYJ.fly      then XYJ.fly.cancel() end
  if XYJ.walker   then XYJ.walker.stop() end
  if XYJ.combat   and XYJ.combat.active then XYJ.combat.stop("灭妖模块退出") end
  if XYJ.recovery and XYJ.recovery.active then XYJ.recovery.stop() end
  XYJ.log("INFO", string.format("[Mieyao] %s已关闭（累计击杀 %d，取消 %d，原因：%s）",
    p and p.label or "灭妖", Mieyao.stats.killed, Mieyao.stats.canceled, tostring(reason or "done")))
end

-- 前向声明
local goto_npc, ask_quest, goto_region, start_search, engage_target, enter_recover

goto_npc = function(after_fn)
  local p = active_profile()
  if not p or not is_active() then return end
  clear_timers()
  Mieyao.state = "TO_NPC"
  XYJ.log("INFO", string.format("[Mieyao] 前往 %s 处 (fly %s)...", p.label, p.fly_hub))

  XYJ.fly.go(p.fly_hub, function(ok, reason)
    if not is_active() then return end
    if not ok then
      XYJ.log("WARN", "[Mieyao] 飞行失败：" .. tostring(reason) .. "，请手动处理或先 #rec")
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

goto_region = function()
  local t = Mieyao.target
  if not t or not is_active() then return end
  clear_timers()

  local reg = XYJ.regions and XYJ.regions.get(t.region) or nil
  if not reg or not reg.hub then
    Mieyao.state = "SEARCH"
    XYJ.log("WARN", string.format("[Mieyao] 目标区域【%s】无直飞枢纽！请手动前往（遇 %s 自动开打），或 #%s cancel",
      t.region, t.id, Mieyao.profile))
    return
  end

  Mieyao.state = "TO_REGION"
  XYJ.log("INFO", string.format("[Mieyao] 目标【%s(%s)】位于【%s】-> fly %s",
    t.name, t.id, t.region, reg.hub))

  XYJ.fly.go(reg.hub, function(ok, reason)
    if not is_active() then return end
    if not ok then
      XYJ.log("WARN", "[Mieyao] 飞往目标区域失败：" .. tostring(reason))
      XYJ.runner.release("飞往区域失败")
      return
    end
    if reg.entry and #reg.entry > 0 then
      XYJ.log("INFO", string.format("[Mieyao] 正在沿固定路径进入【%s】(%d 步)...", t.region, #reg.entry))
      XYJ.walker.walk(reg.entry, function(ok2, r2)
        if not is_active() then return end
        if not ok2 then
          XYJ.log("WARN", "[Mieyao] 进区路径受阻：" .. tostring(r2) .. "，请人工接管")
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

start_search = function()
  if not is_active() or not Mieyao.target then return end
  clear_timers()
  Mieyao.state = "SEARCH"
  Mieyao.search_steps = 0
  Mieyao.last_dir = nil

  -- 优先使用统一巡逻入口（自动处理随机落点归位 + 锚点安全 DFS 巡逻）
  if XYJ.regions and XYJ.regions.start_patrol(Mieyao.target.region, function(ok, reason)
    if not is_active() or Mieyao.state ~= "SEARCH" then return end
    if ok then
      XYJ.log("WARN", string.format("[Mieyao] 已巡逻完【%s】公共区域未见 %s（可能在门禁/偏僻房），请手动寻找或 #%s cancel",
        Mieyao.target.region, Mieyao.target.id, Mieyao.profile))
    else
      XYJ.log("WARN", "[Mieyao] 巡逻中断 (" .. tostring(reason) .. ")，保持遇怪侦测，请人工接管")
    end
  end) then
    return
  end

  -- 兜底：尚未建巡逻表的直飞区域，采用受控防回头搜索 + 无出口熔断
  local empty_exits = 0
  XYJ.log("INFO", string.format("[Mieyao] 开始在【%s】受控搜寻 %s（最多 %d 步）",
    Mieyao.target.region, Mieyao.target.id, Mieyao.cfg.max_search_steps))

  local function step()
    if Mieyao.state ~= "SEARCH" then return end
    if Mieyao.search_steps >= Mieyao.cfg.max_search_steps then
      XYJ.log("WARN", string.format("[Mieyao] 已搜寻 %d 步未找到 %s，暂停自动漫步！可手动寻找或 #%s cancel",
        Mieyao.search_steps, Mieyao.target.id, Mieyao.profile))
      return
    end

    local exits = XYJ.walker and XYJ.walker.last_exits or {}
    if #exits == 0 then
      empty_exits = empty_exits + 1
      if empty_exits >= 2 then
        XYJ.log("WARN", "[Mieyao] 当前房间无任何明显出口，已熔断停步，请人工脱困")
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

  Mieyao.state = "FIGHT"
  Mieyao.round_settled = false
  local t = Mieyao.target
  XYJ.log("OK", string.format("[Mieyao] 锁定目标 %s(%s)！转交战斗引擎开杀", t.name, t.id))

  XYJ.combat.engage(t.id, { kill_mode = true, follow = true }, function(ok, reason)
    if not is_active() then return end
    if ok then
      if not Mieyao.round_settled and Mieyao.state == "FIGHT" then
        Mieyao.round_settled = true
        set_timer("post_kill_rec", 1.0, function()
          if is_active() and Mieyao.state == "FIGHT" then enter_recover() end
        end)
      end
    else
      if Mieyao.state ~= "FIGHT" then return end
      XYJ.log("WARN", "[Mieyao] 战斗中止 (" .. tostring(reason) .. ")，已暂停交还人工")
      XYJ.runner.release("战斗中止: " .. tostring(reason))
    end
  end)
end

-- 允许在 SEARCH/TO_REGION 人工寻到怪后执行 #fight 接管战斗而不打断 #lijing loop
function Mieyao.manual_engage(target_id)
  if not is_active() then return false end
  if Mieyao.state ~= "SEARCH" and Mieyao.state ~= "TO_REGION" then return false end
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

-- 4b. 2026 安全房刷怪失败回滚兜底（循环模式延迟重试最多 3 次）
XYJ.reg_trigger(tempRegexTrigger("眼下四海升平，暂未发现妖魔踪迹，请稍后再试", function()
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

-- 6. 取消任务确认
XYJ.reg_trigger(tempRegexTrigger("(?:袁天罡说道：既然力有未逮，这次便作罢吧|李靖说道：你既然无力收服|李靖说道：那个畜生已经跑了，这次就算了。)", function()
  if is_active() then
    Mieyao.stats.canceled = Mieyao.stats.canceled + 1
    XYJ.log("OK", "[Mieyao] 灭妖任务已取消")
    XYJ.runner.release("任务已取消")
  end
end))

-- 7. 房间物件栏实时侦测目标妖怪（自动搜图或人工走动均生效）
XYJ.reg_trigger(tempRegexTrigger("^  .+\\(([A-Za-z0-9_ -]+)\\)", function()
  if not is_active() or not Mieyao.target then return end
  if Mieyao.state ~= "SEARCH" and Mieyao.state ~= "TO_REGION" then return end
  local seen_id = matches[2]:lower():gsub("^%s+", ""):gsub("%s+$", "")
  if seen_id == Mieyao.target.id then
    engage_target()
  end
end))

-- 8. 击杀结算奖励（不依赖黄金文案，与 combat 回调双保险驱动下一轮）
XYJ.reg_trigger(tempRegexTrigger("你得到了(.+)点武学经验和(.+)点潜能(?:、(.+)道行)?[!！]", function()
  if not is_active() then return end
  if Mieyao.state ~= "FIGHT" and Mieyao.state ~= "SEARCH" then return end
  Mieyao.round_settled = true
  Mieyao.state = "RECOVER"
  if XYJ.combat and XYJ.combat.active then XYJ.combat.stop("任务已结算") end
  Mieyao.stats.killed = Mieyao.stats.killed + 1
  local dx_msg = (matches[4] and matches[4] ~= "") and ("，道行 +" .. matches[4]) or ""
  XYJ.log("OK", string.format("[Mieyao] 第 %d 轮灭妖完成！武学 +%s，潜能 +%s%s",
    Mieyao.stats.killed, matches[2], matches[3], dx_msg))
  set_timer("reward_rec", 0.8, enter_recover)
end))

return Mieyao