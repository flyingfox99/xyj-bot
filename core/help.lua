-- ~/xyj-bot/core/help.lua
local Help = {
  entries = {}, -- { { cat = "core", cmd = "#stat", desc = "...", ready = true }, ... }
  cat_order = { "core", "assist", "nav", "combat", "task" },
  cat_names = {
    core   = "基础与诊断 (core)",
    assist = "半自动辅助 (assist)",
    nav    = "飞行与导航 (nav)",
    combat = "战斗与招式 (combat)",
    task   = "任务与剧情 (task)",
  },
}

local function vis_width(s)
  local plain = s:gsub("<[^>]+>", "")
  local w, i, len = 0, 1, #plain
  while i <= len do
    local b = plain:byte(i)
    if b < 128 then w = w + 1; i = i + 1
    elseif b >= 240 then w = w + 2; i = i + 4
    elseif b >= 224 then w = w + 2; i = i + 3
    elseif b >= 192 then w = w + 2; i = i + 2
    else i = i + 1 end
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
  local lines = {
    "\n<cyan>──────────────────【XYJ Bot 指令帮助手册】──────────────────<reset>",
    "  <dim_grey>用法：#help [分类]   例：#help core | #help task   急停：#stop<reset>",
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
            and item.desc
            or ("<dim_grey>" .. item.desc .. " [规划中]<reset>")
          table.insert(lines, "    " .. tag .. " " .. pad_col(cmd_col, 22) .. desc_col)
        end
      end
    end
  end

  if not matched_any then
    table.insert(lines, "\n  <yellow>未找到分类「" .. f .. "」，可选：core / assist / nav / combat / task<reset>")
  end

  table.insert(lines, "<cyan>────────────────────────────────────────────────────────────<reset>\n")
  local out = table.concat(lines, "\n")

  cecho("\n<yellow>【执行位置与操作注意事项】<reset>\n")
  cecho("  <cyan>1. 室外可飞：<reset>#ytg / #lijing / #baihua go / #kf / #rulai / #mp 需在室外非禁飞区启动（推荐先 fly changan）。\n")
  cecho("  <cyan>2. 定点启动：<reset>#baihua 须在百花谷内执行；#walk / #patrol 须站在对应起点；#fight 须在目标房间；#rec 建议在安全区。\n")
  cecho("  <cyan>3. 禁飞避坑：<reset>室内、洞穴、大殿、水下及特殊禁飞区（如女儿国 greenyard、迎客厅）无法起飞，需先走出室外。\n")
  cecho("  <cyan>4. 指令分隔：<reset>#combo 与 #walk 统一用逗号 <green>,<reset> 分隔（勿用分号 ;，会被 Mudlet 提前拆成多条指令）。\n")
  cecho("  <cyan>5. 任务互斥：<reset>所有任务受单任务锁保护；且服务端 #mp 与 #lijing 共用 mieyao 状态键，不可同时挂起。\n")
 
  tempTimer(0, function() cecho(out) end)
end


-- 注册 #help 别名
XYJ.reg_alias(tempAlias("^#help(?:\\s+(.*))?$", function()
  Help.show(matches[2])
end))

return Help
