-- ~/xyj-bot/core/sender.lua
local Sender = {
  queue = {},
  interval = 0.18,
  paused_until = 0,
  last_send_at = os.time(),
  idle_limit = 360, -- 6分钟保活，远离15分钟踢出线
  running = false,
}

local function now()
  return os.time()
end

function Sender.send(cmd, priority)
  if not cmd or cmd == "" then return end
  if priority then
    table.insert(Sender.queue, 1, cmd)
  else
    table.insert(Sender.queue, cmd)
  end
  Sender.tick()
end

function Sender.send_batch(cmds)
  for _, c in ipairs(cmds) do
    table.insert(Sender.queue, c)
  end
  Sender.tick()
end

function Sender.clear()
  Sender.queue = {}
end

function Sender.tick()
  if Sender.running then return end
  if #Sender.queue == 0 then return end

  local wait = Sender.paused_until - now()
  if wait > 0 then
    Sender.running = true
    XYJ.reg_timer(tempTimer(wait + 0.2, function()
      Sender.running = false
      Sender.tick()
    end))
    return
  end

  local cmd = table.remove(Sender.queue, 1)
  send(cmd, false)
  Sender.last_send_at = now()
  Sender.running = true

  XYJ.reg_timer(tempTimer(Sender.interval, function()
    Sender.running = false
    Sender.tick()
  end))
end

-- 防刷屏熔断触发器：收到警告强制静默 6 秒
XYJ.reg_trigger(tempRegexTrigger("^你一次输入太多命令了。$", function()
  Sender.paused_until = now() + 6
  XYJ.log("WARN", "触发服务器防刷屏限制，指令队列强制静默 6 秒")
end))

-- 防发呆心跳定时器（每 60 秒巡检一次）
XYJ.reg_timer(tempTimer(60, function()
  if now() - Sender.last_send_at >= Sender.idle_limit then
    Sender.send("hp")
  end
end, true))

return Sender
