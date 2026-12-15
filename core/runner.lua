-- ~/xyj-bot/core/runner.lua
local Runner = {
  active = nil, -- { name = "baihua", stop_fn = function(reason), started_at = os.time() }
}

function Runner.acquire(name, stop_fn)
  if Runner.active then
    if Runner.active.name == name then
      XYJ.log("WARN", string.format("[Runner] 模块 [%s] 已在运行中，先重启该模块", name))
    else
      XYJ.log("WARN", string.format("[Runner] 互斥切换：自动关闭运行中的 [%s]，启动 [%s]", Runner.active.name, name))
    end
    Runner.release("切换至模块 " .. name)
  end

  -- 清理残留的恢复状态与发包队列
  if XYJ.recovery and XYJ.recovery.active then XYJ.recovery.stop() end
  if XYJ.sender then XYJ.sender.clear() end

  Runner.active = {
    name       = name,
    stop_fn    = stop_fn,
    started_at = os.time(),
  }
  XYJ.log("OK", string.format("[Runner] 已锁定执行权 -> [%s]", name))
  return true
end

function Runner.release(reason)
  if not Runner.active then return end
  local cur = Runner.active
  Runner.active = nil
  if cur.stop_fn then
    pcall(cur.stop_fn, reason or "released")
  end
  XYJ.log("INFO", string.format("[Runner] 模块 [%s] 已关闭 (%s)", cur.name, tostring(reason or "done")))
end

function Runner.is_running(name)
  if not Runner.active then return false end
  if not name then return true end
  return Runner.active.name == name
end

function Runner.status()
  if not Runner.active then
    XYJ.log("INFO", "[Runner] 当前无运行中的任务模块（空闲）")
  else
    local dur = os.time() - Runner.active.started_at
    XYJ.log("INFO", string.format("[Runner] 当前独占模块: [%s]（已运行 %d 秒）", Runner.active.name, dur))
  end
end

-- 响应全局急停 #stop
XYJ.events.on("bot:stop", function(reason)
  Runner.release(reason or "全局急停")
end)

return Runner
