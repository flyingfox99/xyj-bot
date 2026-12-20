-- ~/xyj-bot/tasks/poetry.lua
-- 乐府诗社 (/d/city/clubpoem) & 大观园蘅芜院 (/d/ourhome/honglou/yard2) 全自动双模式对诗
local Poetry = {
  active         = false,
  state          = "IDLE", -- IDLE / GOING / LISTENING
  mode           = "auto", -- clubpoem / yard2 / auto
  last_q         = nil,
  pending_author = nil,
  ans_timer      = nil,
  auth_timer     = nil,
  last_regen_at  = 0,
  stats          = {
    answered  = 0,
    author_ok = 0,
    wrong     = 0,
    dx        = 0,
    pot       = 0,
    lit       = 0,
  },
}

local ROUTE_CLUBPOEM = "south,south,west,up,up,up"

local function ensure_db()
  if not XYJ.poem_db then
    XYJ.poem_db = XYJ.load("nav/poem_db.lua")
  end
  return XYJ.poem_db
end

local function clear_timers()
  if Poetry.ans_timer then pcall(killTimer, Poetry.ans_timer); Poetry.ans_timer = nil end
  if Poetry.auth_timer then pcall(killTimer, Poetry.auth_timer); Poetry.auth_timer = nil end
end

local function clean_poem_text(s)
  if type(s) ~= "string" then return "" end
  s = s:gsub("^%s+", ""):gsub("%s+$", "")
  s = s:gsub("　", ""):gsub("%s+", "")
  return s
end

-- UTF-8 字符拆分并按字节序排序（与 Unicode 码点序完全等价，匹配 poem_db.anagram）
local function sort_utf8_key(s)
  local stripped = clean_poem_text(s):gsub(",", ""):gsub("，", "")
  local chars = {}
  local i, len = 1, #stripped
  while i <= len do
    local b = stripped:byte(i)
    local step = 1
    if b >= 240 then step = 4
    elseif b >= 224 then step = 3
    elseif b >= 192 then step = 2 end
    if i + step - 1 > len then break end
    table.insert(chars, stripped:sub(i, i + step - 1))
    i = i + step
  end
  table.sort(chars)
  return table.concat(chars)
end

local function detect_room_mode()
  local r = XYJ.walker and XYJ.walker.last_room or ""
  if r:find("clubpoem", 1, true) then return "clubpoem" end
  if r:find("honglou/yard2", 1, true) then return "yard2" end
  return Poetry.mode ~= "auto" and Poetry.mode or "clubpoem"
end

local function print_summary(reason)
  local st = Poetry.stats
  XYJ.log("OK", string.format(
    "[Poetry] 已停止 (%s) | 答对 %d 题 (作者 +%d) · 失误 %d | 收获: 道行 %d 次 / 潜能 %d 次 / 读书识字 %d 次",
    tostring(reason or "manual"),
    st.answered, st.author_ok, st.wrong, st.dx, st.pot, st.lit
  ))
end

local function internal_stop(reason)
  if not Poetry.active then return end
  Poetry.active = false
  Poetry.state = "IDLE"
  Poetry.pending_author = nil
  clear_timers()
  if XYJ.walker and XYJ.walker.stop then XYJ.walker.stop() end
  print_summary(reason)
end

local function schedule_answer(ans, src_tag, author_name)
  if not Poetry.active or not ans or ans == "" then return end
  clear_timers()
  Poetry.pending_author = author_name
  local delay = 0.8 + math.random() * 1.0 -- 0.8~1.8s 自然延迟
  XYJ.log("INFO", string.format("[Poetry][%s] 命中答案「%s」，%.1fs 后作答", src_tag, ans, delay))
  Poetry.ans_timer = tempTimer(delay, function()
    Poetry.ans_timer = nil
    if not Poetry.active then return end
    XYJ.sender.send("answer " .. ans)
    tempTimer(0.6, function()
      if Poetry.active then XYJ.sender.send("hp") end
    end)
  end)
end

local function handle_clubpoem_question(raw_q)
  if not Poetry.active or Poetry.state ~= "LISTENING" then return end
  local db = ensure_db()
  if not db or not db.anagram then return end
  local key = sort_utf8_key(raw_q)
  if #key < 4 then return end
  if Poetry.last_q == key then return end
  Poetry.last_q = key
  Poetry.mode = "clubpoem"

  local ans = db.anagram[key]
  if ans then
    schedule_answer(ans, "乐府诗社", nil)
  else
    XYJ.log("WARN", "[Poetry] 题库未命中该乱序诗句: " .. tostring(raw_q))
  end
end

local function handle_yard2_question(raw_q, dir)
  if not Poetry.active or Poetry.state ~= "LISTENING" then return end
  local db = ensure_db()
  if not db then return end
  local q = clean_poem_text(raw_q)
  if #q < 4 then return end
  local tag = dir .. ":" .. q
  if Poetry.last_q == tag then return end
  Poetry.last_q = tag
  Poetry.mode = "yard2"

  local ans = (dir == "next") and db.next_line[q] or db.prev_line[q]
  local auth = db.author and db.author[q] or nil
  if ans then
    schedule_answer(ans, "蘅芜院", auth)
  else
    XYJ.log("WARN", "[Poetry] 蘅芜院题库未命中: " .. tostring(raw_q))
  end
end

function Poetry.start()
  local db = ensure_db()
  if not db then
    XYJ.log("ERROR", "[Poetry] 无法加载离线诗库 nav/poem_db.lua")
    return
  end
  XYJ.runner.acquire("poetry", internal_stop)
  Poetry.active = true
  Poetry.state = "LISTENING"
  Poetry.mode = detect_room_mode()
  Poetry.last_q = nil
  Poetry.pending_author = nil
  Poetry.stats = { answered = 0, author_ok = 0, wrong = 0, dx = 0, pot = 0, lit = 0 }

  XYJ.log("OK", "[Poetry] 全自动对诗已启动（乐府诗社 / 蘅芜院双模式）| 输入 #poem stop 停止")
  XYJ.sender.send("look poem")
  XYJ.sender.send("hp")
end

function Poetry.go()
  local db = ensure_db()
  if not db then
    XYJ.log("ERROR", "[Poetry] 无法加载离线诗库 nav/poem_db.lua")
    return
  end
  XYJ.runner.acquire("poetry", internal_stop)
  Poetry.active = true
  Poetry.state = "GOING"
  Poetry.mode = "clubpoem"
  Poetry.last_q = nil
  Poetry.pending_author = nil
  Poetry.stats = { answered = 0, author_ok = 0, wrong = 0, dx = 0, pot = 0, lit = 0 }

  XYJ.log("INFO", "[Poetry] 正在前往长安乐府诗社 (fly changan -> 6 步)...")
  XYJ.fly.go("changan", function(ok, reason)
    if not Poetry.active then return end
    if not ok then
      XYJ.log("WARN", "[Poetry] 飞长安失败: " .. tostring(reason) .. "，请先移至室外非禁飞区")
      XYJ.runner.release("飞长安失败")
      return
    end
    XYJ.walker.walk(ROUTE_CLUBPOEM, function(ok2, r2)
      if not Poetry.active then return end
      if not ok2 then
        XYJ.log("WARN", "[Poetry] 前往乐府诗社中断: " .. tostring(r2))
        XYJ.runner.release("寻路失败")
        return
      end
      Poetry.state = "LISTENING"
      Poetry.mode = "clubpoem"
      XYJ.log("OK", "[Poetry] 已抵达乐府诗社，开始自动监听猜诗！")
      XYJ.sender.send("look poem")
      XYJ.sender.send("hp")
    end)
  end)
end

function Poetry.stop()
  if Poetry.active then
    XYJ.runner.release("用户手动停止")
  else
    XYJ.log("INFO", "[Poetry] 当前未在运行对诗任务")
  end
end

-- === 乐府诗社 (clubpoem.c) 触发器 ===
XYJ.reg_trigger(tempRegexTrigger("^茶博士提笔在墙上写道：(.+)$", function()
  handle_clubpoem_question(matches[2])
end))
XYJ.reg_trigger(tempRegexTrigger("^当前诗题：(.+)$", function()
  handle_clubpoem_question(matches[2])
end))
XYJ.reg_trigger(tempRegexTrigger("^当前题目：[\\s　]+(.+)$", function()
  handle_clubpoem_question(matches[2])
end))

-- === 蘅芜院 (yard2.c) 触发器 ===
XYJ.reg_trigger(tempRegexTrigger("^探春道：“([^”]+)”的后半句是什么？$", function()
  handle_yard2_question(matches[2], "next")
end))
XYJ.reg_trigger(tempRegexTrigger("^探春说：(.+)．．．后面是什么来着？$", function()
  handle_yard2_question(matches[2], "next")
end))
XYJ.reg_trigger(tempRegexTrigger("^探春问道：“([^”]+)”的前半句是什么？$", function()
  handle_yard2_question(matches[2], "prev")
end))
XYJ.reg_trigger(tempRegexTrigger("^探春自言自语：．．．([^？]+)？前面是什么来着？$", function()
  handle_yard2_question(matches[2], "prev")
end))

-- === 结算与追答作者触发器 ===
XYJ.reg_trigger(tempRegexTrigger("^茶博士点头道：“.+”不错！不错！$", function()
  if not Poetry.active then return end
  Poetry.stats.answered = Poetry.stats.answered + 1
  Poetry.last_q = nil
end))
XYJ.reg_trigger(tempRegexTrigger("^探春点头道：“.+”好诗！好诗！$", function()
  if not Poetry.active then return end
  Poetry.stats.answered = Poetry.stats.answered + 1
  Poetry.last_q = nil
  local auth = Poetry.pending_author
  Poetry.pending_author = nil
  if auth and auth ~= "" then
    local delay = 0.8 + math.random() * 0.8
    Poetry.auth_timer = tempTimer(delay, function()
      Poetry.auth_timer = nil
      if Poetry.active then XYJ.sender.send("author " .. auth) end
    end)
  end
end))
XYJ.reg_trigger(tempRegexTrigger("^探春说道：对了！$", function()
  if Poetry.active then Poetry.stats.author_ok = Poetry.stats.author_ok + 1 end
end))
XYJ.reg_trigger(tempRegexTrigger("^茶博士摇了摇头：好象不对吧？$", function()
  if Poetry.active then Poetry.stats.wrong = Poetry.stats.wrong + 1 end
end))
XYJ.reg_trigger(tempRegexTrigger("^别人已经回答过这句诗了。$", function()
  if Poetry.active then Poetry.last_q = nil end
end))
XYJ.reg_trigger(tempRegexTrigger("^你的道行增加了！$", function()
  if Poetry.active then Poetry.stats.dx = Poetry.stats.dx + 1 end
end))
XYJ.reg_trigger(tempRegexTrigger("^你的潜能增加了！$", function()
  if Poetry.active then Poetry.stats.pot = Poetry.stats.pot + 1 end
end))
XYJ.reg_trigger(tempRegexTrigger("^你的读书识字进步了！$", function()
  if Poetry.active then Poetry.stats.lit = Poetry.stats.lit + 1 end
end))
XYJ.reg_trigger(tempRegexTrigger("^你一觉醒来，睁开了眼，梦中所见似乎还历历在目", function()
  if Poetry.active and Poetry.mode == "yard2" then
    XYJ.log("INFO", "[Poetry] 蘅芜院满 10 题梦醒返回，自动结束对诗")
    XYJ.runner.release("蘅芜院梦醒返回")
  end
end))

-- === 精神续航护栏 ===
XYJ.events.on("hp:updated", function(d)
  if not Poetry.active or Poetry.state ~= "LISTENING" or not d then return end
  local max_sen = d.max_sen or 0
  if max_sen <= 0 then return end
  local ratio = (d.sen or 0) / max_sen
  if ratio < 0.50 then
    local now = os.time()
    if (d.force or 0) >= 30 then
      if now - Poetry.last_regen_at >= 3 then
        Poetry.last_regen_at = now
        XYJ.log("INFO", string.format("[Poetry] 精神偏低 (%d/%d)，自动 exert regenerate 回神", d.sen or 0, max_sen))
        XYJ.sender.send("exert regenerate")
      end
    else
      XYJ.log("WARN", string.format("[Poetry] 精神低于 50%% (%d/%d) 且内力不足 (%d)，为防晕倒自动暂停！", d.sen or 0, max_sen, d.force or 0))
      XYJ.runner.release("精神与内力不足风控暂停")
    end
  end
end)

return Poetry
