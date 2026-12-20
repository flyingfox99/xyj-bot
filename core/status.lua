-- ~/xyj-bot/core/status.lua
local Status = {
  data = {
    kee = 0, eff_kee = 0, max_kee = 0, kee_eff_pct = 100,
    sen = 0, eff_sen = 0, max_sen = 0, sen_eff_pct = 100,
    force = 0, max_force = 0, force_pct = 100, force_factor = 0,
    mana = 0, max_mana = 0, mana_pct = 100, mana_factor = 0,
    food = 0, max_food = 100,
    water = 0, max_water = 100,
    exp = 0, daoxing_str = "", pot = 0, bellicosity = 0,
    family = "",
    updated_at = 0,
    daoxing_years = 0,
  }
}

local CN_DIGIT = { ["零"]=0, ["一"]=1, ["二"]=2, ["两"]=2, ["三"]=3, ["四"]=4, ["五"]=5, ["六"]=6, ["七"]=7, ["八"]=8, ["九"]=9 }
local CN_UNIT  = { ["十"]=10, ["百"]=100, ["千"]=1000 }

local function parse_cn_section(s)
  local total, cur = 0, 0
  for ch in s:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
    if CN_DIGIT[ch] then
      cur = CN_DIGIT[ch]
    elseif CN_UNIT[ch] then
      local u = CN_UNIT[ch]
      if cur == 0 and u == 10 then cur = 1 end
      total = total + cur * u
      cur = 0
    end
  end
  return total + cur
end

local function parse_daoxing_years(str)
  if not str or str == "" or str:find("没有道行") then return 0 end
  local y_part = str:match("^(.-)年")
  if not y_part then return 0 end
  local wan, rest = y_part:match("^(.-)万(.*)$")
  if wan then
    return parse_cn_section(wan) * 10000 + parse_cn_section(rest)
  end
  return parse_cn_section(y_part)
end

local function calc_max(eff, pct)
  if pct and pct > 0 then
    return math.floor(eff * 100 / pct + 0.5)
  end
  return eff
end

-- hp 第1行：气血 + 内力
XYJ.reg_trigger(tempRegexTrigger(
  "气血：\\s*(\\d+)\\s*/\\s*(\\d+)\\s*\\(\\s*(\\d+)%\\)\\s+内力：\\s*(\\d+)\\s*/\\s*(\\d+)\\s*\\(\\s*(\\d+)%\\)\\s*\\(\\+(\\d+)\\)",
  function()
    local d = Status.data
    d.kee          = tonumber(matches[2]) or 0
    d.eff_kee      = tonumber(matches[3]) or 0
    d.kee_eff_pct  = tonumber(matches[4]) or 100
    d.max_kee      = calc_max(d.eff_kee, d.kee_eff_pct)
    d.force        = tonumber(matches[5]) or 0
    d.max_force    = tonumber(matches[6]) or 0
    d.force_pct    = tonumber(matches[7]) or 100
    d.force_factor = tonumber(matches[8]) or 0
  end
))

-- hp 第2行：精神 + 法力
XYJ.reg_trigger(tempRegexTrigger(
  "精神：\\s*(\\d+)\\s*/\\s*(\\d+)\\s*\\(\\s*(\\d+)%\\)\\s+法力：\\s*(\\d+)\\s*/\\s*(\\d+)\\s*\\(\\s*(\\d+)%\\)\\s*\\(\\+(\\d+)\\)",
  function()
    local d = Status.data
    d.sen         = tonumber(matches[2]) or 0
    d.eff_sen     = tonumber(matches[3]) or 0
    d.sen_eff_pct = tonumber(matches[4]) or 100
    d.max_sen     = calc_max(d.eff_sen, d.sen_eff_pct)
    d.mana        = tonumber(matches[5]) or 0
    d.max_mana    = tonumber(matches[6]) or 0
    d.mana_pct    = tonumber(matches[7]) or 100
    d.mana_factor = tonumber(matches[8]) or 0
  end
))

-- hp 第3行：食物 + 武学
XYJ.reg_trigger(tempRegexTrigger(
  "食物：\\s*(\\d+)\\s*/\\s*(\\d+)\\s+武学：\\s*(\\d+)",
  function()
    local d = Status.data
    d.food     = tonumber(matches[2]) or 0
    d.max_food = tonumber(matches[3]) or 100
    d.exp      = tonumber(matches[4]) or 0
  end
))

-- hp 第4行：饮水 + 道行
XYJ.reg_trigger(tempRegexTrigger(
  "饮水：\\s*(\\d+)\\s*/\\s*(\\d+)\\s+道行：\\s*(.+)$",
  function()
    local d = Status.data
    d.water       = tonumber(matches[2]) or 0
    d.max_water   = tonumber(matches[3]) or 100
    d.daoxing_str = matches[4]:gsub("^%s+", ""):gsub("%s+$", "")
    d.daoxing_years = parse_daoxing_years(d.daoxing_str)
  end
))

-- hp 第5行：潜能 + 杀气（作为一次 hp 采集完成的信号）
XYJ.reg_trigger(tempRegexTrigger(
  "潜能：\\s*(-?\\d+)\\s+杀气：\\s*(\\d+)",
  function()
    local d = Status.data
    d.pot         = tonumber(matches[2]) or 0
    d.bellicosity = tonumber(matches[3]) or 0
    d.updated_at  = os.time()
    XYJ.events.emit("hp:updated", d)
  end
))

-- score 门派抓取（兼容 2026 76 列「门    派：[xxx]」与旧版「门派：[xxx]」）
XYJ.reg_trigger(tempRegexTrigger(
  "门\\s*派：\\[([^\\]]+)\\]",
  function()
    Status.data.family = matches[2]:gsub("^%s+", ""):gsub("%s+$", "")
    XYJ.events.emit("score:updated", Status.data)
  end
))

-- 解析角色名与英文 ID（兼容 2026「 职    称：xxx(id)」与旧版「你现在的职称：xxx(id)」）
XYJ.reg_trigger(tempRegexTrigger("(?:你现在的)?职\\s*称：(.+?)\\(([A-Za-z0-9_]+)\\)", function()
  local raw = matches[2]:gsub("　", " "):gsub("^%s+", ""):gsub("%s+$", "")
  Status.data.name = raw:match("([^%s]+)$") or raw
  Status.data.id   = matches[3]:lower()
  Status.data.updated_at = os.time()
  if XYJ.ui and XYJ.ui.refresh then XYJ.ui.refresh() end
end))

-- 计算去除 <color> 标签后的 UTF-8 视觉宽度（ASCII 计 1，中文等宽字符计 2）
local function vis_width(s)
  local plain = s:gsub("<[^>]+>", "")
  local w, i, len = 0, 1, #plain
  while i <= len do
    local b = plain:byte(i)
    if b < 128 then
      w = w + 1
      i = i + 1
    elseif b >= 240 then
      w = w + 2
      i = i + 4
    elseif b >= 224 then
      w = w + 2
      i = i + 3
    elseif b >= 192 then
      w = w + 2
      i = i + 2
    else
      i = i + 1
    end
  end
  return w
end

local function pad_col(s, width)
  local pad = width - vis_width(s)
  if pad < 2 then pad = 2 end
  return s .. string.rep(" ", pad)
end

function Status.summary()
  local d = Status.data
  local function pct_color(cur, maxv)
    if not maxv or maxv <= 0 then return "white" end
    local r = cur / maxv
    if r >= 0.8 then return "green" elseif r >= 0.4 then return "yellow" else return "red" end
  end

  local kc = pct_color(d.kee, d.eff_kee)
  local sc = pct_color(d.sen, d.eff_sen)
  local fc = pct_color(d.force, d.max_force)
  local mc = pct_color(d.mana, d.max_mana)
  local LEFT_W = 38 -- 左列固定视觉宽度，给道行与气血留足余量

  local function row(left, right)
    return "  " .. pad_col(left, LEFT_W) .. right
  end

  local out = table.concat({
    "\n<cyan>──────────────────────────────【角色实时档案】──────────────────────────────<reset>",
    string.format("  门派：<yellow>%s<reset>", d.family ~= "" and d.family or "未同步"),
    row(
      string.format("食物：<white>%d/%d<reset>", d.food, d.max_food),
      string.format("饮水：<white>%d/%d<reset>", d.water, d.max_water)
    ),
    row(
      string.format("气血：<%s>%d/%d<reset> (上限%d%%)", kc, d.kee, d.eff_kee, d.kee_eff_pct),
      string.format("内力：<%s>%d/%d<reset> (+%d)", fc, d.force, d.max_force, d.force_factor)
    ),
    row(
      string.format("精神：<%s>%d/%d<reset> (上限%d%%)", sc, d.sen, d.eff_sen, d.sen_eff_pct),
      string.format("法力：<%s>%d/%d<reset> (+%d)", mc, d.mana, d.max_mana, d.mana_factor)
    ),
    row(
      string.format("道行：<cyan>%s<reset>", d.daoxing_str ~= "" and d.daoxing_str or "未同步"),
      string.format("武学：<white>%d<reset>", d.exp)
    ),
    row(
      string.format("潜能：<green>%d<reset>", d.pot),
      string.format("杀气：<white>%d<reset>", d.bellicosity)
    ),
    "<cyan>────────────────────────────────────────────────────────────────────────────<reset>\n"
  }, "\n")

  tempTimer(0, function() cecho(out) end)
end

return Status
