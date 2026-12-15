-- ~/xyj-bot/tasks/baihua.lua
local Baihua = {
  state         = "IDLE", -- IDLE / TRAVEL / WANDER / ENGAGE / FIGHTING / HARVEST / RECOVER
  loop_mode     = false,
  disarmed      = false,
  capturing_inv = false,
  equipped_ids  = {},
  snapshot      = nil,
  timers        = {},
  stats         = { eaten = 0, angry = 0, rounds = 0 },
  cfg = {
    fight_sec    = 25,   -- 单轮最长切磋秒数（到点主动 stop 领花）
    hp_poll_sec  = 6.0,  -- 切磋中 hp 轮询间隔
    wander_sec   = 2.2,  -- 百花谷随机漫步间隔
    safe_kee_pct = 0.60, -- 高于游戏内 wimpy 30，确保脚本先 stop 领花
    safe_sen_pct = 0.60,
    safe_eff_pct = 80,   -- 受伤上限低于 80% 立即停手
    gate = {
      weapon_lvl = 100,     -- 兵器基础技能最低 100 级
      weapon_eff = 180,     -- 兵器或法术有效等级最低 180
      min_exp    = 1000000, -- 最低武学 100 万
      min_dx     = 1200,    -- 最低道行 1200 年
      min_kee    = 1200,    -- 最低气血上限
      min_force  = 1500,    -- 最低最大内力
    },
  },
}

local DIRS = { "north", "south", "east", "west" }
local WEAPON_SLOTS = { "sword", "stick", "blade", "whip", "staff", "spear", "axe", "hammer", "fork", "mace", "rake" }
local ARMOR_KEYWORDS = {
  "衣", "袍", "衫", "袄", "甲", "胄", "盔", "帽", "冠", "巾",
  "靴", "鞋", "履", "带", "裙", "裤", "戒", "链", "镯",
  "披风", "斗篷", "护腕", "手套", "盾",
}

local function is_armor_name(name)
  for _, kw in ipairs(ARMOR_KEYWORDS) do
    if name:find(kw, 1, true) then return true end
  end
  return false
end

local function clear_timers()
  for name, id in pairs(Baihua.timers) do
    if id then killTimer(id) end
    Baihua.timers[name] = nil
  end
end

local function set_timer(name, sec, fn)
  if Baihua.timers[name] then
    killTimer(Baihua.timers[name])
    Baihua.timers[name] = nil
  end
  Baihua.timers[name] = XYJ.reg_timer(tempTimer(sec, function()
    Baihua.timers[name] = nil
    fn()
  end))
end

-- 记录当前装配并卸防（扫描 i 获取精确兵器 ID，过滤防具，不碰 force/spells）
local function disarm()
  if Baihua.disarmed then return end
  local en = XYJ.skills and XYJ.skills.enabled or {}
  local st = XYJ.status and XYJ.status.data or {}

  Baihua.snapshot = {
    parry        = en.parry and en.parry.id or nil,
    dodge        = en.dodge and en.dodge.id or nil,
    unarmed      = en.unarmed and en.unarmed.id or nil,
    force_factor = st.force_factor or 0,
    mana_factor  = st.mana_factor or 0,
    weapons      = {},
  }

  Baihua.disarmed = true
  Baihua.capturing_inv = true
  Baihua.equipped_ids = {}
  XYJ.log("INFO", "[Baihua] 正在扫描装备并切换为挨打模式（卸兵器/清加力/关防御激发）")
  XYJ.sender.send("i")

  set_timer("disarm_apply", 0.8, function()
    Baihua.capturing_inv = false
    local cmds = {}
    for _, id in ipairs(Baihua.equipped_ids) do
      table.insert(Baihua.snapshot.weapons, id)
      table.insert(cmds, "unwield " .. id)
    end
    table.insert(cmds, "enforce 0")
    table.insert(cmds, "enchant 0")
    table.insert(cmds, "enable parry none")
    table.insert(cmds, "enable dodge none")
    table.insert(cmds, "enable unarmed none")
    XYJ.sender.send_batch(cmds)
  end)
end

-- 退出时自动还原装配与兵器
local function restore_gear()
  if not Baihua.disarmed or not Baihua.snapshot then return end
  local s = Baihua.snapshot
  Baihua.disarmed = false
  Baihua.snapshot = nil
  Baihua.capturing_inv = false

  local cmds = {}
  if s.parry   then table.insert(cmds, "enable parry " .. s.parry) end
  if s.dodge   then table.insert(cmds, "enable dodge " .. s.dodge) end
  if s.unarmed then table.insert(cmds, "enable unarmed " .. s.unarmed) end
  if s.force_factor and s.force_factor > 0 then
    table.insert(cmds, "enforce " .. s.force_factor)
  end
  if s.mana_factor and s.mana_factor > 0 then
    table.insert(cmds, "enchant " .. s.mana_factor)
  end
  for _, id in ipairs(s.weapons or {}) do
    table.insert(cmds, "wield " .. id)
  end

  XYJ.log("INFO", "[Baihua] 正在还原原有激发、加力与兵器...")
  XYJ.sender.send_batch(cmds)
end

-- 内部清理停机（供 Runner 回调）
local function shutdown(reason)
  clear_timers()
  Baihua.state = "IDLE"
  Baihua.loop_mode = false
  if XYJ.walker then XYJ.walker.stop() end
  if XYJ.recovery and XYJ.recovery.active then XYJ.recovery.stop() end
  restore_gear()
  XYJ.log("INFO", string.format("[Baihua] 已退出（累计吃花 %d 朵，气走 %d 次，原因：%s）",
    Baihua.stats.eaten, Baihua.stats.angry, tostring(reason or "done")))
end

-- 非月宫强闯战力评估
function Baihua.check_ready()
  local d  = XYJ.status and XYJ.status.data
  local sk = XYJ.skills
  if not d or d.updated_at == 0 then
    return false, { "尚未同步角色档案，请先执行 #sync" }
  end
  if d.family == "月宫" then
    return true, {}
  end

  local g = Baihua.cfg.gate
  local reasons = {}

  local best_w_lvl, best_w_eff = 0, 0
  for _, slot in ipairs(WEAPON_SLOTS) do
    local lvl = sk.level(slot)
    local eff = (sk.enabled[slot] and sk.enabled[slot].eff) or 0
    if lvl > best_w_lvl then best_w_lvl = lvl end
    if eff > best_w_eff then best_w_eff = eff end
  end
  local spells_eff = (sk.enabled.spells and sk.enabled.spells.eff) or 0

  if best_w_lvl < g.weapon_lvl then
    table.insert(reasons, string.format("基础兵器技能不足 %d 级 (当前最高 %d)", g.weapon_lvl, best_w_lvl))
  end
  if math.max(best_w_eff, spells_eff) < g.weapon_eff then
    table.insert(reasons, string.format("兵器/法术有效等级不足 %d (当前最高 %d)", g.weapon_eff, math.max(best_w_eff, spells_eff)))
  end
  if d.exp < g.min_exp then
    table.insert(reasons, string.format("武学不足 %d (当前 %d)", g.min_exp, d.exp))
  end
  if (d.daoxing_years or 0) < g.min_dx then
    table.insert(reasons, string.format("道行不足 %d 年 (当前 %d 年)", g.min_dx, d.daoxing_years or 0))
  end
  if d.max_kee < g.min_kee then
    table.insert(reasons, string.format("气血上限不足 %d (当前 %d)", g.min_kee, d.max_kee))
  end
  if d.max_force < g.min_force then
    table.insert(reasons, string.format("最大内力不足 %d (当前 %d)", g.min_force, d.max_force))
  end

  return (#reasons == 0), reasons
end

-- 前向声明状态流转函数
local enter_wander, enter_harvest, enter_recover

enter_wander = function()
  if not XYJ.runner.is_running("baihua") then return end
  clear_timers()
  Baihua.state = "WANDER"
  XYJ.log("INFO", "[Baihua] 开始在百花谷随机漫步寻花仙子...")

  local function step()
    if Baihua.state ~= "WANDER" then return end
    local dir = DIRS[math.random(1, #DIRS)]
    XYJ.sender.send(dir)
    set_timer("wander", Baihua.cfg.wander_sec, step)
  end
  set_timer("wander", 1.2, step)
end

enter_harvest = function(reason)
  if Baihua.state ~= "FIGHTING" and Baihua.state ~= "ENGAGE" then return end
  clear_timers()
  Baihua.state = "HARVEST"
  XYJ.log("INFO", "[Baihua] 叫停收割 (" .. tostring(reason) .. ") -> 发送 stop")
  XYJ.sender.send("stop", true)

  set_timer("harvest_fallback", 3.5, function()
    if Baihua.state == "HARVEST" then
      XYJ.log("WARN", "[Baihua] 未检测到赠花提示，补发 surrender 兜底脱战")
      XYJ.sender.send("surrender", true)
      set_timer("to_rec", 1.5, function() enter_recover() end)
    end
  end)
end

enter_recover = function()
  if not XYJ.runner.is_running("baihua") then return end
  clear_timers()
  Baihua.state = "RECOVER"
  Baihua.stats.rounds = Baihua.stats.rounds + 1
  XYJ.log("INFO", "[Baihua] 进入脱战恢复阶段 (疗伤/打坐/冥思/回血回神)...")

  XYJ.recovery.start(function()
    if not XYJ.runner.is_running("baihua") then return end
    if Baihua.loop_mode then
      XYJ.log("OK", "[Baihua] 状态已满，开启下一轮吃花循环")
      enter_wander()
    else
      XYJ.log("OK", "[Baihua] 单次吃花任务完成")
      XYJ.runner.release("单次吃花完成")
    end
  end)
end

function Baihua.start(mode)
  if not XYJ.status or XYJ.status.data.updated_at == 0 then
    XYJ.log("WARN", "[Baihua] 请先执行 #sync 同步当前技能与激发，以便退出时准确还原装备！")
    return
  end

  XYJ.runner.acquire("baihua", shutdown)
  Baihua.loop_mode = (mode == "loop")
  disarm()

  XYJ.log("OK", string.format("[Baihua] 已启动（模式：%s，单轮最长 %ds，安全血线 %d%%）",
    Baihua.loop_mode and "循环挂机" or "单次吃花",
    Baihua.cfg.fight_sec,
    math.floor(Baihua.cfg.safe_kee_pct * 100)))

  set_timer("boot", 2.5, function()
    if XYJ.runner.is_running("baihua") then
      enter_wander()
    end
  end)
end

function Baihua.stop()
  if XYJ.runner.is_running("baihua") then
    XYJ.runner.release("手动停止")
  else
    shutdown("手动停止")
  end
end

function Baihua.go()
  local ok_gate, reasons = Baihua.check_ready()
  if not ok_gate then
    XYJ.log("WARN", "[Baihua] 非月宫强闯红颜洞战力未达标，已中止：")
    for _, r in ipairs(reasons) do
      XYJ.log("WARN", "  - " .. r)
    end
    return
  end

  XYJ.runner.acquire("baihua_go", function()
    clear_timers()
    Baihua.state = "IDLE"
    if XYJ.walker then XYJ.walker.stop() end
  end)
  Baihua.state = "TRAVEL"
  XYJ.log("INFO", "[Baihua] 前往蓬莱百花谷（请确保未骑坐骑，且携带 eastsea map）...")

  XYJ.fly.go("penglai", function(ok, reason)
    if not ok then
      XYJ.log("WARN", "[Baihua] 飞往蓬莱失败：" .. tostring(reason))
      XYJ.runner.release("飞行失败")
      return
    end
    XYJ.walker.walk({ "southup" }, function(ok2)
      if not ok2 then
        XYJ.runner.release("进入红颜洞失败")
        return
      end
      local function try_out()
        if Baihua.state ~= "TRAVEL" then return end
        XYJ.walker.walk({ "out" }, function(ok3)
          if not ok3 then return end
          XYJ.log("INFO", "[Baihua] 已抵达薄命岩，准备 jump down 进入百花谷...")
          XYJ.sender.send("jump down")
          set_timer("jump_done", 2.5, function()
            XYJ.log("OK", "[Baihua] 已落入百花谷！输入 #baihua 或 #baihua loop 开始吃花")
            XYJ.runner.release("抵达百花谷")
          end)
        end)
      end
      Baihua._retry_out = try_out
      try_out()
    end)
  end)
end

-- ======================== 精确触发器 ========================

-- 0. 兼容新版 inventory.c 的已装备兵器抓取（过滤防具）
XYJ.reg_trigger(tempRegexTrigger("^\\s*你身上带着下列这些东西", function()
  if Baihua.capturing_inv then
    Baihua.equipped_ids = {}
  end
end))

XYJ.reg_trigger(tempRegexTrigger("^\\s*□\\s*(.+)\\(([A-Za-z0-9_ -]+)\\)$", function()
  if Baihua.capturing_inv then
    local name = matches[2]
    local id   = matches[3]:lower():gsub("^%s+", ""):gsub("%s+$", "")
    if not is_armor_name(name) then
      table.insert(Baihua.equipped_ids, id)
    end
  end
end))

-- 1. 非月宫红颜洞被百花仙子拦路 -> 交由人工/战斗引擎强闯
XYJ.reg_trigger(tempRegexTrigger("百花仙子一把揪住你：“不是月宫的人不许进！”", function()
  if Baihua.state == "TRAVEL" then
    if XYJ.walker then XYJ.walker.stop() end
    XYJ.log("WARN", "[Baihua] 已抵达红颜洞，非月宫被百花仙子拦路！可输入 #fight baihua 强闯，随后 out -> jump down 入谷")
    XYJ.runner.release("等待强闯红颜洞")
  end
end))

-- 2. 红颜洞 50% 被百花仙子拉手，等 2.2 秒自动重试 out
XYJ.reg_trigger(tempRegexTrigger("百花仙子拉住你的手，叮咛道：“外面是悬崖峭壁，千万小心！”", function()
  if Baihua.state == "TRAVEL" and Baihua._retry_out then
    if XYJ.walker then XYJ.walker.stop() end
    XYJ.log("INFO", "[Baihua] 红颜洞被拉手提醒，2.2 秒后自动重试 out...")
    set_timer("retry_out", 2.2, Baihua._retry_out)
  end
end))

-- 3. 刷出花仙子 -> 立刻暂停随机漫步，发起切磋
XYJ.reg_trigger(tempRegexTrigger("一阵幽香袭来，花丛中翩然走出一位(.+)仙子，笑盈盈地望着", function()
  if Baihua.state ~= "WANDER" then return end
  clear_timers()
  XYJ.sender.clear()
  Baihua.state = "ENGAGE"
  XYJ.log("OK", "[Baihua] 发现 " .. matches[2] .. "仙子！暂停走动，发起切磋")
  set_timer("engage_delay", 0.5, function()
    if Baihua.state == "ENGAGE" then
      XYJ.sender.send("fight xianzi")
      set_timer("engage_timeout", 5, function()
        if Baihua.state == "ENGAGE" then
          XYJ.log("WARN", "[Baihua] 发起切磋超时，重新漫步")
          enter_wander()
        end
      end)
    end
  end)
end))

-- 4. 切磋正式开始 -> 开启定额收割计时器 + hp 轮询
XYJ.reg_trigger(tempRegexTrigger("仙子对着你嫣然一笑，说道：“你出手可别太重了。如果打累了，可以随时叫停\\(stop\\)。”", function()
  if Baihua.state ~= "ENGAGE" and Baihua.state ~= "WANDER" then return end
  clear_timers()
  Baihua.state = "FIGHTING"
  XYJ.log("OK", string.format("[Baihua] 切磋开始（最长 %d 秒后自动 stop 领花）", Baihua.cfg.fight_sec))

  set_timer("harvest_timer", Baihua.cfg.fight_sec, function()
    enter_harvest("达到设定切磋时长")
  end)

  local function poll_hp()
    if Baihua.state ~= "FIGHTING" then return end
    XYJ.sender.send("hp")
    set_timer("hp_poll", Baihua.cfg.hp_poll_sec, poll_hp)
  end
  set_timer("hp_poll", Baihua.cfg.hp_poll_sec, poll_hp)
end))

-- 5. 战中 hp 实时安全线监测 + 主动运功回血/回神
XYJ.events.on("hp:updated", function(d)
  if Baihua.state ~= "FIGHTING" then return end
  local kee_ratio = (d.eff_kee > 0) and (d.kee / d.eff_kee) or 1
  local sen_ratio = (d.eff_sen > 0) and (d.sen / d.eff_sen) or 1

  -- 优先判断硬性撤退线（受伤上限掉太多或血神过低，立刻停手保命）
  if d.kee_eff_pct < Baihua.cfg.safe_eff_pct or d.sen_eff_pct < Baihua.cfg.safe_eff_pct then
    XYJ.log("WARN", string.format("[Baihua] 受伤上限告急 (气血%d%% 精神%d%%)，立即停手！",
      d.kee_eff_pct, d.sen_eff_pct))
    enter_harvest("受伤上限低于安全线")
    return
  elseif kee_ratio < Baihua.cfg.safe_kee_pct or sen_ratio < Baihua.cfg.safe_sen_pct then
    XYJ.log("WARN", string.format("[Baihua] 当前血/神告急 (气血%.0f%% 精神%.0f%%)，立即停手！",
      kee_ratio * 100, sen_ratio * 100))
    enter_harvest("气血或精神低于安全线")
    return
  end

  -- 尚未触及撤退线但已掉血/掉神：主动运功撑满 25s
  if kee_ratio < 0.85 and (d.force or 0) >= 50 then
    XYJ.sender.send("exert recover")
  elseif sen_ratio < 0.85 and (d.force or 0) >= 50 then
    XYJ.sender.send("exert refresh")
  end
end)

-- 5b. 捕捉自身受击状态描述，不等下一次 hp 轮询直接补 exert recover（2.5s 节流）
XYJ.reg_trigger(tempRegexTrigger("^\\( 你(?:看起来可能受了点轻伤|动作似乎开始有点不太灵光|气喘嘘嘘|受了几处伤|受伤不轻|似乎十分疲惫)", function()
  if Baihua.state ~= "FIGHTING" then return end
  local t = os.time()
  if t - (Baihua.last_rec_ts or 0) >= 2.5 then
    Baihua.last_rec_ts = t
    XYJ.sender.send("exert recover")
  end
end))

-- 6. 花仙子生气逃走（10% 误打中）
XYJ.reg_trigger(tempRegexTrigger("玩玩而已，干嘛下手这么重？算你厉害行不行？不和你打了！", function()
  if Baihua.state == "FIGHTING" or Baihua.state == "ENGAGE" or Baihua.state == "HARVEST" then
    Baihua.stats.angry = Baihua.stats.angry + 1
    XYJ.log("WARN", "[Baihua] 误打中导致花仙子生气离开，转入状态恢复")
    enter_recover()
  end
end))

-- 7. 花仙子超时离开
XYJ.reg_trigger(tempRegexTrigger("仙子幽幽地叹了口气，见无人陪她玩耍，化作一缕幽香飘然而去。", function()
  if Baihua.state == "ENGAGE" or Baihua.state == "FIGHTING" then
    XYJ.log("WARN", "[Baihua] 花仙子超时离开，转入状态恢复")
    enter_recover()
  end
end))

-- 8. 获赠鲜花 -> 立刻 eat flower
XYJ.reg_trigger(tempRegexTrigger("仙子送你一朵(.+)。", function()
  if not XYJ.runner.is_running("baihua") then return end
  clear_timers()
  XYJ.log("OK", "[Baihua] 获赠 " .. matches[2] .. "，立即 eat flower")
  set_timer("eat_delay", 0.4, function()
    XYJ.sender.send("eat flower")
  end)
end))

-- 9. 吃花成功 -> 统计并进入恢复闭环
XYJ.reg_trigger(tempRegexTrigger("你吃下一朵(.+)，只觉得香气扑鼻，齿颊芬芳。", function()
  if not XYJ.runner.is_running("baihua") then return end
  Baihua.stats.eaten = Baihua.stats.eaten + 1
  set_timer("post_eat", 0.8, function()
    enter_recover()
  end)
end))

XYJ.reg_trigger(tempRegexTrigger("你得到了(.+)道行，(\\d+)点潜能。", function()
  if XYJ.runner.is_running("baihua") then
    XYJ.log("OK", string.format("[Baihua] 第 %d 朵入袋！收益：道行 +%s，潜能 +%s",
      Baihua.stats.eaten, matches[2], matches[3]))
  end
end))

return Baihua