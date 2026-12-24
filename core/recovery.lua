-- ~/xyj-bot/core/recovery.lua
-- 自动疗伤 / 回血 / 回神 / 打坐 / 冥思状态机（对标 cmds/std/meditate.c & exercise.c）
-- 迟滞阈值：内力/法力低于 100% 触发，一口气充至 150% 达标；内置无增长防死循环兜底
local Recovery = {
  active          = false,
  on_done         = nil,
  hp_timer        = nil,
  watchdog_timer  = nil,
  watchdog_hits   = 0,
  charging_force  = false,
  charging_mana   = false,
  force_capped    = false,
  mana_capped     = false,
  heal_kee_capped = false,
  heal_sen_capped = false,
  last_action     = nil,
  last_val        = nil,
  stall_count     = 0,
  cfg = {
    eff_heal_pct    = 95,   -- 气血/精神上限低于95%则疗伤
    kee_pct         = 0.85, -- 当前气血低于上限85%则 recover
    sen_pct         = 0.85, -- 当前精神低于上限85%则 refresh
    force_start_pct = 1.00, -- 内力低于100%触发打坐
    force_stop_pct  = 1.50, -- 一旦触发，打坐充至>=150%达标
    mana_start_pct  = 1.00, -- 法力低于100%触发冥思
    mana_stop_pct   = 1.50, -- 一旦触发，冥思充至>=150%达标
    safe_margin_pct = 0.50, -- 打坐/冥思前及消耗后确保气血/精神 > 最大值50%
    dazuo_step      = 100,
    mingsi_step     = 100,
    watchdog_sec    = 16,   -- 打坐/冥思超时看门狗（秒）
  },
}

local function clear_timers()
  if Recovery.hp_timer then
    pcall(killTimer, Recovery.hp_timer)
    Recovery.hp_timer = nil
  end
  if Recovery.watchdog_timer then
    pcall(killTimer, Recovery.watchdog_timer)
    Recovery.watchdog_timer = nil
  end
end

local function reset_state()
  Recovery.watchdog_hits  = 0
  Recovery.charging_force = false
  Recovery.charging_mana  = false
  Recovery.force_capped    = false
  Recovery.mana_capped     = false
  Recovery.heal_kee_capped = false
  Recovery.heal_sen_capped = false
  Recovery.last_action     = nil
  Recovery.last_val       = nil
  Recovery.stall_count    = 0
end

local function schedule_hp(delay)
  if Recovery.hp_timer then
    pcall(killTimer, Recovery.hp_timer)
    Recovery.hp_timer = nil
  end
  Recovery.hp_timer = XYJ.reg_timer(tempTimer(delay or 1.0, function()
    Recovery.hp_timer = nil
    if Recovery.active then XYJ.sender.send("hp") end
  end))
end

local function arm_watchdog()
  if Recovery.watchdog_timer then
    pcall(killTimer, Recovery.watchdog_timer)
    Recovery.watchdog_timer = nil
  end
  Recovery.watchdog_timer = XYJ.reg_timer(tempTimer(Recovery.cfg.watchdog_sec, function()
    Recovery.watchdog_timer = nil
    if not Recovery.active then return end
    Recovery.watchdog_hits = Recovery.watchdog_hits + 1
    if Recovery.watchdog_hits >= 4 then
      XYJ.log("WARN", "[Recovery] 连续看门狗超时，强制结束恢复并交还控制权")
      local cb = Recovery.on_done
      Recovery.active = false
      Recovery.on_done = nil
      clear_timers()
      reset_state()
      if cb then pcall(cb) end
      return
    end
    XYJ.log("WARN", string.format("[Recovery] 恢复等待超时 (%ds)，自动补发 hp 重新推进 (%d/3)",
      Recovery.cfg.watchdog_sec, Recovery.watchdog_hits))
    XYJ.sender.send("hp")
    arm_watchdog()
  end))
end

local function finish_recovery(msg)
  clear_timers()
  Recovery.active = false
  reset_state()
  XYJ.log("OK", msg or "[Recovery] 状态已满")
  local cb = Recovery.on_done
  Recovery.on_done = nil
  if cb then pcall(cb) end
end

function Recovery.needs_recovery()
  local d = XYJ.status.data
  if d.eff_kee <= 0 then return false end
  if not Recovery.heal_kee_capped and d.kee_eff_pct < Recovery.cfg.eff_heal_pct then return true, "heal_kee" end
  if not Recovery.heal_sen_capped and d.sen_eff_pct < Recovery.cfg.eff_heal_pct then return true, "heal_sen" end
  if d.kee < d.eff_kee * Recovery.cfg.kee_pct then return true, "recover" end
  if d.sen < d.eff_sen * Recovery.cfg.sen_pct then return true, "refresh" end

  if not Recovery.force_capped and d.max_force > 0 then
    local f_thr = Recovery.charging_force and Recovery.cfg.force_stop_pct or Recovery.cfg.force_start_pct
    if d.force < d.max_force * f_thr then
      return true, "exercise"
    end
  end

  if not Recovery.mana_capped and d.max_mana > 0 then
    local m_thr = Recovery.charging_mana and Recovery.cfg.mana_stop_pct or Recovery.cfg.mana_start_pct
    if d.mana < d.max_mana * m_thr then
      return true, "meditate"
    end
  end

  return false, "full"
end

function Recovery.start(cb)
  clear_timers()
  reset_state()
  Recovery.active = true
  Recovery.on_done = cb
  XYJ.log("INFO", "[Recovery] 开始状态检查与恢复")
  arm_watchdog()
  XYJ.sender.send("hp")
end

function Recovery.stop()
  clear_timers()
  reset_state()
  Recovery.active = false
  Recovery.on_done = nil
  XYJ.log("INFO", "[Recovery] 已停止")
end

local function check_stall(d)
  if Recovery.last_action == "exercise" then
    if (d.force or 0) <= (Recovery.last_val or 0) then
      Recovery.stall_count = Recovery.stall_count + 1
      if Recovery.stall_count >= 2 then
        Recovery.force_capped = true
        Recovery.charging_force = false
        Recovery.stall_count = 0
        XYJ.log("WARN", string.format("[Recovery] 内力连续 2 次打坐无增长 (%d/%d)，判定已达上限，跳过内力恢复",
          d.force or 0, d.max_force or 0))
      end
    else
      Recovery.stall_count = 0
    end
  elseif Recovery.last_action == "meditate" then
    if (d.mana or 0) <= (Recovery.last_val or 0) then
      Recovery.stall_count = Recovery.stall_count + 1
      if Recovery.stall_count >= 2 then
        Recovery.mana_capped = true
        Recovery.charging_mana = false
        Recovery.stall_count = 0
        XYJ.log("WARN", string.format("[Recovery] 法力连续 2 次冥思无增长 (%d/%d)，判定已达上限，跳过法力恢复",
          d.mana or 0, d.max_mana or 0))
      end
    else
      Recovery.stall_count = 0
    end
  elseif Recovery.last_action == "heal_kee" then
    if (d.eff_kee or 0) <= (Recovery.last_val or 0) then
      Recovery.stall_count = Recovery.stall_count + 1
      if Recovery.stall_count >= 2 then
        Recovery.heal_kee_capped = true
        Recovery.stall_count = 0
        XYJ.log("WARN", string.format("[Recovery] 气血上限连续 2 次 exert heal 无增长 (%d/%d%%)，放弃继续疗伤并推进后续恢复",
          d.eff_kee or 0, d.kee_eff_pct or 0))
      end
    else
      Recovery.stall_count = 0
    end
  elseif Recovery.last_action == "heal_sen" then
    if (d.eff_sen or 0) <= (Recovery.last_val or 0) then
      Recovery.stall_count = Recovery.stall_count + 1
      if Recovery.stall_count >= 2 then
        Recovery.heal_sen_capped = true
        Recovery.stall_count = 0
        XYJ.log("WARN", string.format("[Recovery] 精神上限连续 2 次 exert heal 无增长 (%d/%d%%)，放弃继续疗伤并推进后续恢复",
          d.eff_sen or 0, d.sen_eff_pct or 0))
      end
    else
      Recovery.stall_count = 0
    end
  end
  Recovery.last_action = nil
  Recovery.last_val = nil
end

local function step(d)
  if not Recovery.active then return end
  Recovery.watchdog_hits = 0
  check_stall(d)

  local need, reason = Recovery.needs_recovery()
  if not need then
    finish_recovery("[Recovery] 状态已满")
    return
  end

  arm_watchdog()

  if reason == "heal_kee" or reason == "heal_sen" then
    if d.force >= 50 then
      Recovery.last_action = reason
      Recovery.last_val    = (reason == "heal_kee") and (d.eff_kee or 0) or (d.eff_sen or 0)
      XYJ.sender.send("exert heal")
      schedule_hp(2.5)
    else
      Recovery.last_action = "exercise"
      Recovery.last_val    = d.force or 0
      XYJ.sender.send("exercise " .. math.min(Recovery.cfg.dazuo_step, math.max(20, math.floor(d.kee * 0.4))))
    end
  elseif reason == "recover" then
    if d.force >= 30 then
      XYJ.sender.send("exert recover")
      schedule_hp(1.2)
    else
      Recovery.last_action = "exercise"
      Recovery.last_val    = d.force or 0
      XYJ.sender.send("exercise 30")
    end
  elseif reason == "refresh" then
    if d.force >= 30 then
      XYJ.sender.send("exert refresh")
      schedule_hp(1.2)
    else
      Recovery.last_action = "exercise"
      Recovery.last_val    = d.force or 0
      XYJ.sender.send("exercise 30")
    end
  elseif reason == "exercise" then
    Recovery.charging_force = true
    -- 打坐前确保当前气血 > 最大气血的 50%，并保留 >50% 安全余量
    local min_safe_kee = math.floor((d.max_kee or d.eff_kee or 0) * Recovery.cfg.safe_margin_pct)
    local spare_kee = (d.kee or 0) - min_safe_kee
    if spare_kee < 15 then
      if (d.force or 0) >= 30 then
        XYJ.sender.send("exert recover")
        schedule_hp(1.2)
      else
        Recovery.last_action = "exercise"
        Recovery.last_val    = d.force or 0
        XYJ.sender.send("exercise 20")
      end
    else
      local amt = math.min(Recovery.cfg.dazuo_step, math.max(10, spare_kee - 5))
      Recovery.last_action = "exercise"
      Recovery.last_val    = d.force or 0
      XYJ.sender.send("exercise " .. amt)
    end
  elseif reason == "meditate" then
    Recovery.charging_mana = true
    -- 冥思前确保当前精神 > 最大精神的 50%，并保留 >50% 安全余量
    local min_safe_sen = math.floor((d.max_sen or d.eff_sen or 0) * Recovery.cfg.safe_margin_pct)
    local spare_sen = (d.sen or 0) - min_safe_sen
    if spare_sen < 15 then
      if (d.force or 0) >= 30 then
        XYJ.sender.send("exert refresh")
        schedule_hp(1.2)
      else
        Recovery.last_action = "exercise"
        Recovery.last_val    = d.force or 0
        XYJ.sender.send("exercise 20")
      end
    else
      local amt = math.min(Recovery.cfg.mingsi_step, math.max(10, spare_sen - 5))
      Recovery.last_action = "meditate"
      Recovery.last_val    = d.mana or 0
      XYJ.sender.send("meditate " .. amt)
    end
  end
end

XYJ.events.on("hp:updated", step)

-- 1. 捕获 meditate.c & exercise.c 全部精确完成/低收益/状态不足文案，自动刷 hp 推进下一拍
XYJ.reg_trigger(tempRegexTrigger(
  "你冥想完毕，睁开眼睛定了定神，站了起来。|但是当你睁开眼睛，只觉得脑中一片空白。|" ..
  "你行功完毕，吸一口气，缓缓站了起来。|但是当你行功完毕，只觉得全身发麻。|" ..
  "你运功完毕|你将内息走了个小周天|你从入定中醒来|" ..
  "你现在精神太差了，进行冥思将会迷失|你现在身体状况太差了，无法集中精神|" ..
  "你现在的气太少了，无法产生内息运行全身经脉|你现在精气不足|" ..
  "你最少要花 10 点「[神气]」才能(?:冥思|练功)",
  function()
    if Recovery.active then
      schedule_hp(0.8)
    end
  end
))

-- 2. 打坐/冥思遇 busy，延迟 1.5s 重新刷 hp 推进
XYJ.reg_trigger(tempRegexTrigger("^你现在正忙着呢。", function()
  if Recovery.active then
    schedule_hp(1.5)
  end
end))

-- 3. 安全区禁练 / 未激发内功 / 战斗打断：优雅结束恢复并回调，防止死循环
XYJ.reg_trigger(tempRegexTrigger(
  "^安全区内禁止练功。|^你必须先用 enable 选择你要用的内功心法。",
  function()
    if Recovery.active then
      finish_recovery("[Recovery] 当前环境不支持打坐/冥思，已跳过并继续后续流程")
    end
  end
))

XYJ.reg_trigger(tempRegexTrigger(
  "^战斗中冥思──找死吗？|^战斗中不能练内功，会走火入魔。",
  function()
    if Recovery.active then
      XYJ.log("WARN", "[Recovery] 检测到战斗状态，已中止恢复")
      Recovery.stop()
    end
  end
))

return Recovery
