-- ~/xyj-bot/core/events.lua
local Events = { listeners = {} }

function Events.on(event, fn)
  if not Events.listeners[event] then
    Events.listeners[event] = {}
  end
  table.insert(Events.listeners[event], fn)
end

function Events.emit(event, ...)
  local list = Events.listeners[event]
  if not list then return end
  for _, fn in ipairs(list) do
    local ok, err = pcall(fn, ...)
    if not ok then
      XYJ.log("ERROR", "Event [" .. event .. "] 异常: " .. tostring(err))
    end
  end
end

function Events.clear()
  Events.listeners = {}
end

return Events
