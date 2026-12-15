-- ~/xyj-bot/nav/regions.lua
-- 区域进区路径 (entry) + 纯区内 DFS 巡逻路径 (patrol)
local Regions = {}

Regions.data = {
  ["长安城"] = {
    hub = "changan",
    entry = {},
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
    hub = "kaifeng",
    entry = {},
    patrol = { "northeast", "east", "west", "north", "east", "east", "north", "north", "south", "south", "west", "west", "north", "east", "west", "north", "north", "east", "east", "west", "west", "northwest", "north", "north", "east", "east", "southeast", "southeast", "northeast", "northwest", "northwest", "west", "east", "southeast", "southeast", "southwest", "northwest", "northwest", "west", "west", "west", "northwest", "west", "southwest", "south", "north", "northeast", "east", "southeast", "east", "south", "south", "southeast", "south", "south", "south", "south", "southwest" },
  },
  ["方寸山"] = {
    hub = "lingtai",
    entry = {},
    patrol = { "southdown", "southdown", "southwest", "east", "west", "northeast", "northup", "northup" },
  },
  ["月宫"] = {
    hub = "moon",
    entry = {},
    patrol = { "east", "enter", "out", "west", "north", "east", "west", "north", "south", "south", "southdown", "eastdown", "eastdown", "northdown", "northdown", "eastdown", "east", "southeast", "southeast", "southeast", "northwest", "northwest", "northwest", "west", "westup", "southup", "southup", "westup", "westup", "northup", "west", "west", "east", "east" },
  },
  ["普陀山"] = {
    hub = "putuo",
    entry = {},
    patrol = { "southdown", "southdown", "south", "south", "north", "north", "northup", "northup" },
  },
  ["五庄观"] = {
    hub = "wuzhuang",
    entry = {},
    patrol = { "southdown", "south", "southeast", "southdown", "northup", "northwest", "north", "northup" },
  },
  ["大雪山"] = {
    hub = "xueshan",
    entry = {},
    patrol = { "northup", "northup", "northup", "east", "west", "north", "south", "west", "east", "southdown", "southdown", "southdown" },
  },
  ["蓬莱仙岛"] = {
    hub = "penglai",
    entry = {},
    patrol = {},
  },
  -- 其余可直飞区域（暂用受控防回头搜索，后续可继续补全 patrol）
  ["梅山"]     = { hub = "meishan" },
  ["灵山"]     = { hub = "lingshan" },
  ["宝象国"]   = { hub = "baoxiang" },
  ["平顶山"]   = { hub = "pingding" },
  ["压龙山"]   = { hub = "yalong" },
  ["乌鸡国"]   = { hub = "wuji" },
  ["车迟国"]   = { hub = "chechi" },
  ["通天河"]   = { hub = "tongtian" },
  ["金兜山"]   = { hub = "jindou" },
  ["女儿国"]   = { hub = "nuerguo" },
  ["毒敌山"]   = { hub = "dudi" },
  ["火焰山"]   = { hub = "firemount" },
  ["积雷山"]   = { hub = "jilei" },
  ["祭赛国"]   = { hub = "jisaiguo" },
  ["荆棘岭"]   = { hub = "jingjiling" },
  ["小西天"]   = { hub = "xiaoxitian" },
  ["朱紫国"]   = { hub = "zhuzi" },
  ["麒麟山"]   = { hub = "qilin" },
  ["盘丝岭"]   = { hub = "pansi" },
  ["流沙河"]   = { hub = "liusha" },
  ["黑风山"]   = { hub = "heifeng" },
  ["鹰愁涧"]   = { hub = "yingjian" },
  ["云栈洞"]   = { hub = "yunzhan" },
  ["双叉岭"]   = { hub = "shuangcha" },
  ["四圣庄"]   = { hub = "sisheng" },
  ["黄风岭"]   = { hub = "huangfeng" },
  ["比丘国"]   = { hub = "biqiu" },
  ["清华庄"]   = { hub = "qinghua" },
  ["无底洞"]   = { hub = "wudidong" },
  ["钦法国"]   = { hub = "qinfa" },
  ["隐雾山"]   = { hub = "yinwu" },
  ["凤仙郡"]   = { hub = "fengxian" },
  ["玉华县"]   = { hub = "yuhua" },
  ["豹头山"]   = { hub = "baotou" },
  ["竹节山"]   = { hub = "zhujie" },
  ["金平府"]   = { hub = "jinping" },
  ["青龙山"]   = { hub = "qinglong" },
  ["天竺国"]   = { hub = "tianzhu" },
  ["毛颖山"]   = { hub = "maoying" },
}

function Regions.get(name)
  return Regions.data[name]
end

return Regions
