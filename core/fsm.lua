-- ~/xyj-bot/core/fsm.lua
local FSM = {}
FSM.__index = FSM

function FSM.new(name, states, opts)
  local self = setmetatable({}, FSM)
  self.name = name
  self.states = states or {}
  self.current = nil
  self.timer_id = nil
  self.fail_count = 0
  self.max_fail = (opts and opts.max_fail) or 3
  return self
end

function FSM:clear_timer()
  if self.timer_id then
    killTimer(self.timer_id)
    self.timer_id = nil
  end
end

function FSM:transition(next_state, ctx)
  local target = self.states[next_state]
  if not target then
    XYJ.log("ERROR", string.format("[%s] 未知状态: %s", self.name, tostring(next_state)))
    return
  end

  if self.current and self.states[self.current] and self.states[self.current].on_exit then
    pcall(self.states[self.current].on_exit, self, ctx)
  end

  self:clear_timer()
  self.current = next_state
  XYJ.log("INFO", string.format("[%s] -> %s", self.name, next_state))

  if target.timeout and target.timeout > 0 then
    self.timer_id = tempTimer(target.timeout, function()
      self.timer_id = nil
      self:handle_timeout(ctx)
    end)
  end

  if target.on_enter then
    local ok, err = pcall(target.on_enter, self, ctx)
    if not ok then
      XYJ.log("ERROR", string.format("[%s:%s] on_enter 异常: %s", self.name, next_state, tostring(err)))
      self:record_fail("on_enter_error")
    end
  end
end

function FSM:handle_timeout(ctx)
  local st = self.states[self.current]
  XYJ.log("WARN", string.format("[%s:%s] 状态超时", self.name, tostring(self.current)))
  if st and st.on_timeout then
    pcall(st.on_timeout, self, ctx)
  else
    self:record_fail("timeout")
  end
end

function FSM:record_fail(reason)
  self.fail_count = self.fail_count + 1
  XYJ.log("WARN", string.format("[%s] 异常计数 %d/%d (%s)", self.name, self.fail_count, self.max_fail, tostring(reason)))
  if self.fail_count >= self.max_fail then
    self:stop("触发熔断: " .. tostring(reason))
  end
end

function FSM:reset_fail()
  self.fail_count = 0
end

function FSM:stop(reason)
  self:clear_timer()
  if self.current and self.states[self.current] and self.states[self.current].on_exit then
    pcall(self.states[self.current].on_exit, self)
  end
  self.current = nil
  XYJ.log("WARN", string.format("[%s] 已停止 (%s)", self.name, tostring(reason or "manual")))
end

return FSM
