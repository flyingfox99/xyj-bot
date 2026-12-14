-- ~/xyj-bot/init.lua
local ROOT = os.getenv("HOME") .. "/xyj-bot"

-- 若已有旧实例，先回收全部句柄
if XYJ and XYJ.cleanup then
  pcall(XYJ.cleanup)
end

XYJ = {
  root = ROOT,
  version = "0.1.0",
  handles = { triggers = {}, timers = {}, aliases = {} },
  state = {},
  modules = {},
}

function XYJ.log(level, msg)
  local colors = { INFO = "cyan", WARN = "yellow", ERROR = "red", OK = "green" }
  local c = colors[level] or "white"
  local line = string.format("<dim_grey>[XYJ]<reset> <%s>[%s]<reset> %s\n", c, level, tostring(msg))
  tempTimer(0, function()
    cecho(line)
  end)
end

function XYJ.reg_trigger(id)
  if id then table.insert(XYJ.handles.triggers, id) end
  return id
end

function XYJ.reg_timer(id)
  if id then table.insert(XYJ.handles.timers, id) end
  return id
end

function XYJ.reg_alias(id)
  if id then table.insert(XYJ.handles.aliases, id) end
  return id
end

function XYJ.cleanup()
  for _, id in ipairs(XYJ.handles.triggers) do killTrigger(id) end
  for _, id in ipairs(XYJ.handles.timers) do killTimer(id) end
  for _, id in ipairs(XYJ.handles.aliases) do killAlias(id) end
  XYJ.handles = { triggers = {}, timers = {}, aliases = {} }
  if XYJ.events and XYJ.events.clear then XYJ.events.clear() end
end

function XYJ.load(rel_path)
  local full = XYJ.root .. "/" .. rel_path
  local ok, res = pcall(dofile, full)
  if not ok then
    XYJ.log("ERROR", "加载失败 " .. rel_path .. ": " .. tostring(res))
    return nil
  end
  return res
end

function XYJ.reload()
  XYJ.log("INFO", "正在热重载脚本...")
  dofile(ROOT .. "/init.lua")
end

-- 加载核心基座
XYJ.events = XYJ.load("core/events.lua")
XYJ.FSM    = XYJ.load("core/fsm.lua")

-- 加载核心基座与 Phase 1 模块
XYJ.events   = XYJ.load("core/events.lua")
XYJ.FSM      = XYJ.load("core/fsm.lua")
XYJ.sender   = XYJ.load("core/sender.lua")
XYJ.status   = XYJ.load("core/status.lua")
XYJ.skills   = XYJ.load("core/skills.lua")
XYJ.recovery = XYJ.load("core/recovery.lua")

-- 注册控制别名
XYJ.reg_alias(tempAlias("^#reload$", function() XYJ.reload() end))
XYJ.reg_alias(tempAlias("^#sync$", function()
  XYJ.log("INFO", "正在同步角色档案 (score / skills / enable / hp)...")
  XYJ.sender.send_batch({ "score", "skills", "enable", "hp" })
end))
XYJ.reg_alias(tempAlias("^#stat$", function() XYJ.status.summary() end))
XYJ.reg_alias(tempAlias("^#moves$", function() XYJ.skills.dump_available() end))
XYJ.reg_alias(tempAlias("^#rec$", function() XYJ.recovery.start() end))
XYJ.reg_alias(tempAlias("^#rec stop$", function() XYJ.recovery.stop() end))

XYJ.log("OK", "XYJ Bot v0.2.0 (Phase 1) 加载完成 | 指令: #reload #sync #stat #moves #rec")