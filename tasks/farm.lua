-- ~/xyj-bot/tasks/farm.lua
-- 全服片区刷金卖装 & 定点刷穿戴装模块（#farm gold [片区] [loop [分钟]] | #farm gear <代号> | #farm list | #farm stop）
-- 对标 xyj2026-ultimate: std/room/hockshop.c + std/room/bank.c + cmds/std/get.c
local Farm = {
  mode             = nil,    -- "gold" | "gear"
  state            = "IDLE", -- IDLE / TRAVEL / CHECK_NPC / FIGHT / LOOT / LEAVE_ROOM / TO_DANGPU / SELLING / TO_BANK / SCAN_CASH / DEPOSITING / LEAVE_BANK / RECOVER / WAIT_RESET
  loop_mode        = false,
  reset_wait_min   = 12,
  zone_filter      = nil,
  plan_queue       = {},     -- 当前轮要打的目标列表
  plan_idx         = 1,
  cur_target       = nil,
  cur_zone_key     = nil,
  at_room          = false,
  overweight       = false,
  loot_bag         = {},     -- 本轮明确拾取的可卖战利品 ID 列表（绝不误卖玩家自带装备）
  sell_idx         = 1,
  cash_found       = { gold = 0, silver = 0, coin = 0 },
  _scanning_cash   = false,
  _npc_seen        = false,
  _loot_queue      = {},     -- 顺序摸尸队列：{ { id=..., is_sell=bool, retries=0, recorded=false }, ... }
  _loot_idx        = 1,
  _loot_waiting    = false,
  _loot_done_cb    = nil,
  timers           = {},
  stats            = { rounds = 0, killed = 0, sold = 0, gears = 0 },
}

-- ======================== 7 大安全刷金片区（不含任何师父与任务 NPC） ========================
-- 同一片区内按最优顺序排列，支持 from_prev[上一个target.key] 顺路串联步进
local SEA_ENTRY_WALK = {
  "south", "south", "south", "south", "south", "south", "south", "south",
  "south", "south", "south", "south", "south", "south", "south", "south",
  "east", "east", "east", "dive",
}

local function concat_steps(a, b)
  local res = {}
  for _, v in ipairs(a) do table.insert(res, v) end
  for _, v in ipairs(b) do table.insert(res, v) end
  return res
end

local GOLD_ZONES = {
  {
    key         = "changan",
    label       = "长安片区",
    hub         = "changan",
    skip_family = "将军府",
    targets     = {
      {
        key        = "qin_an",
        name       = "秦安",
        id         = "qin an",
        min_exp    = 60000,
        est_gold   = 1.11,
        walk       = { "east", "east", "south" },
        leave_walk = { "north" }, -- 退回长安东门大街 (outdoors)，非将军府亦可通行
        loot       = { "gold", "silver" },
        sell_ids   = {},
      },
    },
  },
  {
    key         = "putuo",
    label       = "普陀片区",
    hub         = "putuo",
    skip_family = "南海普陀山",
    targets     = {
      {
        key        = "zhangchan",
        name       = "掌禅僧",
        id         = "zhangchan seng",
        min_exp    = 30000,
        est_gold   = 1.00,
        walk       = { "north", "west", "south" },
        leave_walk = { "north", "east" },
        loot       = { "gold", "silver" },
        sell_ids   = {},
      },
      {
        key        = "xingzhe",
        name       = "游方行者",
        id         = "xingzhe",
        min_exp    = 180000,
        est_gold   = 1.00,
        walk       = { "north", "north", "east" },
        from_prev  = { zhangchan = { "north", "east", "north", "east" } },
        leave_walk = {}, -- outdoors
        loot       = { "gold", "silver" },
        sell_ids   = {},
      },
      {
        key        = "shizhe",
        name       = "净瓶使者",
        id         = "shizhe",
        min_exp    = 180000,
        est_gold   = 1.10,
        walk       = { "north", "north", "enter" },
        from_prev  = { xingzhe = { "west", "enter" } },
        leave_walk = { "out" }, -- 退回广场 (outdoors)；同房观音/善财不援护，单点开杀
        loot       = { "gold", "silver", "jingping" },
        sell_ids   = { "jingping" },
      },
    },
  },
  {
    key     = "gao",
    label   = "高老庄片区",
    hub     = "lingtai",
    targets = {
      {
        key        = "gaopo",
        name       = "高婆",
        id         = "gao po",
        min_exp    = 20000,
        est_gold   = 1.02,
        walk       = {
          "southdown", "southdown", "southwest", "southwest", "southdown",
          "south", "southdown", "southeast", "east", "east", "east", "east",
          "north", "north", "west",
        },
        leave_walk = { "east", "north" },
        loot       = { "gold", "silver" },
        sell_ids   = {},
      },
      {
        key        = "gaoxiaojie",
        name       = "高小姐",
        id         = "gao xiaojie",
        min_exp    = 20000,
        est_gold   = 1.00,
        walk       = {
          "southdown", "southdown", "southwest", "southwest", "southdown",
          "south", "southdown", "southeast", "east", "east", "east", "east",
          "north", "north", "north", "west", "up",
        },
        from_prev  = { gaopo = { "east", "north", "west", "up" } },
        leave_walk = { "down", "east" },
        loot       = { "gold", "silver" },
        sell_ids   = {},
      },
    },
  },
  {
    key         = "tianzhu",
    label       = "天竺片区",
    hub         = "tianzhu",
    manual_only = true,
    manual_hint = "进午门需先在天竺十字街头接绣球触发剧情，满足后请用 #farm gold tianzhu 单刷",
    targets     = {
      {
        key        = "tianzhu_king",
        name       = "天竺国王",
        id         = "guo wang",
        min_exp    = 350000,
        est_gold   = 0.54,
        -- 由 fly_homing 归位至 /d/qujing/tianzhu/jiedao14 后出发（经西门/十字街头/午门/朝阳殿至金銮殿）
        walk       = {
          "west", "west", "west",
          "south", "south", "south", "south",
          "east", "east", "east",
          "north", "north", "north", "north",
        },
        leave_walk = { "north" }, -- 退至御花园 (outdoors)
        loot       = { "gold", "silver", "longpao", "zuan jie" },
        sell_ids   = { "longpao", "zuan jie" },
      },
    },
  },
  {
    key         = "huangfeng",
    label       = "黄风岭片区",
    hub         = "huangfeng",
    manual_only = true,
    manual_hint = "进黄风洞需同时携带定风丹并变身花脚蚊子，备齐后请用 #farm gold huangfeng 单刷",
    targets     = {
      {
        key        = "huangfeng",
        name       = "黄风怪",
        id         = "huangfeng guai",
        min_exp    = 1200000,
        est_gold   = 10.02,
        -- fly huangfeng 固定落点 /d/qujing/huangfeng/dongkou，直下 3 步至 in3（原王奶奶 chufang 为单向不可达孤岛已移除）
        walk       = { "northdown", "north", "north" },
        leave_walk = { "south", "south", "southup" }, -- 退回 dongkou (outdoors)
        loot       = { "gold", "silver" },
        sell_ids   = {},
      },
    },
  },
  {
    key     = "meishan",
    label   = "梅山片区",
    hub     = "meishan",
    targets = {
      {
        key        = "guo_shen",
        name       = "郭申",
        id         = "guo shen",
        min_exp    = 1200000,
        est_gold   = 0.14,
        walk       = { "east", "east", "northeast", "northup", "northwest" },
        leave_walk = {}, -- /d/meishan/jixian outdoors
        loot       = { "gold", "silver", "qingfeng sword" },
        sell_ids   = { "qingfeng sword" },
      },
      {
        key        = "zhi_jian",
        name       = "直健",
        id         = "zhi jian",
        min_exp    = 1200000,
        est_gold   = 0.20,
        walk       = { "east", "east", "northeast", "northup", "northwest" },
        from_prev  = { guo_shen = {} }, -- 同房双将，无需移动直接连杀
        leave_walk = {}, -- /d/meishan/jixian outdoors
        loot       = { "gold", "silver", "huangtong chanzhang" },
        sell_ids   = { "huangtong chanzhang" },
      },
    },
  },
  {
    key         = "sea",
    label       = "东海龙宫片区",
    hub         = "changan",
    skip_family = "东海龙宫",
    targets     = {
      {
        key        = "long_biaodi",
        name       = "龙表弟",
        id         = "long biaodi",
        min_exp    = 130000,
        est_gold   = 1.01,
        walk       = concat_steps(SEA_ENTRY_WALK, { "east", "east", "northeast", "east", "east", "northeast", "northeast", "east" }),
        leave_walk = { "west", "southwest", "southwest", "southeast", "southeast" }, -- 退至 /d/sea/girl2 (outdoors)
        loot       = { "gold", "silver" },
        sell_ids   = {},
      },
      {
        key        = "gui_badou",
        name       = "龟八斗",
        id         = "gui badou",
        min_exp    = 200000,
        est_gold   = 1.01,
        walk       = concat_steps(SEA_ENTRY_WALK, { "east", "east", "northeast", "east", "east", "eastup", "east", "south" }),
        from_prev  = { long_biaodi = { "west", "southwest", "southwest", "eastup", "east", "south" } },
        leave_walk = { "north", "west", "westdown", "southeast", "southeast" }, -- 退至 /d/sea/girl2 (outdoors)
        loot       = { "gold", "silver" },
        sell_ids   = {},
      },
      {
        key        = "long_po",
        name       = "龙婆",
        id         = "long po",
        min_exp    = 130000,
        est_gold   = 1.10,
        walk       = concat_steps(SEA_ENTRY_WALK, { "east", "east", "northeast", "east", "east", "eastup", "east", "east", "eastup", "eastup", "east" }),
        from_prev  = {
          gui_badou   = { "north", "east", "eastup", "eastup", "east" },
          long_biaodi = { "west", "southwest", "southwest", "eastup", "east", "east", "eastup", "eastup", "east" },
        },
        leave_walk = { "west", "westdown", "westdown", "west", "west", "westdown", "southeast", "southeast" }, -- 退至 /d/sea/girl2 (outdoors)
        loot       = { "gold", "silver", "jinhua pao" },
        sell_ids   = { "jinhua pao" },
      },
    },
  },
}

-- ======================== 9 档定点刷穿戴装代号池 ========================
local GEAR_TARGETS = {
  baiyang = {
    label = "白羊圣衣 (armor=90)", gear_id = "baiyang shengyi",
    npc_name = "修道士", npc_id = "xiu daoshi", min_exp = 180000,
    hub = "kaifeng", walk = { "east", "northeast" }, leave_walk = {},
  },
  shoupi = {
    label = "兽皮裙 (armor=150)", gear_id = "shoupi qun",
    npc_name = "伶俐虫", npc_id = "lingli chong", min_exp = 600000,
    hub = "pingding", walk = { "southeast", "southeast" }, leave_walk = {},
  },
  shoupi_low = {
    label = "兽皮裙·新手版 (armor=150)", gear_id = "shoupi qun",
    npc_name = "守门牛精", npc_id = "shoumen niujing", min_exp = 40000,
    hub = "qinglong",
    walk = { "northwest", "westup", "westup", "northwest", "northup", "northeast", "northeast", "north" },
    leave_walk = { "south", "southwest" },
  },
  jiasha = {
    label = "锦绒褊衫 (armor=85)", gear_id = "cloth",
    npc_name = "金池长老", npc_id = "jin chi", min_exp = 450000,
    hub = "heifeng",
    walk = { "northwest", "westup", "westup", "westup", "westup", "westup", "westup", "westup", "enter", "south" },
    leave_walk = { "north", "out" },
  },
  jinjia = {
    label = "金环锁子甲 (armor=60)", gear_id = "golden armor",
    npc_name = "太子", npc_id = "tai zi", min_exp = 450000,
    hub = "wuji",
    walk = { "east", "east", "east", "east", "east", "eastup", "southeast", "eastup", "southup" },
    leave_walk = {},
  },
  jinniu = {
    label = "金牛圣衣 (armor=70)", gear_id = "jinniu shengyi",
    npc_name = "亚鲁迪巴", npc_id = "aldebaran", min_exp = 1500000,
    hub = "kaifeng",
    walk = { "east", "northeast", "southup", "westup", "northup", "eastup", "southup" },
    leave_walk = {},
  },
  panlong = {
    label = "蟠龙拐 (damage=75)", gear_id = "panlong guai",
    npc_name = "国丈", npc_id = "guo zhang", min_exp = 1800000,
    hub = "biqiu",
    walk = { "southwest", "south", "south", "southwest", "south", "west", "west" },
    leave_walk = { "east", "east" },
  },
  wufeng = {
    label = "乌凤锏 (damage=65)", gear_id = "wufeng jian",
    npc_name = "玉面公主", npc_id = "yumian gongzhu", min_exp = 650000,
    hub = "jilei",
    walk = { "southwest", "south", "southeast", "southwest", "southeast" },
    leave_walk = { "northwest", "northeast", "northwest" },
  },
  qingfeng = {
    label = "青锋剑 (damage=65)", gear_id = "qingfeng sword",
    npc_name = "郭申", npc_id = "guo shen", min_exp = 1200000,
    hub = "meishan",
    walk = { "east", "east", "northeast", "northup", "northwest" },
    leave_walk = {},
  },
}

-- 长安卖装存钱闭环路径（经 /d/city/ 源码验证）
local PATH_TO_DANGPU       = { "south", "west" }
local PATH_DANGPU_TO_BANK  = { "east", "north", "west", "south" }
local PATH_TO_BANK         = { "west", "south" }
local PATH_BANK_TO_CENTER  = { "north", "east" }

-- 中文数字解析器（解析 i 列表中的黄金/银子/铜板数量，适配 bank.c deposit <数量> <币种>）
local CN_D = { ["零"]=0, ["一"]=1, ["二"]=2, ["两"]=2, ["三"]=3, ["四"]=4, ["五"]=5, ["六"]=6, ["七"]=7, ["八"]=8, ["九"]=9 }
local CN_U = { ["十"]=10, ["百"]=100, ["千"]=1000 }

local function parse_cn_sec(s)
  local total, cur = 0, 0
  for ch in s:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
    if CN_D[ch] then
      cur = CN_D[ch]
    elseif CN_U[ch] then
      local u = CN_U[ch]
      if cur == 0 and u == 10 then cur = 1 end
      total = total + cur * u
      cur = 0
    end
  end
  return total + cur
end

local function parse_cn_num(str)
  if not str or str == "" then return 0 end
  local num = tonumber(str)
  if num then return num end
  local wan, rest = str:match("^(.-)万(.*)$")
  if wan then
    return parse_cn_sec(wan) * 10000 + parse_cn_sec(rest)
  end
  return parse_cn_sec(str)
end

local function clear_timers()
  for k, id in pairs(Farm.timers) do
    if id then killTimer(id) end
    Farm.timers[k] = nil
  end
end

local function set_timer(name, sec, fn)
  if Farm.timers[name] then
    killTimer(Farm.timers[name])
    Farm.timers[name] = nil
  end
  Farm.timers[name] = XYJ.reg_timer(tempTimer(sec, function()
    Farm.timers[name] = nil
    fn()
  end))
end

local function is_active()
  return XYJ.runner and XYJ.runner.is_running("farm")
end

local function shutdown(reason)
  clear_timers()
  Farm.mode           = nil
  Farm.state          = "IDLE"
  Farm.loop_mode      = false
  Farm.cur_target     = nil
  Farm.cur_zone_key   = nil
  Farm.at_room        = false
  Farm.overweight     = false
  Farm._scanning_cash = false
  Farm._npc_seen      = false
  Farm._loot_queue    = {}
  Farm._loot_idx      = 1
  Farm._loot_waiting  = false
  Farm._loot_done_cb  = nil
  if XYJ.fly      then XYJ.fly.cancel() end
  if XYJ.walker   then XYJ.walker.stop() end
  if XYJ.combat   and XYJ.combat.active then XYJ.combat.stop("刷金刷装模块退出") end
  if XYJ.recovery and XYJ.recovery.active then XYJ.recovery.stop() end
  XYJ.log("INFO", string.format("[Farm] 刷金/刷装已关闭（累计 %d 轮，击杀 %d，卖装 %d，刷装 %d，原因：%s）",
    Farm.stats.rounds, Farm.stats.killed, Farm.stats.sold, Farm.stats.gears, tostring(reason or "done")))
end

-- 构建本轮可执行刷金队列（自动按武学过滤 + 跳过本门派）
local function build_gold_queue(zone_filter)
  local st  = XYJ.status and XYJ.status.data or {}
  local exp = st.exp or 0
  local fam = st.family or ""
  local queue = {}

  for _, z in ipairs(GOLD_ZONES) do
    local explicit = (zone_filter and zone_filter ~= "")
    if (not explicit or z.key == zone_filter) then
      if z.manual_only and not explicit then
        XYJ.log("INFO", string.format("[Farm] 默认路线自动跳过【%s】（%s）", z.label, z.manual_hint or "需前置条件"))
      elseif z.skip_family and fam == z.skip_family then
        XYJ.log("INFO", string.format("[Farm] 自动跳过本门派片区【%s】", z.label))
      else
        for _, t in ipairs(z.targets) do
          if exp >= t.min_exp then
            table.insert(queue, { zone = z, target = t })
          end
        end
      end
    end
  end
  return queue
end

local run_next_gold, leave_current_room, settle_in_changan, sell_next_loot, go_bank_and_deposit, finish_gold_round

-- 安全飞行封装：若因状态不足自动 Recovery 重试 1 次；若因战斗标记残留延迟 2.5s 自动重试最多 2 次
local function safe_fly_go(hub, cb, retried, combat_retries)
  combat_retries = combat_retries or 0
  XYJ.fly.go(hub, function(ok, reason)
    if not is_active() then return end
    local r_str = tostring(reason or "")
    if not ok and r_str:find("战斗中", 1, true) and combat_retries < 2 then
      local nxt = combat_retries + 1
      XYJ.log("WARN", string.format("[Farm] 飞往 %s 遇战斗状态残留，2.5s 后自动重试起飞 (%d/2)...", hub, nxt))
      set_timer("fly_combat_retry", 2.5, function()
        if is_active() then safe_fly_go(hub, cb, retried, nxt) end
      end)
      return
    end
    if not ok and not retried and (
      r_str:find("精神", 1, true) or r_str:find("气血", 1, true) or r_str:find("法力", 1, true)
      or r_str == "low_sen" or r_str == "low_kee" or r_str == "low_mana"
    ) then
      XYJ.log("WARN", string.format("[Farm] 飞往 %s 前状态不足 (%s)，自动恢复满状态后重试起飞...", hub, r_str))
      Farm.state = "RECOVER"
      XYJ.recovery.start(function()
        if not is_active() then return end
        Farm.state = "TRAVEL"
        safe_fly_go(hub, cb, true, combat_retries)
      end)
      return
    end
    cb(ok, reason)
  end)
end

-- 通用随机落点归位封装：飞抵 hub 后若 fly_homing 中有该枢纽归位表，先归位至 anchor 再执行 walk
local function fly_and_walk(hub, walk_steps, cb)
  safe_fly_go(hub, function(ok, reason)
    if not is_active() then return end
    if not ok then
      cb(false, "飞行失败: " .. tostring(reason))
      return
    end
    local function do_main_walk()
      if not is_active() then return end
      if not walk_steps or #walk_steps == 0 then
        cb(true, "arrived")
        return
      end
      XYJ.walker.walk(walk_steps, function(ok2, r2)
        if not is_active() then return end
        cb(ok2, r2)
      end)
    end

    local h_info = XYJ.fly_homing and XYJ.fly_homing[hub]
    local landed = XYJ.walker and XYJ.walker.last_room
    if h_info and h_info.homing and landed and h_info.homing[landed] then
      local h_steps = h_info.homing[landed]
      if #h_steps > 0 then
        XYJ.log("INFO", string.format("[Farm] 检测到随机落点 %s，先归位至 %s (%d 步)...",
          landed, h_info.anchor, #h_steps))
        XYJ.walker.walk(h_steps, function(hok, hr)
          if not is_active() then return end
          if not hok then
            cb(false, "归位受阻: " .. tostring(hr))
            return
          end
          do_main_walk()
        end)
        return
      end
    end
    do_main_walk()
  end)
end

-- 顺序摸尸引擎：遇 busy 延迟 1.2s 重试（单条最多 4 次），兵器尸体未搜到时自动补检地面 get <id>，实捡才登记至 loot_bag
local function step_loot()
  if not is_active() or Farm.state ~= "LOOT" then return end
  if Farm._loot_idx > #Farm._loot_queue then
    Farm._loot_waiting = false
    local done = Farm._loot_done_cb
    Farm._loot_done_cb = nil
    if done then done() end
    return
  end
  local cur = Farm._loot_queue[Farm._loot_idx]
  Farm._loot_waiting = true
  if cur.ground_mode then
    XYJ.sender.send("get " .. cur.id)
    set_timer("loot_step", 0.7, function()
      if not is_active() or Farm.state ~= "LOOT" then return end
      Farm._loot_waiting = false
      Farm._loot_idx = Farm._loot_idx + 1
      step_loot()
    end)
  else
    XYJ.sender.send("get " .. cur.id .. " from corpse")
    set_timer("loot_step", 0.9, function()
      if not is_active() or Farm.state ~= "LOOT" then return end
      Farm._loot_waiting = false
      if cur.is_sell and not cur.recorded and not cur.ground_tried then
        cur.ground_tried = true
        cur.ground_mode  = true
        step_loot()
        return
      end
      Farm._loot_idx = Farm._loot_idx + 1
      step_loot()
    end)
  end
end

local function start_loot_sequence(loot_list, sell_list, done_fn)
  local sell_set = {}
  for _, sid in ipairs(sell_list or {}) do sell_set[sid] = true end
  Farm._loot_queue   = {}
  Farm._loot_idx     = 1
  Farm._loot_waiting = false
  Farm._loot_done_cb = done_fn
  for _, lid in ipairs(loot_list or { "gold", "silver" }) do
    table.insert(Farm._loot_queue, {
      id       = lid,
      is_sell  = (sell_set[lid] == true),
      retries  = 0,
      recorded = false,
    })
  end
  Farm.state = "LOOT"
  -- 战斗结束稍等 0.4s 避开尾帧 busy
  set_timer("loot_start", 0.4, step_loot)
end

leave_current_room = function(after_fn)
  local t = Farm.cur_target
  if Farm.at_room and t and t.leave_walk and #t.leave_walk > 0 then
    Farm.state   = "LEAVE_ROOM"
    Farm.at_room = false
    XYJ.walker.walk(t.leave_walk, function()
      if is_active() then after_fn() end
    end)
  else
    Farm.at_room = false
    after_fn()
  end
end

run_next_gold = function()
  if not is_active() then return end
  clear_timers()

  if Farm.overweight or Farm.plan_idx > #Farm.plan_queue then
    leave_current_room(settle_in_changan)
    return
  end

  local item = Farm.plan_queue[Farm.plan_idx]
  local z    = item.zone
  local t    = item.target
  local prev = Farm.cur_target
  local same_zone_steps = (Farm.at_room and Farm.cur_zone_key == z.key and prev and t.from_prev and t.from_prev[prev.key]) or nil

  local function arrive_and_check()
    if not is_active() then return end
    Farm.cur_target   = t
    Farm.cur_zone_key = z.key
    Farm.at_room      = true
    Farm.state        = "CHECK_NPC"
    Farm._npc_seen    = false
    XYJ.sender.send("look")

    set_timer("check_npc", 1.2, function()
      if not is_active() or Farm.state ~= "CHECK_NPC" then return end
      if Farm._npc_seen then
        Farm.state = "FIGHT"
        XYJ.log("OK", string.format("[Farm] [%s] 锁定肥羊 %s(%s)！开杀", z.label, t.name, t.id))
        XYJ.combat.engage(t.id, { kill_mode = true, follow = false }, function(ok, reason)
          if not is_active() or Farm.state ~= "FIGHT" then return end
          if ok then
            Farm.stats.killed = Farm.stats.killed + 1
            start_loot_sequence(t.loot or { "gold", "silver" }, t.sell_ids or {}, function()
              if not is_active() then return end
              if Farm.overweight then
                XYJ.log("WARN", "[Farm] 触发负重护栏！立刻中断本轮剩余目标，回长安卖装存钱")
                leave_current_room(settle_in_changan)
                return
              end
              XYJ.recovery.start(function()
                if not is_active() then return end
                Farm.plan_idx = Farm.plan_idx + 1
                run_next_gold()
              end)
            end)
          else
            XYJ.log("WARN", string.format("[Farm] 击杀 %s 中止 (%s)，跳过下一目标", t.name, tostring(reason)))
            Farm.plan_idx = Farm.plan_idx + 1
            run_next_gold()
          end
        end)
      else
        XYJ.log("INFO", string.format("[Farm] [%s] %s(%s) 尚未刷新，跳过下一目标", z.label, t.name, t.id))
        Farm.plan_idx = Farm.plan_idx + 1
        run_next_gold()
      end
    end)
  end

  if same_zone_steps then
    Farm.state = "TRAVEL"
    XYJ.log("INFO", string.format("[Farm] 同片区顺路连刷 -> %s (%d 步)", t.name, #same_zone_steps))
    XYJ.walker.walk(same_zone_steps, function(ok, reason)
      if not is_active() then return end
      if not ok then
        XYJ.log("WARN", "[Farm] 同片区顺路受阻：" .. tostring(reason) .. "，改由起飞前往")
        leave_current_room(function()
          Farm.cur_zone_key = nil
          run_next_gold()
        end)
        return
      end
      arrive_and_check()
    end)
  else
    leave_current_room(function()
      if not is_active() then return end
      Farm.state = "TRAVEL"
      XYJ.log("INFO", string.format("[Farm] 前往 [%s] %s -> fly %s (%d 步)", z.label, t.name, z.hub, #t.walk))
      fly_and_walk(z.hub, t.walk, function(ok2, r2)
        if not is_active() then return end
        if not ok2 then
          local err_s = tostring(r2 or "")
          if err_s:find("避水咒", 1, true) then
            XYJ.log("WARN", "[Farm] 未携带避水咒，跳过东海龙宫片区，继续后续片区！")
            while Farm.plan_idx <= #Farm.plan_queue and Farm.plan_queue[Farm.plan_idx].zone.key == z.key do
              Farm.plan_idx = Farm.plan_idx + 1
            end
          else
            XYJ.log("WARN", "[Farm] 前往目标受阻：" .. err_s .. "，跳过")
            Farm.plan_idx = Farm.plan_idx + 1
          end
          run_next_gold()
          return
        end
        arrive_and_check()
      end)
    end)
  end
end

-- ======================== 长安「当铺卖装 -> 钱庄全额存钱 -> 归位」闭环 ========================

sell_next_loot = function()
  if not is_active() then return end
  clear_timers()
  if Farm.sell_idx > #Farm.loot_bag then
    Farm.loot_bag = {}
    XYJ.log("OK", "[Farm] 战利品清仓完毕，前往相记钱庄存钱...")
    Farm.state = "TO_BANK"
    XYJ.walker.walk(PATH_DANGPU_TO_BANK, function(ok, reason)
      if not is_active() then return end
      if not ok then
        XYJ.log("WARN", "[Farm] 前往钱庄受阻：" .. tostring(reason))
        XYJ.runner.release("去钱庄受阻")
        return
      end
      go_bank_and_deposit()
    end)
    return
  end

  local sid = Farm.loot_bag[Farm.sell_idx]
  Farm.sell_idx = Farm.sell_idx + 1
  Farm.state = "SELLING"
  XYJ.sender.send("sell " .. sid)
  set_timer("sell_step", 1.3, sell_next_loot)
end

go_bank_and_deposit = function()
  if not is_active() then return end
  clear_timers()
  Farm.state          = "SCAN_CASH"
  Farm.cash_found     = { gold = 0, silver = 0, coin = 0 }
  Farm._scanning_cash = true
  XYJ.log("INFO", "[Farm] 已入相记钱庄，扫描背包金银铜板并全额存入...")
  XYJ.sender.send("i")

  set_timer("do_deposit", 1.2, function()
    if not is_active() or Farm.state ~= "SCAN_CASH" then return end
    Farm._scanning_cash = false
    Farm.state = "DEPOSITING"

    local cmds = {}
    if Farm.cash_found.gold   > 0 then table.insert(cmds, "deposit " .. Farm.cash_found.gold   .. " gold") end
    if Farm.cash_found.silver > 0 then table.insert(cmds, "deposit " .. Farm.cash_found.silver .. " silver") end
    if Farm.cash_found.coin   > 0 then table.insert(cmds, "deposit " .. Farm.cash_found.coin   .. " coin") end

    local function step_dep(idx)
      if not is_active() then return end
      if idx > #cmds then
        XYJ.sender.send("balance")
        set_timer("leave_bank", 1.0, function()
          if not is_active() then return end
          Farm.state = "LEAVE_BANK"
          XYJ.walker.walk(PATH_BANK_TO_CENTER, function()
            if is_active() then finish_gold_round() end
          end)
        end)
        return
      end
      XYJ.sender.send(cmds[idx])
      set_timer("dep_next", 1.3, function() step_dep(idx + 1) end)
    end

    if #cmds == 0 then
      XYJ.log("INFO", "[Farm] 身上暂无可存现金，返回长安中心")
      step_dep(1)
    else
      XYJ.log("OK", string.format("[Farm] 准备存入：黄金 %d / 白银 %d / 铜板 %d",
        Farm.cash_found.gold, Farm.cash_found.silver, Farm.cash_found.coin))
      step_dep(1)
    end
  end)
end

settle_in_changan = function()
  if not is_active() then return end
  clear_timers()
  Farm.overweight   = false
  Farm.cur_target   = nil
  Farm.cur_zone_key = nil
  Farm.at_room      = false

  local has_loot = (#Farm.loot_bag > 0)
  XYJ.log("INFO", has_loot
    and string.format("[Farm] 飞回长安董记当铺变现 (%d 件战利品) 并存钱...", #Farm.loot_bag)
    or "[Farm] 飞回长安相记钱庄存入全部现金...")

  safe_fly_go("changan", function(ok, reason)
    if not is_active() then return end
    if not ok then
      XYJ.log("WARN", "[Farm] 飞回长安失败：" .. tostring(reason))
      XYJ.runner.release("回长安失败")
      return
    end
    if has_loot then
      Farm.state = "TO_DANGPU"
      XYJ.walker.walk(PATH_TO_DANGPU, function(ok2, r2)
        if not is_active() then return end
        if not ok2 then
          XYJ.log("WARN", "[Farm] 进入当铺受阻：" .. tostring(r2))
          XYJ.runner.release("进当铺受阻")
          return
        end
        Farm.sell_idx = 1
        sell_next_loot()
      end)
    else
      Farm.state = "TO_BANK"
      XYJ.walker.walk(PATH_TO_BANK, function(ok2, r2)
        if not is_active() then return end
        if not ok2 then
          XYJ.log("WARN", "[Farm] 进入钱庄受阻：" .. tostring(r2))
          XYJ.runner.release("进钱庄受阻")
          return
        end
        go_bank_and_deposit()
      end)
    end
  end)
end

finish_gold_round = function()
  if not is_active() then return end
  clear_timers()
  Farm.stats.rounds = Farm.stats.rounds + 1
  if not Farm.loop_mode then
    XYJ.log("OK", string.format("[Farm] 单轮刷金卖装存钱圆满完成（已归位长安中心，累计 %d 轮）", Farm.stats.rounds))
    XYJ.runner.release("单轮刷金完成")
    return
  end

  local wait_sec = math.max(60, (Farm.reset_wait_min or 12) * 60)
  Farm.state = "WAIT_RESET"
  XYJ.log("OK", string.format("[Farm] 第 %d 轮刷金存钱完成！等待 %d 分钟待肥羊刷新后开启下一轮...",
    Farm.stats.rounds, Farm.reset_wait_min or 12))
  set_timer("reset_wait", wait_sec, function()
    if not is_active() or Farm.state ~= "WAIT_RESET" then return end
    Farm.plan_queue = build_gold_queue(Farm.zone_filter)
    Farm.plan_idx   = 1
    Farm.loot_bag   = {}
    run_next_gold()
  end)
end

-- ======================== 公开控制接口 ========================

function Farm.start_gold(zone_filter, loop_mode, wait_min)
  if not XYJ.status or XYJ.status.data.updated_at == 0 then
    XYJ.log("WARN", "[Farm] 请先执行 #sync 同步角色武学与门派，以便自动过滤战力与跳过本门派")
    return
  end
  local queue = build_gold_queue(zone_filter)
  if #queue == 0 then
    XYJ.log("WARN", "[Farm] 当前武学或片区筛选下无合适刷金目标（可用 #farm list 查看全部片区）")
    return
  end

  XYJ.runner.acquire("farm", shutdown)
  Farm.mode           = "gold"
  Farm.loop_mode      = (loop_mode == true)
  Farm.reset_wait_min = tonumber(wait_min) or 12
  Farm.zone_filter    = zone_filter
  Farm.plan_queue     = queue
  Farm.plan_idx       = 1
  Farm.loot_bag       = {}
  Farm.overweight     = false
  Farm.cur_target     = nil
  Farm.cur_zone_key   = nil
  Farm.at_room        = false

  XYJ.log("OK", string.format("[Farm] 启动片区刷金（共 %d 个目标，模式：%s%s）",
    #queue,
    Farm.loop_mode and "循环" or "单轮",
    Farm.loop_mode and ("，间隔 " .. Farm.reset_wait_min .. " 分钟") or ""))
  run_next_gold()
end

function Farm.start_gear(code)
  code = code and code:lower():gsub("^%s+", ""):gsub("%s+$", "") or ""
  local g = GEAR_TARGETS[code]
  if not g then
    XYJ.log("WARN", "[Farm] 未知装备代号：" .. tostring(code) .. "，请输入 #farm list 查看")
    return
  end
  if not XYJ.status or XYJ.status.data.updated_at == 0 then
    XYJ.log("WARN", "[Farm] 请先执行 #sync 同步角色武学")
    return
  end
  local exp = XYJ.status.data.exp or 0
  if exp < g.min_exp then
    XYJ.log("WARN", string.format("[Farm] 战力预检未通过：%s 建议武学 ≥ %d 万（当前 %d 万），已拦截防送死",
      g.label, math.floor(g.min_exp / 10000), math.floor(exp / 10000)))
    return
  end

  XYJ.runner.acquire("farm", shutdown)
  Farm.mode       = "gear"
  Farm.loop_mode  = false
  Farm.cur_target = { id = g.npc_id, name = g.npc_name, leave_walk = g.leave_walk }
  Farm.at_room    = false
  Farm.state      = "TRAVEL"

  XYJ.log("OK", string.format("[Farm] 启动定点刷装：%s <- %s(%s) -> fly %s", g.label, g.npc_name, g.npc_id, g.hub))
  fly_and_walk(g.hub, g.walk, function(ok2, r2)
    if not is_active() then return end
    if not ok2 then
      XYJ.log("WARN", "[Farm] 前往刷装点受阻：" .. tostring(r2))
      XYJ.runner.release("寻路受阻")
      return
    end
    Farm.at_room   = true
    Farm.state     = "CHECK_NPC"
    Farm._npc_seen = false
    XYJ.sender.send("look")
    set_timer("gear_check", 1.2, function()
      if not is_active() or Farm.state ~= "CHECK_NPC" then return end
      if not Farm._npc_seen then
        XYJ.log("WARN", string.format("[Farm] 目标 %s(%s) 当前未刷新，请稍后再试", g.npc_name, g.npc_id))
        leave_current_room(function() XYJ.runner.release("目标未刷新") end)
        return
      end
      Farm.state = "FIGHT"
      XYJ.combat.engage(g.npc_id, { kill_mode = true, follow = false }, function(ok3, r3)
        if not is_active() or Farm.state ~= "FIGHT" then return end
        if not ok3 then
          XYJ.log("WARN", "[Farm] 刷装战斗中止：" .. tostring(r3))
          XYJ.runner.release("刷装战斗中止")
          return
        end
        start_loot_sequence({ g.gear_id }, {}, function()
          if not is_active() then return end
          XYJ.sender.send("get " .. g.gear_id)
          set_timer("gear_return", 0.8, function()
            if not is_active() then return end
            Farm.stats.gears = Farm.stats.gears + 1
            leave_current_room(function()
              safe_fly_go("changan", function()
                XYJ.log("OK", string.format("[Farm] 已击杀 %s 并拾取【%s】，已安全返回长安中心！", g.npc_name, g.label))
                XYJ.runner.release("定点刷装完成")
              end)
            end)
          end)
        end)
      end)
    end)
  end)
end

function Farm.list()
  local hr = string.rep("=", 76)
  local title = string.rep("=", 27) .. "【刷金片区与刷装代号】" .. string.rep("=", 27)
  local lines = {
    "\n<cyan>" .. title .. "<reset>",
    "  <yellow>■ 默认刷金片区 (#farm gold [片区] [loop [分钟]])<reset>",
    "    <white>changan   <reset>长安片区：秦安 (1.11金；将军府自动跳过)",
    "    <white>putuo     <reset>普陀片区：掌禅僧 / 游方行者 / 净瓶使者 (3.10金；普陀跳过)",
    "    <white>gao       <reset>高老庄：高婆 / 高小姐 (2.02金)",
    "    <white>meishan   <reset>梅山集仙坡双将：郭申 / 直健，顺手卖青锋剑+禅杖 (0.34金)",
    "    <white>sea       <reset>东海龙宫：龙表弟 / 龟八斗 / 龙婆 (3.12金；需避水咒，无则跳过)",
    "",
    "  <yellow>■ 剧情门槛片区（默认跳过，满足前置后支持单刷）<reset>",
    "    <white>tianzhu   <reset>天竺国王 (0.54金) <light_grey>需先在十字街头接绣球 -> #farm gold tianzhu<reset>",
    "    <white>huangfeng <reset>黄风怪 (10.02金)  <light_grey>需定风丹+变身花脚蚊子 -> #farm gold huangfeng<reset>",
    "",
    "  <yellow>■ 定点刷穿戴装 (#farm gear <代号>)<reset>",
  }
  local order = { "baiyang", "shoupi", "shoupi_low", "jiasha", "jinjia", "jinniu", "panlong", "wufeng", "qingfeng" }
  for _, k in ipairs(order) do
    local g = GEAR_TARGETS[k]
    table.insert(lines, string.format("    <white>%-10s<reset>%s  <light_grey>← %s (建议≥%d万)<reset>",
      k, g.label, g.npc_name, math.floor(g.min_exp / 10000)))
  end
  table.insert(lines, "<cyan>" .. hr .. "<reset>\n")
  local out = table.concat(lines, "\n")
  tempTimer(0, function() cecho(out) end)
end

function Farm.stop()
  if is_active() then
    XYJ.runner.release("手动停止")
  else
    shutdown("手动停止")
  end
end

-- ======================== 精确触发器 ========================

-- 1. 房间物件栏确认目标 NPC 在场
XYJ.reg_trigger(tempRegexTrigger("^  .+\\(([A-Za-z0-9_ -]+)\\)", function()
  if not is_active() or Farm.state ~= "CHECK_NPC" or not Farm.cur_target then return end
  local seen = matches[2]:lower():gsub("^%s+", ""):gsub("%s+$", "")
  if seen == Farm.cur_target.id then
    Farm._npc_seen = true
  end
end))

-- 2. 摸尸 busy 重试（延迟 1.2s，单条最多重试 4 次）
XYJ.reg_trigger(tempRegexTrigger("^(?:你上一个动作还没有完成|你现在正忙着呢|你正忙着呢)", function()
  if not is_active() or Farm.state ~= "LOOT" or not Farm._loot_waiting then return end
  local cur = Farm._loot_queue[Farm._loot_idx]
  if not cur then return end
  if Farm.timers["loot_step"] then
    killTimer(Farm.timers["loot_step"])
    Farm.timers["loot_step"] = nil
  end
  Farm._loot_waiting = false
  if cur.retries < 4 then
    cur.retries = cur.retries + 1
    XYJ.log("INFO", string.format("[Farm] 摸尸 busy，1.2s 后重试 get %s from corpse (%d/4)", cur.id, cur.retries))
    set_timer("loot_retry", 1.2, step_loot)
  else
    XYJ.log("WARN", string.format("[Farm] 摸尸 get %s from corpse 重试达上限，跳过", cur.id))
    Farm._loot_idx = Farm._loot_idx + 1
    step_loot()
  end
end))

-- 3. 实捡实记：仅当真正从尸体或地面拾取到该战利品时，才登记进待卖清单（对标 cmds/std/get.c）
XYJ.reg_trigger(tempRegexTrigger("^(?:你从.+(?:身上(?:搜出|除下)|中拿出)|你捡起).+。", function()
  if not is_active() or Farm.state ~= "LOOT" or not Farm._loot_waiting then return end
  local cur = Farm._loot_queue[Farm._loot_idx]
  if not cur then return end
  if cur.is_sell and not cur.recorded then
    cur.recorded = true
    table.insert(Farm.loot_bag, cur.id)
    XYJ.log("OK", string.format("[Farm] 实捡待卖战利品 -> %s", cur.id))
  end
  if Farm.timers["loot_step"] then
    killTimer(Farm.timers["loot_step"])
    Farm.timers["loot_step"] = nil
  end
  Farm._loot_waiting = false
  Farm._loot_idx = Farm._loot_idx + 1
  set_timer("loot_next", 0.25, step_loot)
end))

-- 4. 昏迷苏醒护栏（防被机关/三昧神风吹晕后盲发 fly 导致中断）
XYJ.reg_trigger(tempRegexTrigger("你的眼前一黑，接着什么也不知道了", function()
  if not is_active() or Farm.state == "UNCONSCIOUS" then return end
  clear_timers()
  Farm.state        = "UNCONSCIOUS"
  Farm.at_room      = false
  Farm.cur_zone_key = nil
  Farm._loot_waiting = false
  if XYJ.fly      then XYJ.fly.cancel() end
  if XYJ.walker   then XYJ.walker.stop() end
  if XYJ.combat   and XYJ.combat.active then XYJ.combat.stop("角色昏迷暂停") end
  if XYJ.recovery and XYJ.recovery.active then XYJ.recovery.stop() end
  XYJ.log("WARN", "[Farm] 检测到角色昏迷！已暂停寻路与飞行，静候苏醒后自动恢复并继续...")
end))

XYJ.reg_trigger(tempRegexTrigger("慢慢地你终于又有了知觉", function()
  if not is_active() or Farm.state ~= "UNCONSCIOUS" then return end
  XYJ.log("OK", "[Farm] 角色已苏醒！1.5s 后自动恢复状态并安全续跑")
  set_timer("wake_recover", 1.5, function()
    if not is_active() or Farm.state ~= "UNCONSCIOUS" then return end
    Farm.state = "RECOVER"
    XYJ.recovery.start(function()
      if not is_active() then return end
      if Farm.mode == "gold" then
        Farm.plan_idx = Farm.plan_idx + 1
        if Farm.overweight or Farm.plan_idx > #Farm.plan_queue then
          settle_in_changan()
        else
          run_next_gold()
        end
      else
        XYJ.fly.go("changan", function()
          XYJ.log("WARN", "[Farm] 刷装期间遭遇昏迷，已苏醒恢复并返回长安中心")
          XYJ.runner.release("昏迷后安全返回")
        end)
      end
    end)
  end)
end))

-- 5. 负重护栏监测
XYJ.reg_trigger(tempRegexTrigger("(?:对你而言太重了|拿不动|负重不足|负重太高|负荷过重)", function()
  if is_active() and (Farm.state == "LOOT" or Farm.state == "FIGHT") then
    Farm.overweight = true
  end
end))

-- 3. 卖装统计
XYJ.reg_trigger(tempRegexTrigger("掌柜的唱道：.+，当.+。", function()
  if is_active() and Farm.state == "SELLING" then
    Farm.stats.sold = Farm.stats.sold + 1
  end
end))

-- 4. 钱庄内解析 i 列表中的金/银/铜板精确数量
XYJ.reg_trigger(tempRegexTrigger("^\\s*(.+)两黄金\\(Gold\\)", function()
  if is_active() and Farm._scanning_cash then
    Farm.cash_found.gold = parse_cn_num(matches[2]:gsub("^%s+", ""):gsub("%s+$", ""))
  end
end))

XYJ.reg_trigger(tempRegexTrigger("^\\s*(.+)两银子\\(Silver\\)", function()
  if is_active() and Farm._scanning_cash then
    Farm.cash_found.silver = parse_cn_num(matches[2]:gsub("^%s+", ""):gsub("%s+$", ""))
  end
end))

XYJ.reg_trigger(tempRegexTrigger("^\\s*(.+)文钱\\(Coin\\)", function()
  if is_active() and Farm._scanning_cash then
    Farm.cash_found.coin = parse_cn_num(matches[2]:gsub("^%s+", ""):gsub("%s+$", ""))
  end
end))

return Farm
