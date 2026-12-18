-- ~/xyj-bot/tasks/train.lua
-- 统一修炼模块：打坐(#dz) / 冥思(#ms) / 读书(#read) / 向师父学艺(#learn)
-- 支持动态/固定步长(#train chunk) + 自定义各门派睡房往返路径(#train sleep)
local Train = {
  mode           = nil,    -- "dz" | "ms" | "read" | "learn"
  state          = "IDLE", -- IDLE / WORKING / DAZUO / MINGSI / TO_SLEEP / SLEEPING / FROM_SLEEP / WAIT_REGEN / SYNC_HP / SYNC_SKILLS
  target_val     = nil,
  book_id        = nil,
  master_id      = nil,
  learn_queue    = {},
  learn_idx      = 1,
  skills_cache   = {},
  no_dazuo_here  = false,
  no_sleep_here  = false,
  last_sleep_at  = 0,
  sleep_go       = nil,    -- 自定义去睡房路径，如 { "south", "west" }
  sleep_back     = nil,    -- 自定义回练功点路径（未填时自动反向推导）
  timers         = {},
  stats          = { dz_up = 0, ms_up = 0, read_n = 0, learn_up = 0 },
  cfg = {
    fixed_chunk   = nil,   -- nil = 动态计算；正整数(>=10) = 固定单次打坐/冥思值
    learn_batch   = 10,    -- learn 单次批量次数 (1~50)
    allow_qiecuo  = false, -- 达到师父等级进入 4 倍潜能切磋时是否继续
    sleep_cd      = 92,    -- sleep 90 秒冷却（留 2 秒余量）
    step_delay    = 0.35,
    regen_wait    = 8.0,
  },
}

local OPPOSITE = {
  north = "south", south = "north", east = "west", west = "east",
  n = "s", s = "n", e = "w", w = "e",
  up = "down", down = "up", u = "d", d = "u",
  enter = "out", out = "enter",
  northeast = "southwest", southwest = "northeast", ne = "sw", sw = "ne",
  northwest = "southeast", southeast = "northwest", nw = "se", se = "nw",
  northup = "southdown", southdown = "northup", nu = "sd", sd = "nu",
  southup = "northdown", northdown = "southup", su = "nd", nd = "su",
  eastup = "westdown", westdown = "eastup", eu = "wd", wd = "eu",
  westup = "eastdown", eastdown = "westup", wu = "ed", ed = "wu",
}

local function parse_steps(str)
  local steps = {}
  if not str then return steps end
  for token in str:gmatch("[^;%s,，；]+") do
    if token ~= "" then table.insert(steps, token) end
  end
  return steps
end

local function reverse_steps(steps)
  local rev = {}
  for i = #steps, 1, -1 do
    table.insert(rev, OPPOSITE[steps[i]] or steps[i])
  end
  return rev
end

local function clear_timers()
  for k, id in pairs(Train.timers) do
    if id then killTimer(id) end
    Train.timers[k] = nil
  end
end

local function set_timer(name, sec, fn)
  if Train.timers[name] then
    killTimer(Train.timers[name])
    Train.timers[name] = nil
  end
  Train.timers[name] = XYJ.reg_timer(tempTimer(sec, function()
    Train.timers[name] = nil
    fn()
  end))
end

local function is_active()
  return XYJ.runner and XYJ.runner.is_running("train")
end

local function get_hp()
  return (XYJ.status and XYJ.status.data) or {}
end

local function shutdown(reason)
  clear_timers()
  local old_mode = Train.mode
  Train.mode          = nil
  Train.state         = "IDLE"
  Train.no_dazuo_here = false
  Train.no_sleep_here = false
  if XYJ.walker then XYJ.walker.stop() end
  XYJ.log("INFO", string.format("[Train] 修炼模块已停止（原模式：%s，原因：%s）",
    tostring(old_mode or "-"), tostring(reason or "done")))
end

-- 计算打坐步长（支持固定值覆盖，否则按气血与内功阶段动态计算）
local function calc_dz_chunk(d, keep_ratio)
  local kee     = d.kee or 0
  local max_kee = math.max(100, d.max_kee or 100)
  local floor_k = math.max(30, math.floor(max_kee * (keep_ratio or 0.18)))
  local avail   = kee - floor_k
  if avail < 10 then return 0 end

  if Train.cfg.fixed_chunk and Train.cfg.fixed_chunk >= 10 then
    return math.min(avail, Train.cfg.fixed_chunk)
  end
  local cap = ((d.max_force or 0) >= 2000) and math.min(1000, math.floor(max_kee * 0.70))
                                            or math.min(300, math.floor(max_kee * 0.50))
  return math.min(avail, math.max(20, cap))
end

-- 计算冥思步长（支持固定值覆盖，否则按精神与法力阶段动态计算）
local function calc_ms_chunk(d)
  local sen     = d.sen or 0
  local max_sen = math.max(100, d.max_sen or 100)
  local floor_s = math.max(30, math.floor(max_sen * 0.18))
  local avail   = sen - floor_s
  if avail < 10 then return 0 end

  if Train.cfg.fixed_chunk and Train.cfg.fixed_chunk >= 10 then
    return math.min(avail, Train.cfg.fixed_chunk)
  end
  local cap = ((d.max_mana or 0) >= 2000) and math.min(1000, math.floor(max_sen * 0.70))
                                           or math.min(300, math.floor(max_sen * 0.50))
  return math.min(avail, math.max(20, cap))
end

-- 前向声明
local tick, sync_hp_then, sync_skills_then, advance_learn_skill, do_dazuo, do_mingsi, do_sleep, return_from_sleep, wait_regen

sync_hp_then = function(after_fn)
  if not is_active() then return end
  clear_timers()
  Train.state = "SYNC_HP"
  Train._after_hp = after_fn
  XYJ.sender.send("hp")
  set_timer("hp_timeout", 2.0, function()
    if is_active() and Train.state == "SYNC_HP" then
      local fn = Train._after_hp
      Train._after_hp = nil
      if fn then fn() end
    end
  end)
end

sync_skills_then = function(after_fn)
  if not is_active() then return end
  clear_timers()
  Train.state = "SYNC_SKILLS"
  XYJ.sender.send("skills")
  set_timer("skills_wait", 1.5, function()
    if is_active() and Train.state == "SYNC_SKILLS" then
      after_fn()
    end
  end)
end

do_dazuo = function(chunk)
  if not is_active() then return end
  clear_timers()
  Train.state = "DAZUO"
  XYJ.sender.send("dazuo " .. tostring(chunk))
  set_timer("dz_guard", 8.0, function()
    if is_active() and Train.state == "DAZUO" then
      sync_hp_then(tick)
    end
  end)
end

do_mingsi = function(chunk)
  if not is_active() then return end
  clear_timers()
  Train.state = "MINGSI"
  XYJ.sender.send("mingsi " .. tostring(chunk))
  set_timer("ms_guard", 8.0, function()
    if is_active() and Train.state == "MINGSI" then
      sync_hp_then(tick)
    end
  end)
end

return_from_sleep = function(after_fn)
  if not is_active() then return end
  clear_timers()
  if Train.sleep_back and #Train.sleep_back > 0 then
    Train.state = "FROM_SLEEP"
    XYJ.log("INFO", "[Train] 已醒来，正在返回原练功点...")
    XYJ.walker.walk(Train.sleep_back, function(ok, reason)
      if not is_active() then return end
      if not ok then
        XYJ.log("WARN", "[Train] 从睡房返回受阻：" .. tostring(reason))
        XYJ.runner.release("睡房回程受阻")
        return
      end
      after_fn()
    end)
  else
    after_fn()
  end
end

do_sleep = function()
  if not is_active() then return end
  clear_timers()

  local function send_sleep()
    if not is_active() then return end
    Train.state = "SLEEPING"
    XYJ.sender.send("sleep")
    set_timer("sleep_guard", 45.0, function()
      if is_active() and Train.state == "SLEEPING" then
        return_from_sleep(function() sync_hp_then(tick) end)
      end
    end)
  end

  if Train.sleep_go and #Train.sleep_go > 0 then
    Train.state = "TO_SLEEP"
    XYJ.log("INFO", string.format("[Train] 前往自定义睡房 (%s)...", table.concat(Train.sleep_go, ";")))
    XYJ.walker.walk(Train.sleep_go, function(ok, reason)
      if not is_active() then return end
      if not ok then
        XYJ.log("WARN", "[Train] 前往睡房路径受阻：" .. tostring(reason))
        XYJ.runner.release("前往睡房受阻")
        return
      end
      send_sleep()
    end)
  else
    XYJ.log("INFO", "[Train] 尝试原地 sleep 恢复精神...")
    send_sleep()
  end
end

wait_regen = function(reason)
  if not is_active() then return end
  clear_timers()
  Train.state = "WAIT_REGEN"
  XYJ.log("INFO", string.format("[Train] %s，等待 %d 秒后继续...", tostring(reason), Train.cfg.regen_wait))
  set_timer("regen_wait", Train.cfg.regen_wait, function()
    if is_active() and Train.state == "WAIT_REGEN" then
      sync_hp_then(tick)
    end
  end)
end

-- 精神续航：exert refresh -> dazuo(+exert recover) -> 自定义/原地 sleep -> 自然回复
local function sustain_sen(d, min_sen)
  local sen       = d.sen or 0
  local force     = d.force or 0
  local max_force = d.max_force or 0

  if sen >= min_sen then return true end

  if force >= 30 and max_force >= 100 then
    XYJ.sender.send("exert refresh")
    set_timer("after_refresh", 0.5, function() sync_hp_then(tick) end)
    return false
  end

  if not Train.no_dazuo_here and max_force >= 600 then
    local chunk = calc_dz_chunk(d, 0.20)
    if chunk >= 10 then
      do_dazuo(chunk)
    elseif force >= 25 then
      XYJ.sender.send("exert recover")
      set_timer("after_rec", 0.5, function() sync_hp_then(tick) end)
    else
      wait_regen("气血与内力均见底")
    end
    return false
  end

  if not Train.no_sleep_here and (os.time() - Train.last_sleep_at) >= Train.cfg.sleep_cd then
    do_sleep()
    return false
  end

  wait_regen("等待精神自然回复或睡眠冷却")
  return false
end

advance_learn_skill = function(reason)
  local cur = Train.learn_queue[Train.learn_idx]
  if cur and reason then
    XYJ.log("INFO", string.format("[Train] 技能【%s】结束（%s）", cur.skill, tostring(reason)))
  end
  Train.learn_idx = Train.learn_idx + 1
  if Train.learn_idx > #Train.learn_queue then
    XYJ.log("OK", "[Train] 全部预定学习技能已完成！")
    XYJ.runner.release("学习队列完成")
    return
  end
  local nxt = Train.learn_queue[Train.learn_idx]
  XYJ.log("OK", string.format("[Train] 切换下一技能 -> %s（目标 %d 级）", nxt.skill, nxt.target))
  sync_skills_then(tick)
end

tick = function()
  if not is_active() then return end
  clear_timers()
  local d = get_hp()

  if Train.mode == "dz" then
    if Train.target_val and (d.max_force or 0) >= Train.target_val then
      XYJ.log("OK", string.format("[Train] 内力上限已达目标 %d（当前 %d），停止打坐",
        Train.target_val, d.max_force or 0))
      XYJ.runner.release("内力达标")
      return
    end
    local chunk = calc_dz_chunk(d, 0.18)
    if chunk >= 10 then
      do_dazuo(chunk)
    elseif (d.force or 0) >= 25 then
      XYJ.sender.send("exert recover")
      set_timer("dz_rec", 0.5, function() sync_hp_then(tick) end)
    else
      wait_regen("气血不足且无内力可吸气")
    end
    return
  end

  if Train.mode == "ms" then
    if Train.target_val and (d.max_mana or 0) >= Train.target_val then
      XYJ.log("OK", string.format("[Train] 法力上限已达目标 %d（当前 %d），停止冥思",
        Train.target_val, d.max_mana or 0))
      XYJ.runner.release("法力达标")
      return
    end
    local max_kee = math.max(100, d.max_kee or 100)
    if ((d.kee or 0) * 100 / max_kee) < 75 then
      if (d.force or 0) >= 25 then
        XYJ.sender.send("exert recover")
        set_timer("ms_rec", 0.5, function() sync_hp_then(tick) end)
      else
        wait_regen("冥思要求气血 >= 70%")
      end
      return
    end
    local chunk = calc_ms_chunk(d)
    if chunk >= 10 then
      do_mingsi(chunk)
    else
      sustain_sen(d, math.max(40, math.floor((d.max_sen or 100) * 0.35)))
    end
    return
  end

  if Train.mode == "read" then
    if not sustain_sen(d, math.max(40, math.floor((d.max_sen or 100) * 0.25))) then return end
    Train.state = "WORKING"
    XYJ.sender.send("study " .. Train.book_id)
    set_timer("read_next", Train.cfg.step_delay, function()
      if is_active() and Train.state == "WORKING" then
        Train.stats.read_n = Train.stats.read_n + 1
        if (Train.stats.read_n % 8) == 0 then sync_hp_then(tick) else tick() end
      end
    end)
    return
  end

  if Train.mode == "learn" then
    local item = Train.learn_queue[Train.learn_idx]
    if not item then XYJ.runner.release("学习队列为空"); return end
    local cur_lvl = Train.skills_cache[item.skill] or 0
    if item.target and cur_lvl >= item.target then
      advance_learn_skill(string.format("已达目标 %d 级", cur_lvl))
      return
    end
    if not sustain_sen(d, math.max(50, math.floor((d.max_sen or 100) * 0.30))) then return end

    Train.state = "WORKING"
    local batch = math.max(1, math.min(50, Train.cfg.learn_batch or 10))
    XYJ.sender.send(string.format("learn %s from %s for %d", item.skill, Train.master_id, batch))
    set_timer("learn_next", 0.55, function()
      if is_active() and Train.state == "WORKING" then sync_hp_then(tick) end
    end)
    return
  end
end

-- ======================== 公开控制与配置接口 ========================

function Train.set_chunk(arg)
  local a = arg and arg:lower() or ""
  if a == "" or a == "show" then
    XYJ.log("INFO", "[Train] 当前单次打坐/冥思步长：" ..
      (Train.cfg.fixed_chunk and ("固定 " .. Train.cfg.fixed_chunk) or "动态自适应 (auto)"))
    return
  end
  if a == "auto" or a == "0" then
    Train.cfg.fixed_chunk = nil
    XYJ.log("OK", "[Train] 已切换为动态自适应步长 (auto)")
    return
  end
  local n = tonumber(a)
  if not n or n < 10 then
    XYJ.log("WARN", "[Train] 步长必须为 >= 10 的数字，或输入 auto")
    return
  end
  Train.cfg.fixed_chunk = math.floor(n)
  XYJ.log("OK", "[Train] 已设置固定单次打坐/冥思步长：" .. Train.cfg.fixed_chunk)
end

function Train.set_sleep(spec)
  local s = spec and spec:gsub("^%s+", ""):gsub("%s+$", "") or ""
  if s == "" or s == "show" then
    if Train.sleep_go and #Train.sleep_go > 0 then
      XYJ.log("INFO", string.format("[Train] 当前睡房路径：去 [%s] | 回 [%s]",
        table.concat(Train.sleep_go, ";"), table.concat(Train.sleep_back or {}, ";")))
    else
      XYJ.log("INFO", "[Train] 当前睡房路径：未设置（默认原地 sleep）")
    end
    return
  end
  if s == "off" or s == "clear" or s == "none" then
    Train.sleep_go   = nil
    Train.sleep_back = nil
    XYJ.log("OK", "[Train] 已清除自定义睡房路径（恢复原地 sleep）")
    return
  end

  local go_str, back_str = s:match("^(.+)|(.+)$")
  local go_steps   = parse_steps(go_str or s)
  local back_steps = back_str and parse_steps(back_str) or reverse_steps(go_steps)
  if #go_steps == 0 then
    XYJ.log("WARN", "[Train] 用法：#train sleep <去程路径> [| <回程路径>]（例：#train sleep s;w;enter）")
    return
  end

  Train.sleep_go      = go_steps
  Train.sleep_back    = back_steps
  Train.no_sleep_here = false
  XYJ.log("OK", string.format("[Train] 已设置睡房路径：去 [%s] | 回 [%s]",
    table.concat(go_steps, ";"), table.concat(back_steps, ";")))
end

local function begin_session(mode)
  if not XYJ.status or XYJ.status.data.updated_at == 0 then
    XYJ.log("WARN", "[Train] 请先执行 #sync 同步角色状态")
    return false
  end
  XYJ.runner.acquire("train", shutdown)
  Train.mode          = mode
  Train.state         = "IDLE"
  Train.no_dazuo_here = false
  Train.no_sleep_here = false
  return true
end

function Train.start_dz(target_max)
  if not begin_session("dz") then return end
  Train.target_val = tonumber(target_max)
  XYJ.log("OK", string.format("[Train] 启动自动打坐（目标内力上限：%s，步长：%s）",
    Train.target_val and tostring(Train.target_val) or "直至瓶颈",
    Train.cfg.fixed_chunk and tostring(Train.cfg.fixed_chunk) or "动态"))
  sync_hp_then(tick)
end

function Train.start_ms(target_max)
  if not begin_session("ms") then return end
  Train.target_val = tonumber(target_max)
  XYJ.log("OK", string.format("[Train] 启动自动冥思（目标法力上限：%s，步长：%s）",
    Train.target_val and tostring(Train.target_val) or "直至瓶颈",
    Train.cfg.fixed_chunk and tostring(Train.cfg.fixed_chunk) or "动态"))
  sync_hp_then(tick)
end

function Train.start_read(book_id, target_lvl)
  if not book_id or book_id == "" then
    XYJ.log("WARN", "[Train] 用法：#read <书ID> [目标等级]")
    return
  end
  if not begin_session("read") then return end
  Train.book_id    = book_id
  Train.target_val = tonumber(target_lvl)
  XYJ.log("OK", string.format("[Train] 启动循环读书：%s（目标等级：%s）",
    book_id, Train.target_val and tostring(Train.target_val) or "直至读透"))
  sync_hp_then(tick)
end

function Train.start_learn(master_id, spec_str)
  if not master_id or master_id == "" or not spec_str or spec_str == "" then
    XYJ.log("WARN", "[Train] 用法：#learn <师父ID> <技能:目标级,...>")
    return
  end
  local queue = {}
  local s1, l1 = spec_str:match("^([a-zA-Z0-9_-]+)%s+(%d+)$")
  if s1 and l1 then
    table.insert(queue, { skill = s1:lower(), target = tonumber(l1) })
  else
    for token in spec_str:gmatch("[^,，;；]+") do
      local sk, lv = token:match("^%s*([a-zA-Z0-9_-]+)%s*[:=]%s*(%d+)%s*$")
      if sk and lv then table.insert(queue, { skill = sk:lower(), target = tonumber(lv) }) end
    end
  end
  if #queue == 0 then
    XYJ.log("WARN", "[Train] 未解析出有效技能列表，例：#learn zhenyuan taiyi:300, force:300")
    return
  end
  if not begin_session("learn") then return end
  Train.master_id   = master_id
  Train.learn_queue = queue
  Train.learn_idx   = 1
  local desc = {}
  for _, q in ipairs(queue) do table.insert(desc, q.skill .. "->" .. q.target) end
  XYJ.log("OK", string.format("[Train] 启动向【%s】学艺：%s", master_id, table.concat(desc, ", ")))
  sync_skills_then(function() sync_hp_then(tick) end)
end

function Train.stop()
  if is_active() then XYJ.runner.release("手动停止") else shutdown("手动停止") end
end

-- ======================== 精确事件与触发器 ========================

XYJ.events.on("hp:updated", function()
  if is_active() and Train.state == "SYNC_HP" and Train._after_hp then
    clear_timers()
    local fn = Train._after_hp
    Train._after_hp = nil
    set_timer("hp_next", 0.15, fn)
  end
end)

XYJ.reg_trigger(tempRegexTrigger("\\(([a-z0-9_-]+)\\).+?(\\d+)\\s*/\\s*\\d+", function()
  local sk, lv = matches[2], tonumber(matches[3])
  if sk and lv then Train.skills_cache[sk] = lv end
end))

XYJ.reg_trigger(tempRegexTrigger("(?:你行功完毕，吸一口气，缓缓站了起来。|你冥想完毕，睁开眼睛定了定神，站了起来。)", function()
  if is_active() and (Train.state == "DAZUO" or Train.state == "MINGSI") then
    clear_timers()
    set_timer("post_sit", 0.25, function() sync_hp_then(tick) end)
  end
end))

XYJ.reg_trigger(tempRegexTrigger("你的内力增强了！", function()
  if is_active() then Train.stats.dz_up = Train.stats.dz_up + 1 end
end))

XYJ.reg_trigger(tempRegexTrigger("你的法力提高了！", function()
  if is_active() then Train.stats.ms_up = Train.stats.ms_up + 1 end
end))

XYJ.reg_trigger(tempRegexTrigger("(?:似乎内力修为已经遇到了瓶颈。|似乎法力的提升已经到了瓶颈。)", function()
  if is_active() and (Train.mode == "dz" or Train.mode == "ms") then
    XYJ.log("OK", "[Train] 已达到当前技能对应的上限瓶颈，自动停止")
    XYJ.runner.release("上限已满")
  end
end))

XYJ.reg_trigger(tempRegexTrigger("安全区内禁止练功。", function()
  if not is_active() then return end
  Train.no_dazuo_here = true
  if Train.mode == "dz" or Train.mode == "ms" then
    XYJ.log("WARN", "[Train] 当前房间为安全区禁止打坐/冥思，请移动到非安全区后重试")
    XYJ.runner.release("安全区禁练功")
  elseif Train.state == "DAZUO" then
    clear_timers()
    XYJ.log("INFO", "[Train] 当前房间禁止打坐，自动切回睡眠/自然回复续航")
    sync_hp_then(tick)
  end
end))

XYJ.reg_trigger(tempRegexTrigger("你必须先用 enable 选择你要用的内功心法。", function()
  if is_active() then
    XYJ.log("WARN", "[Train] 尚未 enable force，无法打坐")
    XYJ.runner.release("未激发内功")
  end
end))

XYJ.reg_trigger(tempRegexTrigger("(?:你现在的气太少了，无法产生内息运行全身经脉。|你现在精神太差了，进行冥思将会迷失，永远醒不过来！|你现在身体状况太差了，无法集中精神！|你现在过于疲倦，无法专心下来研读新知。|你今天太累了，结果什么也没有学到。)", function()
  if is_active() and Train.state ~= "SYNC_HP" then
    clear_timers()
    set_timer("low_stat_hp", 0.4, function() sync_hp_then(tick) end)
  end
end))

-- sleep 醒来：若配置了睡房路径，先自动返回原练功点再继续
XYJ.reg_trigger(tempRegexTrigger("你一觉醒来，只觉精力充沛。该活动一下了。", function()
  Train.last_sleep_at = os.time()
  if is_active() and Train.state == "SLEEPING" then
    clear_timers()
    set_timer("after_wake", 0.5, function()
      return_from_sleep(function() sync_hp_then(tick) end)
    end)
  end
end))

XYJ.reg_trigger(tempRegexTrigger("这里不是睡觉的地方。", function()
  if is_active() and Train.state == "SLEEPING" then
    Train.no_sleep_here = true
    XYJ.log("WARN", "[Train] 当前位置不能睡觉（可用 #train sleep <去程路径> 指定门派睡房）")
    return_from_sleep(function() wait_regen("当前位置不能睡觉") end)
  end
end))

XYJ.reg_trigger(tempRegexTrigger("你刚睡过一觉, 先活动活动吧。", function()
  Train.last_sleep_at = os.time() - 45
  if is_active() and Train.state == "SLEEPING" then
    clear_timers()
    XYJ.log("INFO", "[Train] 睡眠冷却未到，15 秒后在睡房原地重试 sleep...")
    set_timer("sleep_cd_retry", 15, function()
      if is_active() and Train.state == "SLEEPING" then XYJ.sender.send("sleep") end
    end)
  end
end))

XYJ.reg_trigger(tempRegexTrigger("(?:但是发现上面所说的对你而言都太浅了，没有学到任何东西。|你是个文盲，先学学读书识字|你要读什么？|你无法从这样东西学到任何东西。|这里不是读书的地方。|你的武学修为还没到这个境界，光读是没用的。|你的道行还没到这个境界，光读是没用的。)", function()
  if is_active() and Train.mode == "read" then
    XYJ.log("OK", "[Train] 读书结束：" .. line)
    XYJ.runner.release("读书完成或受限")
  end
end))

XYJ.reg_trigger(tempRegexTrigger("你的「(.+)」进步了！", function()
  if not is_active() then return end
  if Train.mode == "learn" then
    Train.stats.learn_up = Train.stats.learn_up + 1
    clear_timers()
    sync_skills_then(function() sync_hp_then(tick) end)
  elseif Train.mode == "read" and Train.target_val then
    clear_timers()
    sync_skills_then(function() sync_hp_then(tick) end)
  end
end))

XYJ.reg_trigger(tempRegexTrigger("(?:你的潜能已经发挥到极限了，没有办法再成长了。|你要向谁求教？)", function()
  if is_active() and Train.mode == "learn" then
    XYJ.log("OK", "[Train] 学艺停止：" .. line)
    XYJ.runner.release("潜能耗尽或师父不在场")
  end
end))

XYJ.reg_trigger(tempRegexTrigger("(?:这项技能你恐怕必须找别人学了。|不愿意教你这项技能。|您太客气了，这怎么敢当？|也许是实战经验不够|也许是道行不够|已经无力指导你进一步提高了。|火候不够|才能练)", function()
  if is_active() and Train.mode == "learn" then
    clear_timers()
    advance_learn_skill(line:gsub("^%s+", ""):gsub("%s+$", ""))
  end
end))

XYJ.reg_trigger(tempRegexTrigger("已经不输为师了，咱们一起切磋切磋吧！", function()
  if is_active() and Train.mode == "learn" and not Train.cfg.allow_qiecuo then
    clear_timers()
    advance_learn_skill("已达师父等级，避免 4 倍潜能消耗")
  end
end))

return Train
