-- ~/xyj-bot/core/skills.lua
local Skills = {
  list = {},       -- [skill_id] = { cn = "太乙仙法", lvl = 200, exp = 1234, enabled = true }
  cn_to_id = {},   -- ["太乙仙法"] = "taiyi"
  enabled = {},    -- [base_type] = { id = "taiyi", cn = "太乙仙法", eff = 300 }
  capturing_skills = false,
  capturing_enable = false,
}

-- 经典 9 大门派核心招式定义表（基于 xyj2026-ultimate 服务端源码，排除自残/自爆招）
Skills.catalog = {
  -- 1. 五庄观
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
  -- 2. 方寸山三星洞
  { cmd = "cast dingshen",     role = "control", skill = "spells",        min = 100, req_enable = { spells = "dao" }, family = { "方寸山三星洞", "陷空山无底洞" }, mana = 500 },
  { cmd = "cast thunder",      role = "burst",   skill = "dao",           min = 1,   req_enable = { spells = "dao" }, family = { "方寸山三星洞", "陷空山无底洞" }, mana = 100, sen = 100 },
  { cmd = "cast light",        role = "burst",   skill = "dao",           min = 1,   req_enable = { spells = "dao" }, family = { "方寸山三星洞", "陷空山无底洞" }, mana = 100, sen = 100 },
  { cmd = "cast fenshen",      role = "escape",  skill = "dao",           min = 1,   req_enable = { spells = "dao" }, family = { "方寸山三星洞", "陷空山无底洞" }, mana = 100, sen = 50 },
  { cmd = "perform pili",      role = "burst",   skill = "qianjun-bang",  min = 100, req_enable = { stick = "qianjun-bang" }, family = { "方寸山三星洞" }, force = 1000, sen = 500 },
  { cmd = "perform qiankun",   role = "control", skill = "qianjun-bang",  min = 1,   req_enable = { stick = "qianjun-bang" }, family = { "方寸山三星洞" }, force = 1000, sen = 500 },
  { cmd = "perform panlong",   role = "burst",   skill = "qianjun-bang",  min = 120, req_enable = { stick = "qianjun-bang" }, family = { "方寸山三星洞" }, force = 2000 },
  { cmd = "perform yin",       role = "control", skill = "liangyi-sword", min = 1,   req_enable = { sword = "liangyi-sword" }, family = { "方寸山三星洞" }, force = 150, sen = 150 },
  { cmd = "exert jinjia",      role = "buff",    skill = "wuxiangforce",  min = 1,   req_enable = { force = "wuxiangforce" }, family = { "方寸山三星洞" }, force = 250 },
  -- 3. 月宫（排除自残招 huifeng）
  { cmd = "cast invocation",   role = "summon",  skill = "moonshentong",  min = 1,   req_enable = { spells = "moonshentong" }, family = { "月宫" }, mana = 150, sen = 80 },
  { cmd = "cast mihun",        role = "control", skill = "moonshentong",  min = 60,  req_enable = { spells = "moonshentong" }, family = { "月宫" }, mana = 200, sen = 10 },
  { cmd = "cast qingwang",     role = "control", skill = "jueqingbian",   min = 100, req_enable = { spells = "moonshentong", whip = "jueqingbian" }, family = { "月宫" }, mana = 200, sen = 10 },
  { cmd = "cast huimeng",      role = "control", skill = "moonshentong",  min = 120, req_enable = { spells = "moonshentong" }, family = { "月宫" }, mana = 400, sen = 20 },
  { cmd = "cast arrow",        role = "burst",   skill = "moonshentong",  min = 1,   req_enable = { spells = "moonshentong" }, family = { "月宫" }, mana = 25, sen = 50 },
  { cmd = "cast shiyue",       role = "burst",   skill = "moonshentong",  min = 80,  req_enable = { spells = "moonshentong" }, family = { "月宫" }, mana = 300, sen = 10 },
  { cmd = "perform wuxue",     role = "burst",   skill = "snowsword",     min = 1,   req_enable = { sword = "snowsword" }, family = { "月宫" }, force = 50 },
  { cmd = "perform sanhua",    role = "burst",   skill = "snowsword",     min = 100, req_enable = { sword = "snowsword", force = "moonforce" }, family = { "月宫" }, force = 200 },
  { cmd = "perform tian",      role = "burst",   skill = "snowsword",     min = 1,   req_enable = { sword = "snowsword" }, family = { "月宫" }, force = 400 },
  { cmd = "perform sanshou",   role = "burst",   skill = "jueqingbian",   min = 100, req_enable = { whip = "jueqingbian", dodge = "moondance" }, family = { "月宫" }, force = 500, sen = 50 },
  { cmd = "perform duanfa",    role = "burst",   skill = "xuanhu-blade",  min = 100, req_enable = { blade = "xuanhu-blade" }, family = { "月宫" }, force = 300, sen = 100 },
  { cmd = "perform flower",    role = "burst",   skill = "baihua-zhang",  min = 80,  req_enable = { unarmed = "baihua-zhang" }, family = { "月宫" }, force = 25 },
  -- 4. 南海普陀山
  { cmd = "cast lianhua",      role = "buff",    skill = "buddhism",      min = 50,  req_enable = { spells = "buddhism" }, family = { "南海普陀山" }, mana = 300, sen = 300 },
  { cmd = "cast jingang",      role = "summon",  skill = "buddhism",      min = 1,   req_enable = { spells = "buddhism" }, family = { "南海普陀山" }, mana = 150, sen = 80 },
  { cmd = "cast jinguzhou",    role = "control", skill = "spells",        min = 100, req_enable = { spells = "buddhism" }, family = { "南海普陀山" }, mana = 25, sen = 10 },
  { cmd = "cast bighammer",    role = "burst",   skill = "buddhism",      min = 1,   req_enable = { spells = "buddhism" }, family = { "南海普陀山" }, mana = 25, sen = 20 },
  { cmd = "cast yinshen",      role = "escape",  skill = "buddhism",      min = 1,   req_enable = { spells = "buddhism" }, family = { "南海普陀山" }, mana = 2, sen = 50 },
  { cmd = "perform chaodu",    role = "burst",   skill = "lunhui-zhang",  min = 80,  req_enable = { staff = "lunhui-zhang" }, family = { "南海普陀山" }, force = 100 },
  { cmd = "perform pudu",      role = "burst",   skill = "lunhui-zhang",  min = 80,  req_enable = { staff = "lunhui-zhang", force = "lotusforce" }, family = { "南海普陀山" }, force = 300, sen = 300 },
  { cmd = "perform puzhao",    role = "burst",   skill = "lunhui-zhang",  min = 150, req_enable = { staff = "lunhui-zhang" }, family = { "南海普陀山" }, force = 500, sen = 500 },
  { cmd = "perform dashi",     role = "burst",   skill = "bighammer",     min = 1,   req_enable = { hammer = "bighammer" }, family = { "南海普陀山" }, force = 500, sen = 200 },
  { cmd = "perform lingxi",    role = "burst",   skill = "jienan-zhi",    min = 1,   req_enable = { unarmed = "jienan-zhi" }, family = { "南海普陀山" }, force = 600, sen = 500 },
  { cmd = "perform rulai",     role = "burst",   skill = "jienan-zhi",    min = 100, req_enable = { unarmed = "jienan-zhi" }, family = { "南海普陀山" }, force = 800 },
  -- 5. 阎罗地府
  { cmd = "exert powerup",     role = "buff",    skill = "tonsillit",     min = 1,   req_enable = { force = "tonsillit" }, family = { "阎罗地府" }, force = 100 },
  { cmd = "cast invocation",   role = "summon",  skill = "gouhunshu",     min = 1,   req_enable = { spells = "gouhunshu" }, family = { "阎罗地府" }, mana = 100, sen = 100 },
  { cmd = "cast townportal",   role = "escape",  skill = "gouhunshu",     min = 1,   req_enable = { spells = "gouhunshu" }, family = { "阎罗地府" }, mana = 50, sen = 50 },
  { cmd = "cast inferno",      role = "burst",   skill = "gouhunshu",     min = 30,  req_enable = { spells = "gouhunshu" }, family = { "阎罗地府" }, mana = 25, sen = 100 },
  { cmd = "cast gouhun",       role = "burst",   skill = "gouhunshu",     min = 1,   req_enable = { spells = "gouhunshu" }, family = { "阎罗地府" }, mana = 25, sen = 50 },
  { cmd = "perform chanshen",  role = "control", skill = "hellfire-whip", min = 50,  req_enable = { whip = "hellfire-whip" }, family = { "阎罗地府" }, sen = 250 },
  { cmd = "perform lunhui",    role = "burst",   skill = "hellfire-whip", min = 1,   req_enable = { whip = "hellfire-whip" }, family = { "阎罗地府" }, force = 300 },
  { cmd = "perform biluo",     role = "burst",   skill = "hellfire-whip", min = 120, req_enable = { whip = "hellfire-whip" }, family = { "阎罗地府" }, force = 150 },
  { cmd = "perform xingyun",   role = "burst",   skill = "hellfire-whip", min = 100, req_enable = { whip = "hellfire-whip" }, family = { "阎罗地府" }, force = 1000, sen = 100 },
  { cmd = "perform three",     role = "burst",   skill = "hellfire-whip", min = 150, req_enable = { whip = "hellfire-whip" }, family = { "阎罗地府" }, force = 1000 },
  { cmd = "perform yanluo",    role = "burst",   skill = "zhuihun-sword", min = 100, req_enable = { sword = "zhuihun-sword" }, family = { "阎罗地府" }, force = 400 },
  { cmd = "perform qmly",      role = "burst",   skill = "kusang-bang",   min = 120, req_enable = { stick = "kusang-bang" }, family = { "阎罗地府" }, force = 200 },
  { cmd = "perform zhua",      role = "burst",   skill = "jinghun-zhang", min = 50,  req_enable = { unarmed = "jinghun-zhang" }, family = { "阎罗地府" }, force = 100, sen = 100 },
  -- 6. 东海龙宫
  { cmd = "exert shield",      role = "buff",    skill = "dragonforce",   min = 1,   req_enable = { force = "dragonforce" }, family = { "东海龙宫" }, force = 100, sen = 50 },
  { cmd = "exert zhenshen",    role = "buff",    skill = "dragonforce",   min = 1,   req_enable = { force = "dragonforce" }, family = { "东海龙宫" }, force = 300, sen = 150 },
  { cmd = "cast hufa",         role = "summon",  skill = "seashentong",   min = 1,   req_enable = { spells = "seashentong" }, family = { "东海龙宫" }, mana = 150, sen = 80 },
  { cmd = "cast freez",        role = "control", skill = "spells",        min = 100, req_enable = { spells = "seashentong" }, family = { "东海龙宫" }, mana = 500, sen = 10 },
  { cmd = "cast water",        role = "burst",   skill = "seashentong",   min = 1,   req_enable = { spells = "seashentong" }, family = { "东海龙宫" }, mana = 100, sen = 100 },
  { cmd = "cast zhang",        role = "burst",   skill = "seashentong",   min = 1,   req_enable = { spells = "seashentong" }, family = { "东海龙宫" }, force = 700, mana = 700, sen = 200 },
  { cmd = "cast shuidun",      role = "escape",  skill = "seashentong",   min = 1,   req_enable = { spells = "seashentong" }, family = { "东海龙宫" }, mana = 100, sen = 100 },
  { cmd = "perform fengbo",    role = "control", skill = "fengbo-cha",    min = 50,  req_enable = { fork = "fengbo-cha" }, family = { "东海龙宫" }, force = 100 },
  { cmd = "perform bibo",      role = "burst",   skill = "fengbo-cha",    min = 80,  req_enable = { fork = "fengbo-cha", dodge = "dragonstep" }, family = { "东海龙宫" }, force = 400 },
  { cmd = "perform leidong",   role = "burst",   skill = "dragonfight",   min = 100, req_enable = { unarmed = "dragonfight" }, family = { "东海龙宫" }, force = 600 },
  { cmd = "perform shenglong", role = "burst",   skill = "dragonfight",   min = 100, req_enable = { unarmed = "dragonfight" }, family = { "东海龙宫" }, force = 1000, sen = 100 },
  { cmd = "perform long",      role = "burst",   skill = "dragonfight",   min = 120, req_enable = { unarmed = "dragonfight", force = "dragonforce" }, family = { "东海龙宫" }, force = 1000, sen = 500 },
  { cmd = "perform break",     role = "burst",   skill = "huntian-hammer",min = 30,  req_enable = { hammer = "huntian-hammer" }, family = { "东海龙宫" }, force = 200, sen = 200 },
  -- 7. 陷空山无底洞
  { cmd = "cast suliao",       role = "buff",    skill = "yaofa",         min = 70,  req_enable = { spells = "yaofa" }, family = { "陷空山无底洞" }, mana = 100 },
  { cmd = "cast huanying",     role = "control", skill = "yaofa",         min = 50,  req_enable = { spells = "yaofa" }, family = { "陷空山无底洞" }, sen = 10 },
  { cmd = "cast bite",         role = "burst",   skill = "yaofa",         min = 1,   req_enable = { spells = "yaofa" }, family = { "陷空山无底洞" }, mana = 100, sen = 100 },
  { cmd = "cast tudun",        role = "escape",  skill = "yaofa",         min = 20,  req_enable = { spells = "yaofa" }, family = { "陷空山无底洞" }, mana = 100 },
  { cmd = "perform pozhan",    role = "control", skill = "kugu-blade",    min = 1,   req_enable = { blade = "kugu-blade" }, family = { "陷空山无底洞" }, force = 100 },
  { cmd = "perform lianhuan",  role = "burst",   skill = "kugu-blade",    min = 50,  req_enable = { blade = "kugu-blade" }, family = { "陷空山无底洞" }, force = 350, sen = 100 },
  { cmd = "perform sword",     role = "burst",   skill = "kugu-blade",    min = 60,  req_enable = { blade = "kugu-blade", force = "huntian-qigong" }, family = { "陷空山无底洞" }, force = 100 },
  { cmd = "perform xiao",      role = "burst",   skill = "kugu-blade",    min = 100, req_enable = { blade = "kugu-blade", force = "huntian-qigong" }, family = { "陷空山无底洞" }, force = 800 },
  { cmd = "perform yaowu",     role = "burst",   skill = "qixiu-jian",    min = 120, req_enable = { sword = "qixiu-jian" }, family = { "陷空山无底洞" }, force = 500 },
  { cmd = "perform zxzx",      role = "burst",   skill = "qixiu-jian",    min = 1,   req_enable = { sword = "qixiu-jian" }, family = { "陷空山无底洞" }, force = 200 },
  { cmd = "perform duo",       role = "burst",   skill = "yinfeng-zhua",  min = 1,   req_enable = { unarmed = "yinfeng-zhua" }, family = { "陷空山无底洞" }, force = 200 },
  -- 8. 大雪山（排除自爆招 jieti）
  { cmd = "exert powerup",     role = "buff",    skill = "ningxie-force", min = 1,   req_enable = { force = "ningxie-force" }, family = { "大雪山" }, force = 100 },
  { cmd = "cast hufa",         role = "summon",  skill = "dengxian-dafa", min = 40,  req_enable = { spells = "dengxian-dafa" }, family = { "大雪山" }, mana = 150, sen = 80 },
  { cmd = "cast juanbi",       role = "control", skill = "dengxian-dafa", min = 40,  req_enable = { spells = "dengxian-dafa" }, family = { "大雪山" }, force = 100, mana = 300 },
  { cmd = "cast tuntian",      role = "burst",   skill = "dengxian-dafa", min = 1,   req_enable = { spells = "dengxian-dafa" }, family = { "大雪山" }, mana = 100, sen = 100 },
  { cmd = "cast escape",       role = "escape",  skill = "dengxian-dafa", min = 1,   req_enable = { spells = "dengxian-dafa" }, family = { "大雪山" }, mana = 100 },
  { cmd = "perform baoxue",    role = "burst",   skill = "bingpo-blade",  min = 100, req_enable = { blade = "bingpo-blade" }, family = { "大雪山" }, force = 500, sen = 500 },
  { cmd = "perform hanguang",  role = "burst",   skill = "bingpo-blade",  min = 1,   req_enable = { blade = "bingpo-blade" }, family = { "大雪山" }, force = 900 },
  { cmd = "perform xuan",      role = "burst",   skill = "bingpo-blade",  min = 160, req_enable = { blade = "bingpo-blade" }, family = { "大雪山" }, force = 200 },
  { cmd = "perform chaofeng",  role = "burst",   skill = "bainiao-jian",  min = 1,   req_enable = { sword = "bainiao-jian" }, family = { "大雪山" }, force = 200 },
  { cmd = "perform feijian",   role = "burst",   skill = "bainiao-jian",  min = 50,  req_enable = { sword = "bainiao-jian", force = "ningxie-force" }, family = { "大雪山" }, force = 100 },
  { cmd = "perform zheng",     role = "burst",   skill = "bainiao-jian",  min = 80,  req_enable = { sword = "bainiao-jian", force = "ningxie-force" }, family = { "大雪山" }, force = 400 },
  { cmd = "perform cuixin",    role = "burst",   skill = "cuixin-zhang",  min = 100, req_enable = { unarmed = "cuixin-zhang" }, family = { "大雪山" }, force = 500 },
  -- 9. 将军府
  { cmd = "exert jingxin",     role = "buff",    skill = "lengquan-force",min = 1,   req_enable = { force = "lengquan-force" }, family = { "将军府" }, force = 200 },
  { cmd = "perform meihua",    role = "burst",   skill = "bawang-qiang",  min = 1,   req_enable = { spear = "bawang-qiang" }, family = { "将军府" }, force = 300 },
  { cmd = "perform ba",        role = "burst",   skill = "bawang-qiang",  min = 120, req_enable = { spear = "bawang-qiang" }, family = { "将军府" }, force = 150 },
  { cmd = "perform qiangjian", role = "burst",   skill = "bawang-qiang",  min = 1,   req_enable = { spear = "bawang-qiang" }, family = { "将军府" }, force = 300, sen = 100 },
  { cmd = "perform kai",       role = "burst",   skill = "sanban-axe",    min = 60,  req_enable = { axe = "sanban-axe" }, family = { "将军府" }, force = 150 },
  { cmd = "perform sanban",    role = "burst",   skill = "sanban-axe",    min = 100, req_enable = { axe = "sanban-axe", force = "lengquan-force" }, family = { "将军府" }, force = 500 },
  { cmd = "perform suo",       role = "control", skill = "wusi-mace",     min = 100, req_enable = { mace = "wusi-mace", force = "lengquan-force" }, family = { "将军府" }, force = 500 },
  { cmd = "perform andu",      role = "burst",   skill = "wusi-mace",     min = 50,  req_enable = { mace = "wusi-mace" }, family = { "将军府" }, force = 300 },
  { cmd = "perform jingtian",  role = "burst",   skill = "jinglei-mace",  min = 50,  req_enable = { mace = "jinglei-mace" }, family = { "将军府" }, force = 350, sen = 150 },
  { cmd = "perform tian",      role = "burst",   skill = "jinglei-mace",  min = 120, req_enable = { mace = "jinglei-mace", force = "lengquan-force" }, family = { "将军府" }, force = 1500, mana = 1800, sen = 500 },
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
  "^\\s*([^\\s\\(]+)\\s*\\(([a-z0-9_-]+)\\)\\s*[:：]\\s*(.+?)\\s*有效等级[:：]\\s*(\\d+)",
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