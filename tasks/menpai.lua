-- ~/xyj-bot/tasks/menpai.lua
-- 门派灭妖模块（#mp，全面适配经典 9 大门派，支持自动步出室外起飞与随机落点归位）
local Menpai = {
  state        = "IDLE", -- IDLE / TO_NPC / ASKING / LEAVE_NPC / TO_REGION / SEARCH / WAIT_MANUAL / FIGHT / RECOVER / WAIT_CD / CANCELING
  sect_key     = nil,    -- "wzg" | "fc" | "moon" | "putuo" | "ghost" | "dragon" | "wdd" | "xs" | "jjf"
  loop_mode    = false,
  at_npc       = false,
  target       = nil,    -- { name = "...", id = "...", region = "..." }
  timers       = {},
  search_steps = 0,
  search_pass  = 0,
  last_dir     = nil,
  stats        = { killed = 0, canceled = 0 },
  cfg = {
    max_search_steps = 45,
    search_step_sec  = 1.6,
    cd_retry_sec     = 15,
  },
}

local SECTS = {
  wzg = {
    label      = "五庄观灭妖",
    name       = "五庄观",
    hub        = "wuzhuang",
    walk       = { "northup", "northup", "north", "northup", "enter", "east", "north", "westup", "up" },
    leave_walk = {},
    npc_id     = "zhenyuan",
    ask_word   = "灭妖",
  },
  fc = {
    label      = "方寸山灭妖",
    name       = "方寸山三星洞",
    hub        = "lingtai",
    walk       = { "north", "north", "northup" }, -- gate 关门由 walker 自动 open north
    leave_walk = { "southdown" }, -- 步出至 inside1 (outdoors)
    npc_id     = "yunyang",
    ask_word   = "灭妖",
  },
  moon = {
    label      = "月宫灭妖",
    name       = "月宫",
    hub        = "moon",
    walk       = { "climb tree", "up", "up", "enter", "north", "north", "north", "west", "north", "west" },
    leave_walk = { "east", "east" }, -- 步出至 courtyard (outdoors)
    npc_id     = "wangmu",
    ask_word   = "灭妖",
  },
  putuo = {
    label      = "南海普陀降妖",
    name       = "南海普陀山",
    hub        = "putuo",
    walk       = { "north", "north" }, -- 山门关门由 walker 自动 open north
    leave_walk = {},
    npc_id     = "huian",
    ask_word   = "降妖",
  },
  ghost = {
    label      = "阎罗地府招魂",
    name       = "阎罗地府",
    hub        = nil,
    use_cmd    = "cast townportal", -- 地府弟子传送至 /d/death/gate
    walk       = { "north", "north", "north", "north", "north", "north", "north", "north", "north", "north", "north", "northup" },
    leave_walk = {
      "southdown", "south", "south", "south", "south", "south", "south", "south", "south",
      "east", "east", "east", "south", "south", "south", "southeast", "out", "open guancai",
    }, -- 经鬼道门 -> 棺材 -> 长安坟堆 (outdoors)
    npc_id     = "pusa",
    ask_word   = "招魂",
  },
  dragon = {
    label      = "东海龙宫灭妖",
    name       = "东海龙宫",
    hub        = "changan",
    walk       = {
      "south", "south", "south", "south", "south", "south", "south", "south",
      "south", "south", "south", "south", "south", "south", "south", "south",
      "east", "east", "east", "dive",
      "east", "east", "northeast", "east", "east", "eastup", "east", "east", "eastup", "eastup",
    },
    leave_walk = { "westdown", "westdown", "west", "west", "westdown", "southeast", "southeast" }, -- 步出至 girl2 (outdoors)
    npc_id     = "longwang",
    ask_word   = "灭妖",
  },
  wdd = {
    label      = "无底洞斗佛",
    name       = "陷空山无底洞",
    hub        = "wudidong",
    walk       = {
      "southwest", "west", "south", "south", "push statue",
      "southwest", "southup", "southup", "westup", "dive dong",
      "north", "north", "north",
    },
    leave_walk = { "south", "west" }, -- 步出至 guanjia (outdoors)
    npc_id     = "yushu",
    ask_word   = "斗佛",
  },
  xs = {
    label      = "大雪山索命",
    name       = "大雪山",
    hub        = "xueshan", -- 需携带 xueshan map
    walk       = { "northup", "northup", "northup", "north", "jump shi bi", "north", "east" },
    leave_walk = {},
    npc_id     = "baixiang",
    ask_word   = "索命",
  },
  jjf = {
    label      = "将军府除魔",
    name       = "将军府",
    hub        = "changan",
    walk       = { "east", "east", "south", "south", "south", "south" },
    leave_walk = { "north" }, -- 步出至 front_yard2 (outdoors)
    npc_id     = "qin",
    ask_word   = "除魔",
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
  for k, id in pairs(Menpai.timers) do
    if id then killTimer(id) end
    Menpai.timers[k] = nil
  end
end

local function set_timer(name, sec, fn)
  if Menpai.timers[name] then
    killTimer(Menpai.timers[name])
    Menpai.timers[name] = nil
  end
  Menpai.timers[name] = XYJ.reg_timer(tempTimer(sec, function()
    Menpai.timers[name] = nil
    fn()
  end))
end

local function is_active()
  return XYJ.runner and XYJ.runner.is_running("mp")
end

local function detect_sect(override)
  if override and SECTS[override] then return override end
  local fam = XYJ.status and XYJ.status.data and XYJ.status.data.family or ""
  if fam:find("五庄", 1, true) then return "wzg" end
  if fam:find("方寸", 1, true) or fam:find("三星", 1, true) then return "fc" end
  if fam:find("月宫", 1, true) then return "moon" end
  if fam:find("普陀", 1, true) or fam:find("南海", 1, true) then return "putuo" end
  if fam:find("地府", 1, true) or fam:find("阎罗", 1, true) then return "ghost" end
  if fam:find("龙宫", 1, true) or fam:find("东海", 1, true) then return "dragon" end
  if fam:find("无底洞", 1, true) or fam:find("陷空山", 1, true) then return "wdd" end
  if fam:find("雪山", 1, true) then return "xs" end
  if fam:find("将军府", 1, true) then return "jjf" end
  return nil
end

local function shutdown(reason)
  clear_timers()
  local s = Menpai.sect_key and SECTS[Menpai.sect_key] or nil
  Menpai.state     = "IDLE"
  Menpai.loop_mode = false
  Menpai.at_npc    = false
  if XYJ.fly      then XYJ.fly.cancel() end
  if XYJ.walker   then XYJ.walker.stop() end
  if XYJ.combat   and XYJ.combat.active then XYJ.combat.stop("门派模块退出") end
  if XYJ.recovery and XYJ.recovery.active then XYJ.recovery.stop() end
  XYJ.log("INFO", string.format("[MP] %s已关闭（累计击杀 %d，取消 %d，原因：%s）",
    s and s.label or "门派灭妖", Menpai.stats.killed, Menpai.stats.canceled, tostring(reason or "done")))
end

local goto_npc, ask_quest, goto_region, start_search, enter_wait_manual, engage_target, enter_recover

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
        XYJ.log("INFO", string.format("[MP] 起飞精神不足，瞬发 exert refresh 并于 1.0s 后重试 (%d/2)", attempt + 1))
        XYJ.sender.send("exert refresh")
        set_timer("fly_retry", 1.0, function() safe_fly_go(hub, on_done, attempt + 1) end)
        return
      elseif r:find("low_kee", 1, true) or r:find("气血", 1, true) then
        XYJ.log("INFO", string.format("[MP] 起飞气血不足，瞬发 exert recover 并于 1.0s 后重试 (%d/2)", attempt + 1))
        XYJ.sender.send("exert recover")
        set_timer("fly_retry", 1.0, function() safe_fly_go(hub, on_done, attempt + 1) end)
        return
      elseif r:find("low_mana", 1, true) or r:find("法力", 1, true) then
        XYJ.log("INFO", string.format("[MP] 起飞法力不足，快速补法力后重试 (%d/2)", attempt + 1))
        if XYJ.recovery then
          XYJ.recovery.start(function()
            if is_active() then safe_fly_go(hub, on_done, attempt + 1) end
          end)
          return
        end
      elseif r:find("busy", 1, true) or r:find("战斗", 1, true) or r:find("忙", 1, true) then
        XYJ.log("INFO", string.format("[MP] 起飞遇忙乱/战斗残留，2.0s 后重试 (%d/2)", attempt + 1))
        set_timer("fly_retry", 2.0, function() safe_fly_go(hub, on_done, attempt + 1) end)
        return
      end
    end

    on_done(false, reason)
  end)
end

goto_npc = function(after_fn)
  local s = SECTS[Menpai.sect_key]
  if not s or not is_active() then return end
  clear_timers()
  Menpai.state  = "TO_NPC"
  Menpai.at_npc = false

  local function walk_steps(steps)
    XYJ.walker.walk(steps, function(ok2, r2)
      if not is_active() then return end
      if not ok2 then
        XYJ.log("WARN", "[MP] 前往师门 NPC 受阻：" .. tostring(r2))
        XYJ.runner.release("寻路受阻")
        return
      end
      Menpai.at_npc = true
      after_fn()
    end)
  end

  if s.use_cmd then
    XYJ.log("INFO", string.format("[MP] 前往 %s 处 (%s -> %d 步)...", s.label, s.use_cmd, #s.walk))
    local full = { s.use_cmd }
    for _, st in ipairs(s.walk) do table.insert(full, st) end
    walk_steps(full)
    return
  end

  XYJ.log("INFO", string.format("[MP] 前往 %s 处 (fly %s)...", s.label, s.hub))
  safe_fly_go(s.hub, function(ok, reason)
    if not is_active() then return end
    if not ok then
      XYJ.log("WARN", "[MP] 飞往师门失败：" .. tostring(reason))
      XYJ.runner.release("飞行失败")
      return
    end
    walk_steps(s.walk)
  end)
end

ask_quest = function()
  local s = SECTS[Menpai.sect_key]
  if not s or not is_active() then return end
  clear_timers()
  Menpai.state = "ASKING"
  local word = s.ask_word or "灭妖"
  XYJ.log("INFO", "[MP] 正在领取门派任务 -> ask " .. s.npc_id .. " about " .. word)
  XYJ.sender.send("ask " .. s.npc_id .. " about " .. word)

  set_timer("ask_timeout", 6, function()
    if Menpai.state == "ASKING" then
      XYJ.log("WARN", "[MP] 领任务超时未收到播报，请确认是否在师门 NPC 面前")
      XYJ.runner.release("领任务超时")
    end
  end)
end

goto_region = function()
  local t = Menpai.target
  local s = SECTS[Menpai.sect_key]
  if not t or not is_active() then return end
  clear_timers()

  local mp_route = XYJ.mp_routes and (XYJ.mp_routes[t.region] or XYJ.mp_routes[({ ["陈家庄"] = "通天河", ["玉华府"] = "玉华县" })[t.region]]) or nil
  local reg = XYJ.regions and XYJ.regions.get(t.region) or nil
  local hub = (mp_route and mp_route.hub) or (reg and reg.hub) or nil
  if not hub then
    enter_wait_manual("目标区域无直飞枢纽")
    return
  end

  local function do_fly_to_region()
    if not is_active() then return end
    Menpai.state = "TO_REGION"
    XYJ.log("INFO", string.format("[MP] 目标【%s(%s)】位于【%s】-> fly %s", t.name, t.id, t.region, hub))

    safe_fly_go(hub, function(ok, reason)
      if not is_active() then return end
      if not ok then
        XYJ.log("WARN", "[MP] 从师门起飞失败 (" .. tostring(reason) .. ")，切入人工接管")
        enter_wait_manual("起飞失败: " .. tostring(reason))
        return
      end
      if not mp_route and reg and reg.entry and #reg.entry > 0 then
        XYJ.walker.walk(reg.entry, function(ok2, r2)
          if not is_active() then return end
          if not ok2 then
            enter_wait_manual("进区路径受阻: " .. tostring(r2))
            return
          end
          if Menpai.state == "TO_REGION" then start_search() end
        end)
      else
        set_timer("post_fly_search", 0.8, function()
          if Menpai.state == "TO_REGION" then start_search() end
        end)
      end
    end)
  end

  -- 室内师父房先沿 leave_walk 步出室外再起飞，防止室内禁飞失败
  if Menpai.at_npc and s and s.leave_walk and #s.leave_walk > 0 then
    Menpai.state  = "LEAVE_NPC"
    Menpai.at_npc = false
    XYJ.log("INFO", string.format("[MP] 先步出师门室内 (%d 步) 再起飞...", #s.leave_walk))
    XYJ.walker.walk(s.leave_walk, function(ok, reason)
      if not is_active() then return end
      if not ok then
        XYJ.log("WARN", "[MP] 步出师门受阻：" .. tostring(reason) .. "，尝试直接起飞...")
      end
      do_fly_to_region()
    end)
  else
    Menpai.at_npc = false
    do_fly_to_region()
  end
end

enter_wait_manual = function(reason)
  if not is_active() or not Menpai.target then return end
  clear_timers()
  if XYJ.walker then XYJ.walker.stop() end
  Menpai.state = "WAIT_MANUAL"
  local t = Menpai.target
  XYJ.log("WARN", string.format("[MP] %s -> 切入【等待人工寻怪】保活态：目标 %s(%s) @ %s",
    tostring(reason or "巡逻未遇目标"), t.name, t.id, t.region))
  XYJ.log("INFO", "[MP] 请手动寻找目标：进房遇怪自动开杀，手动击杀后自动恢复续跑（#stop 或 #mp cancel 可取消）")
  if XYJ.ui and XYJ.ui.refresh then XYJ.ui.refresh() end
end

start_search = function()
  if not is_active() or not Menpai.target then return end
  clear_timers()
  Menpai.state = "SEARCH"
  Menpai.search_steps = 0
  Menpai.search_pass  = 1
  Menpai.last_dir = nil

  local t = Menpai.target
  local route = XYJ.mp_routes and (XYJ.mp_routes[t.region] or XYJ.mp_routes[({ ["陈家庄"] = "通天河", ["玉华府"] = "玉华县" })[t.region]]) or nil

  -- 1. 优先走门派灭妖专属全覆盖路由表 mp_routes.lua（支持随机落点归位 + 双轮折返复扫）
  if route and route.patrol and #route.patrol > 0 then
    local function run_pass2()
      if not is_active() or Menpai.state ~= "SEARCH" then return end
      if route.reverse and #route.reverse > 0 then
        Menpai.search_pass = 2
        XYJ.log("INFO", string.format("[MP] 第 1 轮未见 %s，启动第 2 轮逆向折返复扫（%d 步）...",
          t.id, #route.reverse))
        XYJ.walker.walk(route.reverse, function(ok2, r2)
          if not is_active() or Menpai.state ~= "SEARCH" then return end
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
      if not is_active() or Menpai.state ~= "SEARCH" then return end
      XYJ.log("INFO", string.format("[MP] 启动【%s】全覆盖第 1 轮巡逻（%d 步）...", t.region, #route.patrol))
      XYJ.walker.walk(route.patrol, function(ok1, r1)
        if not is_active() or Menpai.state ~= "SEARCH" then return end
        if ok1 then
          run_pass2()
        else
          enter_wait_manual("第 1 轮巡逻中断: " .. tostring(r1))
        end
      end)
    end

    local hm = XYJ.fly_homing and (XYJ.fly_homing[route.hub] or XYJ.fly_homing[t.region]) or nil
    local cur_room = XYJ.walker and XYJ.walker.last_room or nil
    local home_steps = (hm and hm.homing and cur_room) and (hm.homing[cur_room] or hm.homing[cur_room .. ".c"]) or nil
    if home_steps and #home_steps > 0 then
      XYJ.log("INFO", string.format("[MP] 【%s】检测到随机落点 %s，先归位（%d 步）再全覆盖巡逻",
        t.region, cur_room, #home_steps))
      XYJ.walker.walk(home_steps, function(okh, rh)
        if not is_active() or Menpai.state ~= "SEARCH" then return end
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

  -- 2. 次选统一区域巡逻入口
  if XYJ.regions and XYJ.regions.start_patrol(t.region, function(ok, reason)
    if not is_active() or Menpai.state ~= "SEARCH" then return end
    enter_wait_manual(ok and "区域巡逻未遇目标" or ("巡逻中断: " .. tostring(reason)))
  end) then
    return
  end

  -- 3. 兜底防回头搜索
  local empty_exits = 0
  local function step()
    if Menpai.state ~= "SEARCH" then return end
    if Menpai.search_steps >= Menpai.cfg.max_search_steps then
      enter_wait_manual("漫步搜寻达上限")
      return
    end
    local exits = XYJ.walker and XYJ.walker.last_exits or {}
    if #exits == 0 then
      empty_exits = empty_exits + 1
      if empty_exits >= 2 then
        enter_wait_manual("当前房间无出口")
        return
      end
      XYJ.sender.send("look")
      set_timer("search", 2.0, step)
      return
    end
    empty_exits = 0
    local back = Menpai.last_dir and OPPOSITE[Menpai.last_dir] or nil
    local pool = {}
    for _, d in ipairs(exits) do if d ~= back then table.insert(pool, d) end end
    if #pool == 0 then pool = exits end
    local dir = pool[math.random(1, #pool)]
    Menpai.last_dir = dir
    Menpai.search_steps = Menpai.search_steps + 1
    XYJ.sender.send(dir)
    set_timer("search", Menpai.cfg.search_step_sec, step)
  end
  set_timer("search", 0.8, step)
end

engage_target = function()
  if not is_active() or not Menpai.target or Menpai.state == "FIGHT" then return end
  clear_timers()
  XYJ.sender.clear()
  if XYJ.walker then XYJ.walker.stop() end

  Menpai.state = "FIGHT"
  local t = Menpai.target
  XYJ.log("OK", string.format("[MP] 锁定门派目标 %s(%s)！开杀", t.name, t.id))

  XYJ.combat.engage(t.id, { kill_mode = true, follow = true }, function(ok, reason)
    if not is_active() or Menpai.state ~= "FIGHT" then return end
    if ok then
      set_timer("post_kill_rec", 1.2, function()
        if Menpai.state == "FIGHT" then enter_recover() end
      end)
    else
      XYJ.log("WARN", "[MP] 战斗中止 (" .. tostring(reason) .. ")，已交还人工")
      XYJ.runner.release("战斗中止: " .. tostring(reason))
    end
  end)
end

enter_recover = function()
  if not is_active() then return end
  clear_timers()
  Menpai.state = "RECOVER"
  Menpai.target = nil
  XYJ.log("INFO", "[MP] 目标已清除，开始恢复状态...")

  XYJ.recovery.start(function()
    if not is_active() then return end
    if Menpai.loop_mode then
      XYJ.log("OK", "[MP] 状态已满，返回师门领取下一轮门派任务")
      goto_npc(ask_quest)
    else
      XYJ.log("OK", "[MP] 单次门派任务完成")
      XYJ.runner.release("单次门派任务完成")
    end
  end)
end

-- ======================== 公开控制接口 ========================

function Menpai.start(mode, sect_override)
  if not XYJ.status or XYJ.status.data.updated_at == 0 then
    XYJ.log("WARN", "[MP] 请先执行 #sync 同步角色门派与状态")
    return
  end
  local sk = detect_sect(sect_override)
  if not sk then
    XYJ.log("WARN", "[MP] 无法识别当前门派，请先 #sync 或显式指定简码 (wzg|fc|moon|putuo|ghost|dragon|wdd|xs|jjf)")
    return
  end

  XYJ.runner.acquire("mp", shutdown)
  Menpai.sect_key           = sk
  Menpai.loop_mode          = (mode == "loop")
  Menpai.target             = nil
  Menpai.spawn_fail_retries = 0

  XYJ.log("OK", string.format("[MP] 启动 %s（模式：%s）",
    SECTS[sk].label, Menpai.loop_mode and "循环" or "单次"))
  goto_npc(ask_quest)
end

function Menpai.cancel(sect_override)
  local sk = detect_sect(sect_override)
  if not sk then
    XYJ.log("WARN", "[MP] 无法识别门派，请先 #sync")
    return
  end
  XYJ.runner.acquire("mp", shutdown)
  Menpai.sect_key  = sk
  Menpai.loop_mode = false
  Menpai.target    = nil

  goto_npc(function()
    Menpai.state = "CANCELING"
    XYJ.sender.send("ask " .. SECTS[sk].npc_id .. " about cancel")
    set_timer("cancel_done", 3, function()
      if is_active() then XYJ.runner.release("门派任务取消指令已发送") end
    end)
  end)
end

function Menpai.stop()
  if is_active() then
    XYJ.runner.release("手动停止")
  else
    shutdown("手动停止")
  end
end

-- ======================== 精确触发器 ========================

-- 1. 门派灭妖派发（唯一特征：<玩家id>'s <原id>，兼容仙/妖全部 6 种 mieyao.c 句式）
XYJ.reg_trigger(tempRegexTrigger("([^：:\\s]+)\\(([A-Za-z0-9_]+'s [A-Za-z0-9_ -]+)\\)在(.+?)(?:一带(?:扰乱|护法)|居然在一带积德行善|替.+救济贫民)", function()
  if not is_active() then return end
  clear_timers()
  Menpai.spawn_fail_retries = 0
  Menpai.target = {
    name   = matches[2]:gsub("^%s+", ""):gsub("%s+$", ""),
    id     = matches[3]:lower():gsub("^%s+", ""):gsub("%s+$", ""),
    region = matches[4]:gsub("^%s+", ""):gsub("%s+$", ""),
  }
  goto_region()
end))

-- 2. 冷却未到（100 秒）
XYJ.reg_trigger(tempRegexTrigger("辛苦你了，你还是先下去休息一下吧！", function()
  if not is_active() or Menpai.state ~= "ASKING" then return end
  clear_timers()
  if Menpai.loop_mode then
    Menpai.state = "WAIT_CD"
    XYJ.log("INFO", string.format("[MP] 门派任务冷却中，%d 秒后自动重试...", Menpai.cfg.cd_retry_sec))
    set_timer("cd_wait", Menpai.cfg.cd_retry_sec, ask_quest)
  else
    XYJ.log("WARN", "[MP] 门派任务冷却尚未结束，请稍后再试")
    XYJ.runner.release("任务冷却中")
  end
end))

-- 2b. 2026 安全房刷怪失败回滚兜底（循环模式延迟重试最多 3 次）
XYJ.reg_trigger(tempRegexTrigger("眼下四方安宁，暂未发现敌踪，请稍后再来询问", function()
  if not is_active() or Menpai.state ~= "ASKING" then return end
  clear_timers()
  if Menpai.loop_mode then
    Menpai.spawn_fail_retries = (Menpai.spawn_fail_retries or 0) + 1
    if Menpai.spawn_fail_retries <= 3 then
      XYJ.log("INFO", string.format("[MP] 服务端暂未刷出安全房目标，6 秒后重试 (%d/3)...", Menpai.spawn_fail_retries))
      set_timer("spawn_retry", 6, ask_quest)
    else
      XYJ.log("WARN", "[MP] 连续 3 次未能刷出安全房目标，已暂停并交还人工")
      XYJ.runner.release("连续刷怪失败超限")
    end
  else
    XYJ.log("WARN", "[MP] 服务端暂未发现敌踪，请稍后再来询问")
    XYJ.runner.release("暂未刷出目标")
  end
end))

-- 3. 忠诚不足 / 已有未完成任务
XYJ.reg_trigger(tempRegexTrigger("你还是先多加修炼为妙。", function()
  if is_active() and Menpai.state == "ASKING" then
    XYJ.log("WARN", "[MP] 门派忠诚 (faith) 不足 100，无法领取门派灭妖")
    XYJ.runner.release("门派忠诚不足")
  end
end))

XYJ.reg_trigger(tempRegexTrigger("不是让你去杀了(.+)的(.+)么\\?", function()
  if is_active() and Menpai.state == "ASKING" then
    XYJ.log("WARN", string.format("[MP] 身上已有未完成门派怪：%s 的 %s（可手动击杀或 #mp cancel）", matches[2], matches[3]))
    XYJ.runner.release("存在未完成任务")
  end
end))

XYJ.reg_trigger(tempRegexTrigger("没用的东西！", function()
  if is_active() and Menpai.state == "CANCELING" then
    Menpai.stats.canceled = Menpai.stats.canceled + 1
    XYJ.log("OK", "[MP] 已取消门派任务（注意：取消会扣忠诚）")
    XYJ.runner.release("任务已取消")
  end
end))

-- 4. 房间物件栏侦测目标（兼容 <玩家id>'s <原id>，含 WAIT_MANUAL 人工遇怪自动接管）
XYJ.reg_trigger(tempRegexTrigger("^  .+\\(([A-Za-z0-9_ '-]+)\\)", function()
  if not is_active() or not Menpai.target then return end
  if Menpai.state ~= "SEARCH" and Menpai.state ~= "TO_REGION" and Menpai.state ~= "WAIT_MANUAL" then return end
  local seen_id = matches[2]:lower():gsub("^%s+", ""):gsub("%s+$", "")
  if seen_id == Menpai.target.id then
    if Menpai.state == "WAIT_MANUAL" then
      XYJ.log("OK", string.format("[MP] 人工寻怪命中目标 %s(%s)，自动接管开杀！", Menpai.target.name, Menpai.target.id))
    end
    engage_target()
  end
end))

-- 5. 门派灭妖击杀自动结算
XYJ.reg_trigger(tempRegexTrigger("你得到了(.+)道行和(.+)点潜能！", function()
  if not is_active() then return end
  Menpai.state = "RECOVER"
  if XYJ.combat and XYJ.combat.active then XYJ.combat.stop("门派任务已结算") end
  Menpai.stats.killed = Menpai.stats.killed + 1
  XYJ.log("OK", string.format("[MP] 第 %d 轮门派灭妖完成！武学/道行 +%s，潜能 +%s",
    Menpai.stats.killed, matches[2], matches[3]))
  set_timer("reward_rec", 0.8, enter_recover)
end))

return Menpai