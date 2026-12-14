-- ~/xyj-bot/core/recovery.lua
local Recovery = {
  active = false,
  on_done = nil,
  cfg = {
    eff_heal_pct = 95,   -- 气血/精神上限低于95%则疗伤
    kee_pct      = 0.85, -- 当前气血低于上限85%则 recover
    sen_pct      = 0.85, -- 当前精神低于上限85%则 refresh
    force_pct    = 0.85, -- 内力低于85%则打坐
    mana_pct     = 0.85, -- 法力低于85%则冥思
    dazuo_step   = 100,
    mingsi_step  = 100,
  }
}

function Recovery.needs_recovery()
  local d = XYJ.status.data
  if d.eff_kee <= 0 then return false end
  if d.kee_eff_pct < Recovery.cfg.eff_heal_pct then return true, "heal_kee" end
  if d.sen_eff_pct < Recovery.cfg.eff_heal_pct then return true, "heal_sen" end
  if d.kee < d.eff_kee * Recovery.cfg.kee_pct then return true, "recover" end
  if d.sen < d.eff_sen * Recovery.cfg.sen_pct then return true, "refresh" end
  if d.max_force > 0 and d.force < d.max_force * Recovery.cfg.force_pct then return true, "exercise" end
  if d.max_mana  > 0 and d.mana  < d.max_mana  * Recovery.cfg.mana_pct  then return true, "meditate" end
  return false, "full"
end

function Recovery.start(cb)
  Recovery.active = true
  Recovery.on_done = cb
  XYJ.log("INFO", "[Recovery] 开始状态检查与恢复")
  XYJ.sender.send("hp")
end

function Recovery.stop()
  Recovery.active = false
  Recovery.on_done = nil
  XYJ.log("INFO", "[Recovery] 已停止")
end

local function step(d)
  if not Recovery.active then return end
  local need, reason = Recovery.needs_recovery()
  if not need then
    Recovery.active = false
    XYJ.log("OK", "[Recovery] 状态已满")
    local cb = Recovery.on_done
    Recovery.on_done = nil
    if cb then pcall(cb) end
    return
  end

  if reason == "heal_kee" or reason == "heal_sen" then
    if d.force >= 50 then
      XYJ.sender.send("exert heal")
      XYJ.reg_timer(tempTimer(2.5, function() if Recovery.active then XYJ.sender.send("hp") end end))
    else
      XYJ.sender.send("exercise " .. math.min(Recovery.cfg.dazuo_step, math.max(20, math.floor(d.kee * 0.4))))
    end
  elseif reason == "recover" then
    if d.force >= 30 then
      XYJ.sender.send("exert recover")
      XYJ.reg_timer(tempTimer(1.2, function() if Recovery.active then XYJ.sender.send("hp") end end))
    else
      XYJ.sender.send("exercise 30")
    end
  elseif reason == "refresh" then
    if d.force >= 30 then
      XYJ.sender.send("exert refresh")
      XYJ.reg_timer(tempTimer(1.2, function() if Recovery.active then XYJ.sender.send("hp") end end))
    else
      XYJ.sender.send("exercise 30")
    end
  elseif reason == "exercise" then
    local amt = math.min(Recovery.cfg.dazuo_step, math.max(20, math.floor(d.kee * 0.5)))
    XYJ.sender.send("exercise " .. amt)
  elseif reason == "meditate" then
    local amt = math.min(Recovery.cfg.mingsi_step, math.max(20, math.floor(d.sen * 0.5)))
    XYJ.sender.send("meditate " .. amt)
  end
end

XYJ.events.on("hp:updated", step)

-- 捕获打坐/冥思完成提示，自动再刷一次 hp 进入下一拍
XYJ.reg_trigger(tempRegexTrigger("你运功完毕|你将内息走了个小周天|你行功完毕|你从入定中醒来|你睁开眼睛|你现在精气不足|你现在的气太少了", function()
  if Recovery.active then
    XYJ.reg_timer(tempTimer(1.0, function()
      if Recovery.active then XYJ.sender.send("hp") end
    end))
  end
end))

return Recovery
