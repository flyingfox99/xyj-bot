-- ~/xyj-bot/core/help.lua
-- 游戏内 76 列指令帮助手册（高对比度配色，无暗蓝字）
local Help = {
  entries = {}, -- { { cat = "core", cmd = "#stat", desc = "...", ready = true }, ... }
  cat_order = { "core", "assist", "nav", "combat", "train", "task" },
  cat_names = {
    core   = "基础与面板 (core)",
    assist = "状态与恢复 (assist)",
    nav    = "飞行与导航 (nav)",
    combat = "战斗与招式 (combat)",
    train  = "打坐与修炼 (train)",
    task   = "日常与刷装 (task)",
  },
}

local LINE_W = 76

local function vis_width(s)
  local plain = s:gsub("<[^>]+>", "")
  local w, i, len = 0, 1, #plain
  while i <= len do
    local b = plain:byte(i)
    if b < 128 then
      w = w + 1; i = i + 1
    elseif b >= 240 then
      w = w + 2; i = i + 4
    elseif b >= 224 then
      w = w + 2; i = i + 3
    elseif b >= 192 then
      w = w + 2; i = i + 2
    else
      i = i + 1
    end
  end
  return w
end

local function pad_col(s, width)
  local pad = width - vis_width(s)
  if pad < 2 then pad = 2 end
  return s .. string.rep(" ", pad)
end

-- 注册指令帮助（ready=false 表示已规划待上线）
function Help.register(cat, cmd, desc, ready)
  table.insert(Help.entries, {
    cat   = cat or "core",
    cmd   = cmd,
    desc  = desc,
    ready = (ready ~= false),
  })
end

function Help.show(filter)
  local f = filter and filter:gsub("^%s+", ""):gsub("%s+$", ""):lower() or ""
  local hr = string.rep("=", LINE_W)
  local title_bar = string.rep("=", 26) .. "【XYJ Bot 指令帮助手册】" .. string.rep("=", 26)

  local lines = {
    "\n<cyan>" .. title_bar .. "<reset>",
    "  <light_grey>用法：#help [分类]   分类：core | assist | nav | combat | train | task   急停：#stop<reset>",
  }

  local matched_any = false
  for _, cat in ipairs(Help.cat_order) do
    if f == "" or f == cat then
      local bucket = {}
      for _, item in ipairs(Help.entries) do
        if item.cat == cat then table.insert(bucket, item) end
      end
      if #bucket > 0 then
        matched_any = true
        table.insert(lines, "")
        table.insert(lines, string.format("  <yellow>■ %s<reset>", Help.cat_names[cat] or cat))
        for _, item in ipairs(bucket) do
          local tag = item.ready and "<green>●<reset>" or "<dim_grey>○<reset>"
          local cmd_col = item.ready
            and string.format("<white>%s<reset>", item.cmd)
            or string.format("<dim_grey>%s<reset>", item.cmd)
          local desc_col = item.ready
            and ("<light_grey>" .. item.desc .. "<reset>")
            or ("<dim_grey>" .. item.desc .. " [规划中]<reset>")
          table.insert(lines, "    " .. tag .. " " .. pad_col(cmd_col, 30) .. desc_col)
        end
      end
    end
  end

  if not matched_any then
    table.insert(lines, "\n  <yellow>未找到分类「" .. f .. "」，可选：core / assist / nav / combat / train / task<reset>")
  end

  table.insert(lines, "")
  table.insert(lines, "  <yellow>【执行位置与操作注意事项】<reset>")
  table.insert(lines, "  <cyan>1. 室外可飞：<reset><light_grey>日常/刷金任务需在室外非禁飞区启动（推荐先 fly changan）。<reset>")
  table.insert(lines, "  <cyan>2. 定点启动：<reset><light_grey>#baihua 须在百花谷内；#walk/#patrol 须在起点；#fight 须在目标房。<reset>")
  table.insert(lines, "  <cyan>3. 指令分隔：<reset><light_grey>#combo 与 #walk 统一用逗号 <green>,<light_grey> 分隔（勿用分号 ;，会被 Mudlet 拆分）。<reset>")
  table.insert(lines, "  <cyan>4. 门槛提示：<reset><light_grey>#xue 需持刀/剑且武学≥10万；#ld 需武学≥30万、已学潜能≥20万与50两银。<reset>")
  table.insert(lines, "  <cyan>5. 任务互斥：<reset><light_grey>客户端单任务锁自动切换；服务端 #mp 与 #lijing 共用 mieyao 不可并存。<reset>")
  table.insert(lines, "<cyan>" .. hr .. "<reset>\n")

  local out = table.concat(lines, "\n")
  tempTimer(0, function() cecho(out) end)
end

-- 注册 #help 别名
XYJ.reg_alias(tempAlias("^#help(?:\\s+(.*))?$", function()
  Help.show(matches[2])
end))

return Help
