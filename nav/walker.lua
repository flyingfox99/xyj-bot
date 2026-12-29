-- ~/xyj-bot/nav/walker.lua
local Walker = {
  last_exits = {},
  dark_warned = false,
  last_room = nil,
  job = nil, -- { steps = {...}, idx = 1, cb = fn, timer = id, retries = 0, door_tried = false }
  auto_clear_guard = true, -- 行走遇可击杀把守 NPC 时，先做 Threat 战力评估，稳杀则自动清障
}

local MAX_GUARDS_PER_STEP = 4

local DIR_EXPAND = {
  n = "north", s = "south", e = "east", w = "west",
  u = "up", d = "down",
  ne = "northeast", nw = "northwest", se = "southeast", sw = "southwest",
  nu = "northup", nd = "northdown", su = "southup", sd = "southdown",
  eu = "eastup", ed = "eastdown", wu = "westup", wd = "westdown",
}

local function expand_dir(step)
  local s = step:lower():gsub("^%s+", ""):gsub("%s+$", "")
  return DIR_EXPAND[s] or s
end

local function parse_exits(raw)
  local list = {}
  local cleaned = raw:gsub("和", "、"):gsub("。", "")
  for dir in cleaned:gmatch("[a-zA-Z]+") do
    table.insert(list, dir)
  end
  return list
end

local function finish_job(ok, reason)
  local j = Walker.job
  if not j then return end
  Walker.job = nil
  if j.timer then killTimer(j.timer) end
  if not ok then
    XYJ.log("WARN", "[Walker] 移动中止: " .. tostring(reason))
  end
  if j.cb then pcall(j.cb, ok, reason) end
end

local function send_next_step()
  local j = Walker.job
  if not j then return end
  if j.idx > #j.steps then
    finish_job(true, "done")
    return
  end

  local step = j.steps[j.idx]
  if j.timer then killTimer(j.timer) end

  -- 特殊指令：荆棘岭循环推荆棘（若目标方向已畅通直接跳过；否则循环推至开路，最多 40 次防死循环）
  if step == "@push_jingji" then
    local next_step = j.steps[j.idx + 1]
    if next_step then
      local next_dir = expand_dir(next_step)
      for _, ex in ipairs(Walker.last_exits or {}) do
        if ex == next_dir then
          j.pushing = false
          j.push_count = 0
          j.idx = j.idx + 1
          send_next_step()
          return
        end
      end
    end
    j.push_count = (j.push_count or 0) + 1
    if j.push_count > 40 then
      j.pushing = false
      j.push_count = 0
      finish_job(false, "单房推荆棘超过 40 次仍未开路")
      return
    end
    j.pushing = true
    XYJ.sender.send("push jingji")
    j.timer = XYJ.reg_timer(tempTimer(0.8, function()
      if Walker.job == j and j.pushing then
        send_next_step()
      end
    end))
    return
  end

  -- 特殊指令：纯交互命令（不切换房间，执行后延迟推进，如 @cmd:ask chanshi about 扫塔）
  if step:sub(1, 5) == "@cmd:" then
    local raw_cmd = step:sub(6)
    XYJ.sender.send(raw_cmd)
    j.timer = XYJ.reg_timer(tempTimer(1.0, function()
      if Walker.job == j then
        j.idx = j.idx + 1
        send_next_step()
      end
    end))
    return
  end

  j.pushing = false
  j.awaiting_move = true
  j.timer = XYJ.reg_timer(tempTimer(5, function()
    j.awaiting_move = false
    finish_job(false, string.format("第 %d 步 (%s) 超时未收到房间反馈", j.idx, step))
  end))

  XYJ.sender.send(step)
end

local function on_room_exits(exits)
  Walker.last_exits = exits
  -- 仅在真正发出移动步进且未处于清障状态时才推进 1 步，彻底杜绝清障/look 回显吞步
  local j = Walker.job
  if j and not j.clearing_guard and j.awaiting_move then
    j.awaiting_move = false
    j.idx = j.idx + 1
    j.retries = 0
    j.door_tried = false
    j.killed_guards = {}
    j.guard_kills = 0
    send_next_step()
  end
  XYJ.events.emit("room:exits", exits)
end

-- 按路径列表逐步移动，支持普通方向词或特殊动作（如 jump down）
function Walker.walk(steps, cb)
  if type(steps) == "string" then
  local arr = {}
  local normalized = steps:gsub("；", ","):gsub("，", ","):gsub(";", ","):gsub("|", ",")
  for s in normalized:gmatch("[^,]+") do
    local t = s:gsub("^%s+", ""):gsub("%s+$", "")
    if t ~= "" then table.insert(arr, t) end
  end
  steps = arr
end
  if not steps or #steps == 0 then
    if cb then pcall(cb, true, "empty") end
    return
  end

  if Walker.job then finish_job(false, "被新路径覆盖") end
  Walker.job = {
    steps = steps, idx = 1, cb = cb, timer = nil,
    retries = 0, door_tried = false, awaiting_move = false, clearing_guard = false,
    killed_guards = {}, guard_kills = 0,
  }
  send_next_step()
end

function Walker.stop()
  if Walker.job then finish_job(false, "手动停止") end
end

-- 实时捕获当前房间精确路径（独立顶层注册，非步行状态也实时更新，杜绝触发器泄漏）
XYJ.reg_trigger(tempRegexTrigger("^.+\\s+-\\s+(/d/\\S+)\\s*$", function()
  Walker.last_room = matches[2]:gsub("%.c$", "")
  Walker._exit_buf = nil
  Walker._exit_lines = 0
end))

-- 捕获 look.c 出口行（兼容 76 列 vis_wrap 多行折行出口）
XYJ.reg_trigger(tempRegexTrigger("^  这里(?:唯一的出口是|明显的出口是)\\s*(.+)$", function()
  Walker.dark_warned = false
  local raw = matches[2]
  if raw:find("。%s*$") then
    Walker._exit_buf = nil
    Walker._exit_lines = 0
    on_room_exits(parse_exits(raw))
  else
    Walker._exit_buf = raw
    Walker._exit_lines = 1
  end
end))

XYJ.reg_trigger(tempRegexTrigger("^  这里没有任何明显的出路。$", function()
  Walker._exit_buf = nil
  Walker._exit_lines = 0
  on_room_exits({})
end))

XYJ.reg_trigger(tempRegexTrigger("^  天色太黑了，你看不清明显的出路。$", function()
  Walker._exit_buf = nil
  Walker._exit_lines = 0
  if not Walker.dark_warned then
    Walker.dark_warned = true
    XYJ.log("WARN", "[Walker] 夜间室外无照明！请随身携带火折子 (fire) 以便精准识别出口")
  end
  on_room_exits({})
end))

-- 遇到关门：自动 open <方向> 并重走当前步
XYJ.reg_trigger(tempRegexTrigger("^你必须先把(.+)打开！$", function()
  local j = Walker.job
  if not j then return end
  if j.door_tried then
    finish_job(false, "尝试打开【" .. matches[2] .. "】后仍无法通过")
    return
  end
  j.door_tried = true
  j.awaiting_move = false
  local dir = expand_dir(j.steps[j.idx])
  XYJ.log("INFO", string.format("[Walker] 遇到关闭的【%s】，自动执行 open %s", matches[2], dir))
  if j.timer then killTimer(j.timer) end
  XYJ.sender.send("open " .. dir)
  j.timer = XYJ.reg_timer(tempTimer(0.7, function()
    if Walker.job == j then send_next_step() end
  end))
end))

-- 忙碌时原地延迟 1.5s 重发当前步（严禁递增 idx，最多重试 6 次）
XYJ.reg_trigger(tempRegexTrigger("^(?:你的动作还没有完成，不能移动。|你现在正忙着呢|你正忙着呢)", function()
  local j = Walker.job
  if not j or j.clearing_guard or not j.awaiting_move then return end
  j.awaiting_move = false
  j.retries = j.retries + 1
  if j.retries > 6 then
    finish_job(false, "连续忙碌超过 6 次")
    return
  end
  if j.timer then killTimer(j.timer) end
  XYJ.log("INFO", string.format("[Walker] 移动遇到 busy，1.5s 后原地重发第 %d 步 (%s) [%d/6]",
    j.idx, tostring(j.steps[j.idx]), j.retries))
  j.timer = XYJ.reg_timer(tempTimer(1.5, function()
    if Walker.job == j then send_next_step() end
  end))
end))

-- 荆棘岭推荆棘闭环（兼容新方向提示、已开路提示及旧版穿透 emote 兜底，延迟 0.3s 推进下一步）
XYJ.reg_trigger(tempRegexTrigger("(?:荆棘被推到两旁，闪出一条|周围已经没有荆棘了。|你要对谁做这个动作？)", function()
  local j = Walker.job
  if not j or not j.pushing then return end
  j.pushing = false
  j.push_count = 0
  if j.timer then killTimer(j.timer) end
  j.timer = XYJ.reg_timer(tempTimer(0.3, function()
    if Walker.job == j then
      j.idx = j.idx + 1
      send_next_step()
    end
  end))
end))

XYJ.reg_trigger(tempRegexTrigger("^你太累了，歇歇吧！$", function()
  local j = Walker.job
  if not j or not j.pushing then return end
  if j.timer then killTimer(j.timer) end
  XYJ.sender.send("exert recover")
  j.timer = XYJ.reg_timer(tempTimer(1.5, function()
    if Walker.job == j and j.pushing then send_next_step() end
  end))
end))

XYJ.reg_trigger(tempRegexTrigger("想用手去扯那荆棘，却扎了满手鲜血！", function()
  local j = Walker.job
  if j and j.pushing then
    finish_job(false, "推荆棘需要装备兵器")
  end
end))

-- 通用拦截检测 + 多行折行出口续接（最多续接 3 行，遇空行或房间头自动丢弃缓冲）
XYJ.reg_trigger(tempRegexTrigger("^(.+)$", function()
  local line = matches[2]

  if Walker._exit_buf then
    if not (line:find("^  这里唯一的出口是") or line:find("^  这里明显的出口是")) then
      if line:match("^%s*$") or line:match("^.+%s+%-%s+/d/%S+%s*$") then
        Walker._exit_buf = nil
        Walker._exit_lines = 0
      else
        Walker._exit_buf = Walker._exit_buf .. " " .. line
        Walker._exit_lines = (Walker._exit_lines or 1) + 1
        if line:find("。%s*$") then
          local full = Walker._exit_buf
          Walker._exit_buf = nil
          Walker._exit_lines = 0
          on_room_exits(parse_exits(full))
        elseif Walker._exit_lines >= 4 then
          Walker._exit_buf = nil
          Walker._exit_lines = 0
        end
      end
    end
  end

  local j = Walker.job
  if not j or j.clearing_guard or not j.awaiting_move or not XYJ.obstacles then return end

  -- A. 纯交互机关（如乌鸦先生 answer 0）
  local inter = XYJ.obstacles.match_interactive(line)
  if inter and not j.inter_tried then
    j.inter_tried = true
    j.awaiting_move = false
    if j.timer then killTimer(j.timer) end
    XYJ.log("INFO", string.format("[Walker] 命中机关【%s】，自动执行: %s", inter.desc, inter.cmd))
    XYJ.sender.send(inter.cmd)
    j.timer = XYJ.reg_timer(tempTimer(inter.delay or 0.8, function()
      if Walker.job == j then
        j.inter_tried = false
        send_next_step()
      end
    end))
    return
  end

  -- B. 把守 NPC 拦路 -> 战力评估 -> 稳杀则清障（支持同一步骤连续清理多名同名/异名守卫，上限 MAX_GUARDS_PER_STEP 名）
  local guards = XYJ.obstacles.match_guards(line)
  if #guards == 0 then return end

  j.guard_kills = j.guard_kills or 0
  if j.guard_kills >= MAX_GUARDS_PER_STEP then
    j.awaiting_move = false
    finish_job(false, string.format("第 %d 步 (%s) 连续清理守卫已达上限(%d名)仍无法通行",
      j.idx, tostring(j.steps[j.idx]), MAX_GUARDS_PER_STEP))
    return
  end

  -- 优先选择尚未击杀的守卫；若命中列表中的守卫 ID 均已击杀过（如同房存在多名同名同 ID 守卫），则按击杀次数最少者继续清理
  j.killed_guards = j.killed_guards or {}
  local target_guard = nil
  local min_kills = nil
  for _, g in ipairs(guards) do
    local cnt = j.killed_guards[g.id] or 0
    if not target_guard or cnt < min_kills then
      target_guard = g
      min_kills = cnt
    end
  end
  if not target_guard then return end

  if not Walker.auto_clear_guard or not XYJ.threat or not XYJ.combat then
    finish_job(false, "被把守 NPC【" .. target_guard.name .. "】拦路")
    return
  end

  local ok_beat, reasons = XYJ.threat.can_beat(target_guard)
  if not ok_beat then
    XYJ.log("WARN", string.format("[Walker] 把守 NPC【%s(%s)】战力评估未通过，拒绝强闯：", target_guard.name, target_guard.id))
    for _, r in ipairs(reasons) do XYJ.log("WARN", "  - " .. r) end
    finish_job(false, "守卫不可强闯: " .. target_guard.name)
    return
  end

  -- 战力压制通过：暂停走步超时，转交战斗引擎清障，击杀后延迟 1.5s 避开战斗 busy 再重发当前步（重置超时与拦路检测）
  j.clearing_guard = true
  j.awaiting_move = false
  if j.timer then killTimer(j.timer) end
  XYJ.log("OK", string.format("[Walker] 战力评估通过！自动清理把守 NPC【%s(%s)】(%d/%d)后继续通行",
    target_guard.name, target_guard.id, j.guard_kills + 1, MAX_GUARDS_PER_STEP))

  XYJ.combat.engage(target_guard.id, { kill_mode = true, follow = false }, function(ok, reason)
    if Walker.job ~= j then return end
    j.clearing_guard = false
    if ok then
      j.guard_kills = (j.guard_kills or 0) + 1
      j.killed_guards[target_guard.id] = (j.killed_guards[target_guard.id] or 0) + 1
      j.retries = 0
      if j.timer then killTimer(j.timer) end
      XYJ.log("OK", string.format("[Walker] 守卫【%s】已清除(%d/%d)，等待 1.5s 待战斗 busy 消退后重发当前步...",
        target_guard.name, j.guard_kills, MAX_GUARDS_PER_STEP))
      j.timer = XYJ.reg_timer(tempTimer(1.5, function()
        if Walker.job == j then send_next_step() end
      end))
    else
      finish_job(false, "清理守卫失败: " .. tostring(reason))
    end
  end)
end))

-- 不可恢复移动失败：立刻停步并告警（第 3 项为 true 时仅在 awaiting_move 期间触发，防止误判开门/手打命令）
local hard_fails = {
  { "^你的负荷过重，动弹不得。", "负重超限" },
  { "^你现在不能移动！", "被定身" },
  { "^这个方向没有出路。", "方向无出路" },
  { "^你要去的区域还没有连通。", "区域未连通" },
  { "^无法移动。", "无法移动" },
  { "^你的座骑走动不了。", "坐骑受阻" },
  { "但没多会儿就被憋得半死", "缺少避水咒，无法潜入东海" },
  { "^什么？$", "方向指令无效(什么？)", true },
  { "^没有这个指令或动作。$", "方向指令无效", true },
}

for _, rule in ipairs(hard_fails) do
  XYJ.reg_trigger(tempRegexTrigger(rule[1], function()
    local j = Walker.job
    if not j then return end
    if rule[3] and not j.awaiting_move then return end
    finish_job(false, rule[2])
  end))
end

XYJ.events.on("bot:stop", function()
  Walker.stop()
end)

return Walker