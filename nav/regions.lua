-- ~/xyj-bot/nav/regions.lua
-- 全图区域进区路径 (entry) + 纯区内双向安全 DFS 巡逻路径 (patrol)
local Regions = {}

Regions.data = {
  -- ==================== 第一批：10 大核心区域 ====================
  ["长安城"] = {
    hub = "changan", entry = {},
    patrol = { "east", "east", "east", "east", "west", "north", "south", "west", "north", "south", "west", "north", "east", "west", "south", "south", "north", "west", "north", "north", "east", "east", "west", "west", "west", "east", "south", "south", "south", "south", "east", "west", "south", "east", "west", "south", "west", "northwest", "east", "west", "west", "north", "northwest", "east", "west", "southeast", "west", "east", "south", "south", "north", "east", "southeast", "east", "north", "north", "north", "north" },
  },
  ["长安城西"] = {
    hub = "changan",
    entry = { "west", "west", "west", "west", "west" },
    patrol = { "west", "west", "northwest", "west", "west", "southwest", "northeast", "east", "east", "southeast", "east", "east" },
  },
  ["长安城东"] = {
    hub = "changan",
    entry = { "east", "east", "east", "south" },
    patrol = { "east", "west", "southwest", "south", "southeast", "northeast", "east", "east", "west", "west", "southeast", "northwest", "southwest", "northwest", "west", "north", "north", "north", "south", "south", "west", "enter", "up", "up", "up", "up", "up", "up", "up", "up", "up", "up", "up", "up", "up", "up", "down", "down", "down", "down", "down", "down", "down", "down", "down", "down", "down", "down", "down", "down", "out", "east", "south", "southwest", "northeast", "east", "north", "northeast" },
  },
  ["开封城"] = {
    hub = "kaifeng", entry = {},
    patrol = { "northeast", "east", "west", "north", "east", "east", "north", "north", "south", "south", "west", "west", "north", "east", "west", "north", "north", "east", "east", "west", "west", "northwest", "north", "north", "east", "east", "southeast", "southeast", "northeast", "northwest", "northwest", "west", "east", "southeast", "southeast", "southwest", "northwest", "northwest", "west", "west", "west", "northwest", "west", "southwest", "south", "north", "northeast", "east", "southeast", "east", "south", "south", "southeast", "south", "south", "south", "south", "southwest" },
  },
  ["方寸山"] = {
    hub = "lingtai", entry = {},
    patrol = { "southdown", "southdown", "southwest", "east", "west", "northeast", "northup", "northup" },
  },
  ["月宫"] = {
    hub = "moon", entry = {},
    patrol = { "east", "enter", "out", "west", "north", "east", "west", "north", "south", "south", "southdown", "eastdown", "eastdown", "northdown", "northdown", "eastdown", "east", "southeast", "southeast", "southeast", "northwest", "northwest", "northwest", "west", "westup", "southup", "southup", "westup", "westup", "northup", "west", "west", "east", "east" },
  },
  ["普陀山"] = {
    hub = "putuo", entry = {},
    patrol = { "southdown", "southdown", "south", "south", "north", "north", "northup", "northup" },
  },
  ["五庄观"] = {
    hub = "wuzhuang", entry = {},
    patrol = { "southdown", "south", "southeast", "southdown", "northup", "northwest", "north", "northup" },
  },
  ["大雪山"] = {
    hub = "xueshan", entry = {},
    patrol = { "northup", "northup", "northup", "east", "west", "north", "south", "west", "east", "southdown", "southdown", "southdown" },
  },
  ["蓬莱仙岛"] = {
    hub = "penglai", entry = {},
    patrol = {}, -- 周边带 valid_leave 门禁
  },

  -- ==================== 第二批：7 个取经区域 ====================
  ["宝象国"] = {
    hub = "baoxiang", entry = {},
    patrol = { "south", "south", "east", "west", "south", "east", "west", "north", "north", "north" },
  },
  ["平顶山"] = {
    hub = "pingding", entry = {},
    patrol = { "southeast", "south", "northwest", "south", "southeast", "southwest", "southeast", "south", "eastdown", "eastdown", "southeast", "northeast", "southwest", "northwest", "westup", "westup", "southwest", "southup", "southeast", "southwest", "southwest", "southeast", "westup", "southwest", "southeast", "south", "southwest", "east", "west", "southwest", "northeast", "northeast", "north", "northwest", "northeast", "eastdown", "northwest", "northeast", "northeast", "northwest", "northdown", "northeast", "north", "northwest", "northeast", "northwest", "north", "southwest", "westdown", "southwest", "northeast", "eastup", "northeast", "southeast", "north", "southeast", "southeast", "east", "east", "west", "west", "northeast", "southwest", "south", "north", "northwest", "northwest", "northwest" },
  },
  ["乌鸡国"] = {
    hub = "wuji", entry = {},
    patrol = { "east", "east", "south", "north", "west", "west", "north", "south", "south", "north" },
  },
  ["车迟国"] = {
    hub = "chechi", entry = {},
    patrol = { "south", "south", "south", "north", "west", "west", "west", "north", "west", "east", "south", "south", "south", "east", "west", "south", "south", "north", "west", "east", "north", "west", "east", "north", "north", "west", "east", "east", "east", "east", "north", "west", "east", "north", "west", "east" },
  },
  ["通天河"] = {
    hub = "tongtian", entry = {},
    patrol = { "south", "south", "south", "east", "northeast", "east", "east", "out", "north", "east", "northeast", "out", "northwest", "out", "southeast", "northwest", "west", "north", "out", "west", "out", "south", "south", "north", "southeast", "out", "west", "southwest", "west", "south", "south", "north", "north", "north", "west", "north", "west", "south", "west", "north", "north", "north", "south", "northwest", "southeast", "south", "south", "south", "south", "north", "north", "east", "north", "east", "south", "east", "north", "north" },
  },
  ["金兜山"] = {
    hub = "jindou", entry = {},
    patrol = { "south", "southeast", "southeast", "south", "northeast", "eastdown", "northeast", "east", "west", "southwest", "westup", "southwest", "north", "northwest", "southwest", "south", "southwest", "southwest", "north", "south", "northeast", "northeast", "north", "northeast", "northwest", "north", "southwest", "west", "southwest", "southdown", "westdown", "eastup", "northup", "northeast", "east", "northeast" },
  },
  ["女儿国"] = {
    hub = "nuerguo", entry = {},
    patrol = { "east", "east", "south", "south", "west", "north", "west", "south", "north", "east", "south", "east", "north", "north", "west", "north", "south", "west" },
  },

  -- ==================== 第三批：21 个取经与高频区域 ====================
  ["毒敌山"] = {
    hub = "dudi", entry = {},
    patrol = { "southwest", "southeast", "southwest", "southwest", "southeast", "southdown", "southeast", "westdown", "southeast", "eastdown", "southwest", "southeast", "northeast", "east", "west", "southwest", "northwest", "west", "east", "northeast", "westup", "northwest", "eastup", "northwest", "northup", "northwest", "northeast", "northeast" },
  },
  ["火焰山"] = {
    hub = "firemount", entry = {},
    patrol = { "east", "east", "west", "west", "northdown", "eastdown", "northdown", "eastdown", "north", "northup", "northup", "northup", "eastdown", "northdown", "northdown", "northeast", "northeast", "east", "east", "east", "east", "southeast", "northwest", "west", "north", "south", "south", "north", "west", "west", "west", "westup", "enter", "out", "eastdown", "southwest", "southwest", "southup", "southup", "westup", "southdown", "southdown", "southdown", "south", "westup", "southup", "westup", "southup" },
  },
  ["积雷山"] = {
    hub = "jilei", entry = {},
    patrol = { "northeast", "northdown", "west", "northwest", "northeast", "northdown", "northeast", "southeast", "northeast", "southwest", "northwest", "west", "northwest", "southeast", "east", "southwest", "southup", "southwest", "southeast", "east", "southup", "southwest", "southeast", "southwest", "north", "south", "southeast", "southwest", "southeast", "northwest", "west", "southwest", "northeast", "east", "northeast", "northwest", "northeast", "northwest" },
  },
  ["祭赛国"] = {
    hub = "jisaiguo", entry = {},
    patrol = { "north", "east", "east", "northeast", "east", "eastup", "southeast", "northwest", "westdown", "west", "southwest", "west", "west", "west", "south", "north", "west", "north", "south", "south", "north", "west", "north", "south", "south", "north", "west", "south", "south", "south", "south", "east", "west", "north", "north", "north", "north", "west", "west", "west", "east", "east", "east", "east", "east", "east", "east", "south", "south", "south", "south", "west", "east", "north", "north", "north" },
  },
  ["荆棘岭"] = {
  hub = "jingjiling", entry = {},
  patrol = {
    "@push_jingji", "westup",
    "@push_jingji", "southwest",
    "@push_jingji", "west",
    "@push_jingji", "northwest",
    "@push_jingji", "westup",
    "@push_jingji", "northwest",
    "@push_jingji", "westup",
    "@push_jingji", "south",
    "north", "eastdown", "southeast", "eastdown", "southeast", "east", "northeast", "eastdown",
  },
},
  ["小西天"] = {
    hub = "xiaoxitian", entry = {},
    patrol = { "northwest", "northwest", "east", "northeast", "east", "east", "east", "west", "west", "west", "southwest", "west", "north", "west", "southwest", "west", "east", "northeast", "east", "south", "southeast", "southeast", "south", "east", "east", "west", "north", "south", "south", "north", "west", "southwest", "south", "north", "northeast", "north" },
  },
  ["朱紫国"] = {
    hub = "zhuzi", entry = {},
    patrol = { "north", "north", "northeast", "north", "northwest", "southeast", "south", "southwest", "west", "west", "northwest", "southeast", "east", "east", "south", "south", "south", "south", "east", "east", "east", "south", "south", "west", "north", "south", "south", "east", "west", "south", "north", "north", "west", "north", "south", "west", "north", "west", "south", "south", "north", "west", "north", "north", "east", "west", "west", "east", "south", "south", "south", "north", "west", "east", "east", "north", "east", "south", "east", "east", "east", "north", "north", "west", "west", "west", "north", "north" },
  },
  ["麒麟山"] = {
    hub = "qilin", entry = {},
    patrol = { "left", "left", "left", "left", "left", "right", "right", "right", "right", "right" },
  },
  ["盘丝岭"] = {
    hub = "pansi", entry = {},
    patrol = { "southeast", "eastup", "northeast", "eastdown", "eastdown", "down", "down", "down", "down", "down", "up", "up", "up", "up", "up", "westup", "westup", "southwest", "southeast", "southeast", "eastdown", "east", "northeast", "southwest", "west", "westup", "southeast", "southeast", "southeast", "east", "south", "east", "northeast", "southwest", "south", "north", "west", "west", "east", "north", "west", "northwest", "northwest", "west", "southwest", "southeast", "east", "southdown", "northup", "west", "northwest", "southwest", "northeast", "northeast", "west", "northwest", "west", "south", "north", "east", "southeast", "east", "east", "northwest", "northwest", "northwest", "westdown", "northwest" },
  },
  ["比丘国"] = {
    hub = "biqiu", entry = {},
    patrol = { "east", "east", "east", "west", "south", "north", "southeast", "east", "west", "south", "southwest", "east", "west", "southeast", "southeast", "northwest", "west", "east", "northwest", "northeast", "north", "northwest", "west", "west", "southwest", "east", "south", "west", "south", "southeast", "northwest", "southwest", "north", "south", "northeast", "north", "east", "north", "west", "northwest", "southeast", "northeast" },
  },
  ["无底洞"] = {
    hub = "wudidong", entry = {},
    patrol = { "northup", "eastdown", "westup", "southdown", "southwest", "west", "north", "south", "south", "south", "north", "north", "west", "north", "south", "west", "north", "south", "south", "north", "west", "east", "east", "east", "east", "northeast" },
  },
  ["钦法国"] = {
    hub = "qinfa", entry = {},
    patrol = { "east", "east", "north", "south", "south", "south", "south", "south", "east", "west", "west", "west", "east", "east", "north", "north", "west", "west", "north", "east", "west", "south", "west", "north", "south", "south", "north", "west", "north", "south", "west", "west", "east", "east", "east", "east", "east", "east", "north", "north", "west", "north", "south", "west" },
  },
  ["隐雾山"] = {
    hub = "yinwu", entry = {},
    patrol = { "northeast", "southwest", "northwest", "northwest", "southeast", "southeast", "southeast", "east", "west", "southwest", "southeast", "northwest", "northeast", "northwest", "southwest", "west", "west", "west", "east", "east", "east", "northeast" },
  },
  ["凤仙郡"] = {
    hub = "fengxian", entry = {},
    patrol = { "south", "east", "east", "east", "north", "north", "south", "south", "south", "west", "west", "east", "east", "north", "west", "west", "north", "south", "west", "south", "south", "southeast", "southwest", "northwest", "southeast", "northeast", "northwest", "north", "north", "up", "down", "west", "north", "south", "south", "west", "north", "north", "south", "west", "north", "south", "south", "north", "east", "south", "south", "north", "east", "north", "east", "north" },
  },
  ["玉华县"] = {
    hub = "yuhua", entry = {},
    patrol = { "east", "west", "south", "south", "east", "west", "south", "south", "east", "east", "west", "south", "north", "west", "west", "south", "north", "west", "west", "east", "east", "east", "north", "north", "west", "east", "north", "west", "east", "north" },
  },
  ["豹头山"] = {
    hub = "baotou", entry = {},
    patrol = { "southdown", "southdown", "southeast", "southeast", "southeast", "southdown", "northup", "northwest", "northwest", "northwest", "westup", "westup", "northwest", "southeast", "eastdown", "eastdown", "northup", "northup" },
  },
  ["竹节山"] = {
    hub = "zhujie", entry = {},
    patrol = { "southeast", "northeast", "northup", "northeast", "northwest", "west", "west", "west", "southwest", "southwest", "southeast", "east", "northeast", "east", "northeast", "southwest", "west", "northwest", "west", "southwest", "west", "northwest", "west", "southwest", "northeast", "east", "southeast", "east", "northeast", "east", "southeast", "southwest", "west", "southdown", "southwest", "southeast", "southdown", "southwest", "northeast", "northup", "northwest", "northeast", "northup", "northwest", "northeast", "northeast", "east", "east", "east", "southeast", "southwest", "southdown", "southwest", "northwest" },
  },
  ["金平府"] = {
    hub = "jinping", entry = {},
    patrol = { "east", "west", "north", "south", "south", "east", "west", "north" },
  },
  ["青龙山"] = {
    hub = "qinglong", entry = {},
    patrol = { "northwest", "westup", "westup", "northwest", "northup", "northeast", "northeast", "southwest", "southwest", "southdown", "southeast", "eastdown", "eastdown", "southeast", "southwest", "southeast", "southdown", "southeast", "northwest", "northup", "northwest", "northeast" },
  },
  ["天竺国"] = {
    hub = "tianzhu", entry = {},
    patrol = { "east", "east", "east", "east", "east", "east", "east", "east", "west", "north", "south", "south", "south", "south", "north", "west", "east", "north", "west", "east", "north", "west", "west", "north", "south", "west", "west", "west", "north", "south", "west", "south", "west", "south", "east", "west", "south", "west", "east", "north", "north", "west", "east", "east", "north", "west" },
  },
  ["梅山"] = {
    hub = "meishan", entry = {},
    patrol = { "north", "south", "southwest", "west", "north", "north", "south", "south", "west", "northwest", "west", "west", "east", "east", "southeast", "east", "east", "northeast" },
  },

  -- ==================== 其余可直飞区域（兜底防回头搜索） ====================
  ["灵山"]     = { hub = "lingshan" },
  ["压龙山"]   = { hub = "yalong" },
  ["流沙河"]   = { hub = "liusha" },
  ["黑风山"]   = { hub = "heifeng" },
  ["鹰愁涧"]   = { hub = "yingjian" },
  ["云栈洞"]   = { hub = "yunzhan" },
  ["双叉岭"]   = { hub = "shuangcha" },
  ["四圣庄"]   = { hub = "sisheng" },
  ["黄风岭"]   = { hub = "huangfeng" },
  ["清华庄"]   = { hub = "qinghua" },
  ["毛颖山"]   = { hub = "maoying" },
}

function Regions.get(name)
  return Regions.data[name]
end

return Regions