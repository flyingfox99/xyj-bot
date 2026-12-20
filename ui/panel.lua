-- ~/xyj-bot/ui/panel.lua
-- Mudlet Geyser 右侧停靠信息面板（精简实战版）
local Panel = {
  visible        = true,
  width          = 360,
  root           = nil,
  widgets        = {},
  timer          = nil,
  baihua_rewards = { count = 0, last = "-" },
}

local FONT_UI = '"PingFang SC", "Hiragino Sans GB", "Microsoft YaHei", sans-serif'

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

local function gauge_html(text)
  return string.format(
    "<span style='font-family:%s; font-size:15px; font-weight:700; color:#f8fafc;'>&nbsp;%s</span>",
    FONT_UI, text
  )
end

local function make_gauge(parent, name, y_px, fg_color, bg_color)
  local g = Geyser.Gauge:new({
    name   = name,
    x      = "12px",
    y      = y_px .. "px",
    width  = "-12px",
    height = "30px",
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

local function make_btn(parent, name, x_pct, y_px, w_pct, label, bg, hover, fn)
  local b = Geyser.Label:new({
    name   = name,
    x      = x_pct,
    y      = y_px .. "px",
    width  = w_pct,
    height = "40px",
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
    }
  ]], bg, FONT_UI, hover))
  b:echo(string.format(
    "<center><span style='font-family:%s; font-size:15px; font-weight:700; color:#f8fafc;'>%s</span></center>",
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

  local bg = Geyser.Label:new({
    name = pfx .. "bg", x = 0, y = 0, width = "100%", height = "100%",
  }, root)
  bg:setStyleSheet("background-color: #0f172a; border-left: 2px solid #334155;")

  -- 1. 顶部角色标题栏 (y: 12..58)
  local header = Geyser.Label:new({
    name = pfx .. "hdr", x = "12px", y = "12px", width = "-12px", height = "46px",
  }, root)
  header:setStyleSheet(string.format([[
    QLabel {
      background-color: #1e293b;
      color: #e2e8f0;
      border-radius: 6px;
      border: 1px solid #334155;
      padding: 6px 12px;
      font-family: %s;
      qproperty-alignment: 'AlignVCenter | AlignLeft';
    }
  ]], FONT_UI))

  -- 2. 四维进度条 (y: 68..212)
  local g_kee   = make_gauge(root, pfx .. "kee",   68,  "#dc2626", "#3f1d1d")
  local g_sen   = make_gauge(root, pfx .. "sen",   106, "#2563eb", "#172554")
  local g_force = make_gauge(root, pfx .. "force", 144, "#d97706", "#422006")
  local g_mana  = make_gauge(root, pfx .. "mana",  182, "#7c3aed", "#2e1065")

  -- 3. 食水状态条 (y: 222..266)
  local food_box = Geyser.Label:new({
    name = pfx .. "food", x = "12px", y = "222px", width = "-12px", height = "44px",
  }, root)
  food_box:setStyleSheet(string.format([[
    QLabel {
      background-color: #1e293b;
      color: #cbd5e1;
      border-radius: 6px;
      border: 1px solid #334155;
      padding: 6px 12px;
      font-family: %s;
      qproperty-alignment: 'AlignVCenter | AlignLeft';
    }
  ]], FONT_UI))

  -- 4. 吃花统计卡片 (y: 276..390)
  local baihua_box = Geyser.Label:new({
    name = pfx .. "baihua", x = "12px", y = "276px", width = "-12px", height = "114px",
  }, root)
  baihua_box:setStyleSheet(string.format([[
    QLabel {
      background-color: #1e293b;
      color: #e2e8f0;
      border-radius: 6px;
      border: 1px solid #334155;
      padding: 10px 12px;
      font-family: %s;
      qproperty-alignment: 'AlignTop | AlignLeft';
    }
  ]], FONT_UI))

  -- 5. 杀怪信息卡片 (y: 400..560)
  local hunt_box = Geyser.Label:new({
    name = pfx .. "hunt", x = "12px", y = "400px", width = "-12px", height = "160px",
  }, root)
  hunt_box:setStyleSheet(string.format([[
    QLabel {
      background-color: #1e293b;
      color: #e2e8f0;
      border-radius: 6px;
      border: 1px solid #334155;
      padding: 10px 12px;
      font-family: %s;
      qproperty-alignment: 'AlignTop | AlignLeft';
    }
  ]], FONT_UI))

  -- 6. 底部 4 个快捷控制按钮 (y: 572..662)
  make_btn(root, pfx .. "b_sync", "4%",  572, "44%", "同步 #sync", "#334155", "#475569", function()
    XYJ.sender.send_batch({ "score", "skills", "enable", "hp" })
  end)
  make_btn(root, pfx .. "b_rec",  "52%", 572, "44%", "恢复 #rec",  "#0f766e", "#115e59", function()
    if XYJ.recovery then XYJ.recovery.start() end
  end)
  make_btn(root, pfx .. "b_help", "4%",  622, "44%", "帮助 #help", "#334155", "#475569", function()
    if XYJ.help then XYJ.help.show() end
  end)
  make_btn(root, pfx .. "b_stop", "52%", 622, "44%", "急停 #stop", "#b91c1c", "#991b1b", function()
    XYJ.stop_all("面板一键急停")
  end)

  Panel.widgets = {
    header     = header,
    g_kee      = g_kee,
    g_sen      = g_sen,
    g_force    = g_force,
    g_mana     = g_mana,
    food_box   = food_box,
    baihua_box = baihua_box,
    hunt_box   = hunt_box,
  }
  Panel.visible = true
  Panel.refresh()
end

local function build_baihua_html()
  local act = XYJ.runner and XYJ.runner.active or nil
  local is_bh = act and (act.name == "baihua" or act.name == "baihua_go")
  local b = XYJ.baihua or { state = "IDLE", stats = {} }
  local stats = b.stats or {}
  local badge = is_bh and "#10b981" or "#64748b"
  local state_txt = is_bh and tostring(b.state or "运行中") or "待机"

  local last_r = Panel.baihua_rewards.last or "-"
  if #last_r > 54 then last_r = last_r:sub(1, 51) .. "..." end

  return string.format(
    "<div style='line-height:148%%;'>" ..
    "<span style='color:%s; font-size:15px; font-weight:700;'>■ 吃花统计</span>" ..
    "&nbsp;&nbsp;<span style='color:#94a3b8; font-size:13px;'>[%s]</span><br>" ..
    "<span style='font-size:14px;'>" ..
    "<span style='color:#94a3b8;'>次数：</span><b style='color:#4ade80;'>%d</b> 朵" ..
    "&nbsp;&nbsp;|&nbsp;&nbsp;<span style='color:#94a3b8;'>气走：</span>%d 次<br>" ..
    "<span style='color:#94a3b8;'>奖励：</span><span style='color:#fde047;'>%s</span>" ..
    "</span></div>",
    badge, state_txt,
    stats.eaten or 0, stats.angry or 0,
    last_r
  )
end

local function build_hunt_html()
  local act = XYJ.runner and XYJ.runner.active or nil
  local mod_name = act and act.name or nil
  local dur_str  = act and fmt_dur(os.time() - act.started_at) or "-"

  local badge = "#64748b"
  local title = "杀怪信息 · 空闲"
  local region, cn_name, en_id = "-", "-", "-"
  local killed = 0

  if XYJ.mieyao and XYJ.mieyao.stats then killed = killed + (XYJ.mieyao.stats.killed or 0) end
  if XYJ.menpai and XYJ.menpai.stats then killed = killed + (XYJ.menpai.stats.killed or 0) end
  if XYJ.rulai    and XYJ.rulai.stats    then killed = killed + (XYJ.rulai.stats.done or 0) end
  if XYJ.xue      and XYJ.xue.stats      then killed = killed + (XYJ.xue.stats.done or 0) end
  if XYJ.zhongkui and XYJ.zhongkui.stats then killed = killed + (XYJ.zhongkui.stats.done or 0) end
  if XYJ.liandan  and XYJ.liandan.stats  then killed = killed + (XYJ.liandan.stats.done or 0) end
  if XYJ.farm     and XYJ.farm.stats     then killed = killed + (XYJ.farm.stats.killed or 0) end

  if mod_name == "ytg" or mod_name == "lijing" then
    badge = "#38bdf8"
    local m = XYJ.mieyao
    title = ((mod_name == "ytg") and "袁天罡灭妖" or "李靖灭妖") .. " · " .. tostring(m.state)
    if m.target then
      region  = m.target.region or "-"
      cn_name = m.target.name or "-"
      en_id   = m.target.id or "-"
    end
  elseif mod_name == "mp" then
    badge = "#a855f7"
    local mp = XYJ.menpai
    title = "门派灭妖 · " .. tostring(mp.state)
    if mp.target then
      region  = mp.target.region or "-"
      cn_name = mp.target.name or "-"
      en_id   = mp.target.id or "-"
    end
  elseif mod_name == "rulai" then
    badge = "#eab308"
    local r = XYJ.rulai
    title = "灵山如来 · " .. tostring(r.state)
    if r.target then
      region  = r.target.region or "-"
      cn_name = string.format("[%s] %s", r.target.kind or "杀", r.target.name or "-")
      en_id   = r.target.id or "-"
    end
  elseif mod_name == "xue" then
    badge = "#f43f5e"
    local x = XYJ.xue
    title = "薛仁贵逃犯 · " .. tostring(x.state)
    if x.target then
      region  = x.target.region or "-"
      cn_name = x.target.name or "-"
      en_id   = x.target.id or "-"
    end
  elseif mod_name == "zk" then
    badge = "#8b5cf6"
    local z = XYJ.zhongkui
    title = "钟馗捉鬼 · " .. tostring(z.state)
    if z.clue then
      region  = z.clue.region or "-"
      cn_name = z.clue.raw or "-"
      en_id   = "burn seal"
    end
  elseif mod_name == "ld" then
    badge = "#10b981"
    local ld = XYJ.liandan
    title   = "神农炼丹 · " .. tostring(ld.state)
    region  = "神农岛"
    cn_name = string.format("成丹 %d 炉 / 采药 %d 株", ld.stats.done or 0, ld.stats.herbs or 0)
    en_id   = "liandan"
  elseif mod_name == "farm" then
    badge = "#f59e0b"
    local fm = XYJ.farm
    title   = ((fm.mode == "gear") and "定点刷装" or "片区刷金") .. " · " .. tostring(fm.state)
    region  = fm.cur_zone_key or "长安结算"
    cn_name = (fm.cur_target and fm.cur_target.name) or string.format("累计 %d 轮", fm.stats.rounds or 0)
    en_id   = (fm.cur_target and fm.cur_target.id) or "farm"
  elseif mod_name == "kf" then
    badge = "#ec4899"
    local kf = XYJ.kaifeng
    title = "开封府 · " .. tostring(kf.state)
    if kf.plan and kf.plan.desc then
      cn_name = kf.plan.desc
    end
  elseif mod_name == "train" then
    badge = "#22c55e"
    local tr = XYJ.train
    title = "修炼模式 · " .. tostring(tr.mode or "-") .. " (" .. tostring(tr.state) .. ")"
    if tr.mode == "learn" and tr.learn_queue[tr.learn_idx] then
      local cur = tr.learn_queue[tr.learn_idx]
      cn_name = string.format("师父 %s · %s -> %d", tr.master_id or "?", cur.skill, cur.target)
      en_id   = string.format("当前 %d 级", tr.skills_cache[cur.skill] or 0)
    elseif tr.mode == "read" then
      cn_name = "读书：" .. tostring(tr.book_id)
      en_id   = string.format("已读 %d 次", tr.stats.read_n or 0)
    elseif tr.mode == "dz" or tr.mode == "ms" then
      cn_name = (tr.mode == "dz") and "打坐涨内力" or "冥思涨法力"
      en_id   = string.format("目标：%s", tr.target_val and tostring(tr.target_val) or "直至瓶颈")
    end

  elseif mod_name == "fight" then
    badge = "#f97316"
    local c = XYJ.combat
    title   = "战斗辅助 · 进行中"
    region  = "当前房间"
    en_id   = tostring(c.target or "-")
  elseif XYJ.recovery and XYJ.recovery.active then
    badge = "#14b8a6"
    title = "自动恢复 · 进行中"
  end

  return string.format(
    "<div style='line-height:148%%;'>" ..
    "<span style='color:%s; font-size:15px; font-weight:700;'>■ %s</span><br>" ..
    "<span style='font-size:14px;'>" ..
    "<span style='color:#94a3b8;'>地点：</span><span style='color:#93c5fd;'>%s</span><br>" ..
    "<span style='color:#94a3b8;'>怪名：</span><span style='color:#fca5a5; font-weight:600;'>%s</span><br>" ..
    "<span style='color:#94a3b8;'>英文：</span><span style='color:#e2e8f0;'>%s</span><br>" ..
    "<span style='color:#94a3b8; font-size:13px;'>累计击杀：<b style='color:#f8fafc;'>%d</b> &nbsp;|&nbsp; 时长：%s</span>" ..
    "</span></div>",
    badge, title, region, cn_name, en_id, killed, dur_str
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
  local name_color = synced and "#38bdf8" or "#f59e0b"
  local family     = (d.family and d.family ~= "") and d.family or "-"

  w.header:echo(string.format(
    "<span style='color:%s; font-size:18px; font-weight:700;'>%s</span>" ..
    "&nbsp;&nbsp;<span style='color:#cbd5e1; font-size:14px;'>[%s]</span>",
    name_color, title_name, family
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

  w.food_box:echo(string.format(
    "<span style='font-size:15px;'>" ..
    "<span style='color:#94a3b8;'>食物：</span><span style='color:#f8fafc; font-weight:600;'>%d/%d</span>" ..
    "&nbsp;&nbsp;&nbsp;&nbsp;" ..
    "<span style='color:#94a3b8;'>饮水：</span><span style='color:#f8fafc; font-weight:600;'>%d/%d</span>" ..
    "</span>",
    d.food or 0, d.max_food or 0, d.water or 0, d.max_water or 0
  ))

  w.baihua_box:echo(build_baihua_html())
  w.hunt_box:echo(build_hunt_html())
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
end
Panel.timer = XYJ.reg_timer(tempTimer(1.5, tick_refresh))

return Panel