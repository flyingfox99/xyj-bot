-- ~/xyj-bot/nav/regions.lua
-- 全图区域进区路径 (entry) + 纯区内双向安全 DFS 巡逻路径 (patrol)
local Regions = {}

Regions.data = {
  -- ==================== 第一批：10 大核心区域 ====================
  ["长安城"] = {
    hub = "changan", entry = {},
    patrol = { "down", "up", "east", "east", "east", "east", "west", "north", "south", "west", "north", "south", "west", "north", "east", "west", "north", "south", "up", "down", "south", "south", "north", "west", "north", "north", "east", "east", "west", "west", "west", "east", "south", "south", "south", "east", "north", "south", "west", "south", "east", "west", "south", "east", "west", "south", "west", "northwest", "east", "west", "north", "south", "west", "north", "northwest", "east", "west", "north", "east", "east", "north", "south", "south", "down", "up", "north", "west", "north", "south", "south", "south", "east", "west", "north", "north", "west", "north", "south", "west", "east", "south", "southeast", "west", "east", "south", "south", "north", "west", "east", "east", "southeast", "south", "north", "west", "east", "east", "north", "west", "east", "north", "west", "up", "east", "west", "north", "south", "south", "north", "up", "east", "west", "north", "south", "south", "north", "up", "down", "west", "east", "down", "west", "east", "down", "east", "north", "west", "east", "north", "up", "down" },
  },
  ["长安城西"] = {
    hub = "changan",
    entry = { "west", "west", "west", "west", "west" },
    patrol = { "west", "west", "northwest", "west", "west", "southwest", "west", "east", "northeast", "east", "east", "southeast", "east", "east" },
  },
  ["长安城东"] = {
    hub = "changan",
    entry = { "east", "east", "east", "south" },
    patrol = { "east", "west", "southwest", "south", "southeast", "northeast", "east", "east", "west", "west", "southeast", "enter", "out", "northwest", "southwest", "northwest", "west", "north", "north", "north", "south", "south", "west", "enter", "up", "up", "up", "up", "up", "up", "up", "up", "up", "up", "up", "up", "up", "up", "down", "down", "down", "down", "down", "down", "down", "down", "down", "down", "down", "down", "down", "down", "out", "east", "south", "southwest", "south", "north", "southeast", "south", "enter", "east", "enter", "up", "up", "up", "up", "up", "up", "down", "down", "down", "down", "down", "down", "out", "west", "out", "north", "northwest", "northeast", "east", "north", "northeast" },
  },
  ["开封城"] = {
    hub = "kaifeng", entry = {},
    patrol = { "northeast", "east", "west", "north", "east", "east", "north", "north", "south", "south", "west", "west", "north", "east", "west", "north", "north", "east", "east", "west", "west", "northwest", "north", "north", "east", "east", "southeast", "southeast", "northeast", "northwest", "northwest", "west", "east", "southeast", "southeast", "southwest", "northwest", "northwest", "west", "west", "west", "northwest", "west", "southwest", "south", "southeast", "northeast", "southwest", "northwest", "north", "northeast", "east", "southeast", "east", "south", "south", "southwest", "south", "south", "south", "south", "west", "east", "north", "west", "east", "north", "north", "west", "west", "north", "south", "south", "north", "east", "east", "north", "northeast", "southeast", "south", "south", "south", "south", "southwest", "southeast", "east", "east", "west", "west", "south", "eastup", "south", "south", "east", "west", "west", "east", "north", "southup", "south", "east", "south", "east", "west", "south", "west", "northdown", "westup", "north", "south", "south", "north", "west", "east", "eastdown", "southup", "south", "north", "east", "north", "north", "west", "north", "northdown", "north", "westdown", "north", "northwest", "west", "south", "north", "west", "west", "west", "west", "west", "west", "west", "east", "east", "east", "east", "east", "east", "east", "east" },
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
    patrol = { "northup", "northup", "north", "northup", "east", "southup", "northdown", "west", "enter", "out", "west", "southup", "northdown", "east", "southdown", "south", "southdown", "southdown", "southdown", "south", "southeast", "southdown", "northup", "northwest", "north", "northup" },
  },
  ["大雪山"] = {
    hub = "xueshan", entry = {},
    patrol = { "northup", "northup", "northup", "east", "east", "east", "west", "west", "west", "north", "south", "west", "east", "southdown", "southdown", "southdown" },
  },
  ["蓬莱仙岛"] = {
    hub = "penglai", entry = {},
    patrol = { "northup", "southdown" }, -- 周边带 valid_leave 门禁
  },

  -- ==================== 第二批：7 个取经区域 ====================
  ["宝象国"] = {
    hub = "baoxiang", entry = {},
    patrol = { "north", "south", "south", "east", "west", "south", "east", "west", "south", "east", "west", "southwest", "north", "south", "west", "west", "south", "north", "west", "east", "east", "east", "northeast", "west", "east", "north", "north", "north" },
  },
  ["平顶山"] = {
    hub = "pingding", entry = {},
    patrol = { "southeast", "south", "northwest", "south", "southeast", "southwest", "southeast", "south", "eastdown", "eastdown", "southeast", "northeast", "southwest", "northwest", "westup", "westup", "southwest", "southup", "southeast", "southwest", "southwest", "southeast", "westup", "southwest", "southeast", "south", "southwest", "east", "west", "southwest", "northeast", "northeast", "north", "northwest", "northeast", "eastdown", "northwest", "northeast", "northeast", "northwest", "northdown", "northeast", "north", "northwest", "northeast", "northwest", "north", "southwest", "westdown", "southwest", "northeast", "eastup", "northeast", "southeast", "north", "southeast", "southeast", "east", "east", "west", "west", "northeast", "southwest", "south", "north", "northwest", "northwest", "northwest" },
  },
  ["乌鸡国"] = {
    hub = "wuji", entry = {},
    patrol = { "east", "east", "south", "north", "west", "south", "north", "west", "north", "north", "south", "south", "south", "north" },
  },
  ["车迟国"] = {
    hub = "chechi", entry = {},
    patrol = { "east", "east", "north", "north", "west", "east", "south", "west", "east", "south", "south", "north", "west", "west", "west", "north", "west", "east", "south", "south", "south", "east", "east", "east", "east", "north", "east", "north", "north", "north", "west", "west", "west", "southup", "eastup", "southwest", "southup", "southeast", "east", "east", "east", "northup", "southdown", "west", "west", "north", "north", "south", "south", "southeast", "northwest", "west", "northwest", "northdown", "northeast", "westdown", "northdown", "west", "west", "west", "south", "south", "south", "south", "south", "south", "east", "east", "east", "east", "east", "east", "north", "north", "south", "south", "west", "west", "west", "northup", "northup", "southdown", "southdown", "west", "west", "west", "north", "north", "north", "north", "north", "north", "east", "east", "east", "east", "east", "east", "south", "south", "south", "west", "south", "south", "east", "west", "south", "east", "west", "north", "north", "west", "west", "west", "west", "south", "south", "north", "west", "east", "north", "west", "east", "north", "north", "west", "east", "east" },
  },
  ["通天河"] = {
    hub = "tongtian", entry = {},
    patrol = { "north", "north", "south", "west", "south", "west", "north", "west", "north", "north", "south", "northwest", "southeast", "south", "south", "south", "south", "north", "north", "north", "east", "south", "east", "north", "east", "south", "south", "east", "northeast", "east", "east", "out", "north", "east", "northeast", "out", "northwest", "out", "southeast", "northwest", "west", "north", "out", "west", "out", "south", "south", "north", "southeast", "out", "west", "southwest", "west", "south", "south", "north", "north", "north" },
  },
  ["金兜山"] = {
    hub = "jindou", entry = {},
    patrol = { "south", "southeast", "southeast", "south", "northeast", "eastdown", "northeast", "east", "west", "southwest", "westup", "southwest", "north", "northwest", "southwest", "south", "southwest", "southwest", "north", "south", "northeast", "northeast", "north", "northeast", "northwest", "north", "southwest", "west", "southwest", "southdown", "westdown", "eastup", "northup", "northeast", "east", "northeast" },
  },
  ["女儿国"] = {
    hub = "nuerguo", entry = {},
    patrol = { "east", "north", "west", "north", "south", "northup", "southdown", "west", "south", "south", "east", "east", "southeast", "northwest", "west", "west", "north", "north", "east", "east", "south", "west" },
  },

  -- ==================== 第三批：21 个取经与高频区域 ====================
  ["毒敌山"] = {
    hub = "dudi", entry = {},
    patrol = { "northeast", "southwest", "southeast", "enter", "out", "southwest", "southwest", "southeast", "southdown", "southeast", "westdown", "southeast", "eastdown", "southwest", "southeast", "northeast", "east", "west", "southwest", "northwest", "west", "east", "northeast", "westup", "northwest", "eastup", "northwest", "northup", "northwest", "northeast" },
  },
  ["火焰山"] = {
    hub = "firemount", entry = {},
    patrol = { "northdown", "eastdown", "north", "northeast", "northwest", "northup", "northup", "eastdown", "northdown", "northdown", "northeast", "northeast", "east", "east", "east", "east", "southeast", "northwest", "west", "north", "south", "south", "north", "west", "west", "west", "westup", "enter", "out", "eastdown", "southwest", "southwest", "southup", "southup", "westup", "southdown", "southdown", "southeast", "southwest", "south", "westup", "southup", "westup", "southup", "east", "east", "west", "west", "northdown", "eastdown" },
  },
  ["积雷山"] = {
    hub = "jilei", entry = {},
    patrol = { "northeast", "northdown", "west", "northwest", "northeast", "northdown", "northeast", "southeast", "northeast", "southwest", "northwest", "west", "northwest", "southeast", "east", "southwest", "southup", "southwest", "southeast", "east", "southup", "southwest", "southeast", "southwest", "north", "south", "southeast", "southwest", "southeast", "northwest", "west", "southwest", "northeast", "east", "northeast", "northwest", "northeast", "northwest" },
  },
  ["祭赛国"] = {
    hub = "jisaiguo", entry = {},
    patrol = { "north", "north", "east", "east", "northeast", "east", "eastup", "southeast", "northwest", "westdown", "west", "southwest", "west", "west", "west", "south", "north", "west", "north", "south", "northup", "southdown", "south", "north", "west", "north", "south", "south", "north", "west", "south", "south", "south", "south", "east", "west", "north", "north", "north", "north", "west", "west", "west", "east", "east", "east", "east", "east", "east", "east", "south", "south", "south", "south", "west", "east", "north", "north" },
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
      -- 南侧林区 6 房闭环（ping 处遇赤身鬼使由 obstacles.lua 自动清障）
      "southup", "southwest", "southeast", "east", "northeast", "west", "north", "northdown",
      -- 返程回到 jingji1
      "north", "eastdown", "southeast", "eastdown", "southeast", "east", "northeast", "eastdown",
    },
  },
  ["小西天"] = {
    hub = "xiaoxitian", entry = {},
    patrol = { "northwest", "northwest", "east", "northeast", "east", "east", "east", "west", "west", "west", "southwest", "west", "north", "west", "southwest", "west", "east", "northeast", "east", "south", "southeast", "southeast", "south", "east", "east", "west", "north", "south", "south", "north", "west", "southwest", "south", "north", "northeast", "north" },
  },
  ["朱紫国"] = {
    hub = "zhuzi", entry = {},
    patrol = { "north", "east", "east", "east", "south", "south", "east", "west", "west", "north", "south", "south", "east", "west", "south", "north", "north", "west", "north", "south", "west", "south", "south", "east", "west", "south", "east", "west", "west", "east", "north", "north", "north", "up", "down", "west", "north", "south", "south", "north", "west", "north", "north", "east", "west", "west", "east", "south", "south", "south", "north", "west", "north", "south", "south", "north", "west", "east", "east", "east", "east", "east", "east", "east", "north", "north", "west", "west", "west", "north", "north", "south", "south", "south" },
  },
  ["麒麟山"] = {
    hub = "qilin", entry = {},
    patrol = { "left", "left", "left", "left", "left", "right", "right", "right", "right", "right" },
  },
  ["盘丝岭"] = {
    hub = "pansi", entry = {},
    patrol = { "southeast", "eastup", "northeast", "eastdown", "eastdown", "down", "down", "down", "down", "down", "up", "up", "up", "up", "up", "westup", "westup", "southwest", "southeast", "southeast", "eastdown", "east", "northeast", "southwest", "west", "westup", "southeast", "southeast", "southeast", "east", "south", "east", "northeast", "southwest", "south", "north", "west", "west", "east", "north", "west", "northwest", "northwest", "west", "southwest", "southeast", "east", "southdown", "northup", "west", "northwest", "southwest", "northeast", "northeast", "west", "northwest", "west", "south", "south", "south", "southwest", "northeast", "north", "west", "east", "north", "north", "east", "southeast", "east", "east", "northwest", "northwest", "northwest", "westdown", "northwest" },
  },
  ["比丘国"] = {
    hub = "biqiu", entry = {},
    patrol = { "east", "east", "west", "south", "north", "southeast", "east", "east", "west", "west", "south", "southwest", "east", "west", "southeast", "southeast", "south", "southwest", "south", "southwest", "south", "east", "southwest", "southeast", "south", "south", "southwest", "east", "southwest", "west", "northwest", "southwest", "northwest", "southeast", "northeast", "southeast", "east", "northeast", "west", "northeast", "north", "north", "northwest", "northeast", "west", "north", "northeast", "north", "northeast", "north", "northwest", "west", "east", "northwest", "northeast", "north", "northwest", "west", "west", "southwest", "east", "south", "west", "south", "southeast", "northwest", "southwest", "north", "south", "northeast", "north", "west", "east", "east", "north", "west", "northwest", "southeast", "northeast", "east" },
  },
  ["无底洞"] = {
    hub = "wudidong", entry = {},
    patrol = { "eastdown", "westup", "southdown", "southwest", "west", "north", "south", "south", "south", "north", "north", "west", "north", "south", "south", "north", "west", "north", "south", "south", "north", "west", "east", "east", "east", "east", "northeast", "northup" },
  },
  ["钦法国"] = {
    hub = "qinfa", entry = {},
    patrol = { "east", "east", "east", "west", "north", "north", "east", "north", "south", "west", "north", "south", "west", "north", "south", "west", "south", "east", "west", "north", "east", "east", "south", "south", "south", "south", "east", "west", "south", "north", "west", "west", "east", "east", "north", "north", "west", "west", "west", "north", "south", "south", "north", "west", "north", "south", "west", "west", "east", "east", "east", "east" },
  },
  ["隐雾山"] = {
    hub = "yinwu", entry = {},
    patrol = { "northeast", "southwest", "northwest", "northwest", "southeast", "southeast", "southeast", "east", "west", "southwest", "southeast", "northwest", "northeast", "northwest", "southwest", "west", "west", "west", "east", "east", "east", "northeast" },
  },
  ["凤仙郡"] = {
    hub = "fengxian", entry = {},
    patrol = { "east", "east", "east", "east", "north", "north", "south", "south", "south", "south", "north", "west", "west", "east", "east", "north", "west", "west", "north", "south", "west", "north", "north", "south", "south", "south", "south", "southeast", "southwest", "northwest", "southeast", "northeast", "northwest", "north", "north", "up", "down", "west", "north", "south", "south", "west", "north", "north", "south", "west", "north", "south", "south", "west", "east", "north", "east", "south", "south", "north", "east", "north" },
  },
  ["玉华县"] = {
    hub = "yuhua", entry = {},
    patrol = { "east", "east", "east", "west", "west", "south", "north", "west", "north", "north", "east", "west", "north", "north", "east", "west", "north", "east", "east", "west", "west", "west", "west", "east", "east", "south", "south", "west", "east", "south", "west", "east", "south", "south", "south", "west", "east", "north", "west", "south", "north", "west", "west", "east", "east", "east" },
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
    patrol = { "east", "north", "east", "west", "north", "east", "west", "north", "south", "south", "south", "west", "north", "south", "west", "south", "north", "west", "north", "east", "west", "north", "south", "south", "west", "south", "north", "east", "east", "east" },
  },
  ["青龙山"] = {
    hub = "qinglong", entry = {},
    patrol = { "northwest", "westup", "westup", "northwest", "northup", "northeast", "northeast", "north", "northwest", "southeast", "south", "southwest", "southwest", "southdown", "southeast", "eastdown", "eastdown", "southeast", "southwest", "southeast", "southdown", "southeast", "northwest", "northup", "northwest", "northeast" },
  },
  ["天竺国"] = {
    hub = "tianzhu", entry = {},
    patrol = { "east", "east", "east", "east", "east", "west", "north", "south", "south", "south", "south", "south", "south", "south", "south", "south", "west", "north", "south", "west", "north", "south", "south", "north", "west", "northwest", "north", "east", "west", "north", "north", "east", "east", "west", "south", "north", "west", "north", "north", "south", "south", "west", "north", "south", "west", "west", "north", "north", "east", "west", "north", "east", "north", "east", "north", "south", "west", "west", "east", "south", "west", "west", "east", "south", "south", "west", "east", "south", "south", "east", "west", "south", "south", "south", "east", "east", "east", "southeast", "northwest", "west", "south", "north", "west", "north", "south", "west", "south", "north", "north", "west", "east", "north", "west", "east", "north", "north", "east", "east", "east", "south", "west", "east", "south", "west", "east", "south", "southeast", "east", "east", "east", "north", "north", "west", "east", "north", "west", "east", "north", "north", "north", "west", "east", "north", "west", "east", "north", "west", "west", "north", "south", "west", "west" },
  },
  ["梅山"] = {
    hub = "meishan", entry = {},
    patrol = { "east", "west", "north", "south", "southwest", "west", "north", "north", "south", "south", "west", "northwest", "west", "west", "east", "east", "southeast", "east", "east", "northeast" },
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

local REGION_ALIASES = {
  ["陈家庄"] = "通天河",
  ["玉华府"] = "玉华县",
}

function Regions.get(name)
  if not name then return nil end
  return Regions.data[name] or Regions.data[REGION_ALIASES[name]]
end

-- 查找某区域的随机落点归位配置
function Regions.get_homing(region_name)
  local reg = Regions.get(region_name)
  local db  = XYJ.fly_homing
  if not reg or not db then return nil end
  return db[reg.hub] or db[region_name]
end

-- 统一巡逻入口：命中随机落点时先自动归位到锚点，再按锚点安全 DFS 巡逻
function Regions.start_patrol(region_name, on_done)
  local reg = Regions.get(region_name)
  if not reg then
    if on_done then on_done(false, "未找到区域配置: " .. tostring(region_name)) end
    return false
  end

  local hm = Regions.get_homing(region_name)
  local patrol = (hm and hm.patrol and #hm.patrol > 0) and hm.patrol or reg.patrol
  if not patrol or #patrol == 0 then
    return false
  end

  local cur_room = XYJ.walker and XYJ.walker.last_room or nil
  local home_steps = nil
  if hm and hm.homing and cur_room then
    home_steps = hm.homing[cur_room] or hm.homing[cur_room .. ".c"]
  end

  if home_steps and #home_steps > 0 then
    XYJ.log("INFO", string.format("[Regions] 【%s】检测到随机落点 %s，先归位（%d 步）再巡逻（%d 步）",
      region_name, cur_room, #home_steps, #patrol))
    XYJ.walker.walk(home_steps, function(ok, reason)
      if not ok then
        if on_done then on_done(false, "归位受阻: " .. tostring(reason)) end
        return
      end
      XYJ.walker.walk(patrol, on_done)
    end)
  else
    XYJ.log("INFO", string.format("[Regions] 启动【%s】精准界内巡逻（共 %d 步）...", region_name, #patrol))
    XYJ.walker.walk(patrol, on_done)
  end
  return true
end

return Regions