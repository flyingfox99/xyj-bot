-- xyj-bot/init.lua (macOS & Windows Mudlet 跨平台入口)
local function normalize_path(p)
  if type(p) ~= "string" then return nil end
  return (p:gsub("\\", "/"):gsub("/+$", ""))
end

local function resolve_root()
  if type(_G.XYJ_ROOT) == "string" and _G.XYJ_ROOT ~= "" then
    return normalize_path(_G.XYJ_ROOT)
  end
  if type(debug) == "table" and type(debug.getinfo) == "function" then
    local info = debug.getinfo(1, "S")
    local src = info and info.source or ""
    if src:sub(1, 1) == "@" then
      local dir = normalize_path(src:sub(2)):match("^(.*)/[^/]+$")
      if dir and dir ~= "" then return dir end
    end
  end
  local home = os.getenv("HOME") or os.getenv("USERPROFILE")
  if home and home ~= "" then
    return normalize_path(home) .. "/xyj-bot"
  end
  return "."
end

local ROOT = resolve_root()
_G.XYJ_ROOT = ROOT

-- 防重复注入 package.path（支持子模块 require）
local pkg_pat = ROOT .. "/?.lua"
if not package.path:find(pkg_pat, 1, true) then
  package.path = pkg_pat .. ";" .. package.path
end

-- 若已有旧实例，先回收全部句柄
if XYJ and XYJ.cleanup then
  pcall(XYJ.cleanup)
end

XYJ = {
  root = ROOT,
  version = "1.0.0",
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
  if XYJ.ui and XYJ.ui.destroy then pcall(XYJ.ui.destroy) end
  if XYJ.mapper and XYJ.mapper.destroy then pcall(XYJ.mapper.destroy) end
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
local function handle_mieyao(profile, arg)
  arg = arg and arg:gsub("^%s+", ""):gsub("%s+$", ""):lower() or ""
  if arg == "stop" then
    XYJ.mieyao.stop()
  elseif arg == "cancel" then
    XYJ.mieyao.cancel(profile)
  elseif arg == "search" then
    XYJ.mieyao.resume_search()
  elseif arg == "loop" then
    XYJ.mieyao.start(profile, "loop")
  else
    XYJ.mieyao.start(profile, "once")
  end
end

-- 加载核心基座与 Phase 1 模块
-- 加载核心基座、互斥锁与导航模块
XYJ.events     = XYJ.load("core/events.lua")
XYJ.FSM        = XYJ.load("core/fsm.lua")
XYJ.sender     = XYJ.load("core/sender.lua")
XYJ.help       = XYJ.load("core/help.lua")
XYJ.runner     = XYJ.load("core/runner.lua")
XYJ.status     = XYJ.load("core/status.lua")
XYJ.skills     = XYJ.load("core/skills.lua")
XYJ.recovery   = XYJ.load("core/recovery.lua")
XYJ.obstacles  = XYJ.load("nav/obstacles.lua")
XYJ.walker     = XYJ.load("nav/walker.lua")
XYJ.fly        = XYJ.load("nav/fly.lua")
XYJ.baihua     = XYJ.load("tasks/baihua.lua")
XYJ.combat     = XYJ.load("combat/engine.lua")
XYJ.mieyao     = XYJ.load("tasks/mieyao.lua")
XYJ.fly_homing = XYJ.load("nav/fly_homing.lua")
XYJ.regions    = XYJ.load("nav/regions.lua")
XYJ.train      = XYJ.load("tasks/train.lua")
XYJ.threat     = XYJ.load("core/threat.lua")
XYJ.menpai     = XYJ.load("tasks/menpai.lua")
XYJ.rulai      = XYJ.load("tasks/rulai.lua")
XYJ.kf_db      = XYJ.load("nav/kf_db.lua")
XYJ.xue_routes = XYJ.load("nav/xue_routes.lua")
XYJ.mp_routes     = XYJ.load("nav/mp_routes.lua")
XYJ.mieyao_routes = XYJ.load("nav/mieyao_routes.lua")
XYJ.kaifeng    = XYJ.load("tasks/kaifeng.lua")
XYJ.xue        = XYJ.load("tasks/xue.lua")
XYJ.zhongkui   = XYJ.load("tasks/zhongkui.lua")
XYJ.liandan    = XYJ.load("tasks/liandan.lua")
XYJ.farm       = XYJ.load("tasks/farm.lua")
XYJ.poetry     = XYJ.load("tasks/poetry.lua")
XYJ.duchang    = XYJ.load("tasks/duchang.lua")
XYJ.ui         = XYJ.load("ui/panel.lua")
XYJ.mapper     = XYJ.load("ui/mapper.lua")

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
  if XYJ.combat and XYJ.combat.reset_missing_fabao then
    XYJ.combat.reset_missing_fabao()
  end
  XYJ.log("INFO", "正在同步角色档案 (score / skills / enable / hp)...")
  XYJ.sender.send_batch({ "score", "skills", "enable", "hp" })
end))
XYJ.reg_alias(tempAlias("^#stat$",     function() XYJ.status.summary() end))
XYJ.reg_alias(tempAlias("^#moves$",    function() XYJ.skills.dump_available() end))
XYJ.reg_alias(tempAlias("^#rec$",      function() XYJ.recovery.start() end))
XYJ.reg_alias(tempAlias("^#rec stop$", function() XYJ.recovery.stop() end))
XYJ.reg_alias(tempAlias("^#task$",          function() XYJ.runner.status() end))
XYJ.reg_alias(tempAlias("^#fly\\s+(\\S+)$", function() XYJ.fly.go(matches[2]) end))
XYJ.reg_alias(tempAlias("^#back$",          function() XYJ.fly.back() end))
XYJ.reg_alias(tempAlias("^#baihua$",            function() XYJ.baihua.start("once") end))
XYJ.reg_alias(tempAlias("^#baihua\\s+loop$",    function() XYJ.baihua.start("loop") end))
XYJ.reg_alias(tempAlias("^#baihua\\s+go$",      function() XYJ.baihua.go() end))
XYJ.reg_alias(tempAlias("^#baihua\\s+stop$",    function() XYJ.baihua.stop() end))
XYJ.reg_alias(tempAlias("^#fight(?:\\s+(\\S+))?$", function()
  local arg = matches[2]
  if arg == "stop" then
    XYJ.combat.stop("用户手动停止")
  else
    XYJ.combat.start(arg)
  end
end))
XYJ.reg_alias(tempAlias("^#ytg(?:\\s+(\\S+))?$",    function() handle_mieyao("ytg", matches[2]) end))
XYJ.reg_alias(tempAlias("^#lijing(?:\\s+(\\S+))?$", function() handle_mieyao("lijing", matches[2]) end))
XYJ.reg_alias(tempAlias("^#(?:ui|panel)(?:\\s+(\\S+))?$", function()
  local arg = matches[2] and matches[2]:lower() or ""
  if arg == "on" or arg == "show" then
    XYJ.ui.set_visible(true)
  elseif arg == "off" or arg == "hide" then
    XYJ.ui.set_visible(false)
  else
    XYJ.ui.toggle()
  end
end))

-- 右侧面板 2D 地图 Tab：#map [on|off|build [区]|save [区]|reset [区]|center|status|help]
XYJ.reg_alias(tempAlias("^#map(?:\\s+(\\S+)(?:\\s+(\\S+))?)?$", function()
  local sub = matches[2] and matches[2]:lower() or ""
  local arg = matches[3] and matches[3]:gsub("^%s+", ""):gsub("%s+$", "") or nil
  if sub == "on" or sub == "show" then
    XYJ.mapper.set_visible(true)
  elseif sub == "off" or sub == "hide" then
    XYJ.mapper.set_visible(false)
  elseif sub == "build" or sub == "rebuild" then
    XYJ.mapper.build(true, arg)
  elseif sub == "save" then
    XYJ.mapper.save_overrides(arg)
  elseif sub == "reset" then
    XYJ.mapper.reset_overrides(arg)
  elseif sub == "center" or sub == "loc" then
    XYJ.mapper.center()
  elseif sub == "status" then
    XYJ.mapper.status()
  elseif sub == "help" or sub == "?" then
    XYJ.mapper.help()
  else
    XYJ.mapper.toggle()
  end
end))

-- 手动步进测试：#walk @push_jingji;westup 或 #walk east;east;enter
XYJ.reg_alias(tempAlias("^#walk\\s+(.+)$", function()
  local arg = matches[2]:gsub("^%s+", ""):gsub("%s+$", "")
  if arg == "stop" then
    XYJ.walker.stop()
    return
  end
  XYJ.walker.walk(arg, function(ok, reason)
    XYJ.log(ok and "OK" or "WARN", "[Walk] 步进结束: " .. tostring(reason))
  end)
end))

-- 单区巡逻测试：#patrol 荆棘岭 / #patrol 乌鸡国
XYJ.reg_alias(tempAlias("^#patrol\\s+(.+)$", function()
  local name = matches[2]:gsub("^%s+", ""):gsub("%s+$", "")
  local reg = XYJ.regions and XYJ.regions.get(name)
  if not reg or not reg.patrol or #reg.patrol == 0 then
    XYJ.log("WARN", "[Patrol] 未找到该区域的巡逻路径: " .. name)
    return
  end
  XYJ.log("INFO", string.format("[Patrol] 开始测试【%s】巡逻 (%d 步)...", name, #reg.patrol))
  XYJ.walker.walk(reg.patrol, function(ok, reason)
    XYJ.log(ok and "OK" or "WARN", "[Patrol] 巡逻结束: " .. tostring(reason))
  end)
end))
-- 自定义连招
XYJ.reg_alias(tempAlias("^#combo(?:\\s+(.+))?$", function()
  local arg = matches[2] and matches[2]:gsub("^%s+", ""):gsub("%s+$", "") or ""
  if arg == "" then
    XYJ.combat.show_combo()
  elseif arg == "auto" or arg == "clear" then
    XYJ.combat.set_combo("")
  elseif arg:sub(1, 4) == "set " then
    XYJ.combat.set_combo(arg:sub(5))
  else
    XYJ.combat.set_combo(arg)
  end
end))

-- 门派灭妖：#mp [loop|cancel|stop|wzg|fc|moon|putuo|ghost|dragon|wdd|xs|jjf]
local MP_SECTS = { "wzg", "fc", "moon", "putuo", "ghost", "dragon", "wdd", "xs", "jjf" }
local function extract_mp_sect(raw)
  for token in raw:gmatch("%S+") do
    for _, code in ipairs(MP_SECTS) do
      if token == code then return code end
    end
  end
  return nil
end

XYJ.reg_alias(tempAlias("^#mp(?:\\s+(.+))?$", function()
  local raw = matches[2] and matches[2]:lower() or ""
  if raw == "stop" then
    XYJ.menpai.stop()
  elseif raw:find("cancel", 1, true) then
    XYJ.menpai.cancel(extract_mp_sect(raw))
  else
    local mode = raw:find("loop", 1, true) and "loop" or "once"
    XYJ.menpai.start(mode, extract_mp_sect(raw))
  end
end))

-- 如来任务：#rulai [loop|cancel|chan|stop]
XYJ.reg_alias(tempAlias("^#rulai(?:\\s+(\\S+))?$", function()
  local arg = matches[2] and matches[2]:lower() or ""
  if arg == "stop" then
    XYJ.rulai.stop()
  elseif arg == "cancel" then
    XYJ.rulai.cancel()
  elseif arg == "chan" then
    XYJ.rulai.chan()
  elseif arg == "loop" then
    XYJ.rulai.start("loop")
  else
    XYJ.rulai.start("once")
  end
end))

-- 开封府任务：#kf [loop|reward|cancel|stop]
XYJ.reg_alias(tempAlias("^#kf(?:\\s+(\\S+))?$", function()
  local arg = matches[2] and matches[2]:lower() or ""
  if arg == "stop" then
    XYJ.kaifeng.stop()
  elseif arg == "reward" then
    XYJ.kaifeng.reward()
  elseif arg == "cancel" then
    XYJ.kaifeng.cancel()
  elseif arg == "loop" then
    XYJ.kaifeng.start("loop")
  else
    XYJ.kaifeng.start("once")
  end
end))

-- 薛仁贵捉拿逃犯：#xue [loop|cancel|stop]
XYJ.reg_alias(tempAlias("^#xue(?:\\s+(\\S+))?$", function()
  local arg = matches[2] and matches[2]:lower() or ""
  if arg == "stop" then
    XYJ.xue.stop()
  elseif arg == "cancel" then
    XYJ.xue.cancel()
  elseif arg == "loop" then
    XYJ.xue.start("loop")
  else
    XYJ.xue.start("once")
  end
end))

-- 钟馗捉鬼：#zk / #zhongkui [loop|cancel|stop]
XYJ.reg_alias(tempAlias("^#(?:zk|zhongkui)(?:\\s+(\\S+))?$", function()
  local arg = matches[2] and matches[2]:lower() or ""
  if arg == "stop" then
    XYJ.zhongkui.stop()
  elseif arg == "cancel" then
    XYJ.zhongkui.cancel()
  elseif arg == "loop" then
    XYJ.zhongkui.start("loop")
  else
    XYJ.zhongkui.start("once")
  end
end))

-- 神农岛炼丹：#ld / #liandan [loop|stop]
XYJ.reg_alias(tempAlias("^#(?:ld|liandan)(?:\\s+(\\S+))?$", function()
  local arg = matches[2] and matches[2]:lower() or ""
  if arg == "stop" then
    XYJ.liandan.stop()
  elseif arg == "loop" then
    XYJ.liandan.start("loop")
  else
    XYJ.liandan.start("once")
  end
end))

-- 全服片区刷金卖装 & 定点刷穿戴装：#farm gold [片区] [loop [分钟]] | #farm gear <代号> | #farm list | #farm stop
XYJ.reg_alias(tempAlias("^#farm(?:\\s+(.+))?$", function()
  local raw = matches[2] and matches[2]:lower():gsub("^%s+", ""):gsub("%s+$", "") or ""
  if raw == "" or raw == "list" then
    XYJ.farm.list()
    return
  end
  if raw == "stop" then
    XYJ.farm.stop()
    return
  end
  local tokens = {}
  for tok in raw:gmatch("%S+") do table.insert(tokens, tok) end
  if tokens[1] == "gear" then
    XYJ.farm.start_gear(tokens[2])
  elseif tokens[1] == "gold" then
    local zone, loop_m, wait_m = nil, false, nil
    for i = 2, #tokens do
      if tokens[i] == "loop" then
        loop_m = true
      elseif tonumber(tokens[i]) then
        wait_m = tonumber(tokens[i])
      else
        zone = tokens[i]
      end
    end
    XYJ.farm.start_gold(zone, loop_m, wait_m)
  else
    XYJ.farm.list()
  end
end))

-- 乐府诗社 / 蘅芜院全自动对诗：#poem / #duishi [go|stop]
XYJ.reg_alias(tempAlias("^#(?:poem|duishi)(?:\\s+(\\S+))?$", function()
  local arg = matches[2] and matches[2]:lower() or ""
  if arg == "stop" then
    XYJ.poetry.stop()
  elseif arg == "go" then
    XYJ.poetry.go()
  else
    XYJ.poetry.start()
  end
end))

-- 长安乐坊风控博彩：#bet <单注> <轮数> [止盈] [止损] [币种] [押项] | #bet go <1~4> | #bet stop
XYJ.reg_alias(tempAlias("^#bet(?:\\s+(.+))?$", function()
  local raw = matches[2] and matches[2]:gsub("^%s+", ""):gsub("%s+$", "") or ""
  local low = raw:lower()
  if low == "stop" then
    XYJ.duchang.stop()
  elseif low:match("^go%s+(%d+)$") then
    XYJ.duchang.go(low:match("^go%s+(%d+)$"))
  elseif low == "go" then
    XYJ.duchang.go(nil)
  else
    XYJ.duchang.start(raw)
  end
end))

-- 打坐：#dz [目标内力上限|stop]
XYJ.reg_alias(tempAlias("^#dz(?:\\s+(\\S+))?$", function()
  local arg = matches[2] and matches[2]:lower() or ""
  if arg == "stop" then XYJ.train.stop() else XYJ.train.start_dz(arg) end
end))

-- 冥思：#ms [目标法力上限|stop]
XYJ.reg_alias(tempAlias("^#ms(?:\\s+(\\S+))?$", function()
  local arg = matches[2] and matches[2]:lower() or ""
  if arg == "stop" then XYJ.train.stop() else XYJ.train.start_ms(arg) end
end))

-- 读书：#read <书ID> [目标等级] / #read stop
XYJ.reg_alias(tempAlias("^#read\\s+(\\S+)(?:\\s+(\\d+))?$", function()
  if matches[2]:lower() == "stop" then
    XYJ.train.stop()
  else
    XYJ.train.start_read(matches[2], matches[3])
  end
end))

-- 向师父学艺：#learn <师父ID> <技能:目标级,...> / #learn stop
XYJ.reg_alias(tempAlias("^#learn\\s+(\\S+)(?:\\s+(.+))?$", function()
  if matches[2]:lower() == "stop" then
    XYJ.train.stop()
  else
    XYJ.train.start_learn(matches[2], matches[3])
  end
end))

  -- 修炼配置：#train chunk <数值|auto> | #train sleep <去程路径[|回程]|show|off>
  XYJ.reg_alias(tempAlias("^#train\\s+(\\S+)(?:\\s+(.+))?$", function()
    local sub = matches[2]:lower()
    local arg = matches[3]
    if sub == "chunk" then
      XYJ.train.set_chunk(arg)
    elseif sub == "sleep" then
      XYJ.train.set_sleep(arg)
    else
      XYJ.log("INFO", "[Train] 用法：#train chunk <数值|auto> | #train sleep <去程[|回程]|show|off>")
    end
  end))


-- 注册当前与规划指令说明（与全部 # 别名 100% 对应）
XYJ.help.register("core",   "#help [分类]",               "查看帮助（core/assist/nav/combat/train/task）", true)
XYJ.help.register("core",   "#reload",                    "热重载全部外置 Lua 脚本并无残影重建面板", true)
XYJ.help.register("core",   "#stop",                      "全局急停：清空队列并中止所有自动动作", true)
XYJ.help.register("core",   "#sync",                      "同步角色门派、技能、激发与气血状态", true)
XYJ.help.register("core",   "#stat",                      "显示 76 列角色实时状态卡片", true)
XYJ.help.register("core",   "#moves",                     "按当前门派+激发筛选可用法术与绝招", true)
XYJ.help.register("core",   "#task",                      "查看当前独占运行的任务模块与耗时", true)
XYJ.help.register("core",   "#panel / #ui [on|off]",      "显示/隐藏右侧360px双Tab面板（顶栏切换[状态]/[地图]）", true)

XYJ.help.register("assist", "#rec",                       "一键自动疗伤/回血/打坐/冥思至满状态", true)
XYJ.help.register("assist", "#rec stop",                  "手动停止自动恢复", true)

XYJ.help.register("nav",    "#fly <地名>",                "校验状态并腾云飞行到指定枢纽", true)
XYJ.help.register("nav",    "#map [on|off|build|save|help]", "全服96区2D地图：切Tab/单区重建/微调保存/定位（#map help）", true)
XYJ.help.register("nav",    "#back",                      "安全返回长安中心复位", true)
XYJ.help.register("nav",    "#walk <路径|stop>",          "按逗号 , 分隔路径自动步进（支持开门/清障）", true)
XYJ.help.register("nav",    "#patrol <区域名>",           "原地测试指定区域的巡逻与机关路径", true)

XYJ.help.register("combat", "#fight [目标|stop]",         "按可用招式表半自动辅助施法/出招/追击", true)
XYJ.help.register("combat", "#combo [set 招1,招2|auto]",  "查看或自定义连招顺序（逗号分隔，自动保存）", true)

XYJ.help.register("train",  "#dz [目标上限|stop]",        "自动打坐提升内力（自适应永动/回血）", true)
XYJ.help.register("train",  "#ms [目标上限|stop]",        "自动冥思提升法力（自适应永动/睡眠）", true)
XYJ.help.register("train",  "#read <书ID> [目标级|stop]", "循环读书（自动 exert/dazuo/sleep 续航）", true)
XYJ.help.register("train",  "#learn <师父> <技能:级,...>","循环向师父学艺（逗号分隔多技能队列）", true)
XYJ.help.register("train",  "#train chunk/sleep ...",     "设置打坐冥思步长或门派睡房往返路径", true)

XYJ.help.register("task",   "#baihua [go|loop|stop]",     "蓬莱百花谷入谷与吃花循环（须在谷内启动）", true)
XYJ.help.register("task",   "#ytg [loop|cancel|search|stop]",    "袁天罡灭妖（低中阶，道行武学均值≤50万）", true)
XYJ.help.register("task",   "#lijing [loop|cancel|search|stop]", "天廷李靖灭妖（全阶通用，自动登台巡逻）", true)
XYJ.help.register("task",   "#mp [loop|cancel|stop|简码]","经典9门派灭妖（wzg/fc/moon/putuo/ghost/dragon/wdd/xs/jjf）", true)
XYJ.help.register("task",   "#rulai [loop|cancel|chan|stop]",    "灵山如来任务（杀/擒/降/劝 + 禅房参悟）", true)
XYJ.help.register("task",   "#kf [loop|reward|cancel|stop]",     "开封府买物 Quest / 三心宫洗牌 / 皇宫请赏", true)
XYJ.help.register("task",   "#xue [loop|cancel|stop]",    "长安薛仁贵抓逃犯（需刀/剑、武学≥10万、官职≤300）", true)
XYJ.help.register("task",   "#zk / #zhongkui [loop|cancel|stop]","长安钟馗捉鬼（领符巡逻匹配 burn seal 交差）", true)
XYJ.help.register("task",   "#ld / #liandan [loop|stop]", "神农岛炼丹（需武学≥30万/已学潜能≥20万/50两银）", true)
XYJ.help.register("task",   "#farm <gold|gear|list|stop>","片区刷金(默认5区含sea/meishan;剧情区可单刷)/定点刷装", true)
XYJ.help.register("task",   "#poem / #duishi [go|stop]",  "乐府诗社/蘅芜院自动对诗（319首0碰撞题库+回神）", true)
XYJ.help.register("task",   "#bet <注> <轮> [盈] [损]",   "长安乐坊4房风控博彩（#bet go <1~4> / #bet stop）", true)


XYJ.log("OK", "XYJ Bot v1.0.0 加载完成 | 输入 #help 查看全部指令")