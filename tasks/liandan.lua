-- ~/xyj-bot/tasks/liandan.lua
-- 神农岛炼丹全自动任务模块（#ld / #liandan [loop|stop]）
-- 对标 xyj2026-ultimate: d/liandan/{road1,road2,road3,yejinpu,datang,danfang,baihuagu10} + obj/{yaochu,daotong,baicaoxian*}
local Liandan = {
  state       = "IDLE", -- IDLE / TO_ISLAND / BUY_CHU / TO_GARDEN / FIND_HERB / DIGGING / FIGHT / TO_DATANG / MOVE_LU / GIVE_HERB / REFINING / SLEEP_WAKE / RECOVER
  loop_mode   = false,
  in_garden   = false,  -- true = baihuagu10, false = road3（严格 1 步往返，永不迷路）
  herb_found  = false,
  at_road2    = false,
  timers      = {},
  stats       = { done = 0, herbs = 0, fainted = 0 },
  cfg = {
    step_sec     = 2.6, -- 药圃往返步进间隔（兼容进入药圃 1~2s busy）
    dig_sec      = 3.2, -- 挖药重试间隔
    liandan_sec  = 4.5, -- 炼丹重试间隔
    move_lu_sec  = 2.5, -- 推香炉重试间隔
  },
}

local function clear_timers()
  for k, id in pairs(Liandan.timers) do
    if id then killTimer(id) end
    Liandan.timers[k] = nil
  end
end

local function set_timer(name, sec, fn)
  if Liandan.timers[name] then
    killTimer(Liandan.timers[name])
    Liandan.timers[name] = nil
  end
  Liandan.timers[name] = XYJ.reg_timer(tempTimer(sec, function()
    Liandan.timers[name] = nil
    fn()
  end))
end

local function is_active()
  return XYJ.runner and XYJ.runner.is_running("ld")
end

local function shutdown(reason)
  clear_timers()
  Liandan.state      = "IDLE"
  Liandan.loop_mode  = false
  Liandan.in_garden  = false
  Liandan.herb_found = false
  Liandan.at_road2   = false
  if XYJ.fly      then XYJ.fly.cancel() end
  if XYJ.walker   then XYJ.walker.stop() end
  if XYJ.combat   and XYJ.combat.active then XYJ.combat.stop("炼丹模块退出") end
  if XYJ.recovery and XYJ.recovery.active then XYJ.recovery.stop() end
  XYJ.log("INFO", string.format("[LD] 神农岛炼丹已关闭（累计成丹 %d，采药 %d，走火 %d，原因：%s）",
    Liandan.stats.done, Liandan.stats.herbs, Liandan.stats.fainted, tostring(reason or "done")))
end

local goto_island, buy_yaochu, enter_garden, find_herb_step, do_dig, fight_guard, goto_datang, try_move_xianglu, give_herb, do_liandan, finish_round

goto_island = function()
  if not is_active() then return end
  clear_timers()
  if Liandan.at_road2 then
    buy_yaochu()
    return
  end
  Liandan.state = "TO_ISLAND"
  XYJ.log("INFO", "[LD] 飞往神农岛 (fly shennong -> road2)...")
  XYJ.fly.go("shennong", function(ok, reason)
    if not is_active() then return end
    if not ok then
      XYJ.log("WARN", "[LD] 飞往神农岛失败：" .. tostring(reason))
      XYJ.runner.release("飞行失败")
      return
    end
    XYJ.walker.walk({ "north" }, function(ok2, r2)
      if not is_active() then return end
      if not ok2 then
        XYJ.log("WARN", "[LD] 前往小路受阻：" .. tostring(r2))
        XYJ.runner.release("寻路受阻")
        return
      end
      Liandan.at_road2 = true
      buy_yaochu()
    end)
  end)
end

buy_yaochu = function()
  if not is_active() then return end
  clear_timers()
  Liandan.state = "BUY_CHU"
  XYJ.log("INFO", "[LD] 前往冶金铺购买药锄 (east -> buy yaochu)...")

  XYJ.walker.walk({ "east" }, function(ok, reason)
    if not is_active() then return end
    if not ok then
      XYJ.log("WARN", "[LD] 进入冶金铺受阻：" .. tostring(reason))
      XYJ.runner.release("进冶金铺受阻")
      return
    end
    Liandan.at_road2 = false
    XYJ.sender.send("buy yaochu")
    set_timer("buy_done", 1.5, function()
      if is_active() and Liandan.state == "BUY_CHU" then
        enter_garden()
      end
    end)
  end)
end

enter_garden = function()
  if not is_active() then return end
  clear_timers()
  Liandan.state      = "TO_GARDEN"
  Liandan.herb_found = false
  XYJ.log("INFO", "[LD] 前往神农药圃入口 (west -> north -> north)...")

  XYJ.walker.walk({ "west", "north", "north" }, function(ok, reason)
    if not is_active() then return end
    if not ok then
      XYJ.log("WARN", "[LD] 进入药圃受阻：" .. tostring(reason))
      XYJ.runner.release("进药圃受阻")
      return
    end
    Liandan.in_garden = true
    Liandan.state     = "FIND_HERB"
    XYJ.log("INFO", "[LD] 已入药圃，在入口与药圃间往返寻药（永不迷路）...")
    set_timer("find_step", Liandan.cfg.step_sec, find_herb_step)
  end)
end

find_herb_step = function()
  if not is_active() or Liandan.state ~= "FIND_HERB" then return end
  if Liandan.herb_found then
    do_dig()
    return
  end
  local dir = Liandan.in_garden and "south" or "north"
  Liandan.in_garden = not Liandan.in_garden
  XYJ.sender.send(dir)
  set_timer("find_step", Liandan.cfg.step_sec, find_herb_step)
end

do_dig = function()
  if not is_active() then return end
  clear_timers()
  Liandan.state = "DIGGING"
  XYJ.sender.send("dig yao")
  set_timer("dig_retry", Liandan.cfg.dig_sec, function()
    if is_active() and Liandan.state == "DIGGING" then
      do_dig()
    end
  end)
end

fight_guard = function()
  if not is_active() or Liandan.state == "FIGHT" then return end
  clear_timers()
  XYJ.sender.clear()
  if XYJ.walker then XYJ.walker.stop() end

  Liandan.state = "FIGHT"
  XYJ.log("OK", "[LD] 刷出守卫百草仙！交由战斗引擎击杀 -> baicao xian")
  XYJ.combat.engage("baicao xian", { kill_mode = true, follow = false }, function(ok, reason)
    if not is_active() or Liandan.state ~= "FIGHT" then return end
    if ok then
      XYJ.log("OK", "[LD] 百草仙已击杀，短暂恢复后继续挖药...")
      XYJ.recovery.start(function()
        if is_active() then do_dig() end
      end)
    else
      XYJ.log("WARN", "[LD] 百草仙战斗中止 (" .. tostring(reason) .. ")，已安全交还人工")
      XYJ.runner.release("百草仙战斗中止")
    end
  end)
end

goto_datang = function()
  if not is_active() then return end
  clear_timers()
  Liandan.state      = "TO_DATANG"
  Liandan.herb_found = false
  local steps = Liandan.in_garden and { "south", "south", "west" } or { "south", "west" }
  XYJ.log("OK", "[LD] 已采得药材！火速返回大堂推香炉入丹房（120 秒内有效）...")

  XYJ.walker.walk(steps, function(ok, reason)
    if not is_active() then return end
    if not ok then
      XYJ.log("WARN", "[LD] 返回大堂受阻：" .. tostring(reason))
      XYJ.runner.release("回大堂受阻")
      return
    end
    Liandan.in_garden = false
    try_move_xianglu()
  end)
end

try_move_xianglu = function()
  if not is_active() then return end
  clear_timers()
  Liandan.state = "MOVE_LU"
  XYJ.sender.send("move xianglu")
  set_timer("move_lu_retry", Liandan.cfg.move_lu_sec, function()
    if is_active() and Liandan.state == "MOVE_LU" then
      try_move_xianglu()
    end
  end)
end

give_herb = function()
  if not is_active() then return end
  clear_timers()
  Liandan.state = "GIVE_HERB"
  XYJ.log("INFO", "[LD] 已进入炼丹室，将药材交给小道童 -> give yaocai to tong")
  XYJ.sender.send("give yaocai to tong")

  set_timer("give_timeout", 5, function()
    if is_active() and Liandan.state == "GIVE_HERB" then
      XYJ.log("WARN", "[LD] 交付药材超时（可能药材已过期或未拿到），中止本轮")
      XYJ.runner.release("交付药材超时")
    end
  end)
end

do_liandan = function()
  if not is_active() then return end
  clear_timers()
  Liandan.state = "REFINING"
  XYJ.sender.send("liandan")
  set_timer("liandan_retry", Liandan.cfg.liandan_sec, function()
    if is_active() and Liandan.state == "REFINING" then
      do_liandan()
    end
  end)
end

finish_round = function()
  if not is_active() then return end
  clear_timers()
  Liandan.state = "RECOVER"
  Liandan.stats.done = Liandan.stats.done + 1
  XYJ.log("OK", string.format("[LD] 第 %d 炉仙丹炼成！离开丹房恢复状态...", Liandan.stats.done))

  XYJ.walker.walk({ "up", "east" }, function(ok, reason)
    if not is_active() then return end
    if ok then Liandan.at_road2 = true end
    XYJ.recovery.start(function()
      if not is_active() then return end
      if Liandan.loop_mode then
        XYJ.log("OK", "[LD] 状态已满，开启下一轮炼丹循环")
        goto_island()
      else
        XYJ.log("OK", "[LD] 单次神农岛炼丹圆满完成")
        XYJ.runner.release("单次炼丹完成")
      end
    end)
  end)
end

-- ======================== 公开控制接口 ========================

function Liandan.start(mode)
  if not XYJ.status or XYJ.status.data.updated_at == 0 then
    XYJ.log("WARN", "[LD] 请先执行 #sync 同步角色状态（需武学 ≥ 30 万、已学潜能 ≥ 20 万且带足银两）")
    return
  end
  XYJ.runner.acquire("ld", shutdown)
  Liandan.loop_mode  = (mode == "loop")
  Liandan.in_garden  = false
  Liandan.herb_found = false
  Liandan.at_road2   = false

  XYJ.log("OK", string.format("[LD] 启动神农岛炼丹（模式：%s）", Liandan.loop_mode and "循环" or "单次"))
  goto_island()
end

function Liandan.stop()
  if is_active() then
    XYJ.runner.release("手动停止")
  else
    shutdown("手动停止")
  end
end

-- ======================== 精确触发器 ========================

-- 1. 买药锄余额不足 / 负重满
XYJ.reg_trigger(tempRegexTrigger("(?:你的钱不够。|你没有足够的零钱|你身上负重太高)", function()
  if is_active() and Liandan.state == "BUY_CHU" then
    clear_timers()
    XYJ.log("WARN", "[LD] 购买药锄失败（银两不足或背包负重满），已安全暂停")
    XYJ.runner.release("购买药锄失败")
  end
end))

-- 2. 药圃发现草药 -> 立即停步并开始挖药
XYJ.reg_trigger(tempRegexTrigger("你看到草丛中似乎有些异样，不由停住脚步", function()
  if is_active() and Liandan.state == "FIND_HERB" then
    clear_timers()
    Liandan.herb_found = true
    Liandan.in_garden  = true
  end
end))

XYJ.reg_trigger(tempRegexTrigger("你的眼前一亮，看到一颗(?:普通药材|珍贵药材)藏在草丛中。", function()
  if is_active() and (Liandan.state == "FIND_HERB" or Liandan.state == "TO_GARDEN") then
    clear_timers()
    Liandan.herb_found = true
    Liandan.in_garden  = true
    XYJ.log("OK", "[LD] 药圃发现草药！立即开始挖药 -> dig yao")
    set_timer("start_dig", 0.6, do_dig)
  end
end))

-- 3. 挖药刷出百草仙 -> 转交战斗引擎
XYJ.reg_trigger(tempRegexTrigger("何方妖孽,敢来神农药圃撒野\\?百草仙驾着祥云", function()
  if is_active() and (Liandan.state == "DIGGING" or Liandan.state == "FIND_HERB") then
    fight_guard()
  end
end))

XYJ.reg_trigger(tempRegexTrigger("当人家面偷药,不好吧！", function()
  if is_active() and Liandan.state == "DIGGING" then
    fight_guard()
  end
end))

-- 4. 挖药血神不足 -> 自动恢复后再挖；武学不足 -> 退出
XYJ.reg_trigger(tempRegexTrigger("(?:你的精力不能集中，挖了也是白挖！|你太累了，怎么都拿不动这把药锄！)", function()
  if is_active() and Liandan.state == "DIGGING" then
    clear_timers()
    XYJ.log("INFO", "[LD] 挖药体力/精神不足，自动恢复后继续...")
    XYJ.recovery.start(function()
      if is_active() then do_dig() end
    end)
  end
end))

XYJ.reg_trigger(tempRegexTrigger("你的武功修为还不足够拿起这把药锄", function()
  if is_active() then
    XYJ.log("WARN", "[LD] 武学不足 30 万，无法使用药锄")
    XYJ.runner.release("武学不足30万")
  end
end))

XYJ.reg_trigger(tempRegexTrigger("这里什么都没有,原来是你看花了眼。", function()
  if is_active() and Liandan.state == "DIGGING" then
    clear_timers()
    Liandan.herb_found = false
    Liandan.state      = "FIND_HERB"
    set_timer("find_step", Liandan.cfg.step_sec, find_herb_step)
  end
end))

-- 5. 成功挖到药材（药锄自动损毁）-> 立刻回大堂
XYJ.reg_trigger(tempRegexTrigger("(?:终于把那颗药材小心翼翼地掘了出来。|别不知足,你已经挖到药了！)", function()
  if is_active() and (Liandan.state == "DIGGING" or Liandan.state == "FIND_HERB") then
    clear_timers()
    Liandan.stats.herbs = Liandan.stats.herbs + 1
    set_timer("to_datang", 1.2, goto_datang)
  end
end))

-- 6. 大堂推香炉结果
XYJ.reg_trigger(tempRegexTrigger("香炉下竟然有间地下室,", function()
  if is_active() and Liandan.state == "MOVE_LU" then
    clear_timers()
    set_timer("enter_df", 0.8, give_herb)
  end
end))

XYJ.reg_trigger(tempRegexTrigger("看你的所学,似乎还有点不够,没必要去里面！", function()
  if is_active() and Liandan.state == "MOVE_LU" then
    clear_timers()
    XYJ.log("WARN", "[LD] 已学潜能 (learned_points) 不足 20 万，无法进入炼丹室")
    XYJ.runner.release("潜能门槛不足")
  end
end))

-- 7. 小道童投炉 -> 开始循环炼丹
XYJ.reg_trigger(tempRegexTrigger("你可以开始炼\\(liandan\\)了", function()
  if is_active() and Liandan.state == "GIVE_HERB" then
    clear_timers()
    set_timer("start_refine", 0.6, do_liandan)
  end
end))

XYJ.reg_trigger(tempRegexTrigger("上次的仙丹都没有炼完，怎么又来炼了？", function()
  if is_active() and Liandan.state == "GIVE_HERB" then
    clear_timers()
    set_timer("resume_refine", 0.6, do_liandan)
  end
end))

-- 8. 炼丹血神不足 / 走火昏迷 / 成丹结算
XYJ.reg_trigger(tempRegexTrigger("你还是先休息一下吧，炼丹很耗气血和精神的哦。", function()
  if is_active() and Liandan.state == "REFINING" then
    clear_timers()
    XYJ.log("INFO", "[LD] 炼丹气血/精神不足，原地恢复后继续...")
    XYJ.recovery.start(function()
      if is_active() then do_liandan() end
    end)
  end
end))

XYJ.reg_trigger(tempRegexTrigger("行功时突然走火入魔，口喷鲜血栽倒在地。", function()
  if is_active() and Liandan.state == "REFINING" then
    clear_timers()
    Liandan.state         = "SLEEP_WAKE"
    Liandan.stats.fainted = Liandan.stats.fainted + 1
    XYJ.log("WARN", "[LD] 炼丹走火入魔昏迷，等待苏醒后自动疗伤并继续炼丹...")
  end
end))

XYJ.reg_trigger(tempRegexTrigger("慢慢睁开眼睛，清醒了过来。", function()
  if is_active() and Liandan.state == "SLEEP_WAKE" then
    clear_timers()
    XYJ.log("OK", "[LD] 已苏醒，开始疗伤回血后继续炼丹...")
    XYJ.recovery.start(function()
      if is_active() then do_liandan() end
    end)
  end
end))

XYJ.reg_trigger(tempRegexTrigger("炉里的火猛的一跳，(?:.+终于炼好了一个香气四溢的.+丹。|炼出来的竟然是黄金!)", function()
  if is_active() and Liandan.state == "REFINING" then
    clear_timers()
    set_timer("round_done", 1.2, finish_round)
  end
end))

return Liandan
