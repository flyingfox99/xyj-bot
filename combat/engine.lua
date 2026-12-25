-- ~/xyj-bot/combat/engine.lua
-- 能力驱动 + 自定义连招战斗引擎
local Combat = {
  active           = false,
  standalone       = false,
  target           = nil,
  kill_mode        = true,
  follow_target    = false,
  stop_on_stun     = false,
  cb               = nil,
  timers           = {},
  busy_until       = 0,
  nocast_until     = 0,
  flee_grace_until = 0,
  moved_after_flee = false,
  cd_until         = {},
  last_cmd         = nil,
  last_cmd_at      = 0,
  last_cmd_prev_cd = nil,
  missing_fabao    = {},
  last_emergency_ts = 0,
  custom_moves     = {},
  cfg = {
    tick_sec        = 1.2,
    hp_poll_sec     = 3.5,
    recover_pct     = 0.75,
    danger_pct      = 0.35,
    danger_eff      = 60,
    default_pfm_cd  = 4,
    default_cast_cd = 5,
  },
}

local CN_DIR = {
  ["北"] = "north", ["南"] = "south", ["东"] = "east", ["西"] = "west",
  ["上"] = "up", ["下"] = "down", ["里"] = "enter", ["外"] = "out",
  ["东北"] = "northeast", ["西北"] = "northwest",
  ["东南"] = "southeast", ["西南"] = "southwest",
  ["北上"] = "northup", ["北下"] = "northdown",
  ["南上"] = "southup", ["南下"] = "southdown",
  ["东上"] = "eastup", ["东下"] = "eastdown",
  ["西上"] = "westup", ["西下"] = "westdown",
}

local COMBO_FILE = ((type(getMudletHomeDir) == "function" and getMudletHomeDir() or (_G.XYJ_ROOT or ".")):gsub("\\", "/"):gsub("/+$", "")) .. "/xyj_combat_combo.lua"

local SELF_PREFIXES = {
  "exert ", "cast sanqing", "cast hufa", "cast jingang",
  "cast invocation", "cast lianhua", "cast yinshen", "cast townportal",
  "cast suliao", "cast tudun", "cast escape", "cast shuidun", "cast fenshen",
  "cast qimen",
}

local function now()
  return (type(getEpoch) == "function") and getEpoch() or os.time()
end

local function is_self_cmd(cmd)
  for _, pfx in ipairs(SELF_PREFIXES) do
    if cmd:sub(1, #pfx) == pfx then return true end
  end
  return false
end

local function load_combo()
  local saved = {}
  if type(table.load) == "function" and io.exists and io.exists(COMBO_FILE) then
    pcall(table.load, COMBO_FILE, saved)
  end
  Combat.custom_moves = (type(saved.moves) == "table") and saved.moves or {}
end

local function save_combo()
  if type(table.save) == "function" then
    pcall(table.save, COMBO_FILE, { moves = Combat.custom_moves })
  end
end

function Combat.reset_missing_fabao()
  Combat.missing_fabao = {}
end

function Combat.set_combo(raw)
  local list = {}
  local normalized = raw:gsub("；", ","):gsub("，", ","):gsub(";", ","):gsub("|", ",")
  for item in normalized:gmatch("[^,]+") do
    local cmd = item:gsub("^%s+", ""):gsub("%s+$", ""):lower()
    if cmd ~= "" then table.insert(list, cmd) end
  end
  Combat.custom_moves  = list
  Combat.missing_fabao = {}
  save_combo()
  if #list == 0 then
    XYJ.log("OK", "[Combat] 已切换为全自动选招模式")
  else
    XYJ.log("OK", "[Combat] 已保存自定义连招 (" .. #list .. " 招): " .. table.concat(list, " -> "))
  end
end

function Combat.show_combo()
  if #Combat.custom_moves > 0 then
    XYJ.log("INFO", "[Combat] 当前为【自定义连招】：")
    for i, cmd in ipairs(Combat.custom_moves) do
      XYJ.log("INFO", string.format("  %d. %s", i, cmd))
    end
  else
    XYJ.log("INFO", "[Combat] 当前为【全自动选招】模式（按技能库优先级自动施放）")
  end
  local avail = XYJ.skills and XYJ.skills.available() or {}
  if #avail > 0 then
    local names = {}
    for _, m in ipairs(avail) do table.insert(names, m.cmd) end
    XYJ.log("INFO", "[Combat] 本角色可用招式参考：" .. table.concat(names, " | "))
  end
  XYJ.log("INFO", "[Combat] 用法: #combo set 招式1, 招式2  |  #combo auto 切回自动")
end

load_combo()

local function clear_timers()
  for k, id in pairs(Combat.timers) do
    if id then killTimer(id) end
    Combat.timers[k] = nil
  end
end

local function set_timer(name, sec, fn)
  if Combat.timers[name] then
    killTimer(Combat.timers[name])
    Combat.timers[name] = nil
  end
  Combat.timers[name] = XYJ.reg_timer(tempTimer(sec, function()
    Combat.timers[name] = nil
    fn()
  end))
end

local function finish(ok, reason)
  if not Combat.active then return end
  local cb = Combat.cb
  local was_standalone = Combat.standalone
  local was_follow = Combat.follow_target
  clear_timers()
  Combat.active           = false
  Combat.standalone       = false
  Combat.target           = nil
  Combat.follow_target    = false
  Combat.stop_on_stun     = false
  Combat.cb               = nil
  Combat.last_cmd         = nil
  Combat.last_cmd_at      = 0
  Combat.last_cmd_prev_cd = nil
  Combat.last_emergency_ts = 0
  Combat.flee_grace_until = 0

  local r = tostring(reason or "")
  local target_gone = ok
    or (r == "目标已逃遁离场")
    or (r == "目标已超时逃遁消失")
    or (r == "目标无效或无法攻击")
    or (r == "目标已击杀")
    or (r == "任务已结算")
  if was_follow and not target_gone then
    XYJ.sender.send("follow none")
  end

  XYJ.log(ok and "OK" or "WARN", "[Combat] 战斗辅助结束: " .. tostring(reason or "done"))
  if was_standalone and XYJ.runner and XYJ.runner.is_running("fight") then
    XYJ.runner.release(reason or "战斗结束")
  end
  if cb then pcall(cb, ok, reason) end
end

local function pick_move()
  local t = now()

  -- 1. 优先走玩家自定义连招列表
  if #Combat.custom_moves > 0 then
    local candidates = {}
    for idx, cmd in ipairs(Combat.custom_moves) do
      if not Combat.missing_fabao[cmd] then
        local is_cast = (cmd:sub(1, 5) == "cast ")
        local cd_ok   = (Combat.cd_until[cmd] or 0) <= t
        local cast_ok = (not is_cast) or (Combat.nocast_until <= t)
        if cd_ok and cast_ok then
          table.insert(candidates, {
            cmd  = cmd,
            role = is_self_cmd(cmd) and "buff" or "burst",
            idx  = idx,
          })
        end
      end
    end
    if #candidates == 0 then return nil end
    table.sort(candidates, function(a, b)
      local ta = Combat.cd_until[a.cmd] or 0
      local tb = Combat.cd_until[b.cmd] or 0
      if ta ~= tb then return ta < tb end
      return a.idx < b.idx
    end)
    return candidates[1]
  end

  -- 2. 默认全自动选招逻辑
  local list = XYJ.skills and XYJ.skills.available() or {}
  if #list == 0 then return nil end

  local d = XYJ.status and XYJ.status.data or {}
  local role_prio = { buff = 1, summon = 2, control = 3, burst = 4 }

  local candidates = {}
  for _, m in ipairs(list) do
    if m.role ~= "escape" and not Combat.missing_fabao[m.cmd] then
      local is_cast = (m.cmd:sub(1, 5) == "cast ")
      local cd_ok   = (Combat.cd_until[m.cmd] or 0) <= t
      local cast_ok = (not is_cast) or (Combat.nocast_until <= t)
      local res_ok  = true
      if m.force and (d.force or 0) < m.force then res_ok = false end
      if m.mana  and (d.mana  or 0) < m.mana  then res_ok = false end
      if m.sen   and (d.sen   or 0) < m.sen   then res_ok = false end

      if cd_ok and cast_ok and res_ok then
        table.insert(candidates, m)
      end
    end
  end

  if #candidates == 0 then return nil end
  table.sort(candidates, function(a, b)
    local pa = role_prio[a.role] or 9
    local pb = role_prio[b.role] or 9
    if pa ~= pb then return pa < pb end
    return (Combat.cd_until[a.cmd] or 0) < (Combat.cd_until[b.cmd] or 0)
  end)

  return candidates[1]
end

local function combat_tick()
  if not Combat.active then return end
  local t = now()

  if t >= Combat.busy_until then
    local d = XYJ.status and XYJ.status.data or {}
    local kee_r = (d.eff_kee and d.eff_kee > 0) and (d.kee / d.eff_kee) or 1
    local sen_r = (d.eff_sen and d.eff_sen > 0) and (d.sen / d.eff_sen) or 1

    if kee_r < Combat.cfg.recover_pct and (d.force or 0) >= 50 then
      XYJ.sender.send("exert recover")
      Combat.busy_until = t + 1.2
    elseif sen_r < Combat.cfg.recover_pct and (d.force or 0) >= 50 then
      XYJ.sender.send("exert refresh")
      Combat.busy_until = t + 1.2
    else
      local m = pick_move()
      if m then
        local cmd = m.cmd
        local is_self = (m.role == "buff" or m.role == "summon") or is_self_cmd(cmd)
        if Combat.target and not is_self then
          cmd = cmd .. " on " .. Combat.target
        end
        Combat.last_cmd         = m.cmd
        Combat.last_cmd_at      = t
        Combat.last_cmd_prev_cd = Combat.cd_until[m.cmd]
        local cd = m.cd or (m.cmd:sub(1, 5) == "cast " and Combat.cfg.default_cast_cd or Combat.cfg.default_pfm_cd)
        Combat.cd_until[m.cmd] = t + cd
        XYJ.sender.send(cmd)
      end
    end
  end

  set_timer("tick", Combat.cfg.tick_sec, combat_tick)
end

local function poll_hp()
  if not Combat.active then return end
  XYJ.sender.send("hp")
  set_timer("hp_poll", Combat.cfg.hp_poll_sec, poll_hp)
end

function Combat.engage(target_id, opts, cb)
  opts = opts or {}
  clear_timers()
  Combat.active           = true
  Combat.standalone       = opts.standalone == true
  Combat.target           = (target_id and target_id ~= "") and target_id or nil
  Combat.kill_mode        = (opts.kill_mode ~= false)
  Combat.follow_target    = (opts.follow == true) and (Combat.target ~= nil)
  Combat.stop_on_stun     = (opts.stop_on_stun == true)
  Combat.cb               = cb
  Combat.busy_until       = 0
  Combat.nocast_until     = 0
  Combat.flee_grace_until = 0
  Combat.moved_after_flee = false
  Combat.last_cmd         = nil
  Combat.last_cmd_at      = 0
  Combat.last_cmd_prev_cd = nil
  Combat.last_emergency_ts = 0

  local t_now = now()
  for k, ts in pairs(Combat.cd_until) do
    if ts <= t_now then Combat.cd_until[k] = nil end
  end

  XYJ.log("OK", string.format("[Combat] 启动辅助战斗 (目标: %s, 模式: %s%s)",
    Combat.target or "当前交战对象",
    Combat.kill_mode and "kill" or "fight",
    Combat.follow_target and ", 自动 follow" or ""))

  if Combat.target then
    if Combat.follow_target then
      XYJ.sender.send("follow " .. Combat.target, true)
    end
    if not opts.no_opener then
      XYJ.sender.send((Combat.kill_mode and "kill " or "fight ") .. Combat.target)
    end
  end

  set_timer("tick", 0.6, combat_tick)
  set_timer("hp_poll", Combat.cfg.hp_poll_sec, poll_hp)
end

function Combat.start(target_id)
  -- 若当前正在运行灭妖循环且处于寻怪阶段，直接并入灭妖战斗链路，不抢占关闭 #lijing loop
  if XYJ.mieyao and XYJ.mieyao.manual_engage and XYJ.mieyao.manual_engage(target_id) then
    return
  end
  XYJ.runner.acquire("fight", function(reason)
    if Combat.active then
      Combat.standalone = false
      finish(false, reason or "runner释放")
    end
  end)
  Combat.engage(target_id, { standalone = true, kill_mode = true, follow = true })
end

function Combat.stop(reason)
  finish(false, reason or "手动停止")
end

-- ======================== 精确触发器 ========================

XYJ.events.on("room:exits", function()
  if Combat.active and now() <= Combat.flee_grace_until then
    Combat.moved_after_flee = true
  end
end)

XYJ.reg_trigger(tempRegexTrigger(
  "(?:^\\( 你上一个动作还没有完成，不能(?:施用外功|念咒文|施用内功)。\\)$|^你上一个动作还没有完成，无暇分身祭法宝。$|^你现在正忙着呢)",
function()
  if not Combat.active then return end
  local t = now()
  -- 发招 1.5s 内遇 busy 被拒：回滚刚扣除的 CD，不跳招，1.2s 退避后第一时间补发
  if Combat.last_cmd and (t - (Combat.last_cmd_at or 0)) <= 1.5 then
    Combat.cd_until[Combat.last_cmd] = Combat.last_cmd_prev_cd
    Combat.last_cmd         = nil
    Combat.last_cmd_at      = 0
    Combat.last_cmd_prev_cd = nil
  end
  Combat.busy_until = t + 1.2
end))

XYJ.reg_trigger(tempRegexTrigger("^你没有\\s*.+\\s*这样法宝。$", function()
  if not Combat.active then return end
  local target_cmd = Combat.last_cmd
  if not target_cmd then
    for _, c in ipairs(Combat.custom_moves) do
      if c:sub(1, 3) == "ji " and not Combat.missing_fabao[c] then
        target_cmd = c
        break
      end
    end
  end
  if target_cmd then
    Combat.missing_fabao[target_cmd] = true
    Combat.last_cmd         = nil
    Combat.last_cmd_at      = 0
    Combat.last_cmd_prev_cd = nil
    XYJ.log("WARN", string.format("[Combat] 未携带对应法宝，本会话已自动跳过 %s（补齐后可执行 #sync 或重设 #combo 恢复）", target_cmd))
  end
end))

XYJ.reg_trigger(tempRegexTrigger("^你现在不能用魔法！$", function()
  if Combat.active then Combat.nocast_until = now() + 3.5 end
end))

XYJ.reg_trigger(tempRegexTrigger("绝招用的太多太滥就不灵了。", function()
  if Combat.active and Combat.last_cmd then
    Combat.cd_until[Combat.last_cmd] = now() + 4.0
  end
end))

XYJ.reg_trigger(tempRegexTrigger("(?:只见顶上三道气出，化为三清。|你刚化过三清，心力不足！)", function()
  if Combat.active then Combat.cd_until["cast sanqing"] = now() + 90 end
end))

XYJ.reg_trigger(tempRegexTrigger("呼地往([东西南北上下里外]+)一窜就消失了。", function()
  if not Combat.active or not Combat.target then return end
  local dir_cn = matches[2]
  local dir_en = CN_DIR[dir_cn]
  Combat.flee_grace_until = now() + 3.5
  Combat.moved_after_flee = false
  XYJ.log("INFO", string.format("[Combat] 目标往【%s】逃窜！等待 follow 跟进并重发 kill...", dir_cn))

  set_timer("chase_reengage", 0.6, function()
    if not Combat.active or not Combat.target then return end
    if not Combat.moved_after_flee and dir_en then
      XYJ.log("INFO", "[Combat] 未随 follow 自动跟进，主动追击 -> " .. dir_en)
      XYJ.sender.send(dir_en, true)
      XYJ.sender.send("follow " .. Combat.target)
    end
    XYJ.sender.send("kill " .. Combat.target)
  end)
end))

XYJ.reg_trigger(tempRegexTrigger("神志迷糊，脚下一个不稳，倒在地上昏了过去。", function()
  if not Combat.active then return end
  if Combat.stop_on_stun then
    XYJ.log("OK", "[Combat] 目标已昏迷（stop_on_stun 生效，停止攻击）")
    finish(true, "目标已昏迷")
  else
    XYJ.log("OK", "[Combat] 目标已昏迷！")
    if Combat.kill_mode and Combat.target then
      XYJ.sender.send("kill " .. Combat.target)
    end
  end
end))

XYJ.reg_trigger(tempRegexTrigger(
  "(?:「啪」的一声倒在地上，挣扎着抽动了几下就死了。|惨叫一声，死了。|" ..
  "只好化成股青烟附到了.+的手中。|变回原形，打了几个转，老老实实地走开了。|" ..
  "如蒙大赦，驯服地走开了。|化做一道青光，直冲云霄去了|" ..
  "你得到了.+点武学经验和.+点潜能|你得到了.+道行和.+点潜能！)",
function()
  if Combat.active then
    finish(true, "目标已击杀")
  end
end))

XYJ.reg_trigger(tempRegexTrigger("^(?:这里没有 .+|对方已经是鬼了|.+瞪了你一眼，你连忙收住了招式。)", function()
  if not Combat.active then return end
  if now() <= Combat.flee_grace_until then return end
  finish(false, "目标无效或无法攻击")
end))

XYJ.reg_trigger(tempRegexTrigger(
  "(?:身子一晃，变成一股青烟散去了。|窜了几窜就不见了。|" ..
  "大鹏鸟往下一扑抓住.+，双翅一振，顿时冲上云霄，无影无踪了！|" ..
  "冷笑一声：“这点本事也敢来降妖？饶你一命！”)",
function()
  if Combat.active then
    finish(false, "目标已逃遁离场")
  end
end))

XYJ.reg_trigger(tempRegexTrigger("^这里(?:不能施用外功|不准念咒文)。$", function()
  if Combat.active then finish(false, "当前处于安全区，无法战斗") end
end))

XYJ.reg_trigger(tempRegexTrigger("^你的眼前一黑，接着什么也不知道了", function()
  if Combat.active then
    XYJ.log("WARN", "[Combat] 检测到自身昏迷，立即中止战斗辅助！")
    finish(false, "自身昏迷")
  end
end))

XYJ.reg_trigger(tempRegexTrigger("^看来该找机会逃跑了", function()
  if Combat.active then
    XYJ.log("WARN", "[Combat] 检测到触发逃跑，立即中止战斗辅助！")
    finish(false, "自身危急/已逃跑")
  end
end))

XYJ.events.on("hp:updated", function(d)
  if not Combat.active then return end
  local kee_r = (d.eff_kee > 0) and (d.kee / d.eff_kee) or 1
  local sen_r = (d.eff_sen > 0) and (d.sen / d.eff_sen) or 1
  local danger_kee = (kee_r < Combat.cfg.danger_pct) or (d.kee_eff_pct < 50 and kee_r < 0.90)
  local danger_sen = (sen_r < Combat.cfg.danger_pct) or (d.sen_eff_pct < 50 and sen_r < 0.90)

  if danger_kee or danger_sen or d.kee_eff_pct < Combat.cfg.danger_eff or d.sen_eff_pct < Combat.cfg.danger_eff then
    XYJ.log("WARN", string.format("[Combat] 血/神告急 (气血%.0f%%/上限%d%%，精神%.0f%%/上限%d%%)！请注意接管或逃跑",
      kee_r * 100, d.kee_eff_pct, sen_r * 100, d.sen_eff_pct))
  end

  local t = now()
  if (t - (Combat.last_emergency_ts or 0)) >= 2.5 and (d.force or 0) >= 50 then
    if danger_kee then
      Combat.last_emergency_ts = t
      Combat.busy_until = math.max(Combat.busy_until, t + 1.2)
      XYJ.log("INFO", "[Combat] 战中保命：瞬发 exert recover")
      XYJ.sender.send("exert recover", true)
    elseif danger_sen then
      Combat.last_emergency_ts = t
      Combat.busy_until = math.max(Combat.busy_until, t + 1.2)
      XYJ.log("INFO", "[Combat] 战中保命：瞬发 exert refresh")
      XYJ.sender.send("exert refresh", true)
    end
  end
end)

XYJ.events.on("bot:stop", function()
  if Combat.active then Combat.stop("全局急停") end
end)

return Combat