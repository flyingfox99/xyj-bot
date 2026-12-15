-- ~/xyj-bot/combat/engine.lua
local Combat = {
  active           = false,
  standalone       = false,
  target           = nil,
  kill_mode        = true,
  follow_target    = false,
  cb               = nil,
  timers           = {},
  busy_until       = 0,
  nocast_until     = 0,
  flee_grace_until = 0,
  moved_after_flee = false,
  cd_until         = {},
  last_cmd         = nil,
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

local function now()
  return (type(getEpoch) == "function") and getEpoch() or os.time()
end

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
  Combat.cb               = nil
  Combat.last_cmd         = nil
  Combat.flee_grace_until = 0

  if was_follow then
    XYJ.sender.send("follow none")
  end

  XYJ.log(ok and "OK" or "WARN", "[Combat] 战斗辅助结束: " .. tostring(reason or "done"))
  if was_standalone and XYJ.runner and XYJ.runner.is_running("fight") then
    XYJ.runner.release(reason or "战斗结束")
  end
  if cb then pcall(cb, ok, reason) end
end

local function pick_move()
  local list = XYJ.skills and XYJ.skills.available() or {}
  if #list == 0 then return nil end

  local d = XYJ.status and XYJ.status.data or {}
  local t = now()
  local role_prio = { buff = 1, summon = 2, control = 3, burst = 4 }

  local candidates = {}
  for _, m in ipairs(list) do
    if m.role ~= "escape" then
      local is_cast = m.cmd:sub(1, 5) == "cast "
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
        local is_self = (m.role == "buff" or m.role == "summon")
        if Combat.target and not is_self then
          cmd = cmd .. " on " .. Combat.target
        end
        Combat.last_cmd = m.cmd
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

-- 内嵌调用接口（供任务模块复用）
function Combat.engage(target_id, opts, cb)
  opts = opts or {}
  clear_timers()
  Combat.active           = true
  Combat.standalone       = opts.standalone == true
  Combat.target           = (target_id and target_id ~= "") and target_id or nil
  Combat.kill_mode        = (opts.kill_mode ~= false)
  Combat.follow_target    = (opts.follow == true) and (Combat.target ~= nil)
  Combat.cb               = cb
  Combat.busy_until       = 0
  Combat.nocast_until     = 0
  Combat.flee_grace_until = 0
  Combat.moved_after_flee = false
  Combat.cd_until         = {}
  Combat.last_cmd         = nil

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

-- 0. 监听移动完成，判断 follow 是否已带人跟入新房间
XYJ.events.on("room:exits", function()
  if Combat.active and now() <= Combat.flee_grace_until then
    Combat.moved_after_flee = true
  end
end)

-- 1. 忙碌中：延后 1.5s 再出招
XYJ.reg_trigger(tempRegexTrigger("^\\( 你上一个动作还没有完成，不能(?:施用外功|念咒文|施用内功)。\\)$", function()
  if Combat.active then Combat.busy_until = now() + 1.5 end
end))

-- 2. 法术公共冷却 (no_cast)
XYJ.reg_trigger(tempRegexTrigger("^你现在不能用魔法！$", function()
  if Combat.active then Combat.nocast_until = now() + 3.5 end
end))

-- 3. 招式独立 CD & 一气化三清长冷却
XYJ.reg_trigger(tempRegexTrigger("绝招用的太多太滥就不灵了。", function()
  if Combat.active and Combat.last_cmd then
    Combat.cd_until[Combat.last_cmd] = now() + 4.0
  end
end))

XYJ.reg_trigger(tempRegexTrigger("(?:只见顶上三道气出，化为三清。|你刚化过三清，心力不足！)", function()
  if Combat.active then Combat.cd_until["cast sanqing"] = now() + 90 end
end))

-- 4. 怪逃跑追击：开启 3.5s 保护期，跟进后重发 kill 并保持大招循环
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

-- 5. 目标昏迷（补刀确保击杀）
XYJ.reg_trigger(tempRegexTrigger("神志迷糊，脚下一个不稳，倒在地上昏了过去。", function()
  if Combat.active then
    XYJ.log("OK", "[Combat] 目标已昏迷！")
    if Combat.kill_mode and Combat.target then
      XYJ.sender.send("kill " .. Combat.target)
    end
  end
end))

-- 6. 目标死亡 / 李靖全部 4 条降服文案 / 袁天罡死亡 / 奖励锚点
XYJ.reg_trigger(tempRegexTrigger(
  "(?:「啪」的一声倒在地上，挣扎着抽动了几下就死了。|惨叫一声，死了。|" ..
  "只好化成股青烟附到了.+的手中。|变回原形，打了几个转，老老实实地走开了。|" ..
  "如蒙大赦，驯服地走开了。|化做一道青光，直冲云霄去了|" ..
  "你得到了.+点武学经验和.+点潜能)",
function()
  if Combat.active then
    finish(true, "目标已击杀")
  end
end))

-- 7. 目标不存在 / 逃遁消失（追击保护期内忽略在途指令报错）
XYJ.reg_trigger(tempRegexTrigger("^(?:这里没有 .+|对方已经是鬼了|.+瞪了你一眼，你连忙收住了招式。)", function()
  if not Combat.active then return end
  if now() <= Combat.flee_grace_until then return end
  finish(false, "目标无效或无法攻击")
end))

XYJ.reg_trigger(tempRegexTrigger("(?:身子一晃，变成一股青烟散去了。|窜了几窜就不见了。)", function()
  if Combat.active then
    finish(false, "目标已超时逃遁消失")
  end
end))

-- 8. 安全区拦截
XYJ.reg_trigger(tempRegexTrigger("^这里(?:不能施用外功|不准念咒文)。$", function()
  if Combat.active then finish(false, "当前处于安全区，无法战斗") end
end))

-- 9. 玩家自身昏迷 / 触发逃跑
XYJ.reg_trigger(tempRegexTrigger("^(?:你的眼前一黑，接着什么也不知道了|看来该找机会逃跑了)", function()
  if Combat.active then
    XYJ.log("WARN", "[Combat] 检测到自身昏迷或触发逃跑，立即中止战斗辅助！")
    finish(false, "自身危急/已逃跑")
  end
end))

-- 10. 战中危险血线监控
XYJ.events.on("hp:updated", function(d)
  if not Combat.active then return end
  local kee_r = (d.eff_kee > 0) and (d.kee / d.eff_kee) or 1
  local sen_r = (d.eff_sen > 0) and (d.sen / d.eff_sen) or 1
  if d.kee_eff_pct < Combat.cfg.danger_eff or d.sen_eff_pct < Combat.cfg.danger_eff
     or kee_r < Combat.cfg.danger_pct or sen_r < Combat.cfg.danger_pct then
    XYJ.log("WARN", string.format("[Combat] 血/神告急 (气血%.0f%%/上限%d%%，精神%.0f%%/上限%d%%)！请注意接管或逃跑",
      kee_r * 100, d.kee_eff_pct, sen_r * 100, d.sen_eff_pct))
  end
end)

XYJ.events.on("bot:stop", function()
  if Combat.active then Combat.stop("全局急停") end
end)

return Combat