-- ~/xyj-bot/tasks/xue.lua
-- 长安薛仁贵捉拿逃犯全自动任务模块（#xue [loop|cancel|stop]）
-- 对标 xyj2026-ultimate: d/huanggong/npc/xuerengui.c + d/obj/bad.c + cmds/std/cut.c + adm/daemons/chard.c
local Xue = {
  state              = "IDLE", -- IDLE / TO_NPC / ASKING / TO_REGION / SEARCH / WAIT_MANUAL / FIGHT / CUTTING / DELIVERING / RECOVER / WAIT_CD
  loop_mode          = false,
  at_npc             = false,
  target             = nil,    -- { name = "...", id = "...", region = "..." }
  timers             = {},
  search_steps       = 0,
  last_dir           = nil,
  spawn_fail_retries = 0,
  swap               = { scanning = false, swapped = false, main_weapon = nil, cut_weapon = nil, tried = false },
  stats              = { done = 0, failed = 0 },
  cfg = {
    max_search_steps = 45,
    search_step_sec  = 1.6,
    cd_retry_sec     = 15,
  },
}

-- fly changan (/d/city/center) -> /d/huanggong/damen (outdoors=1，领完可直接起飞)
local PATH_TO_XUE = { "north", "north", "north", "north" }

-- /d/obj/place.h 15 个区域名 -> regions.lua 别名或直飞兜底
local REGION_ALIAS = {
  ["乌鸡"]     = "乌鸡国",
  ["车迟"]     = "车迟国",
  ["高家庄"]   = "高老庄",
  ["灌江"]     = "梅山",
  ["开封城西"] = "开封",
  ["开封城东"] = "开封",
}

local REGION_FALLBACK = {
  ["长安城南"] = { hub = "changan", entry = { "south", "south" } },
  ["将军府"]   = { hub = "changan", entry = { "east", "east", "south", "south" } },
  ["灌江"]     = { hub = "meishan", entry = {} },
  ["开封城西"] = { hub = "kaifeng", entry = { "west" } },
  ["开封城东"] = { hub = "kaifeng", entry = { "east" } },
  ["高家庄"]   = { hub = "changan", entry = {} },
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
  for k, id in pairs(Xue.timers) do
    if id then killTimer(id) end
    Xue.timers[k] = nil
  end
end

local function set_timer(name, sec, fn)
  if Xue.timers[name] then
    killTimer(Xue.timers[name])
    Xue.timers[name] = nil
  end
  Xue.timers[name] = XYJ.reg_timer(tempTimer(sec, function()
    Xue.timers[name] = nil
    fn()
  end))
end

local function is_active()
  return XYJ.runner and XYJ.runner.is_running("xue")
end

local function resolve_region(raw_name)
  if XYJ.xue_routes and XYJ.xue_routes[raw_name] then
    return raw_name, XYJ.xue_routes[raw_name], true
  end
  local mapped = REGION_ALIAS[raw_name] or raw_name
  local reg = XYJ.regions and XYJ.regions.get(mapped) or nil
  if reg and reg.hub then
    return mapped, reg, false
  end
  local fb = REGION_FALLBACK[raw_name]
  if fb then
    return raw_name, fb, false
  end
  return raw_name, nil, false
end

local function reset_swap()
  Xue.swap = { scanning = false, swapped = false, main_weapon = nil, cut_weapon = nil, tried = false }
end

local ARMOR_CN_WORDS = {
  "靴", "甲", "袍", "衣", "裙", "带", "盔", "冠", "巾", "帽",
  "盾", "链", "戒", "镯", "腕", "披风", "斗篷", "护", "脖", "鞋", "履",
}
local WEAPON_EN_WORDS = {
  "bang", "stick", "gun", "spear", "qiang", "staff", "zhang", "whip", "bian",
  "axe", "fu", "fork", "cha", "hammer", "chui", "mace", "sword", "baojian",
  "jian", "blade", "dao", "dagger", "rake", "pa", "halberd", "ji",
}
local WEAPON_CN_WORDS = {
  "棒", "棍", "枪", "杖", "鞭", "斧", "叉", "锤", "锏", "剑", "刀", "匕", "耙", "戟",
}
local CUT_EN_WORDS = { "sword", "baojian", "blade", "dagger" }
local CUT_CN_WORDS = { "剑", "刀", "匕" }

local function contains_any(str, list)
  if type(str) ~= "string" or str == "" then return false end
  for _, w in ipairs(list) do
    if str:find(w, 1, true) then return true end
  end
  return false
end

local function is_cut_weapon(cn, id)
  if contains_any(cn, ARMOR_CN_WORDS) then return false end
  return contains_any(cn, CUT_CN_WORDS) or contains_any(id, CUT_EN_WORDS)
end

local function is_main_weapon(cn, id)
  if contains_any(cn, ARMOR_CN_WORDS) then return false end
  return contains_any(cn, WEAPON_CN_WORDS) or contains_any(id, WEAPON_EN_WORDS)
end

local function shutdown(reason)
  clear_timers()
  reset_swap()
  Xue.state     = "IDLE"
  Xue.loop_mode = false
  Xue.at_npc    = false
  if XYJ.fly      then XYJ.fly.cancel() end
  if XYJ.walker   then XYJ.walker.stop() end
  if XYJ.combat   and XYJ.combat.active then XYJ.combat.stop("薛仁贵模块退出") end
  if XYJ.recovery and XYJ.recovery.active then XYJ.recovery.stop() end
  XYJ.log("INFO", string.format("[Xue] 薛仁贵捉拿逃犯已关闭（累计交差 %d，失败 %d，原因：%s）",
    Xue.stats.done, Xue.stats.failed, tostring(reason or "done")))
end

local goto_xue, ask_quest, goto_region, start_search, enter_wait_manual, engage_target, do_cut_head, start_weapon_swap_cut, restore_main_weapon, deliver_head, enter_recover

-- 安全起飞封装：遇精神/气血/法力不足或忙乱/战斗残留自动瞬回并重试（最多 2 次），防携头交差中断
local function safe_fly_go(dest, cb, retries)
  retries = retries or 0
  XYJ.fly.go(dest, function(ok, reason)
    if not is_active() then return end
    if ok then
      cb(true, reason)
      return
    end
    local r = tostring(reason or "")
    if retries < 2 then
      local nxt = retries + 1
      if r == "low_sen" or r:find("精神", 1, true) then
        XYJ.log("WARN", string.format("[Xue] 飞往 %s 精神不足 (%s)，立即 exert refresh + hp，1.0s 后重试 (%d/2)...", dest, r, nxt))
        XYJ.sender.send_batch({ "exert refresh", "hp" })
        set_timer("fly_retry", 1.0, function()
          if is_active() then safe_fly_go(dest, cb, nxt) end
        end)
        return
      elseif r == "low_kee" or r:find("气血", 1, true) then
        XYJ.log("WARN", string.format("[Xue] 飞往 %s 气血不足 (%s)，立即 exert recover + hp，1.0s 后重试 (%d/2)...", dest, r, nxt))
        XYJ.sender.send_batch({ "exert recover", "hp" })
        set_timer("fly_retry", 1.0, function()
          if is_active() then safe_fly_go(dest, cb, nxt) end
        end)
        return
      elseif r == "low_mana" or r:find("法力", 1, true) then
        XYJ.log("WARN", string.format("[Xue] 飞往 %s 法力不足 (%s)，启动 Recovery 补法力后重试 (%d/2)...", dest, r, nxt))
        XYJ.recovery.start(function()
          if is_active() then safe_fly_go(dest, cb, nxt) end
        end)
        return
      elseif r:find("busy", 1, true) or r:find("忙", 1, true) or r:find("战斗中", 1, true) then
        XYJ.log("WARN", string.format("[Xue] 飞往 %s 遇状态残留 (%s)，2.0s 后自动重试 (%d/2)...", dest, r, nxt))
        set_timer("fly_retry", 2.0, function()
          if is_active() then safe_fly_go(dest, cb, nxt) end
        end)
        return
      end
    end
    cb(false, reason)
  end)
end

restore_main_weapon = function()
  if not Xue.swap.swapped then return false end
  Xue.swap.swapped = false
  local cmds = {}
  if Xue.swap.cut_weapon then table.insert(cmds, "unwield " .. Xue.swap.cut_weapon) end
  if Xue.swap.main_weapon then table.insert(cmds, "wield " .. Xue.swap.main_weapon) end
  if #cmds > 0 then
    XYJ.log("OK", string.format("[Xue] 割头完毕！自动切回原主武器 (%s)", tostring(Xue.swap.main_weapon or "空手")))
    XYJ.sender.send_batch(cmds)
    return true
  end
  return false
end

start_weapon_swap_cut = function()
  if not is_active() then return end
  clear_timers()
  Xue.swap.tried       = true
  Xue.swap.scanning    = true
  Xue.swap.main_weapon = nil
  Xue.swap.cut_weapon  = nil
  XYJ.log("INFO", "[Xue] 当前主武器无法割头，正在扫描行囊 (i) 自动换装刀/剑割头...")
  XYJ.sender.send("i")

  set_timer("swap_scan_done", 1.2, function()
    if not is_active() or Xue.state ~= "CUTTING" then return end
    Xue.swap.scanning = false
    if not Xue.swap.cut_weapon then
      Xue.stats.failed = Xue.stats.failed + 1
      XYJ.log("WARN", "[Xue] 扫描行囊未发现任何刀/剑类兵器，无法割头，中止任务（请随身备一把刀或剑）")
      XYJ.runner.release("背包无刀剑无法割头")
      return
    end
    local cmds = {}
    if Xue.swap.main_weapon then
      table.insert(cmds, "unwield " .. Xue.swap.main_weapon)
    end
    table.insert(cmds, "wield " .. Xue.swap.cut_weapon)
    Xue.swap.swapped = true
    XYJ.log("OK", string.format("[Xue] 识别到备用刀剑 (%s)%s，自动换装并重新 cut corpse...",
      Xue.swap.cut_weapon,
      Xue.swap.main_weapon and ("，先卸主武器 " .. Xue.swap.main_weapon) or ""))
    XYJ.sender.send_batch(cmds)
    set_timer("swap_recut", 0.7, function()
      if is_active() and Xue.state == "CUTTING" then
        do_cut_head()
      end
    end)
  end)
end

enter_wait_manual = function(reason)
  if not is_active() or not Xue.target then return end
  clear_timers()
  if XYJ.walker then XYJ.walker.stop() end
  Xue.state = "WAIT_MANUAL"
  local t = Xue.target
  XYJ.log("WARN", string.format(
    "[Xue] 自动寻怪未找到目标 (%s)，已转入【等待人工寻怪】挂起态（逃犯：%s(%s) | 地点：%s）",
    tostring(reason or "未找到"), t.name or "-", t.id or "-", t.region or "-"
  ))
  XYJ.log("INFO", "[Xue] 手动进房遇见目标将自动开杀，或手动击杀后将自动砍头回城交差并续跑（输入 #stop 可彻底取消）")
  if XYJ.ui and XYJ.ui.refresh then XYJ.ui.refresh() end
end

goto_xue = function(after_fn)
  if not is_active() then return end
  clear_timers()
  if Xue.at_npc then
    after_fn()
    return
  end
  Xue.state = "TO_NPC"
  XYJ.log("INFO", "[Xue] 前往长安皇宫大门薛仁贵处 (fly changan -> north x4)...")

  safe_fly_go("changan", function(ok, reason)
    if not is_active() then return end
    if not ok then
      XYJ.log("WARN", "[Xue] 飞往长安失败：" .. tostring(reason))
      XYJ.runner.release("飞行失败")
      return
    end
    XYJ.walker.walk(PATH_TO_XUE, function(ok2, r2)
      if not is_active() then return end
      if not ok2 then
        XYJ.log("WARN", "[Xue] 前往皇宫大门受阻：" .. tostring(r2))
        XYJ.runner.release("寻路受阻")
        return
      end
      Xue.at_npc = true
      after_fn()
    end)
  end)
end

ask_quest = function()
  if not is_active() then return end
  clear_timers()
  Xue.state = "ASKING"
  XYJ.log("INFO", "[Xue] 正在向薛仁贵领取逃犯任务 -> ask xue about 逃犯")
  XYJ.sender.send("ask xue about 逃犯")

  set_timer("ask_timeout", 6, function()
    if Xue.state == "ASKING" then
      XYJ.log("WARN", "[Xue] 领取任务超时未收到回复，请确认薛仁贵是否在场")
      XYJ.runner.release("领任务超时")
    end
  end)
end

goto_region = function()
  local t = Xue.target
  if not t or not is_active() then return end
  clear_timers()
  Xue.at_npc = false

  local reg_key, reg, is_xue_route = resolve_region(t.region)
  if not reg or not reg.hub then
    enter_wait_manual("目标区域无直飞枢纽")
    return
  end

  t.patrol_key = reg_key
  t.xue_route  = is_xue_route and reg or nil
  Xue.state = "TO_REGION"
  XYJ.log("INFO", string.format("[Xue] 目标【%s(%s)】位于【%s】-> fly %s%s",
    t.name, t.id, t.region, reg.hub, is_xue_route and " (专属全覆盖表)" or ""))

  safe_fly_go(reg.hub, function(ok, reason)
    if not is_active() then return end
    if not ok then
      XYJ.log("WARN", "[Xue] 飞往目标区域失败：" .. tostring(reason))
      enter_wait_manual("飞往区域失败: " .. tostring(reason))
      return
    end

    local function after_homing()
      if not is_active() or Xue.state ~= "TO_REGION" then return end
      if reg.entry and #reg.entry > 0 then
        XYJ.walker.walk(reg.entry, function(ok2, r2)
          if not is_active() then return end
          if not ok2 then
            enter_wait_manual("进区路径受阻: " .. tostring(r2))
            return
          end
          if Xue.state == "TO_REGION" then start_search() end
        end)
      else
        set_timer("post_fly_search", 0.8, function()
          if Xue.state == "TO_REGION" then start_search() end
        end)
      end
    end

    -- 专属表支持随机落点先归位至 anchor 再执行 entry + patrol
    local h_info = is_xue_route and XYJ.fly_homing and XYJ.fly_homing[reg.hub] or nil
    local landed = XYJ.walker and XYJ.walker.last_room or nil
    local h_steps = (h_info and h_info.homing and landed) and (h_info.homing[landed] or h_info.homing[landed .. ".c"]) or nil
    if h_steps and #h_steps > 0 then
      XYJ.log("INFO", string.format("[Xue] 检测到随机落点 %s，先归位至 %s (%d 步)...",
        landed, h_info.anchor or "锚点", #h_steps))
      XYJ.walker.walk(h_steps, function(hok, hr)
        if not is_active() then return end
        if not hok then
          enter_wait_manual("归位受阻: " .. tostring(hr))
          return
        end
        after_homing()
      end)
    else
      after_homing()
    end
  end)
end

start_search = function()
  if not is_active() or not Xue.target then return end
  clear_timers()
  Xue.state = "SEARCH"
  Xue.search_steps = 0
  Xue.last_dir = nil

  local xr = Xue.target.xue_route
  if xr and xr.patrol and #xr.patrol > 0 then
    XYJ.log("INFO", string.format("[Xue] 启动【%s】专属全覆盖巡逻 第 1 轮（%d 步）...", Xue.target.region, #xr.patrol))
    XYJ.walker.walk(xr.patrol, function(ok, reason)
      if not is_active() or Xue.state ~= "SEARCH" then return end
      if not ok then
        enter_wait_manual("第 1 轮巡逻中断: " .. tostring(reason))
        return
      end
      if xr.reverse and #xr.reverse > 0 then
        XYJ.log("INFO", string.format("[Xue] 第 1 轮未遭遇逃犯，启动第 2 轮逆向折返复扫（%d 步）...", #xr.reverse))
        XYJ.walker.walk(xr.reverse, function(ok2, r2)
          if not is_active() or Xue.state ~= "SEARCH" then return end
          if ok2 then
            enter_wait_manual("已完成双轮正反全覆盖复扫，仍未发现逃犯")
          else
            enter_wait_manual("第 2 轮复扫中断: " .. tostring(r2))
          end
        end)
      else
        enter_wait_manual("已巡逻完区域未发现逃犯")
      end
    end)
    return
  end

  local pkey = Xue.target.patrol_key or Xue.target.region
  if XYJ.regions and XYJ.regions.start_patrol(pkey, function(ok, reason)
    if not is_active() or Xue.state ~= "SEARCH" then return end
    if ok then
      enter_wait_manual("已巡逻完区域未发现逃犯")
    else
      enter_wait_manual("巡逻中断: " .. tostring(reason))
    end
  end) then
    return
  end

  -- 兜底防回头搜索
  local empty_exits = 0
  local function step()
    if Xue.state ~= "SEARCH" then return end
    if Xue.search_steps >= Xue.cfg.max_search_steps then
      enter_wait_manual(string.format("已搜寻 %d 步未找到逃犯", Xue.search_steps))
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
    local back = Xue.last_dir and OPPOSITE[Xue.last_dir] or nil
    local pool = {}
    for _, d in ipairs(exits) do if d ~= back then table.insert(pool, d) end end
    if #pool == 0 then pool = exits end
    local dir = pool[math.random(1, #pool)]
    Xue.last_dir = dir
    Xue.search_steps = Xue.search_steps + 1
    XYJ.sender.send(dir)
    set_timer("search", Xue.cfg.search_step_sec, step)
  end
  set_timer("search", 0.8, step)
end

do_cut_head = function()
  if not is_active() then return end
  clear_timers()
  Xue.state = "CUTTING"
  XYJ.log("OK", "[Xue] 逃犯已伏诛！立刻割取头颅 -> cut corpse")
  XYJ.sender.send("cut corpse", true)

  set_timer("cut_timeout", 5, function()
    if is_active() and Xue.state == "CUTTING" then
      XYJ.log("WARN", "[Xue] 割头超时未收到反馈（请确认装备了刀/剑且尸体在场），已暂停交还人工")
      Xue.stats.failed = Xue.stats.failed + 1
      XYJ.runner.release("割头超时")
    end
  end)
end

deliver_head = function()
  if not is_active() then return end
  clear_timers()
  Xue.state = "DELIVERING"
  Xue.at_npc = false
  XYJ.log("OK", "[Xue] 已取得逃犯头颅！火速返回皇宫大门交差（180 秒腐烂倒计时内）...")

  goto_xue(function()
    if not is_active() then return end
    Xue.state = "DELIVERING"
    XYJ.sender.send("give toulu to xue")
    set_timer("deliver_timeout", 6, function()
      if is_active() and Xue.state == "DELIVERING" then
        XYJ.log("WARN", "[Xue] 交差超时未收到薛仁贵奖励反馈，请人工核查头颅状态")
        Xue.stats.failed = Xue.stats.failed + 1
        XYJ.runner.release("交差超时")
      end
    end)
  end)
end

engage_target = function()
  if not is_active() or not Xue.target or Xue.state == "FIGHT" then return end
  clear_timers()
  XYJ.sender.clear()
  if XYJ.walker then XYJ.walker.stop() end

  Xue.state = "FIGHT"
  reset_swap()
  local t = Xue.target
  XYJ.log("OK", string.format("[Xue] 锁定逃犯 %s(%s)！转交战斗引擎开杀", t.name, t.id))

  XYJ.combat.engage(t.id, { kill_mode = true, follow = true }, function(ok, reason)
    if not is_active() or Xue.state ~= "FIGHT" then return end
    if ok then
      set_timer("pre_cut", 0.5, function()
        if is_active() and Xue.state == "FIGHT" then do_cut_head() end
      end)
    else
      XYJ.log("WARN", "[Xue] 战斗中止 (" .. tostring(reason) .. ")，已交还人工")
      Xue.stats.failed = Xue.stats.failed + 1
      XYJ.runner.release("战斗中止: " .. tostring(reason))
    end
  end)
end

enter_recover = function()
  if not is_active() then return end
  clear_timers()
  reset_swap()
  Xue.state  = "RECOVER"
  Xue.target = nil
  XYJ.log("INFO", "[Xue] 任务交差完成，恢复状态...")

  XYJ.recovery.start(function()
    if not is_active() then return end
    if Xue.loop_mode then
      XYJ.log("OK", "[Xue] 状态已满，继续领取下一单逃犯任务")
      goto_xue(ask_quest)
    else
      XYJ.log("OK", "[Xue] 单次薛仁贵逃犯任务圆满完成")
      XYJ.runner.release("单次逃犯任务完成")
    end
  end)
end

-- ======================== 公开控制接口 ========================

function Xue.start(mode)
  if not XYJ.status or XYJ.status.data.updated_at == 0 then
    XYJ.log("WARN", "[Xue] 请先执行 #sync 同步角色档案与技能（注意：割头需装备刀或剑）")
    return
  end

  XYJ.runner.acquire("xue", shutdown)
  reset_swap()
  Xue.loop_mode          = (mode == "loop")
  Xue.at_npc             = false
  Xue.target             = nil
  Xue.spawn_fail_retries = 0

  XYJ.log("OK", string.format("[Xue] 启动薛仁贵捉拿逃犯（模式：%s，提示：请确保持刀或剑以便 cut corpse）",
    Xue.loop_mode and "循环" or "单次"))
  goto_xue(ask_quest)
end

function Xue.cancel()
  Xue.target = nil
  if is_active() then
    XYJ.log("WARN", "[Xue] 服务端薛仁贵无主动 cancel 接口（8 分钟后自动超时可重领），已中止当前任务")
    XYJ.runner.release("用户取消逃犯任务")
  else
    XYJ.log("INFO", "[Xue] 当前无运行中的薛仁贵任务（服务端逃犯单 8 分钟后自动过期）")
  end
end

function Xue.stop()
  if is_active() then
    XYJ.runner.release("手动停止")
  else
    shutdown("手动停止")
  end
end

-- ======================== 精确触发器 ========================

-- 1. 薛仁贵派发新逃犯
XYJ.reg_trigger(tempRegexTrigger("现有(.+)\\(([A-Za-z0-9_ -]+)\\)流窜到(.+)一带滋扰民众，", function()
  if not is_active() or Xue.state ~= "ASKING" then return end
  clear_timers()
  Xue.spawn_fail_retries = 0
  Xue.target = {
    name   = matches[2]:gsub("^%s+", ""):gsub("%s+$", ""),
    id     = matches[3]:lower():gsub("^%s+", ""):gsub("%s+$", ""),
    region = matches[4]:gsub("^%s+", ""):gsub("%s+$", ""),
  }
  goto_region()
end))

-- 2. 身上已有未完成逃犯 -> 自动续追
XYJ.reg_trigger(tempRegexTrigger("不是让你替我抓回(.+)的(.+)\\(([A-Za-z0-9_ -]+)\\)么？", function()
  if not is_active() or Xue.state ~= "ASKING" then return end
  clear_timers()
  Xue.spawn_fail_retries = 0
  Xue.target = {
    region = matches[2]:gsub("^%s+", ""):gsub("%s+$", ""),
    name   = matches[3]:gsub("^%s+", ""):gsub("%s+$", ""),
    id     = matches[4]:lower():gsub("^%s+", ""):gsub("%s+$", ""),
  }
  XYJ.log("INFO", string.format("[Xue] 检测到未完成逃犯【%s(%s)】位于【%s】，自动续追！",
    Xue.target.name, Xue.target.id, Xue.target.region))
  goto_region()
end))

-- 3. 冷却中（60 秒）
XYJ.reg_trigger(tempRegexTrigger("有劳您了，您先休息一下吧！", function()
  if not is_active() or Xue.state ~= "ASKING" then return end
  clear_timers()
  if Xue.loop_mode then
    Xue.state = "WAIT_CD"
    XYJ.log("INFO", string.format("[Xue] 逃犯任务冷却中，%d 秒后自动重试...", Xue.cfg.cd_retry_sec))
    set_timer("cd_wait", Xue.cfg.cd_retry_sec, ask_quest)
  else
    XYJ.log("WARN", "[Xue] 逃犯任务冷却尚未结束，请稍后再试")
    XYJ.runner.release("任务冷却中")
  end
end))

-- 4. 门槛不符（官职 > 300 或武学 < 10 万）
XYJ.reg_trigger(tempRegexTrigger("(?:不敢有劳大驾。|我怎么能放心你去呢？)", function()
  if is_active() and Xue.state == "ASKING" then
    XYJ.log("WARN", "[Xue] 角色条件不满足薛仁贵任务要求（需武学 ≥ 10 万且官职 ≤ 300）")
    XYJ.runner.release("不满足领单条件")
  end
end))

-- 5. 2026 刷房失败回滚兜底
XYJ.reg_trigger(tempRegexTrigger("眼下暂无逃犯踪迹，请稍后再来询问。", function()
  if not is_active() or Xue.state ~= "ASKING" then return end
  clear_timers()
  if Xue.loop_mode then
    Xue.spawn_fail_retries = (Xue.spawn_fail_retries or 0) + 1
    if Xue.spawn_fail_retries <= 3 then
      XYJ.log("INFO", string.format("[Xue] 服务端暂未刷出逃犯，6 秒后重试 (%d/3)...", Xue.spawn_fail_retries))
      set_timer("spawn_retry", 6, ask_quest)
    else
      XYJ.log("WARN", "[Xue] 连续 3 次未能刷出逃犯，已暂停并交还人工")
      XYJ.runner.release("连续刷怪失败超限")
    end
  else
    XYJ.log("WARN", "[Xue] 眼下暂无逃犯踪迹，请稍后再试")
    XYJ.runner.release("暂未刷出逃犯")
  end
end))

-- 6. 房间物件栏实时侦测逃犯（含 WAIT_MANUAL 人工寻怪保活自动接管，核验 ID/姓名并防误杀他人逃犯）
XYJ.reg_trigger(tempRegexTrigger("^  (.+)\\(([A-Za-z0-9_ -]+)\\)", function()
  if not is_active() or not Xue.target then return end
  if Xue.state ~= "SEARCH" and Xue.state ~= "TO_REGION" and Xue.state ~= "WAIT_MANUAL" then return end
  local seen_name = matches[2]
  local seen_id   = matches[3]:lower():gsub("^%s+", ""):gsub("%s+$", "")
  local id_match   = (seen_id == Xue.target.id)
  local name_match = (Xue.target.name and Xue.target.name ~= "" and seen_name:find(Xue.target.name, 1, true) ~= nil)
  if not id_match and not name_match then return end
  local my_name = XYJ.status and XYJ.status.data and XYJ.status.data.name or nil
  if my_name and my_name ~= "" and not seen_name:find(my_name, 1, true) then
    return
  end
  if Xue.state == "WAIT_MANUAL" then
    XYJ.log("OK", string.format("[Xue] 人工寻怪命中目标【%s(%s)】，自动接管开杀！", Xue.target.name, Xue.target.id))
  end
  engage_target()
end))

-- 6b. WAIT_MANUAL 状态下捕获玩家手动击杀逃犯 -> 自动衔接割头、交差并续跑
XYJ.reg_trigger(tempRegexTrigger("^(.+?)(?:「啪」的一声倒在地上，挣扎了几下就死了|倒在地上，挣扎了几下就死了|扑地倒了下去，死了|惨叫一声，死了|死了。)", function()
  if not is_active() or Xue.state ~= "WAIT_MANUAL" or not Xue.target then return end
  local dead_name = matches[2] or ""
  if not Xue.target.name or Xue.target.name == "" or not dead_name:find(Xue.target.name, 1, true) then
    return
  end
  local my_name = XYJ.status and XYJ.status.data and XYJ.status.data.name or nil
  if my_name and my_name ~= "" and dead_name:find("的", 1, true) and not dead_name:find(my_name, 1, true) then
    return
  end
  XYJ.log("OK", string.format("[Xue] 检测到手动击杀目标逃犯【%s】！自动接管割头、回长安交差并续跑", dead_name))
  reset_swap()
  Xue.state = "FIGHT"
  set_timer("manual_pre_cut", 0.6, function()
    if is_active() and Xue.state == "FIGHT" then do_cut_head() end
  end)
end))

-- 6c. 割头换装行囊扫描（匹配 inventory.c 已装备 □ 行与未装备行）
XYJ.reg_trigger(tempRegexTrigger("^ □ (.+)\\(([A-Za-z0-9_ -]+)\\)", function()
  if not is_active() or Xue.state ~= "CUTTING" or not Xue.swap.scanning then return end
  if Xue.swap.main_weapon then return end
  local cn = matches[2] or ""
  local id = (matches[3] or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
  if id ~= "" and is_main_weapon(cn, id) then
    Xue.swap.main_weapon = id
  end
end))

XYJ.reg_trigger(tempRegexTrigger("^   (.+)\\(([A-Za-z0-9_ -]+)\\)", function()
  if not is_active() or Xue.state ~= "CUTTING" or not Xue.swap.scanning then return end
  if Xue.swap.cut_weapon then return end
  local cn = matches[2] or ""
  local id = (matches[3] or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
  if id ~= "" and is_cut_weapon(cn, id) then
    Xue.swap.cut_weapon = id
  end
end))

-- 7. 割头成功 / 背包满落地补拾 / 未装备刀剑自动换装割头
XYJ.reg_trigger(tempRegexTrigger("你身上负重已满，头颅滚落在了地上，请及时拾取！", function()
  if is_active() and (Xue.state == "CUTTING" or Xue.state == "DELIVERING") then
    XYJ.log("WARN", "[Xue] 背包负重已满导致头颅落地，尝试补发 get toulu...")
    XYJ.sender.send("get toulu", true)
  end
end))

XYJ.reg_trigger(tempRegexTrigger("嚓地一下，把.+的头砍了下来。", function()
  if is_active() and Xue.state == "CUTTING" then
    clear_timers()
    local swapped_back = restore_main_weapon()
    set_timer("post_cut_deliver", swapped_back and 1.0 or 0.6, deliver_head)
  end
end))

XYJ.reg_trigger(tempRegexTrigger("(?:你应该找把剑，或是刀什么的。|你应该先有武器。)", function()
  if is_active() and Xue.state == "CUTTING" then
    clear_timers()
    if not Xue.swap.tried then
      start_weapon_swap_cut()
    else
      restore_main_weapon()
      Xue.stats.failed = Xue.stats.failed + 1
      XYJ.log("WARN", "[Xue] 换装后割头仍失败，请确认备用刀/剑可正常 wield 并手动 cut corpse")
      XYJ.runner.release("换装后割头失败")
    end
  end
end))

XYJ.reg_trigger(tempRegexTrigger("(?:那已是腐烂的尸体了。|这里没有这个死人。|那是不是完整的尸体。)", function()
  if is_active() and Xue.state == "CUTTING" then
    clear_timers()
    restore_main_weapon()
    Xue.stats.failed = Xue.stats.failed + 1
    XYJ.log("WARN", "[Xue] 尸体不存在或已腐烂，无法割取头颅")
    XYJ.runner.release("无法割取头颅")
  end
end))

-- 8. 头颅腐烂保护（180 秒超期）
XYJ.reg_trigger(tempRegexTrigger("的头颅开始腐烂了，发出一股难闻的恶臭。", function()
  if is_active() and Xue.state == "DELIVERING" then
    clear_timers()
    Xue.stats.failed = Xue.stats.failed + 1
    XYJ.log("WARN", "[Xue] 头颅在交差前已腐烂失效，中止本单交差")
    XYJ.runner.release("头颅已腐烂")
  end
end))

-- 9. 薛仁贵验收成功 / 拒收反馈
XYJ.reg_trigger(tempRegexTrigger("薛仁贵点点头：不错，应该奖励。", function()
  if not is_active() then return end
  clear_timers()
  Xue.stats.done = Xue.stats.done + 1
  XYJ.log("OK", string.format("[Xue] 第 %d 单逃犯交差成功！官职 +1", Xue.stats.done))
  set_timer("post_reward", 0.8, enter_recover)
end))

XYJ.reg_trigger(tempRegexTrigger("(?:薛仁贵摇了摇头：我可没派你去捉拿什么逃犯。|薛仁贵怒道：你竟敢糊弄我！|薛仁贵大怒：不是你杀的也敢拿来)", function()
  if is_active() and Xue.state == "DELIVERING" then
    clear_timers()
    Xue.stats.failed = Xue.stats.failed + 1
    XYJ.log("WARN", "[Xue] 薛仁贵拒收头颅，请检查背包头颅名称与任务状态")
    XYJ.runner.release("薛仁贵拒收头颅")
  end
end))

return Xue
