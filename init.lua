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

-- 加载核心基座与 Phase 1 模块
XYJ.events   = XYJ.load("core/events.lua")
XYJ.FSM      = XYJ.load("core/fsm.lua")
XYJ.sender   = XYJ.load("core/sender.lua")
XYJ.help     = XYJ.load("core/help.lua")
XYJ.status   = XYJ.load("core/status.lua")
XYJ.skills   = XYJ.load("core/skills.lua")
XYJ.recovery = XYJ.load("core/recovery.lua")

-- 全局急停：清空发包队列、停恢复、广播停机事件
function XYJ.stop_all(reason)
  if XYJ.sender   then XYJ.sender.clear() end
  if XYJ.recovery then XYJ.recovery.stop() end
  if XYJ.events   then XYJ.events.emit("bot:stop", reason or "manual") end
  XYJ.log("WARN", "已触发全局急停，控制权已交还人工 (" .. tostring(reason or "manual") .. ")")
end

-- 注册控制别名
XYJ.reg_alias(tempAlias("^#reload$", function() XYJ.reload() end))
XYJ.reg_alias(tempAlias("^#stop$",   function() XYJ.stop_all("用户手动急停") end))
XYJ.reg_alias(tempAlias("^#sync$", function()
  XYJ.log("INFO", "正在同步角色档案 (score / skills / enable / hp)...")
  XYJ.sender.send_batch({ "score", "skills", "enable", "hp" })
end))
XYJ.reg_alias(tempAlias("^#stat$",     function() XYJ.status.summary() end))
XYJ.reg_alias(tempAlias("^#moves$",    function() XYJ.skills.dump_available() end))
XYJ.reg_alias(tempAlias("^#rec$",      function() XYJ.recovery.start() end))
XYJ.reg_alias(tempAlias("^#rec stop$", function() XYJ.recovery.stop() end))

-- 注册当前与规划指令说明
XYJ.help.register("core",   "#help [分类]",   "查看指令帮助（分类: core/assist/nav/combat/task）", true)
XYJ.help.register("core",   "#reload",        "热重载全部外置 Lua 脚本（不掉线）", true)
XYJ.help.register("core",   "#stop",          "全局急停：清空队列并中止所有自动动作", true)
XYJ.help.register("core",   "#sync",          "同步角色门派、技能、激发与气血状态", true)
XYJ.help.register("core",   "#stat",          "显示角色实时状态卡片", true)
XYJ.help.register("core",   "#moves",         "按当前门派+激发筛选可用法术与绝招", true)

XYJ.help.register("assist", "#rec",           "一键自动疗伤/回血/打坐/冥思至满状态", true)
XYJ.help.register("assist", "#rec stop",      "手动停止自动恢复", true)

XYJ.help.register("nav",    "#fly <地名>",    "校验状态并飞行到指定枢纽", false)
XYJ.help.register("nav",    "#back",          "安全返回长安客栈/安全区复位", false)

XYJ.help.register("combat", "#fight [目标]",  "按可用招式表半自动辅助施法/出招", false)

XYJ.help.register("task",   "#baihua [loop]", "蓬莱百花谷吃花（默认单次，加 loop 循环）", false)
XYJ.help.register("task",   "#ytg [loop]",    "袁天罡灭妖任务（单次/循环）", false)
XYJ.help.register("task",   "#lijing [loop]", "李靖任务（单次/循环）", false)
XYJ.help.register("task",   "#mp [loop]",     "门派任务（单次/循环）", false)
XYJ.help.register("task",   "#rulai [loop]",  "如来任务（单次/循环）", false)

XYJ.log("OK", "XYJ Bot v0.2.1 加载完成 | 输入 #help 查看全部指令")