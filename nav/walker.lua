-- ~/xyj-bot/nav/walker.lua
local Walker = {
  last_exits = {},
  dark_warned = false,
  job = nil, -- { steps = {...}, idx = 1, cb = fn, timer = id, retries = 0, door_tried = false }
}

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
  j.timer = XYJ.reg_timer(tempTimer(5, function()
    finish_job(false, string.format("第 %d 步 (%s) 超时未收到房间反馈", j.idx, step))
  end))

  XYJ.sender.send(step)
end

local function on_room_exits(exits)
  Walker.last_exits = exits
  -- 先推进已有步进任务，再广播事件，避免回调中新建的 walk 被本次出口误消费
  local j = Walker.job
  if j then
    j.idx = j.idx + 1
    j.retries = 0
    j.door_tried = false
    send_next_step()
  end
  XYJ.events.emit("room:exits", exits)
end

-- 按路径列表逐步移动，支持普通方向词或特殊动作（如 jump down）
function Walker.walk(steps, cb)
  if type(steps) == "string" then
    local arr = {}
    for s in steps:gmatch("[^;]+") do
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
  Walker.job = { steps = steps, idx = 1, cb = cb, timer = nil, retries = 0, door_tried = false }
  send_next_step()
end

function Walker.stop()
  if Walker.job then finish_job(false, "手动停止") end
end

-- 捕获 look.c 出口行（房间到达的核心确认信号）
XYJ.reg_trigger(tempRegexTrigger("^  这里(?:唯一的出口是|明显的出口是)\\s*(.+)。$", function()
  Walker.dark_warned = false
  on_room_exits(parse_exits(matches[2]))
end))

XYJ.reg_trigger(tempRegexTrigger("^  这里没有任何明显的出路。$", function()
  on_room_exits({})
end))

XYJ.reg_trigger(tempRegexTrigger("^  天色太黑了，你看不清明显的出路。$", function()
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
  local dir = expand_dir(j.steps[j.idx])
  XYJ.log("INFO", string.format("[Walker] 遇到关闭的【%s】，自动执行 open %s", matches[2], dir))
  if j.timer then killTimer(j.timer) end
  XYJ.sender.send("open " .. dir)
  j.timer = XYJ.reg_timer(tempTimer(0.7, function()
    if Walker.job == j then send_next_step() end
  end))
end))

-- 忙碌时短延迟重试（最多 3 次）
XYJ.reg_trigger(tempRegexTrigger("^你的动作还没有完成，不能移动。", function()
  local j = Walker.job
  if not j then return end
  j.retries = j.retries + 1
  if j.retries > 3 then
    finish_job(false, "连续忙碌超过 3 次")
    return
  end
  if j.timer then killTimer(j.timer) end
  j.timer = XYJ.reg_timer(tempTimer(1.5, function()
    if Walker.job == j then send_next_step() end
  end))
end))

-- 不可恢复移动失败：立刻停步并告警
local hard_fails = {
  { "^你的负荷过重，动弹不得。", "负重超限" },
  { "^你现在不能移动！", "被定身" },
  { "^这个方向没有出路。", "方向无出路" },
  { "^你要去的区域还没有连通。", "区域未连通" },
  { "^无法移动。", "无法移动" },
  { "^你的座骑走动不了。", "坐骑受阻" },
}

for _, rule in ipairs(hard_fails) do
  XYJ.reg_trigger(tempRegexTrigger(rule[1], function()
    if Walker.job then finish_job(false, rule[2]) end
  end))
end

XYJ.events.on("bot:stop", function()
  Walker.stop()
end)

return Walker