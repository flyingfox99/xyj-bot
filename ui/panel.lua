-- ~/xyj-bot/ui/panel.lua
-- Mudlet Geyser 右侧停靠信息面板（高对比度暗色主题 + 活动任务聚焦 + 12键快捷网格）
local Panel = {
  visible          = true,
  active_tab       = "status", -- "status" | "map"
  status_bg_hidden = false,
  width            = 360,
  root             = nil,
  status_box       = nil,
  status_bg        = nil,
  map_box          = nil,
  tab_btns         = {},
  widgets          = {},
  timer            = nil,
  baihua_rewards   = { count = 0, last = "-" },
}

local FONT_UI = '"PingFang SC", "Hiragino Sans GB", "Microsoft YaHei", sans-serif'

-- UTF-8 安全截断（按字符数，绝不截断半个汉字）
local function trunc_utf8(s, max_chars)
  if type(s) ~= "string" then return "-" end
  local count, i, len = 0, 1, #s
  while i <= len do
    local b = s:byte(i)
    local step = 1
    if b >= 240 then step = 4
    elseif b >= 224 then step = 3
    elseif b >= 192 then step = 2 end
    count = count + 1
    if count > max_chars then
      return s:sub(1, i - 1) .. "..."
    end
    i = i + step
  end
  return s
end

local function html_escape(s)
  if type(s) ~= "string" then return "-" end
  return (s:gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"))
end

local function fmt_dur(sec)
  sec = math.max(0, math.floor(sec or 0))
  local m = math.floor(sec / 60)
  local s = sec % 60
  if m > 0 then return string.format("%dm%02ds", m, s) end
  return string.format("%ds", s)
end

local function fmt_num(n)
  n = tonumber(n) or 0
  if n >= 10000 then
    return string.format("%.1f万", n / 10000)
  end
  return tostring(math.floor(n))
end

local function cleanup_old()
  if _G._XYJ_PANEL_TIMER then
    pcall(killTimer, _G._XYJ_PANEL_TIMER)
    _G._XYJ_PANEL_TIMER = nil
  end
  if type(_G._XYJ_PANEL_WIDGETS) == "table" then
    for _, w in pairs(_G._XYJ_PANEL_WIDGETS) do
      pcall(function() if w and w.hide then w:hide() end end)
    end
    _G._XYJ_PANEL_WIDGETS = nil
  end
  if _G._XYJ_PANEL_ROOT then
    pcall(function() _G._XYJ_PANEL_ROOT:hide() end)
    _G._XYJ_PANEL_ROOT = nil
  end
  Panel.root = nil
  Panel.status_box = nil
  Panel.status_bg = nil
  Panel.status_bg_hidden = false
  Panel.map_box = nil
  Panel.tab_btns = {}
  Panel.widgets = {}
  Panel.timer = nil
end

function Panel.destroy()
  cleanup_old()
end

local function gauge_html(text)
  return string.format(
    "<span style='font-family:%s; font-size:14px; font-weight:700; color:#f8fafc;'>&nbsp;%s</span>",
    FONT_UI, text
  )
end

local function make_gauge(parent, name, y_px, fg_color, bg_color)
  local g = Geyser.Gauge:new({
    name   = name,
    x      = "12px",
    y      = y_px .. "px",
    width  = "-12px",
    height = "26px",
  }, parent)
  g.front:setStyleSheet(string.format(
    "background-color: %s; border-radius: 5px; border: 1px solid #334155;", fg_color))
  g.back:setStyleSheet(string.format(
    "background-color: %s; border-radius: 5px; border: 1px solid #334155;", bg_color))
  g.text:setStyleSheet(string.format(
    "background-color: rgba(0,0,0,0); color: #f8fafc; font-family: %s; padding-left: 6px; qproperty-alignment: 'AlignVCenter | AlignLeft';",
    FONT_UI))
  return g
end

local function make_card(parent, name, y_px, h_px, align, pad)
  local c = Geyser.Label:new({
    name   = name,
    x      = "12px",
    y      = y_px .. "px",
    width  = "-12px",
    height = h_px .. "px",
  }, parent)
  c:setStyleSheet(string.format([[
    QLabel {
      background-color: #1e293b;
      color: #e2e8f0;
      border-radius: 6px;
      border: 1px solid #334155;
      padding: %s;
      font-family: %s;
      qproperty-alignment: '%s';
    }
  ]], pad or "8px 10px", FONT_UI, align or "AlignTop | AlignLeft"))
  return c
end

local function make_btn(parent, name, x_px, y_px, w_px, label, bg, hover, fn)
  local b = Geyser.Label:new({
    name   = name,
    x      = x_px .. "px",
    y      = y_px .. "px",
    width  = w_px .. "px",
    height = "34px",
  }, parent)
  b:setStyleSheet(string.format([[
    QLabel {
      background-color: %s;
      color: #f8fafc;
      border-radius: 6px;
      border: 1px solid #475569;
      font-family: %s;
      qproperty-alignment: 'AlignCenter';
    }
    QLabel::hover {
      background-color: %s;
      border: 1px solid #94a3b8;
    }
  ]], bg, FONT_UI, hover))
  b:echo(string.format(
    "<center><span style='font-family:%s; font-size:13px; font-weight:700; color:#f8fafc;'>%s</span></center>",
    FONT_UI, label
  ))
  b:setClickCallback(function() pcall(fn) end)
  return b
end

function Panel.build()
  cleanup_old()
  if not Geyser then
    XYJ.log("WARN", "[UI] 未检测到 Geyser 框架，跳过信息面板初始化")
    return
  end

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

  local all_w = {}
  local function track(w)
    table.insert(all_w, w)
    return w
  end

  -- 0. 顶部双 Tab 切换栏 (y: 0..28, h: 28px，严禁向下方延伸遮挡原生 Mapper)
  local tab_status = track(Geyser.Label:new({
    name = pfx .. "tab_status", x = "0px", y = "0px", width = "50%", height = "28px",
  }, root))
  tab_status:echo(string.format(
    "<center><span style='font-family:%s; font-size:13px; font-weight:700;'>[ 状态 ]</span></center>",
    FONT_UI
  ))
  tab_status:setClickCallback(function() Panel.set_tab("status") end)

  local tab_map = track(Geyser.Label:new({
    name = pfx .. "tab_map", x = "50%", y = "0px", width = "50%", height = "28px",
  }, root))
  tab_map:echo(string.format(
    "<center><span style='font-family:%s; font-size:13px; font-weight:700;'>[ 地图 ]</span></center>",
    FONT_UI
  ))
  tab_map:setClickCallback(function() Panel.set_tab("map") end)

  Panel.tab_btns = { status = tab_status, map = tab_map }

  -- 状态页容器 (y: 28px..100%)：全高深蓝背景严格归属状态页，切到地图页时一并隐藏
  local status_box = track(Geyser.Container:new({
    name = pfx .. "status_box", x = 0, y = "28px", width = "100%", height = "100%-28px",
  }, root))
  Panel.status_box = status_box

  local bg = track(Geyser.Label:new({
    name = pfx .. "bg", x = 0, y = 0, width = "100%", height = "100%",
  }, status_box))
  bg:setStyleSheet("background-color: #0f172a; border-left: 2px solid #334155;")
  Panel.status_bg = bg
  Panel.status_bg_hidden = false

  -- 地图页顶栏容器：仅占 y: 28..66 (h=38px)，下方 y=66..winH 严禁存在任何 Label 遮挡原生 createMapper
  local map_box = track(Geyser.Container:new({
    name = pfx .. "map_box", x = "0px", y = "28px", width = "100%", height = "38px",
  }, root))
  map_box:hide()
  Panel.map_box = map_box

  -- 1. 顶部角色档案栏 (y: 8..76, h: 68)
  local header = track(make_card(status_box, pfx .. "hdr", 8, 68, "AlignVCenter | AlignLeft", "6px 10px"))

  -- 2. 四维进度条 (y: 82..204, 4x26px + 6px 间距)
  local g_kee   = track(make_gauge(status_box, pfx .. "kee",   82,  "#dc2626", "#3f1d1d"))
  local g_sen   = track(make_gauge(status_box, pfx .. "sen",   114, "#0284c7", "#0c2a42"))
  local g_force = track(make_gauge(status_box, pfx .. "force", 146, "#d97706", "#422006"))
  local g_mana  = track(make_gauge(status_box, pfx .. "mana",  178, "#7c3aed", "#2e1065"))

  -- 3. 食水与潜能状态条 (y: 212..248, h: 36)
  local food_box = track(make_card(status_box, pfx .. "food", 212, 36, "AlignVCenter | AlignLeft", "4px 10px"))

  -- 4. 活动任务聚焦卡片 (y: 256..400, h: 144)
  local task_box = track(make_card(status_box, pfx .. "task", 256, 144, "AlignTop | AlignLeft", "8px 11px"))

  -- 5. 全模块累计战绩简栏 (y: 408..478, h: 70)
  local stats_box = track(make_card(status_box, pfx .. "stats", 408, 70, "AlignVCenter | AlignLeft", "6px 10px"))

  -- 6. 快捷操作按钮网格 (4 行 × 3 列 = 12 键, y: 486..640, 总高 668px 与原版一致防溢出)
  local col_x = { 12, 126, 240 }
  local row_y = { 486, 526, 566, 606 }
  local btn_w = 108

  local buttons = {
    -- 第 1 行：核心控制
    { 1, 1, "b_sync",   "同步 #sync",   "#334155", "#475569", function()
      XYJ.sender.send_batch({ "score", "skills", "enable", "hp" })
    end },
    { 1, 2, "b_rec",    "恢复 #rec",    "#0f766e", "#115e59", function()
      if XYJ.recovery then XYJ.recovery.start() end
    end },
    { 1, 3, "b_stop",   "急停 #stop",   "#b91c1c", "#dc2626", function()
      XYJ.stop_all("面板一键急停")
    end },
    -- 第 2 行：常规灭妖与如来
    { 2, 1, "b_mp",     "师门 #mp",     "#334155", "#475569", function()
      if XYJ.menpai then XYJ.menpai.start("once") end
    end },
    { 2, 2, "b_lijing", "灭妖 #lijing", "#334155", "#475569", function()
      if XYJ.mieyao then XYJ.mieyao.start("lijing", "once") end
    end },
    { 2, 3, "b_rulai",  "如来 #rulai",  "#334155", "#475569", function()
      if XYJ.rulai then XYJ.rulai.start("once") end
    end },
    -- 第 3 行：2026 新增日常
    { 3, 1, "b_xue",    "逃犯 #xue",    "#334155", "#475569", function()
      if XYJ.xue then XYJ.xue.start("once") end
    end },
    { 3, 2, "b_zk",     "捉鬼 #zk",     "#334155", "#475569", function()
      if XYJ.zhongkui then XYJ.zhongkui.start("once") end
    end },
    { 3, 3, "b_ld",     "炼丹 #ld",     "#334155", "#475569", function()
      if XYJ.liandan then XYJ.liandan.start("once") end
    end },
    -- 第 4 行：刷金、百花与帮助
    { 4, 1, "b_farm",   "刷金 #farm",   "#334155", "#475569", function()
      if XYJ.farm then XYJ.farm.start_gold(nil, false) end
    end },
    { 4, 2, "b_bh",     "百花 #baihua", "#334155", "#475569", function()
      if XYJ.baihua then XYJ.baihua.start("once") end
    end },
    { 4, 3, "b_help",   "帮助 #help",   "#0369a1", "#0284c7", function()
      if XYJ.help then XYJ.help.show() end
    end },
  }

  for _, cfg in ipairs(buttons) do
    local r, c, id, lbl, c_bg, c_hv, fn = cfg[1], cfg[2], cfg[3], cfg[4], cfg[5], cfg[6], cfg[7]
    track(make_btn(status_box, pfx .. id, col_x[c], row_y[r], btn_w, lbl, c_bg, c_hv, fn))
  end

  _G._XYJ_PANEL_WIDGETS = all_w
  Panel.widgets = {
    header    = header,
    g_kee     = g_kee,
    g_sen     = g_sen,
    g_force   = g_force,
    g_mana    = g_mana,
    food_box  = food_box,
    task_box  = task_box,
    stats_box = stats_box,
  }
  Panel.visible = true
  Panel.active_tab = "status"
  Panel.update_tab_styles()
  Panel.refresh()
end

function Panel.update_tab_styles()
  local active_css = [[
    QLabel {
      background-color: #1e293b;
      color: #38bdf8;
      border-bottom: 2px solid #38bdf8;
    }
  ]]
  local inactive_css = [[
    QLabel {
      background-color: #0f172a;
      color: #94a3b8;
      border-bottom: 1px solid #334155;
    }
    QLabel::hover {
      background-color: #1e293b;
      color: #e2e8f0;
    }
  ]]
  if Panel.tab_btns.status then
    Panel.tab_btns.status:setStyleSheet(Panel.active_tab == "status" and active_css or inactive_css)
  end
  if Panel.tab_btns.map then
    Panel.tab_btns.map:setStyleSheet(Panel.active_tab == "map" and active_css or inactive_css)
  end
end

function Panel.set_tab(tab_name)
  if tab_name ~= "status" and tab_name ~= "map" then return end
  if not Panel.root then Panel.build() end
  if not Panel.visible then
    Panel.visible = true
    setBorderRight(Panel.width)
    Panel.root:show()
  end

  Panel.active_tab = tab_name
  Panel.update_tab_styles()

  if tab_name == "map" then
    if Panel.status_bg then Panel.status_bg:hide() end
    if Panel.status_box then Panel.status_box:hide() end
    Panel.status_bg_hidden = true
    if Panel.map_box then Panel.map_box:show() end
    if XYJ.mapper and XYJ.mapper.on_tab_show then
      XYJ.mapper.on_tab_show(Panel.map_box)
    end
  else
    if XYJ.mapper and XYJ.mapper.on_tab_hide then
      XYJ.mapper.on_tab_hide()
    end
    if Panel.map_box then Panel.map_box:hide() end
    if Panel.status_box then Panel.status_box:show() end
    if Panel.status_bg then Panel.status_bg:show() end
    Panel.status_bg_hidden = false
    Panel.refresh()
  end
end

local function build_task_html()
  local act = XYJ.runner and XYJ.runner.active or nil
  local mod_name = act and act.name or nil
  local dur_str  = act and fmt_dur(os.time() - act.started_at) or "-"

  local badge, title = "#64748b", "当前空闲 · 待机中"
  local line1_lbl, line1_val = "位置", (XYJ.walker and XYJ.walker.last_room) or "-"
  local line2_lbl, line2_val = "提示", "点击下方快捷按钮或输入 #help"
  local line3_lbl, line3_val = "模式", "人工控制 / 随时可启动任务"
  local foot_txt = "急停：#stop  |  面板：#panel on/off"

  if mod_name == "ytg" or mod_name == "lijing" then
    local m = XYJ.mieyao or {}
    local p_lbl = (mod_name == "ytg") and "袁天罡灭妖" or "李靖灭妖"
    if m.state == "WAIT_MANUAL" then
      badge = "#fbbf24"
      title = p_lbl .. " · 等待人工寻怪"
      line1_lbl, line1_val = "区域", (m.target and m.target.region) or "-"
      line2_lbl, line2_val = "目标", m.target and string.format("%s (%s)", m.target.name or "-", m.target.id or "-") or "-"
      line3_lbl, line3_val = "提示", "手动找到/击杀后自动接管续跑"
      foot_txt = string.format("已杀：%d · #stop 取消 | %s", (m.stats and m.stats.killed) or 0, dur_str)
    else
      badge = "#38bdf8"
      title = p_lbl .. " · " .. tostring(m.state or "-")
      line1_lbl, line1_val = "区域", (m.target and m.target.region) or "-"
      line2_lbl, line2_val = "目标", (m.target and m.target.name) or "-"
      line3_lbl, line3_val = "标识", (m.target and m.target.id) or "-"
      foot_txt = string.format("本次已杀：%d  |  耗时：%s", (m.stats and m.stats.killed) or 0, dur_str)
    end
  elseif mod_name == "mp" then
    local mp = XYJ.menpai or {}
    if mp.state == "WAIT_MANUAL" then
      badge = "#fbbf24"
      title = "门派灭妖 · 等待人工寻怪"
      line1_lbl, line1_val = "区域", (mp.target and mp.target.region) or "-"
      line2_lbl, line2_val = "目标", mp.target and string.format("%s (%s)", mp.target.name or "-", mp.target.id or "-") or "-"
      line3_lbl, line3_val = "提示", "手动找到/击杀后自动接管续跑"
      foot_txt = string.format("完成：%d · #stop 取消 | %s", (mp.stats and mp.stats.killed) or 0, dur_str)
    else
      badge = "#c084fc"
      title = "门派灭妖 · " .. tostring(mp.state or "-")
      line1_lbl, line1_val = "区域", (mp.target and mp.target.region) or "-"
      line2_lbl, line2_val = "目标", (mp.target and mp.target.name) or "-"
      line3_lbl, line3_val = "标识", (mp.target and mp.target.id) or "-"
      foot_txt = string.format("本次完成：%d  |  耗时：%s", (mp.stats and mp.stats.killed) or 0, dur_str)
    end
  elseif mod_name == "rulai" then
    badge = "#facc15"
    local r = XYJ.rulai or {}
    title = "灵山如来 · " .. tostring(r.state or "-")
    line1_lbl, line1_val = "区域", (r.target and r.target.region) or "-"
    line2_lbl, line2_val = "目标", r.target and string.format("[%s] %s", r.target.kind or "杀", r.target.name or "-") or "-"
    line3_lbl, line3_val = "标识", (r.target and r.target.id) or "-"
    foot_txt = string.format("本次完成：%d  |  耗时：%s", (r.stats and r.stats.done) or 0, dur_str)
  elseif mod_name == "xue" then
    local x = XYJ.xue or {}
    if x.state == "WAIT_MANUAL" then
      badge = "#fbbf24"
      title = "薛仁贵逃犯 · 等待人工寻怪"
      line1_lbl, line1_val = "地点", (x.target and x.target.region) or "-"
      line2_lbl, line2_val = "逃犯", x.target and string.format("%s (%s)", x.target.name or "-", x.target.id or "-") or "-"
      line3_lbl, line3_val = "提示", "手动找到/击杀后自动砍头交差续跑"
      foot_txt = string.format("交差：%d · #stop 取消 | %s", (x.stats and x.stats.done) or 0, dur_str)
    else
      badge = "#fb7185"
      title = "薛仁贵逃犯 · " .. tostring(x.state or "-")
      line1_lbl, line1_val = "区域", (x.target and x.target.region) or "-"
      line2_lbl, line2_val = "逃犯", (x.target and x.target.name) or "-"
      line3_lbl, line3_val = "标识", (x.target and x.target.id) or "-"
      foot_txt = string.format("交差次数：%d  |  耗时：%s", (x.stats and x.stats.done) or 0, dur_str)
    end
  elseif mod_name == "zk" then
    badge = "#a78bfa"
    local z = XYJ.zhongkui or {}
    title = "钟馗捉鬼 · " .. tostring(z.state or "-")
    line1_lbl, line1_val = "区域", (z.clue and z.clue.region) or "-"
    line2_lbl, line2_val = "线索", (z.clue and z.clue.raw) or "-"
    line3_lbl, line3_val = "方式", "巡逻比对房描 -> burn seal"
    foot_txt = string.format("抓鬼完成：%d  |  耗时：%s", (z.stats and z.stats.done) or 0, dur_str)
  elseif mod_name == "ld" then
    badge = "#34d399"
    local ld = XYJ.liandan or {}
    title = "神农岛炼丹 · " .. tostring(ld.state or "-")
    line1_lbl, line1_val = "地点", "神农岛（药圃 / 炼丹房）"
    line2_lbl, line2_val = "进度", string.format("采药 %d 株 / 成丹 %d 炉", (ld.stats and ld.stats.herbs) or 0, (ld.stats and ld.stats.done) or 0)
    line3_lbl, line3_val = "清怪", string.format("已清百草仙 %d 次", (ld.stats and ld.stats.guards) or 0)
    foot_txt = string.format("累计成丹：%d  |  耗时：%s", (ld.stats and ld.stats.done) or 0, dur_str)
  elseif mod_name == "farm" then
    badge = "#fbbf24"
    local fm = XYJ.farm or {}
    title = ((fm.mode == "gear") and "定点刷穿戴装" or "片区刷金卖装") .. " · " .. tostring(fm.state or "-")
    line1_lbl, line1_val = "片区", fm.cur_zone_key or "长安当铺 / 钱庄结算"
    line2_lbl, line2_val = "目标", (fm.cur_target and fm.cur_target.name) or "路线推进中"
    line3_lbl, line3_val = "标识", (fm.cur_target and fm.cur_target.id) or "-"
    foot_txt = string.format("击杀：%d · 轮次：%d  |  耗时：%s",
      (fm.stats and fm.stats.killed) or 0, (fm.stats and fm.stats.rounds) or 0, dur_str)
  elseif mod_name == "poetry" then
    badge = "#38bdf8"
    local po = XYJ.poetry or {}
    local pst = po.stats or {}
    local pname = (po.mode == "yard2") and "大观园·蘅芜院" or "长安·乐府诗社"
    title = "自动对诗 · " .. tostring(po.state or "-")
    line1_lbl, line1_val = "诗房", pname
    line2_lbl, line2_val = "战绩", string.format("答对 %d 题 (作者 +%d) / 失误 %d", pst.answered or 0, pst.author_ok or 0, pst.wrong or 0)
    line3_lbl, line3_val = "收获", string.format("道行 %d · 潜能 %d · 识字 %d", pst.dx or 0, pst.pot or 0, pst.lit or 0)
    foot_txt = string.format("输入 #poem stop 停止  |  耗时：%s", dur_str)
  elseif mod_name == "duchang" then
    badge = "#fbbf24"
    local dc = XYJ.duchang or {}
    local dst = dc.stats or {}
    local dcfg = dc.cfg or {}
    local rmap = { duchang1 = "押签房", duchang2 = "骨骰房", duchang3 = "斗鸡房", duchang4 = "赛龟房" }
    local rname = rmap[dc.room_key] or "识别中"
    title = "乐坊博彩 · " .. rname
    line1_lbl, line1_val = "进度", string.format("第 %d / %d 局 (%s)", dst.rounds or 0, dcfg.rounds or 0, dc.pending_stop and "待停" or tostring(dc.state or "-"))
    line2_lbl, line2_val = "盈亏", dc.format_net and dc.format_net() or "0"
    line3_lbl, line3_val = "战绩", string.format("胜 %d · 负 %d · 通杀 %d", dst.wins or 0, dst.losses or 0, dst.sweeps or 0)
    foot_txt = string.format("输入 #bet stop 结算后停机  |  耗时：%s", dur_str)
  elseif mod_name == "kf" then
    badge = "#f472b6"
    local kf = XYJ.kaifeng or {}
    title = "开封府任务 · " .. tostring(kf.state or "-")
    line1_lbl, line1_val = "地点", "开封府 / 禹王林 / 皇宫"
    line2_lbl, line2_val = "目标", (kf.plan and kf.plan.desc) or "准备中"
    line3_lbl, line3_val = "阶段", tostring(kf.state or "-")
    foot_txt = string.format("耗时：%s", dur_str)
  elseif mod_name == "baihua" or mod_name == "baihua_go" then
    badge = "#4ade80"
    local b = XYJ.baihua or { state = "RUN", stats = {} }
    local st = b.stats or {}
    title = ((mod_name == "baihua_go") and "前往百花谷" or "百花谷吃花") .. " · " .. tostring(b.state or "-")
    line1_lbl, line1_val = "地点", "蓬莱仙岛 · 百花谷"
    line2_lbl, line2_val = "战绩", string.format("吃花 %d 朵 / 气走 %d 次", st.eaten or 0, st.angry or 0)
    line3_lbl, line3_val = "奖励", Panel.baihua_rewards.last or "-"
    foot_txt = string.format("累计奖励记录：%d  |  耗时：%s", Panel.baihua_rewards.count or 0, dur_str)
  elseif mod_name == "train" then
    badge = "#22c55e"
    local tr = XYJ.train or {}
    title = "自动修炼 · " .. tostring(tr.mode or "-") .. " (" .. tostring(tr.state or "-") .. ")"
    line1_lbl, line1_val = "模式", tostring(tr.mode or "-")
    if tr.mode == "learn" and tr.learn_queue and tr.learn_queue[tr.learn_idx] then
      local cur = tr.learn_queue[tr.learn_idx]
      line2_lbl, line2_val = "技能", string.format("%s -> %d 级", cur.skill, cur.target)
      line3_lbl, line3_val = "师父", string.format("%s (当前 %d 级)", tr.master_id or "?", (tr.skills_cache and tr.skills_cache[cur.skill]) or 0)
    elseif tr.mode == "read" then
      line2_lbl, line2_val = "书目", tostring(tr.book_id or "-")
      line3_lbl, line3_val = "次数", string.format("已读 %d 次", (tr.stats and tr.stats.read_n) or 0)
    else
      line2_lbl, line2_val = "项目", (tr.mode == "dz") and "打坐涨内力" or "冥思涨法力"
      line3_lbl, line3_val = "目标", tr.target_val and tostring(tr.target_val) or "直至瓶颈"
    end
    foot_txt = string.format("耗时：%s", dur_str)
  elseif mod_name == "fight" then
    badge = "#fb923c"
    local c = XYJ.combat or {}
    title = "半自动战斗 · 交战中"
    line1_lbl, line1_val = "地点", (XYJ.walker and XYJ.walker.last_room) or "当前房间"
    line2_lbl, line2_val = "目标", tostring(c.target or "-")
    line3_lbl, line3_val = "策略", "自动出招 / 追击 / 战中回血"
    foot_txt = string.format("耗时：%s", dur_str)
  elseif XYJ.recovery and XYJ.recovery.active then
    badge = "#2dd4bf"
    title = "自动恢复 · 进行中"
    line1_lbl, line1_val = "地点", (XYJ.walker and XYJ.walker.last_room) or "当前房间"
    line2_lbl, line2_val = "内容", "自动疗伤 / 回血 / 打坐 / 冥思"
    line3_lbl, line3_val = "停止", "输入 #rec stop 或 #stop"
    foot_txt = "满状态后自动结束"
  end

  local v1 = html_escape(trunc_utf8(tostring(line1_val), 22))
  local v2 = html_escape(trunc_utf8(tostring(line2_val), 22))
  local v3 = html_escape(trunc_utf8(tostring(line3_val), 24))
  local ft = html_escape(trunc_utf8(tostring(foot_txt), 34))

  return string.format(
    "<div style='margin:0; padding:0; line-height:142%%;'>" ..
    "<span style='color:%s; font-size:15px; font-weight:700;'>● %s</span><br>" ..
    "<span style='font-size:13px;'>" ..
    "<span style='color:#94a3b8;'>%s：</span><span style='color:#7dd3fc;'>%s</span><br>" ..
    "<span style='color:#94a3b8;'>%s：</span><span style='color:#fde047; font-weight:600;'>%s</span><br>" ..
    "<span style='color:#94a3b8;'>%s：</span><span style='color:#e2e8f0;'>%s</span><br>" ..
    "<span style='color:#94a3b8; font-size:12px;'>%s</span>" ..
    "</span></div>",
    badge, html_escape(trunc_utf8(title, 22)),
    line1_lbl, v1,
    line2_lbl, v2,
    line3_lbl, v3,
    ft
  )
end

local function build_stats_html()
  local c_my   = (XYJ.mieyao   and XYJ.mieyao.stats   and XYJ.mieyao.stats.killed) or 0
  local c_mp   = (XYJ.menpai   and XYJ.menpai.stats   and XYJ.menpai.stats.killed) or 0
  local c_rl   = (XYJ.rulai    and XYJ.rulai.stats    and XYJ.rulai.stats.done)    or 0
  local c_xue  = (XYJ.xue      and XYJ.xue.stats      and XYJ.xue.stats.done)      or 0
  local c_zk   = (XYJ.zhongkui and XYJ.zhongkui.stats and XYJ.zhongkui.stats.done) or 0
  local c_ld   = (XYJ.liandan  and XYJ.liandan.stats  and XYJ.liandan.stats.done)  or 0
  local c_fm   = (XYJ.farm     and XYJ.farm.stats     and XYJ.farm.stats.killed)   or 0
  local c_bh   = (XYJ.baihua   and XYJ.baihua.stats   and XYJ.baihua.stats.eaten)  or 0

  return string.format(
    "<div style='margin:0; padding:0; line-height:150%%; font-size:13px;'>" ..
    "<span style='color:#94a3b8;'>累计战绩</span>&nbsp;&nbsp;" ..
    "<span style='color:#cbd5e1;'>灭妖 <b style='color:#38bdf8;'>%d</b></span>&nbsp;&nbsp;" ..
    "<span style='color:#cbd5e1;'>师门 <b style='color:#c084fc;'>%d</b></span>&nbsp;&nbsp;" ..
    "<span style='color:#cbd5e1;'>如来 <b style='color:#facc15;'>%d</b></span>&nbsp;&nbsp;" ..
    "<span style='color:#cbd5e1;'>逃犯 <b style='color:#fb7185;'>%d</b></span><br>" ..
    "<span style='color:#94a3b8;'>日常收益</span>&nbsp;&nbsp;" ..
    "<span style='color:#cbd5e1;'>捉鬼 <b style='color:#a78bfa;'>%d</b></span>&nbsp;&nbsp;" ..
    "<span style='color:#cbd5e1;'>炼丹 <b style='color:#34d399;'>%d</b></span>&nbsp;&nbsp;" ..
    "<span style='color:#cbd5e1;'>刷金 <b style='color:#fbbf24;'>%d</b></span>&nbsp;&nbsp;" ..
    "<span style='color:#cbd5e1;'>吃花 <b style='color:#4ade80;'>%d</b></span>" ..
    "</div>",
    c_my, c_mp, c_rl, c_xue,
    c_zk, c_ld, c_fm, c_bh
  )
end

function Panel.refresh()
  if not Panel.visible or not Panel.root then return end
  local w = Panel.widgets
  local d = XYJ.status and XYJ.status.data or {}

  local synced = (d.updated_at and d.updated_at > 0) or (d.exp and d.exp > 0)
  local title_name
  if d.name and d.name ~= "" then
    title_name = d.name
  elseif synced then
    title_name = (d.id and d.id ~= "") and d.id or "角色已同步"
  else
    title_name = "未同步"
  end
  local id_part    = (d.id and d.id ~= "" and d.id ~= title_name) and (" (" .. d.id .. ")") or ""
  local name_color = synced and "#38bdf8" or "#fbbf24"
  local sync_badge = synced and "<span style='color:#34d399; font-size:12px;'>[已同步]</span>"
                             or "<span style='color:#fbbf24; font-size:12px;'>[请点同步]</span>"
  local family     = (d.family and d.family ~= "") and d.family or "-"

  w.header:echo(string.format(
    "<div style='margin:0; padding:0; line-height:145%%;'>" ..
    "<span style='color:%s; font-size:16px; font-weight:700;'>%s</span>" ..
    "<span style='color:#94a3b8; font-size:12px;'>%s</span>&nbsp;&nbsp;%s<br>" ..
    "<span style='color:#cbd5e1; font-size:12px;'>门派：<b style='color:#e2e8f0;'>%s</b>" ..
    "&nbsp;&nbsp;|&nbsp;&nbsp;武学：<b style='color:#fde047;'>%s</b></span>" ..
    "</div>",
    name_color, html_escape(title_name), html_escape(id_part), sync_badge,
    html_escape(family), fmt_num(d.exp or 0)
  ))

  local max_kee   = math.max(1, d.max_kee   or 1)
  local max_sen   = math.max(1, d.max_sen   or 1)
  local max_force = math.max(1, d.max_force or 1)
  local max_mana  = math.max(1, d.max_mana  or 1)

  w.g_kee:setValue(math.min(d.kee or 0, max_kee), max_kee,
    gauge_html(string.format("气血  %d / %d (%d%%)", d.kee or 0, d.eff_kee or 0, d.kee_eff_pct or 100)))
  w.g_sen:setValue(math.min(d.sen or 0, max_sen), max_sen,
    gauge_html(string.format("精神  %d / %d (%d%%)", d.sen or 0, d.eff_sen or 0, d.sen_eff_pct or 100)))
  w.g_force:setValue(math.min(d.force or 0, max_force), max_force,
    gauge_html(string.format("内力  %d / %d (+%d)", d.force or 0, d.max_force or 0, d.force_factor or 0)))
  w.g_mana:setValue(math.min(d.mana or 0, max_mana), max_mana,
    gauge_html(string.format("法力  %d / %d (+%d)", d.mana or 0, d.max_mana or 0, d.mana_factor or 0)))

  local food_c  = ((d.food or 0) < 60 and synced) and "#fbbf24" or "#f8fafc"
  local water_c = ((d.water or 0) < 60 and synced) and "#fbbf24" or "#f8fafc"
  w.food_box:echo(string.format(
    "<span style='font-size:13px;'>" ..
    "<span style='color:#94a3b8;'>食物：</span><span style='color:%s; font-weight:700;'>%d/%d</span>" ..
    "&nbsp;&nbsp;&nbsp;&nbsp;" ..
    "<span style='color:#94a3b8;'>饮水：</span><span style='color:%s; font-weight:700;'>%d/%d</span>" ..
    "&nbsp;&nbsp;&nbsp;&nbsp;" ..
    "<span style='color:#94a3b8;'>潜能：</span><span style='color:#4ade80; font-weight:700;'>%s</span>" ..
    "</span>",
    food_c, d.food or 0, d.max_food or 0,
    water_c, d.water or 0, d.max_water or 0,
    fmt_num(d.potential or 0)
  ))

  w.task_box:echo(build_task_html())
  w.stats_box:echo(build_stats_html())
end

function Panel.set_visible(flag)
  local show = (flag == true)
  if show then
    if not Panel.root then
      Panel.build()
      XYJ.log("INFO", "[UI] 信息面板已显示")
      return
    end
    Panel.visible = true
    setBorderRight(Panel.width)
    Panel.root:show()
    Panel.set_tab(Panel.active_tab or "status")
    XYJ.log("INFO", "[UI] 信息面板已显示")
  else
    Panel.visible = false
    if XYJ.mapper and XYJ.mapper.on_tab_hide then
      XYJ.mapper.on_tab_hide()
    end
    if Panel.root then pcall(function() Panel.root:hide() end) end
    setBorderRight(0)
    XYJ.log("INFO", "[UI] 信息面板已隐藏")
  end
end

function Panel.toggle()
  Panel.set_visible(not Panel.visible)
end

-- 捕获吃花期间获得的道行/潜能/上限等奖励文案
XYJ.reg_trigger(tempRegexTrigger("(?:你的道行增加了|你得到了|道行增加了|潜能增加了|内力上限增加了|法力上限增加了|精神上限增加了|气血上限增加了)(.+)", function()
  if XYJ.runner and XYJ.runner.is_running("baihua") then
    Panel.baihua_rewards.count = Panel.baihua_rewards.count + 1
    Panel.baihua_rewards.last  = line:gsub("^%s+", ""):gsub("%s+$", "")
    Panel.refresh()
  end
end))

Panel.build()
XYJ.events.on("hp:updated", function() Panel.refresh() end)
XYJ.events.on("bot:stop",   function() Panel.refresh() end)

local function tick_refresh()
  Panel.refresh()
  Panel.timer = XYJ.reg_timer(tempTimer(1.5, tick_refresh))
  _G._XYJ_PANEL_TIMER = Panel.timer
end
Panel.timer = XYJ.reg_timer(tempTimer(1.5, tick_refresh))
_G._XYJ_PANEL_TIMER = Panel.timer

return Panel
