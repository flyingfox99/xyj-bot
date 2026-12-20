-- ~/xyj-bot/tasks/zhongkui.lua
-- 长安钟馗捉鬼全自动任务模块（#zk / #zhongkui [loop|cancel|stop]）
-- 对标 xyj2026-ultimate: d/wiz/npc/zhongkui.c + d/g_quest/obj/seal.c + adm/daemons/natured.c
local Zhongkui = {
  state              = "IDLE", -- IDLE / CHECK_SEAL / TO_NPC / ASKING / LOOK_SEAL / TO_REGION / SEARCH / BURNING / DELIVERING / RECOVER / WAIT_CD / WAIT_NPC
  loop_mode          = false,
  at_center          = false,
  clue               = nil,    -- { raw = "...", chars = {...}, region = "...", patrol_key = "..." }
  _reading_seal      = false,
  _seal_lines        = {},
  _room_buf          = "",
  timers             = {},
  search_steps       = 0,
  last_dir           = nil,
  spawn_fail_retries = 0,
  stats              = { done = 0, expired = 0 },
  cfg = {
    max_search_steps = 50,
    search_step_sec  = 1.5,
    cd_retry_sec     = 20,
    npc_wait_sec     = 60,
  },
}

-- zhongkui.c 28 个区域中与 regions.lua 命名不同的 6 处兜底映射
local REGION_FALLBACK = {
  ["东土大唐"] = { hub = "changan", entry = {} },
  ["长安城外"] = { hub = "changan", entry = { "south", "south", "south", "south", "south", "south" } },
  ["高老庄"]   = { hub = "changan", entry = {} },
  ["龙宫"]     = { hub = nil, note = "龙宫需从东海海岸 dive 进入" },
  ["地府"]     = { hub = nil, note = "地府无直飞枢纽" },
  ["红楼一梦"] = { hub = nil, note = "红楼一梦无直飞枢纽" },
}

local OPPOSITE = {
  north = "south", south = "north", east = "west", west = "east",
  up = "down", down = "up", enter = "out", out = "enter",
  northeast = "southwest", southwest = "northeast",
  northwest = "southeast", southeast = "northwest",
  northup = "southdown", southdown = "northup",
  southup = "northdown", northdown = "southup",
  eastup = "westdown", westdown = "eastup",
  westup = "eastdown", eastdown = "westup",
}

-- 提取纯 UTF-8 中文汉字数组（与 zhongkui.c replace_long 的 0xE4..0xE9 3 字节汉字判定完全一致）
-- keep_mask=true 时额外保留遮罩符 "■" (E2 96 A0)
local function extract_cjk_chars(str, keep_mask)
  local out = {}
  if type(str) ~= "string" or str == "" then return out end
  local i, len = 1, #str
  while i <= len do
    local b0 = str:byte(i)
    if b0 < 0x80 then
      i = i + 1
    elseif b0 >= 0xE4 and b0 <= 0xE9 and i + 2 <= len then
      table.insert(out, str:sub(i, i + 2))
      i = i + 3
    elseif keep_mask and b0 == 0xE2 and i + 2 <= len and str:byte(i + 1) == 0x96 and str:byte(i + 2) == 0xA0 then
      table.insert(out, "■")
      i = i + 3
    elseif b0 >= 0xF0 then
      i = i + 4
    elseif b0 >= 0xE0 then
      i = i + 3
    elseif b0 >= 0xC0 then
      i = i + 2
    else
      i = i + 1
    end
  end
  return out
end

-- 将带 ■ 遮罩的线索汉字数组与当前房间纯汉字数组做滑窗精确匹配
local function match_room_clue(room_chars, clue_chars)
  local m = #clue_chars
  local n = #room_chars
  if m < 6 or n < m then return false end
  for start = 1, n - m + 1 do
    local ok = true
    for j = 1, m do
      local c = clue_chars[j]
      if c ~= "■" and room_chars[start + j - 1] ~= c then
        ok = false
        break
      end
    end
    if ok then return true end
  end
  return false
end

local function clear_timers()
  for k, id in pairs(Zhongkui.timers) do
    if id then killTimer(id) end
    Zhongkui.timers[k] = nil
  end
end

local function set_timer(name, sec, fn)
  if Zhongkui.timers[name] then
    killTimer(Zhongkui.timers[name])
    Zhongkui.timers[name] = nil
  end
  Zhongkui.timers[name] = XYJ.reg_timer(tempTimer(sec, function()
    Zhongkui.timers[name] = nil
    fn()
  end))
end

local function is_active()
  return XYJ.runner and XYJ.runner.is_running("zk")
end

local function resolve_region(raw_name)
  local reg = XYJ.regions and XYJ.regions.get(raw_name) or nil
  if reg and reg.hub then
    return raw_name, reg
  end
  local fb = REGION_FALLBACK[raw_name]
  if fb and fb.hub then
    return raw_name, fb
  end
  return raw_name, nil
end

local function shutdown(reason)
  clear_timers()
  Zhongkui.state         = "IDLE"
  Zhongkui.loop_mode     = false
  Zhongkui.at_center     = false
  Zhongkui._reading_seal = false
  Zhongkui._seal_lines   = {}
  Zhongkui._room_buf     = ""
  if XYJ.fly      then XYJ.fly.cancel() end
  if XYJ.walker   then XYJ.walker.stop() end
  if XYJ.recovery and XYJ.recovery.active then XYJ.recovery.stop() end
  XYJ.log("INFO", string.format("[ZK] 钟馗捉鬼已关闭（累计交差 %d，失效 %d，原因：%s）",
    Zhongkui.stats.done, Zhongkui.stats.expired, tostring(reason or "done")))
end

local goto_center, ask_quest, inspect_seal, goto_region, start_search, burn_seal, deliver_seal, enter_recover

goto_center = function(after_fn)
  if not is_active() then return end
  clear_timers()
  if Zhongkui.at_center then
    after_fn()
    return
  end
  Zhongkui.state = "TO_NPC"
  XYJ.log("INFO", "[ZK] 前往长安十字街头钟馗处 (fly changan)...")

  XYJ.fly.go("changan", function(ok, reason)
    if not is_active() then return end
    if not ok then
      XYJ.log("WARN", "[ZK] 飞往长安失败：" .. tostring(reason))
      XYJ.runner.release("飞行失败")
      return
    end
    Zhongkui.at_center = true
    after_fn()
  end)
end

ask_quest = function()
  if not is_active() then return end
  clear_timers()
  Zhongkui.state = "ASKING"
  XYJ.log("INFO", "[ZK] 正在向钟馗领抓鬼符 -> xiangyao")
  XYJ.sender.send("xiangyao")

  set_timer("ask_timeout", 5, function()
    if is_active() and Zhongkui.state == "ASKING" then
      if Zhongkui.loop_mode then
        Zhongkui.state = "WAIT_NPC"
        XYJ.log("WARN", string.format("[ZK] 长安十字街头暂未见钟馗（夜间系统刷新），%d 秒后重试或等待百鬼夜行播报...", Zhongkui.cfg.npc_wait_sec))
        set_timer("npc_wait", Zhongkui.cfg.npc_wait_sec, ask_quest)
      else
        XYJ.log("WARN", "[ZK] 长安十字街头暂未见钟馗（需等夜间刷新），已退出")
        XYJ.runner.release("钟馗未刷新")
      end
    end
  end)
end

inspect_seal = function(is_initial_check)
  if not is_active() then return end
  clear_timers()
  Zhongkui.state         = is_initial_check and "CHECK_SEAL" or "LOOK_SEAL"
  Zhongkui._reading_seal = false
  Zhongkui._seal_lines   = {}
  XYJ.sender.send("look seal")

  set_timer("look_seal_timeout", 4, function()
    if not is_active() then return end
    if Zhongkui.state == "CHECK_SEAL" then
      -- 身上没有抓鬼符，正常去长安领单
      goto_center(ask_quest)
    elseif Zhongkui.state == "LOOK_SEAL" then
      XYJ.log("WARN", "[ZK] 查看抓鬼符超时，请手动 look seal 确认")
      XYJ.runner.release("查看抓鬼符超时")
    end
  end)
end

goto_region = function()
  local c = Zhongkui.clue
  if not c or not is_active() then return end
  clear_timers()
  Zhongkui.at_center = false
  Zhongkui._room_buf = ""

  local reg_key, reg = resolve_region(c.region)
  if not reg or not reg.hub then
    Zhongkui.state = "SEARCH"
    XYJ.log("WARN", string.format("[ZK] 线索区域【%s】无直飞枢纽！请手动前往（命中房间描述自动 burn seal）", c.region))
    return
  end

  c.patrol_key = reg_key
  Zhongkui.state = "TO_REGION"
  XYJ.log("INFO", string.format("[ZK] 线索【%s】位于【%s】-> fly %s", c.raw, c.region, reg.hub))

  XYJ.fly.go(reg.hub, function(ok, reason)
    if not is_active() then return end
    if not ok then
      XYJ.log("WARN", "[ZK] 飞往目标区域失败：" .. tostring(reason))
      XYJ.runner.release("飞往区域失败")
      return
    end
    if reg.entry and #reg.entry > 0 then
      XYJ.walker.walk(reg.entry, function(ok2, r2)
        if not is_active() then return end
        if not ok2 then
          XYJ.log("WARN", "[ZK] 进区路径受阻：" .. tostring(r2) .. "，保持房间描述自动匹配")
          return
        end
        if Zhongkui.state == "TO_REGION" then start_search() end
      end)
    else
      set_timer("post_fly_search", 0.6, function()
        if Zhongkui.state == "TO_REGION" then start_search() end
      end)
    end
  end)
end

start_search = function()
  if not is_active() or not Zhongkui.clue then return end
  clear_timers()
  Zhongkui.state        = "SEARCH"
  Zhongkui.search_steps = 0
  Zhongkui.last_dir     = nil

  local pkey = Zhongkui.clue.patrol_key or Zhongkui.clue.region
  if XYJ.regions and XYJ.regions.start_patrol(pkey, function(ok, reason)
    if not is_active() or Zhongkui.state ~= "SEARCH" then return end
    if ok then
      XYJ.log("WARN", string.format("[ZK] 已巡逻完【%s】未命中线索房间（可能在室内/偏僻房），请手动寻找或待符纸过期",
        Zhongkui.clue.region))
      if not Zhongkui.loop_mode then
        XYJ.runner.release("巡逻未命中目标房间")
      end
    else
      XYJ.log("WARN", "[ZK] 巡逻中断 (" .. tostring(reason) .. ")，保持房间描述自动匹配")
    end
  end) then
    return
  end

  local empty_exits = 0
  local function step()
    if Zhongkui.state ~= "SEARCH" then return end
    if Zhongkui.search_steps >= Zhongkui.cfg.max_search_steps then
      XYJ.log("WARN", string.format("[ZK] 已搜寻 %d 步未命中线索房间，暂停交还人工", Zhongkui.search_steps))
      if not Zhongkui.loop_mode then
        XYJ.runner.release("搜寻超时")
      end
      return
    end
    local exits = XYJ.walker and XYJ.walker.last_exits or {}
    if #exits == 0 then
      empty_exits = empty_exits + 1
      if empty_exits >= 2 then
        XYJ.log("WARN", "[ZK] 当前房间无出口，已熔断停步")
        XYJ.runner.release("无出口熔断")
        return
      end
      XYJ.sender.send("look")
      set_timer("search", 2.0, step)
      return
    end
    empty_exits = 0
    local back = Zhongkui.last_dir and OPPOSITE[Zhongkui.last_dir] or nil
    local pool = {}
    for _, d in ipairs(exits) do if d ~= back then table.insert(pool, d) end end
    if #pool == 0 then pool = exits end
    local dir = pool[math.random(1, #pool)]
    Zhongkui.last_dir = dir
    Zhongkui.search_steps = Zhongkui.search_steps + 1
    XYJ.sender.send(dir)
    set_timer("search", Zhongkui.cfg.search_step_sec, step)
  end
  set_timer("search", 0.6, step)
end

burn_seal = function()
  if not is_active() or Zhongkui.state == "BURNING" then return end
  clear_timers()
  XYJ.sender.clear()
  if XYJ.walker then XYJ.walker.stop() end

  Zhongkui.state = "BURNING"
  XYJ.log("OK", "[ZK] 精准命中线索房间！立即祭出抓鬼符 -> burn seal")
  XYJ.sender.send("burn seal", true)

  set_timer("burn_timeout", 5, function()
    if is_active() and Zhongkui.state == "BURNING" then
      XYJ.log("WARN", "[ZK] burn seal 超时未收到反馈，请手动检查背包抓鬼符")
      XYJ.runner.release("施符超时")
    end
  end)
end

deliver_seal = function()
  if not is_active() then return end
  clear_timers()
  Zhongkui.state     = "DELIVERING"
  Zhongkui.at_center = false
  XYJ.log("OK", "[ZK] 恶鬼已被抓鬼符制住！返回长安十字街头交差...")

  goto_center(function()
    if not is_active() then return end
    Zhongkui.state = "DELIVERING"
    XYJ.sender.send("give seal to zhong kui")
    set_timer("deliver_timeout", 6, function()
      if is_active() and Zhongkui.state == "DELIVERING" then
        XYJ.log("WARN", "[ZK] 交差超时未收到钟馗奖励反馈，请确认钟馗是否在场")
        XYJ.runner.release("交差超时")
      end
    end)
  end)
end

enter_recover = function()
  if not is_active() then return end
  clear_timers()
  Zhongkui.state = "RECOVER"
  Zhongkui.clue  = nil
  XYJ.log("INFO", "[ZK] 捉鬼交差完成，恢复法力与状态...")

  XYJ.recovery.start(function()
    if not is_active() then return end
    if Zhongkui.loop_mode then
      XYJ.log("OK", "[ZK] 状态已满，准备领取下一张抓鬼符（冷却 300s 自动等待）")
      goto_center(ask_quest)
    else
      XYJ.log("OK", "[ZK] 单次钟馗捉鬼任务圆满完成")
      XYJ.runner.release("单次捉鬼完成")
    end
  end)
end

-- ======================== 公开控制接口 ========================

function Zhongkui.start(mode)
  if not XYJ.status or XYJ.status.data.updated_at == 0 then
    XYJ.log("WARN", "[ZK] 请先执行 #sync 同步角色状态")
    return
  end
  XYJ.runner.acquire("zk", shutdown)
  Zhongkui.loop_mode          = (mode == "loop")
  Zhongkui.at_center          = false
  Zhongkui.clue               = nil
  Zhongkui.spawn_fail_retries = 0
  Zhongkui._room_buf          = ""

  XYJ.log("OK", string.format("[ZK] 启动钟馗捉鬼（模式：%s），先检查身上是否已有抓鬼符...",
    Zhongkui.loop_mode and "循环" or "单次"))
  inspect_seal(true)
end

function Zhongkui.cancel()
  Zhongkui.clue = nil
  if is_active() then
    XYJ.log("INFO", "[ZK] 已中止当前钟馗捉鬼任务（未完成抓鬼符将在 5 分钟后自动消散）")
    XYJ.runner.release("用户取消捉鬼")
  else
    XYJ.log("INFO", "[ZK] 当前无运行中的钟馗捉鬼任务")
  end
end

function Zhongkui.stop()
  if is_active() then
    XYJ.runner.release("手动停止")
  else
    shutdown("手动停止")
  end
end

-- ======================== 精确触发器 ========================

-- 1. 夜间钟馗刷新全服播报 -> 若在等待刷新则立刻唤醒领单
XYJ.reg_trigger(tempRegexTrigger("鬼门关开，百鬼夜行！", function()
  if is_active() and Zhongkui.state == "WAIT_NPC" then
    clear_timers()
    XYJ.log("OK", "[ZK] 检测到钟馗已刷新，立即前往领单！")
    ask_quest()
  end
end))

-- 2. 领单成功 -> 立即 look seal 解析线索
XYJ.reg_trigger(tempRegexTrigger("钟馗对你说道：这张符给你，你看看符上写的符号去抓鬼吧。", function()
  if not is_active() or Zhongkui.state ~= "ASKING" then return end
  clear_timers()
  Zhongkui.spawn_fail_retries = 0
  set_timer("post_ask_look", 0.5, function()
    if is_active() then inspect_seal(false) end
  end)
end))

-- 3. 冷却中（300 秒）
XYJ.reg_trigger(tempRegexTrigger("现在还算比较太平，你先去歇了吧。", function()
  if not is_active() or Zhongkui.state ~= "ASKING" then return end
  clear_timers()
  if Zhongkui.loop_mode then
    Zhongkui.state = "WAIT_CD"
    XYJ.log("INFO", string.format("[ZK] 钟馗捉鬼冷却中（5 分钟），%d 秒后自动重试...", Zhongkui.cfg.cd_retry_sec))
    set_timer("cd_wait", Zhongkui.cfg.cd_retry_sec, ask_quest)
  else
    XYJ.log("WARN", "[ZK] 捉鬼冷却尚未结束（需间隔 5 分钟），请稍后再试")
    XYJ.runner.release("捉鬼冷却中")
  end
end))

-- 4. 2026 刷房失败兜底
XYJ.reg_trigger(tempRegexTrigger("眼下尚未查明恶鬼踪迹，稍后再来吧。", function()
  if not is_active() or Zhongkui.state ~= "ASKING" then return end
  clear_timers()
  if Zhongkui.loop_mode then
    Zhongkui.spawn_fail_retries = (Zhongkui.spawn_fail_retries or 0) + 1
    if Zhongkui.spawn_fail_retries <= 3 then
      XYJ.log("INFO", string.format("[ZK] 服务端暂未刷出安全房，6 秒后重试 (%d/3)...", Zhongkui.spawn_fail_retries))
      set_timer("spawn_retry", 6, ask_quest)
    else
      XYJ.log("WARN", "[ZK] 连续 3 次未能查明恶鬼踪迹，已暂停交还人工")
      XYJ.runner.release("连续刷房失败超限")
    end
  else
    XYJ.log("WARN", "[ZK] 钟馗暂未查明恶鬼踪迹，请稍后再试")
    XYJ.runner.release("暂未刷出目标")
  end
end))

-- 5. look seal 解析（身上无符 / 已抓到鬼 / 线索正文 + 区域）
XYJ.reg_trigger(tempRegexTrigger("^你要看什么？$", function()
  if is_active() and Zhongkui.state == "CHECK_SEAL" then
    clear_timers()
    goto_center(ask_quest)
  end
end))

XYJ.reg_trigger(tempRegexTrigger("已经有一只鬼被符咒给制住了。", function()
  if is_active() and (Zhongkui.state == "CHECK_SEAL" or Zhongkui.state == "LOOK_SEAL") then
    clear_timers()
    deliver_seal()
  end
end))

XYJ.reg_trigger(tempRegexTrigger("^只见上面画着：$", function()
  if is_active() and (Zhongkui.state == "CHECK_SEAL" or Zhongkui.state == "LOOK_SEAL") then
    Zhongkui._reading_seal = true
    Zhongkui._seal_lines   = {}
  end
end))

XYJ.reg_trigger(tempRegexTrigger("^这个妖怪上次似乎在(.+)出现过。", function()
  if is_active() and Zhongkui._reading_seal then
    Zhongkui._reading_seal = false
    clear_timers()
    local raw_clue = table.concat(Zhongkui._seal_lines, "")
    local region   = matches[2]:gsub("^%s+", ""):gsub("%s+$", "")
    Zhongkui.clue = {
      raw    = raw_clue,
      chars  = extract_cjk_chars(raw_clue, true),
      region = region,
    }
    XYJ.log("OK", string.format("[ZK] 解析抓鬼符成功 -> 区域【%s】，线索【%s】(%d 字)",
      region, raw_clue, #Zhongkui.clue.chars))
    goto_region()
  end
end))

-- 6. 采集线索行 & 搜寻期间采集房间长描述
XYJ.reg_trigger(tempRegexTrigger("^(.+)$", function()
  if not is_active() then return end
  local l = matches[2]
  if Zhongkui._reading_seal then
    if not l:find("只见上面画着：") and not l:find("这个妖怪上次似乎在") then
      table.insert(Zhongkui._seal_lines, (l:gsub("^%s+", ""):gsub("%s+$", "")))
    end
    return
  end
  if (Zhongkui.state == "SEARCH" or Zhongkui.state == "TO_REGION") and Zhongkui.clue then
    if #Zhongkui._room_buf < 3000 then
      Zhongkui._room_buf = Zhongkui._room_buf .. l
    end
  end
end))

-- 7. 房间出口行到达 -> 完整房间描述已收齐，执行纯汉字滑窗比对
XYJ.events.on("room:exits", function()
  if not is_active() then return end
  if (Zhongkui.state == "SEARCH" or Zhongkui.state == "TO_REGION") and Zhongkui.clue and Zhongkui._room_buf ~= "" then
    local room_chars = extract_cjk_chars(Zhongkui._room_buf, false)
    Zhongkui._room_buf = ""
    if match_room_clue(room_chars, Zhongkui.clue.chars) then
      burn_seal()
    end
  else
    Zhongkui._room_buf = ""
  end
end)

-- 8. burn seal 结果与符纸消散
XYJ.reg_trigger(tempRegexTrigger("只见一道亮光闪过，.+鬼已经被抓鬼符给制住。", function()
  if is_active() and Zhongkui.state == "BURNING" then
    clear_timers()
    deliver_seal()
  end
end))

XYJ.reg_trigger(tempRegexTrigger("^结果什么都没有发生。$", function()
  if is_active() and Zhongkui.state == "BURNING" then
    clear_timers()
    Zhongkui.stats.expired = Zhongkui.stats.expired + 1
    XYJ.log("WARN", "[ZK] burn seal 未命中目标房间，抓鬼符已烧毁")
    if Zhongkui.loop_mode then
      enter_recover()
    else
      XYJ.runner.release("抓鬼符烧毁")
    end
  end
end))

XYJ.reg_trigger(tempRegexTrigger("一阵风吹来，抓鬼符片片碎落，随风而去。", function()
  if is_active() then
    clear_timers()
    Zhongkui.stats.expired = Zhongkui.stats.expired + 1
    XYJ.log("WARN", "[ZK] 抓鬼符已超过 5 分钟有效期随风消散")
    if Zhongkui.loop_mode then
      enter_recover()
    else
      XYJ.runner.release("抓鬼符过期")
    end
  end
end))

-- 9. 钟馗交差成功
XYJ.reg_trigger(tempRegexTrigger("钟馗对你说道：很好！", function()
  if not is_active() then return end
  clear_timers()
  Zhongkui.stats.done = Zhongkui.stats.done + 1
  XYJ.log("OK", string.format("[ZK] 第 %d 轮钟馗捉鬼交差成功！", Zhongkui.stats.done))
  set_timer("post_reward", 0.8, enter_recover)
end))

return Zhongkui
