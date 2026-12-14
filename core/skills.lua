-- ~/xyj-bot/core/skills.lua
local Skills = {
  list = {},       -- [skill_id] = { cn = "太乙仙法", lvl = 200, exp = 1234, enabled = true }
  cn_to_id = {},   -- ["太乙仙法"] = "taiyi"
  enabled = {},    -- [base_type] = { id = "taiyi", cn = "太乙仙法", eff = 300 }
  capturing_skills = false,
  capturing_enable = false,
}

-- 五庄观 + 方寸山核心招式定义表（基于服务端源码）
Skills.catalog = {
  -- 五庄观
  { cmd = "cast zhenhuo",      role = "burst",   skill = "taiyi",         min = 50,  req_enable = { spells = "taiyi" }, family = { "五庄观" }, mana = 100, force = 100 },
  { cmd = "cast baxian",       role = "burst",   skill = "taiyi",         min = 20,  req_enable = { spells = "taiyi" }, family = { "五庄观" }, mana = 200, sen = 10 },
  { cmd = "cast sanqing",      role = "summon",  skill = "taiyi",         min = 80,  req_enable = { spells = "taiyi" }, family = { "五庄观" }, mana = 1000, sen = 500 },
  { cmd = "cast qimen",        role = "escape",  skill = "taiyi",         min = 60,  req_enable = { spells = "taiyi" }, family = { "五庄观" }, mana = 400, sen = 100 },
  { cmd = "perform sanqing",   role = "burst",   skill = "sanqing-jian",  min = 60,  req_enable = { sword = "sanqing-jian" }, family = nil, force = 300 },
  { cmd = "perform jianmang",  role = "buff",    skill = "sanqing-jian",  min = 160, req_enable = { sword = "sanqing-jian", force = "zhenyuan-force", spells = "taiyi" }, family = nil, force = 200 },
  { cmd = "perform jianzhang", role = "burst",   skill = "sanqing-jian",  min = 100, req_enable = { sword = "sanqing-jian", force = "zhenyuan-force", unarmed = "wuxing-quan" }, family = { "五庄观" }, force = 150 },
  { cmd = "perform juejian",   role = "burst",   skill = "sanqing-jian",  min = 120, req_enable = { sword = "sanqing-jian", force = "zhenyuan-force" }, family = { "五庄观" }, force = 500, sen = 100 },
  { cmd = "perform zouxiao",   role = "control", skill = "xiaofeng-sword",min = 50,  req_enable = { sword = "xiaofeng-sword", force = "zhenyuan-force" }, family = { "五庄观" }, force = 200, sen = 200 },
  { cmd = "perform huichang",  role = "burst",   skill = "xiaofeng-sword",min = 100, req_enable = { sword = "xiaofeng-sword", parry = "xiaofeng-sword" }, family = { "五庄观" }, force = 1000 },
  -- 方寸山三星洞
  { cmd = "cast dingshen",     role = "control", skill = "spells",        min = 100, req_enable = { spells = "dao" }, family = { "方寸山三星洞", "陷空山无底洞" }, mana = 500 },
  { cmd = "cast thunder",      role = "burst",   skill = "dao",           min = 1,   req_enable = { spells = "dao" }, family = { "方寸山三星洞", "陷空山无底洞" }, mana = 100, sen = 100 },
  { cmd = "cast light",        role = "burst",   skill = "dao",           min = 1,   req_enable = { spells = "dao" }, family = { "方寸山三星洞", "陷空山无底洞" }, mana = 100, sen = 100 },
  { cmd = "cast fenshen",      role = "escape",  skill = "dao",           min = 1,   req_enable = { spells = "dao" }, family = { "方寸山三星洞", "陷空山无底洞" }, mana = 100, sen = 50 },
  { cmd = "perform pili",      role = "burst",   skill = "qianjun-bang",  min = 100, req_enable = { stick = "qianjun-bang" }, family = { "方寸山三星洞" }, force = 1000, sen = 500 },
  { cmd = "perform qiankun",   role = "control", skill = "qianjun-bang",  min = 1,   req_enable = { stick = "qianjun-bang" }, family = { "方寸山三星洞" }, force = 1000, sen = 500 },
  { cmd = "perform panlong",   role = "burst",   skill = "qianjun-bang",  min = 120, req_enable = { stick = "qianjun-bang" }, family = { "方寸山三星洞" }, force = 2000 },
  { cmd = "perform yin",       role = "control", skill = "liangyi-sword", min = 1,   req_enable = { sword = "liangyi-sword" }, family = { "方寸山三星洞" }, force = 150, sen = 150 },
  { cmd = "exert jinjia",      role = "buff",    skill = "wuxiangforce",  min = 1,   req_enable = { force = "wuxiangforce" }, family = { "方寸山三星洞" }, force = 250 },
}

-- 抓取 skills 列表（兼容 * / ＊ / □ 前缀及中英文技能名）
XYJ.reg_trigger(tempRegexTrigger("^你目前共学过.+种技能：", function()
  Skills.list = {}
  Skills.cn_to_id = {}
  Skills.capturing_skills = true
end))

XYJ.reg_trigger(tempRegexTrigger(
  "^\\s*([*＊□])?\\s*([^\\s\\(]+)\\s*\\(([a-z0-9_-]+)\\)\\s+※.+※\\s*(\\d+)\\s*/\\s*(\\d+)",
  function()
    if not Skills.capturing_skills then return end
    local en  = (matches[2] ~= nil and matches[2] ~= "")
    local cn  = matches[3]
    local id  = matches[4]
    local lvl = tonumber(matches[5]) or 0
    local exp = tonumber(matches[6]) or 0
    Skills.list[id] = { cn = cn, lvl = lvl, exp = exp, enabled = en }
    Skills.cn_to_id[cn] = id
  end
))

XYJ.reg_trigger(tempRegexTrigger("[=≡─]+\\s*★.+★\\s*[=≡─]+", function()
  if Skills.capturing_skills then
    Skills.capturing_skills = false
    XYJ.events.emit("skills:updated", Skills.list)
  end
end))

-- 抓取 enable 列表（兼容半角 : 与全角 ：，以及「中文名 (id)」或纯英文/中文名）
XYJ.reg_trigger(tempRegexTrigger("^以下是你目前使用中的特殊技能[。：:]", function()
  Skills.enabled = {}
  Skills.capturing_enable = true
  XYJ.reg_timer(tempTimer(1.2, function()
    if Skills.capturing_enable then
      Skills.capturing_enable = false
      XYJ.events.emit("enable:updated", Skills.enabled)
    end
  end))
end))

XYJ.reg_trigger(tempRegexTrigger(
  "^\\s*([^\\s\\(]+)\\s*\\(([a-z0-9_-]+)\\)\\s*[:：]\\s*(.+?)\\s+有效等级[:：]\\s*(\\d+)",
  function()
    if not Skills.capturing_enable then return end
    local base_id  = matches[3]
    local spec_raw = matches[4]:gsub("^%s+", ""):gsub("%s+$", "")
    local eff      = tonumber(matches[5]) or 0

    if spec_raw == "无" then
      Skills.enabled[base_id] = { id = nil, cn = "无", eff = eff }
      return
    end

    -- 优先从 "千钧棒 (qianjun-bang)" 提取括号内英文 ID
    local cn_part, id_part = spec_raw:match("^(.+)%s*%(([a-z0-9_-]+)%)$")
    if id_part then
      Skills.enabled[base_id] = { id = id_part, cn = cn_part:gsub("%s+$", ""), eff = eff }
    else
      local resolved = Skills.cn_to_id[spec_raw] or spec_raw
      Skills.enabled[base_id] = { id = resolved, cn = spec_raw, eff = eff }
    end
  end
))

function Skills.level(id)
  return (Skills.list[id] and Skills.list[id].lvl) or 0
end

local function family_allowed(req_families, cur_family)
  if not req_families then return true end
  for _, f in ipairs(req_families) do
    if cur_family == f then return true end
  end
  return false
end

function Skills.available(role)
  local st = XYJ.status.data
  local out = {}
  for _, m in ipairs(Skills.catalog) do
    if (not role or m.role == role)
      and Skills.level(m.skill) >= m.min
      and family_allowed(m.family, st.family)
      and (not m.force or st.force >= m.force)
      and (not m.mana  or st.mana  >= m.mana)
      and (not m.sen   or st.sen   >= m.sen)
    then
      local ok = true
      if m.req_enable then
        for slot, need_id in pairs(m.req_enable) do
          if not Skills.enabled[slot] or Skills.enabled[slot].id ~= need_id then
            ok = false
            break
          end
        end
      end
      if ok then table.insert(out, m) end
    end
  end
  return out
end

function Skills.dump_available()
  local list = Skills.available()
  if #list == 0 then
    XYJ.log("WARN", "当前无可用招式（请先执行 #sync 同步 score/skills/enable/hp）")
    return
  end

  local role_meta = {
    burst   = { label = "爆发", color = "red" },
    control = { label = "控制", color = "yellow" },
    summon  = { label = "召唤", color = "magenta" },
    buff    = { label = "增益", color = "cyan" },
    escape  = { label = "遁术", color = "green" },
  }

  local st = XYJ.status.data
  local lines = {
    string.format(
      "\n<cyan>──────────────【当前可用招式 (%d) · %s】──────────────<reset>",
      #list,
      st.family ~= "" and st.family or "未同步"
    )
  }

  for i, m in ipairs(list) do
    local rm = role_meta[m.role] or { label = m.role, color = "white" }
    local costs = {}
    if m.force then table.insert(costs, "内力≥" .. m.force) end
    if m.mana  then table.insert(costs, "法力≥" .. m.mana) end
    if m.sen   then table.insert(costs, "精神≥" .. m.sen) end
    local cost_str = #costs > 0 and table.concat(costs, " ") or "无门槛"

    table.insert(lines, string.format(
      "  <dim_grey>%2d.<reset> <%s>[%s]<reset> <white>%-18s<reset> <dim_grey>| 技能:%s(%d) | %s<reset>",
      i, rm.color, rm.label, m.cmd, m.skill, Skills.level(m.skill), cost_str
    ))
  end

  table.insert(lines, "<cyan>────────────────────────────────────────────────────────<reset>\n")

  local out = table.concat(lines, "\n")
  tempTimer(0, function() cecho(out) end)
end

return Skills