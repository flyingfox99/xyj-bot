-- ~/xyj-bot/nav/fly.lua
local Fly = {
  pending = nil, -- { dest = "changan", cb = fn, timer = id }
}

-- 常用枢纽速查（便于校验与中文提示）
Fly.hubs = {
  changan   = "长安中心",
  kaifeng   = "开封铁塔",
  sky       = "南天门",
  ["33tian"]= "三十三天",
  stone     = "花果山",
  wuzhuang  = "五庄观",
  lingtai   = "方寸山",
  putuo     = "南海普陀",
  moon      = "月宫",
  kunlun    = "昆仑山",
  shushan   = "蜀山",
  penglai   = "蓬莱仙岛(需eastsea map)",
  xueshan   = "大雪山(需xueshan map)",
}

local function finish(ok, reason)
  local p = Fly.pending
  if not p then return end
  Fly.pending = nil
  if p.timer then killTimer(p.timer) end
  if ok then
    XYJ.log("OK", string.format("[Fly] 已抵达 -> %s", p.dest))
  else
    XYJ.log("WARN", string.format("[Fly] 飞往 %s 失败: %s", p.dest, tostring(reason)))
  end
  if p.cb then pcall(p.cb, ok, reason) end
end

function Fly.cancel()
  if Fly.pending then
    finish(false, "已取消")
  end
end

function Fly.go(dest, cb)
  if not dest or dest == "" then
    XYJ.log("WARN", "[Fly] 请指定目的地，例如: #fly changan / #fly penglai")
    if cb then pcall(cb, false, "empty_dest") end
    return
  end

  -- 飞行前本地状态预检（不强制拦截未 sync 的情况）
  local d = XYJ.status and XYJ.status.data
  if d and d.updated_at > 0 then
    if d.mana < 200 then
      XYJ.log("WARN", string.format("[Fly] 法力不足 200 (当前 %d)，建议先 #rec 恢复", d.mana))
      if cb then pcall(cb, false, "low_mana") end
      return
    end
    if d.max_kee > 0 and d.kee < d.max_kee * 0.5 then
      XYJ.log("WARN", "[Fly] 气血低于 50%，无法腾云驾雾")
      if cb then pcall(cb, false, "low_kee") end
      return
    end
    if d.max_sen > 0 and d.sen < d.max_sen * 0.5 then
      XYJ.log("WARN", "[Fly] 精神低于 50%，无法腾云驾雾")
      if cb then pcall(cb, false, "low_sen") end
      return
    end
  end

  if Fly.pending then Fly.cancel() end

  Fly.pending = {
    dest  = dest,
    cb    = cb,
    timer = XYJ.reg_timer(tempTimer(6, function()
      finish(false, "飞行超时（未检测到新房间出口）")
    end)),
  }

  XYJ.log("INFO", string.format("[Fly] 起飞 -> %s", dest))
  XYJ.sender.send("fly " .. dest)
end

-- 快捷安全回长安（先尝试 fly changan）
function Fly.back(cb)
  Fly.go("changan", cb)
end

-- 捕获 fly.c 全部精确失败提示
local fail_patterns = {
  { "^你正在战斗，飞不开。", "战斗中" },
  { "^你正忙着呢，没工夫腾云驾雾。", "忙碌中" },
  { "^周围没有一片云，没办法腾云驾雾。", "当前在室内，无法起飞" },
  { "^你被定住了，哪里飞得起来！", "被定身" },
  { "^你现在还初领妙道都谈不上", "道行不足" },
  { "^看来以你的法力修为还不能腾云驾雾。", "法力修为不足" },
  { "^你目前法力不够充盈。", "法力不足" },
  { "^你现在头脑不太清醒", "精神低于50%" },
  { "^你想飞起来，可是体力似乎有点不支。", "气血低于50%" },
  { "^你在天上转了半天也不知该往那边飞", "缺少对应地图(eastsea map / xueshan map)" },
  { "^咦？．．．怎么还在原来的地方？", "无效的飞行目的地" },
}

for _, rule in ipairs(fail_patterns) do
  XYJ.reg_trigger(tempRegexTrigger(rule[1], function()
    if Fly.pending then finish(false, rule[2]) end
  end))
end

-- 落地后 look 会输出出口行或夜黑提示，借此确认抵达
XYJ.events.on("room:exits", function()
  if Fly.pending then
    finish(true, "arrived")
  end
end)

XYJ.events.on("bot:stop", function()
  Fly.cancel()
end)

return Fly
