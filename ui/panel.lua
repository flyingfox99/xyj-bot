-- ~/xyj-bot/ui/panel.lua
-- Mudlet Geyser 右侧停靠信息面板（玩家状态 + 当前任务 + 快捷控制）
local Panel = {
  visible = true,
  width   = 280,
  root    = nil,
  widgets = {},
  timer   = nil,
}

-- 清理旧版面板实例，确保 #reload 不叠影、不冲突
local function cleanup_old()
  if _G._XYJ_PANEL_ROOT then
    pcall(function() _G._XYJ_PANEL_ROOT:hide() end)
    _G._XYJ_PANEL_ROOT = nil
  end
end

local function fmt_dur(sec)
  sec = math.max(0, math.floor(sec or 0))
  local m = math.floor(sec / 60)
  local s = sec % 60
  if m > 0 then return string.format("%dm%02ds", m, s) end
  return string.format("%ds", s)
end

local function make_gauge(parent, name, y_px, fg_color, bg_color)
  local g = Geyser.Gauge:new({
    name   = name,
    x      = "10px",
    y      = y_px .. "px",
    width  = "-10px",
    height = "22px",
  }, parent)
  g.front:setStyleSheet(string.format(
    "background-color: %s; border-radius: 3px; border: 1px solid #334155;", fg_color))
  g.back:setStyleSheet(string.format(
    "background-color: %s; border-radius: 3px; border: 1px solid #334155;", bg_color))
  g.text:setStyleSheet(
    "background-color: rgba(0,0,0,0); color: #f8fafc; font-size: 11px; font-weight: bold; padding-left: 6px;")
  return g
end

local function make_btn(parent, name, x_pct, y_px, w_pct, label, bg, hover, fn)
  local b = Geyser.Label:new({
    name   = name,
    x      = x_pct,
    y      = y_px .. "px",
    width  = w_pct,
    height = "28px",
  }, parent)
  b:setStyleSheet(string.format([[
    QLabel {
      background-color: %s;
      color: #f8fafc;
      border-radius: 4px;
      border: 1px solid #475569;
      font-size: 12px;
      font-weight: bold;
    }
    QLabel::hover {
      background-color: %s;
    }
  ]], bg, hover))
  b:echo("<center>" .. label .. "</center>")
  b:setClickCallback(function() pcall(fn) end)
  return b
end

function Panel.build()
  cleanup_old()
  if not Geyser then
    XYJ.log("WARN", "[UI] 未检测到 Geyser 框架，跳过信息面板初始化")
    return
  end

  -- 每次热重载递增后缀，避免 Geyser 内部名称缓存冲突
  _G._XYJ_PANEL_SEQ = (_G._XYJ_PANEL_SEQ or 0) + 1
  local pfx = "xyj_p" .. _G._XYJ_PANEL_SEQ .. "_"

  setBorderRight(Panel.width)

  local root = Geyser.Container:new({
    name   = pfx .. "root",
    x      = "-" .. Panel.width .. "px",
    y      = "0px",
    width  = Panel.width .. "px",
    height = "100%",
  })
  _G._XYJ_PANEL_ROOT = root
  Panel.root = root

  -- 整体深色底板
  local bg = Geyser.Label:new({
    name = pfx .. "bg", x = 0, y = 0, width = "100%", height = "100%",
  }, root)
  bg:setStyleSheet("background-color: #0f172a; border-left: 2px solid #334155;")

  -- 1. 顶部角色标题栏
  local header = Geyser.Label:new({
    name = pfx .. "hdr", x = "8px", y = "8px", width = "-8px", height = "44px",
  }, root)
  header:setStyleSheet([[
    background-color: #1e293b;
    color: #e2e8f0;
    border-radius: 5px;
    border: 1px solid #334155;
    padding: 4px 8px;
    font-size: 12px;
  ]])

  -- 2. 四维进度条（气血 / 精神 / 内力 / 法力）
  local g_kee   = make_gauge(root, pfx .. "kee",   60,  "#dc2626", "#3f1d1d")
  local g_sen   = make_gauge(root, pfx .. "sen",   88,  "#2563eb", "#172554")
  local g_force = make_gauge(root, pfx .. "force", 116, "#d97706", "#422006")
  local g_mana  = make_gauge(root, pfx .. "mana",  144, "#7c3aed", "#2e1065")

  -- 3. 角色数值摘要卡片
  local stats_box = Geyser.Label:new({
    name = pfx .. "stats", x = "8px", y = "174px", width = "-8px", height = "98px",
  }, root)
  stats_box:setStyleSheet([[
    background-color: #1e293b;
    color: #cbd5e1;
    border-radius: 5px;
    border: 1px solid #334155;
    padding: 6px 8px;
    font-size: 12px;
  ]])

  -- 4. 当前任务与状态机卡片
  local task_box = Geyser.Label:new({
    name = pfx .. "task", x = "8px", y = "280px", width = "-8px", height = "168px",
  }, root)
  task_box:setStyleSheet([[
    background-color: #1e293b;
    color: #e2e8f0;
    border-radius: 5px;
    border: 1px solid #334155;
    padding: 6px 8px;
    font-size: 12px;
  ]])

  -- 5. 底部 4 个快捷控制按钮
  make_btn(root, pfx .. "b_sync", "4%",  458, "44%", "同步 #sync", "#334155", "#475569", function()
    XYJ.sender.send_batch({ "score", "skills", "enable", "hp" })
  end)
  make_btn(root, pfx .. "b_rec",  "52%", 458, "44%", "恢复 #rec",  "#0f766e", "#115e59", function()
    if XYJ.recovery then XYJ.recovery.start() end
  end)
  make_btn(root, pfx .. "b_help", "4%",  494, "44%", "帮助 #help", "#334155", "#475569", function()
    if XYJ.help then XYJ.help.show() end
  end)
  make_btn(root, pfx .. "b_stop", "52%", 494, "44%", "急停 #stop", "#b91c1c", "#991b1b", function()
    XYJ.stop_all("面板一键急停")
  end)

  Panel.widgets = {
    header    = header,
    g_kee     = g_kee,
    g_sen     = g_sen,
    g_force   = g_force,
    g_mana    = g_mana,
    stats_box = stats_box,
    task_box  = task_box,
  }
  Panel.visible = true
  Panel.refresh()
end

-- 汇总当前任务模块的实时状态文案
local function build_task_html()
  local act = XYJ.runner and XYJ.runner.active or nil
  local mod_name = act and act.name or nil
  local dur_str  = act and fmt_dur(os.time() - act.started_at) or "-"

  local badge_color = "#64748b"
  local title_text  = "空闲（人工控制）"
  local detail_lines = {}

  if mod_name == "baihua" or mod_name == "baihua_go" then
    badge_color = "#10b981"
    local b = XYJ.baihua
    title_text = (mod_name == "baihua_go") and "前往百花谷"
      or ("百花谷吃花 (" .. (b.loop_mode and "循环" or "单次") .. ")")
    table.insert(detail_lines, "状态：<font color='#fde047'>" .. tostring(b.state) .. "</font>")
    table.insert(detail_lines, string.format("累计：吃花 <b>%d</b> 朵 | 气走 %d 次",
      b.stats.eaten or 0, b.stats.angry or 0))
  elseif mod_name == "ytg" or mod_name == "lijing" then
    badge_color = "#38bdf8"
    local m = XYJ.mieyao
    local label = (mod_name == "ytg") and "袁天罡灭妖" or "李靖灭妖"
    title_text = label .. " (" .. (m.loop_mode and "循环" or "单次") .. ")"
    table.insert(detail_lines, "状态：<font color='#fde047'>" .. tostring(m.state) .. "</font>")
    if m.target then
      table.insert(detail_lines, string.format("目标：<font color='#fca5a5'>%s</font> (%s)",
        m.target.name or "?", m.target.id or "?"))
      table.insert(detail_lines, "区域：<font color='#93c5fd'>" .. tostring(m.target.region or "?") .. "</font>")
    else
      table.insert(detail_lines, "目标：待领取")
    end
    table.insert(detail_lines, string.format("累计：击杀 <b>%d</b> | 取消 %d",
      m.stats.killed or 0, m.stats.canceled or 0))
  
  elseif mod_name == "mp" then
    badge_color = "#a855f7"
    local mp = XYJ.menpai
    title_text = "门派灭妖 (" .. (mp.loop_mode and "循环" or "单次") .. ")"
    table.insert(detail_lines, "状态：<font color='#fde047'>" .. tostring(mp.state) .. "</font>")
    if mp.target then
      table.insert(detail_lines, string.format("目标：<font color='#fca5a5'>%s</font> (%s)", mp.target.name or "?", mp.target.id or "?"))
      table.insert(detail_lines, "区域：<font color='#93c5fd'>" .. tostring(mp.target.region or "?") .. "</font>")
    else
      table.insert(detail_lines, "目标：待领取")
    end
    table.insert(detail_lines, string.format("累计：击杀 <b>%d</b> | 取消 %d", mp.stats.killed or 0, mp.stats.canceled or 0))
  
  elseif mod_name == "rulai" then
    badge_color = "#eab308"
    local r = XYJ.rulai
    title_text = "灵山如来 (" .. (r.loop_mode and "循环" or "单次") .. ")"
    table.insert(detail_lines, "状态：<font color='#fde047'>" .. tostring(r.state) .. "</font>")
    if r.target then
      table.insert(detail_lines, string.format("目标：[%s] <font color='#fca5a5'>%s</font> (%s)", r.target.kind or "?", r.target.name or "?", r.target.id or "?"))
      table.insert(detail_lines, "区域：<font color='#93c5fd'>" .. tostring(r.target.region or "?") .. "</font>")
    else
      table.insert(detail_lines, "目标：待领取 / 参悟中")
    end
    table.insert(detail_lines, string.format("累计：完成 <b>%d</b> | 取消 %d", r.stats.done or 0, r.stats.canceled or 0))
  
  elseif mod_name == "kf" then
    badge_color = "#ec4899"
    local kf = XYJ.kaifeng
    title_text = "开封府 Quest (" .. (kf.loop_mode and "循环" or "单次") .. ")"
    table.insert(detail_lines, "状态：<font color='#fde047'>" .. tostring(kf.state) .. "</font>")
    
    if kf.plan and kf.plan.desc then
      table.insert(detail_lines, "当前：<font color='#93c5fd'>" .. tostring(kf.plan.desc) .. "</font>")
    end
    table.insert(detail_lines, string.format("累计：完成 <b>%d</b> | 洗牌 %d", kf.stats.done or 0, kf.stats.resets or 0))

    elseif mod_name == "fight" then
    badge_color = "#f97316"
    local c = XYJ.combat
    title_text = "战斗辅助 (#fight)"
    table.insert(detail_lines, "目标：<font color='#fca5a5'>" .. tostring(c.target or "当前交战") .. "</font>")
  elseif XYJ.recovery and XYJ.recovery.active then
    badge_color = "#14b8a6"
    title_text = "自动恢复 (#rec)"
    table.insert(detail_lines, "状态：疗伤 / 打坐 / 冥思中")
  else
    table.insert(detail_lines, "<font color='#94a3b8'>输入 #baihua / #lijing / #ytg</font>")
    table.insert(detail_lines, "<font color='#94a3b8'>或 #fight &lt;id&gt; 启动辅助</font>")
  end

  local q_len = (XYJ.sender and XYJ.sender.queue) and #XYJ.sender.queue or 0
  table.insert(detail_lines, string.format("<font color='#94a3b8'>运行时长：%s | 队列：%d</font>", dur_str, q_len))

  return string.format(
    "<font color='%s'><b>■ %s</b></font><br><br>%s",
    badge_color, title_text, table.concat(detail_lines, "<br>")
  )
end

function Panel.refresh()
  if not Panel.visible or not Panel.root then return end
  local w = Panel.widgets
  local d = XYJ.status and XYJ.status.data or {}

  local name   = (d.name and d.name ~= "") and d.name or "未同步 (#sync)"
  local family = (d.family and d.family ~= "") and d.family or "-"
  w.header:echo(string.format(
    "<font color='#38bdf8'><b>%s</b></font>  <font color='#94a3b8'>[%s]</font><br><font color='#64748b' size='2'>XYJ Bot 监控面板 · #ui 开关</font>",
    name, family
  ))

  local max_kee   = math.max(1, d.max_kee   or 1)
  local max_sen   = math.max(1, d.max_sen   or 1)
  local max_force = math.max(1, d.max_force or 1)
  local max_mana  = math.max(1, d.max_mana  or 1)

  w.g_kee:setValue(math.min(d.kee or 0, max_kee), max_kee,
    string.format("气血 %d/%d (%d%%)", d.kee or 0, d.eff_kee or 0, d.kee_eff_pct or 100))
  w.g_sen:setValue(math.min(d.sen or 0, max_sen), max_sen,
    string.format("精神 %d/%d (%d%%)", d.sen or 0, d.eff_sen or 0, d.sen_eff_pct or 100))
  w.g_force:setValue(math.min(d.force or 0, max_force), max_force,
    string.format("内力 %d/%d (+%d)", d.force or 0, d.max_force or 0, d.force_factor or 0))
  w.g_mana:setValue(math.min(d.mana or 0, max_mana), max_mana,
    string.format("法力 %d/%d (+%d)", d.mana or 0, d.max_mana or 0, d.mana_factor or 0))

  w.stats_box:echo(string.format(
    "<b>武学：</b><font color='#f8fafc'>%d</font><br>" ..
    "<b>道行：</b><font color='#fde047'>%s</font><br>" ..
    "<b>潜能：</b><font color='#4ade80'>%d</font>  <b>杀气：</b>%d<br>" ..
    "<b>食水：</b>%d/%d  ·  %d/%d",
    d.exp or 0,
    (d.daoxing_str and d.daoxing_str ~= "") and d.daoxing_str or "-",
    d.potential or 0, d.bellicosity or 0,
    d.food or 0, d.max_food or 0, d.water or 0, d.max_water or 0
  ))

  w.task_box:echo(build_task_html())
end

function Panel.toggle()
  if not Panel.root then
    Panel.build()
    return
  end
  Panel.visible = not Panel.visible
  if Panel.visible then
    setBorderRight(Panel.width)
    Panel.root:show()
    Panel.refresh()
    XYJ.log("INFO", "[UI] 信息面板已显示")
  else
    Panel.root:hide()
    setBorderRight(0)
    XYJ.log("INFO", "[UI] 信息面板已隐藏")
  end
end

-- 初始化面板并开启事件 + 1.5s 定时刷新
Panel.build()
XYJ.events.on("hp:updated", function() Panel.refresh() end)
XYJ.events.on("bot:stop",   function() Panel.refresh() end)

local function tick_refresh()
  Panel.refresh()
  Panel.timer = XYJ.reg_timer(tempTimer(1.5, tick_refresh))
end
Panel.timer = XYJ.reg_timer(tempTimer(1.5, tick_refresh))

return Panel
