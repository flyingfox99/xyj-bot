-- ~/xyj-bot/ui/mapper.lua
-- XYJ2026 Mudlet 2D 图形地图（v2 模块化分区域架构）：
-- 1. 复用右侧 360px 面板 [地图] Tab + 原生 createMapper 精确挂载（恒定 setBorderLeft(0)）
-- 2. 按区域独立加载 data/areas/<key>.lua，支持 #map build [area_key] 单区重建与跨区自动重连
-- 3. 硬规则：所有标准出口 100% 走 setExit，特殊出口走 addSpecialExit + addCustomLine，零省略边
-- 4. 支持局部坐标手工微调持久化：#map save [area_key] / #map reset [area_key] -> data/map_overrides.lua
local Mapper = {
  visible         = false,
  panel_width     = 360,
  top_offset      = 66, -- 顶部 28px Tab 栏 + 38px 房名工具栏，下方 y=66..winH 零 Label 遮挡
  built           = false,
  mounted         = false,
  host            = nil,
  widgets         = {},
  event_ids       = {},
  path_to_id      = {},
  id_to_path      = {},
  managed_areas   = {}, -- area_key -> mudlet_area_id
  area_index      = {}, -- area_key -> { key, id, name, file, room_count }
  area_data_cache = {}, -- area_key -> area_table (含 rooms 与 exits，供跨区自动重连)
  default_coords  = {}, -- room_path -> { x, y, z }
  room_coords     = {}, -- room_id -> { x, y, z }
  room_area_key   = {}, -- room_id -> area_key (O(1) 跨区判定，避免循环调 getRoomUserData)
  total_rooms     = 0,
  last_rect       = { winW = 0, winH = 0, x = 0, y = 0, w = 0, h = 0 },
  default_room_id = nil,
  current_path    = nil,
  current_short   = nil,
  current_area    = nil,
  current_id      = nil,
}

local FONT_UI = '"PingFang SC", "Hiragino Sans GB", "Microsoft YaHei", sans-serif'

-- Mudlet 标准短方向 -> XYJ 完整方向词（special exit 原样透传）
local SPEEDWALK_DIR_MAP = {
  n = "north", s = "south", e = "east", w = "west",
  ne = "northeast", nw = "northwest", se = "southeast", sw = "southwest",
  u = "up", d = "down",
  ["in"] = "enter", out = "out",
}

local function normalize_step(dir)
  if type(dir) ~= "string" then return nil end
  local d = dir:gsub("^%s+", ""):gsub("%s+$", "")
  if d == "" then return nil end
  return SPEEDWALK_DIR_MAP[d:lower()] or d
end

local function html_escape(s)
  if type(s) ~= "string" then return "-" end
  return (s:gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"))
end

local function lua_quote(s)
  s = tostring(s or ""):gsub("\\", "\\\\"):gsub('"', '\\"'):gsub("\n", "\\n"):gsub("\r", "")
  return '"' .. s .. '"'
end

-- 原生 createMapper 显式绝对坐标渲染（y = 66 到底部严禁任何 Label 覆盖）
local function show_native_mapper()
  if type(createMapper) ~= "function" or type(getMainWindowSize) ~= "function" then
    return
  end
  local winW, winH = getMainWindowSize()
  local pw = (XYJ.ui and XYJ.ui.width) or Mapper.panel_width
  local x = math.max(0, math.floor(winW - pw))
  local y = Mapper.top_offset
  local w = math.floor(pw)
  local h = math.max(100, math.floor(winH - y))
  Mapper.last_rect = { winW = winW, winH = winH, x = x, y = y, w = w, h = h }
  pcall(createMapper, x, y, w, h)
end

local function hide_native_mapper()
  local winW, winH = 0, 0
  if type(getMainWindowSize) == "function" then
    winW, winH = getMainWindowSize()
  end
  Mapper.last_rect = { winW = winW, winH = winH, x = 0, y = 0, w = 0, h = 0 }
  if type(createMapper) == "function" then
    pcall(createMapper, 0, 0, 0, 0)
  end
end

local function cleanup_old()
  if type(_G._XYJ_MAPPER_EVTS) == "table" then
    for _, eid in ipairs(_G._XYJ_MAPPER_EVTS) do
      pcall(killAnonymousEventHandler, eid)
    end
    _G._XYJ_MAPPER_EVTS = nil
  end
  if type(_G._XYJ_MAPPER_WIDGETS) == "table" then
    for _, w in pairs(_G._XYJ_MAPPER_WIDGETS) do
      pcall(function() if w and w.hide then w:hide() end end)
    end
    _G._XYJ_MAPPER_WIDGETS = nil
  end
  if _G._XYJ_MAPPER_ROOT then
    pcall(function() _G._XYJ_MAPPER_ROOT:hide() end)
    _G._XYJ_MAPPER_ROOT = nil
  end
  hide_native_mapper()
  Mapper.mounted = false
  Mapper.host = nil
  Mapper.widgets = {}
  Mapper.event_ids = {}
end

local function update_header()
  local lbl = Mapper.widgets and Mapper.widgets.title
  if not lbl or not lbl.echo then return end
  local title = Mapper.current_short or "等待 GMCP 定位"
  local tag = ""
  if Mapper.current_path then
    if Mapper.current_id then
      tag = string.format("<span style='color:#38bdf8;'> [%s]</span>", html_escape(Mapper.current_area or ""))
    else
      tag = "<span style='color:#f59e0b;'> [未收录]</span>"
    end
  end
  lbl:echo(string.format(
    "<span style='font-family:%s; font-size:13px; font-weight:700; color:#f8fafc;'>&nbsp;%s</span>%s",
    FONT_UI, html_escape(title), tag
  ))
end

local function center_current_or_default()
  if type(centerview) ~= "function" then return end
  local target_id = Mapper.current_id or Mapper.default_room_id
  if target_id then
    pcall(centerview, target_id)
  end
end

-- 读取/写入手工坐标覆盖层 data/map_overrides.lua
local function overrides_path()
  return XYJ.root .. "/data/map_overrides.lua"
end

local function load_overrides()
  local fp = overrides_path()
  local f = io.open(fp, "r")
  if not f then return {} end
  f:close()
  local ok, tbl = pcall(dofile, fp)
  if ok and type(tbl) == "table" then
    return tbl
  end
  XYJ.log("WARN", "[Map] 读取坐标覆盖文件失败，已忽略: " .. tostring(tbl))
  return {}
end

local function write_overrides(tbl)
  local fp = overrides_path()
  local keys = {}
  for k, v in pairs(tbl) do
    if type(k) == "string" and type(v) == "table" then
      table.insert(keys, k)
    end
  end
  table.sort(keys)

  local lines = {
    "-- 手工坐标微调覆盖层（由 #map save 自动生成，仅保存相对默认布局的差异项）",
    "return {",
  }
  for _, k in ipairs(keys) do
    local v = tbl[k]
    table.insert(lines, string.format(
      "  [%s] = { x = %d, y = %d, z = %d },",
      lua_quote(k), math.floor(v.x or 0), math.floor(v.y or 0), math.floor(v.z or 0)
    ))
  end
  table.insert(lines, "}")

  local f, err = io.open(fp, "w")
  if not f then
    XYJ.log("ERROR", "[Map] 写入坐标覆盖文件失败: " .. tostring(err))
    return false
  end
  f:write(table.concat(lines, "\n") .. "\n")
  f:close()
  return true
end

-- 加载分区域索引 data/areas_index.lua
local function load_index()
  local idx_path = XYJ.root .. "/data/areas_index.lua"
  local ok, idx = pcall(dofile, idx_path)
  if not ok or type(idx) ~= "table" or type(idx.areas) ~= "table" then
    XYJ.log("ERROR", "[Map] 加载区域索引失败 (" .. idx_path .. "): " .. tostring(idx))
    return nil
  end
  Mapper.area_index = {}
  for _, entry in ipairs(idx.areas) do
    Mapper.area_index[entry.key] = entry
  end
  return idx
end

-- 支持用户输入 city / chechi / qujing_chechi / qujing/chechi / 长安城 模糊匹配 area_key
local function resolve_area_key(raw)
  if not raw or raw == "" then return nil end
  if not next(Mapper.area_index) then load_index() end
  local q = raw:gsub("^%s+", ""):gsub("%s+$", "")
  local q_low = q:lower():gsub("^/d/", ""):gsub("/", "_")
  if Mapper.area_index[q_low] then return q_low end
  if Mapper.area_index["qujing_" .. q_low] then return "qujing_" .. q_low end
  for key, entry in pairs(Mapper.area_index) do
    if entry.name == q or entry.id:lower() == q:lower() then
      return key
    end
  end
  return nil
end

-- 注册单条出口（硬规则：所有标准出口 100% 走 setExit；同区特殊出口走 addSpecialExit + addCustomLine）
local function bind_exit(from_id, to_id, ex)
  local same_area = (Mapper.room_area_key[from_id] == Mapper.room_area_key[to_id])
  if ex.kind == "std" then
    setExit(from_id, to_id, ex.dir)
    return "std", (not same_area)
  else
    addSpecialExit(from_id, to_id, ex.dir)
    -- 仅对同区域特殊出口绘制自定义虚线（跨区房间各自独立坐标系，不画跨坐标系飞线）
    if same_area then
      local fc = Mapper.room_coords[from_id]
      local tc = Mapper.room_coords[to_id]
      if fc and tc and type(addCustomLine) == "function" then
        local same_z_long = (fc.z == tc.z) and (math.sqrt((tc.x - fc.x) ^ 2 + (tc.y - fc.y) ^ 2) > 5.5)
        local line_color = same_z_long and { 71, 85, 105 } or { 56, 189, 248 }
        pcall(addCustomLine, from_id, { { tc.x, tc.y } }, ex.dir, "dash line", line_color, not same_z_long)
      end
    end
    return "special", (not same_area)
  end
end

-- 为指定区域集合绑定所有内部出口与双向跨区出口（纯内存哈希 O(1) 匹配，零冗余 API 调用）
local function link_exits_for_areas(rebuilt_keys)
  local rebuilt_set = {}
  for _, k in ipairs(rebuilt_keys) do rebuilt_set[k] = true end

  local std_cnt, sp_cnt, cross_cnt = 0, 0, 0

  -- 1. 重建区域的全部出边（含同区 + 指向相邻已加载区域的跨区边）
  for _, akey in ipairs(rebuilt_keys) do
    local area = Mapper.area_data_cache[akey]
    if area and type(area.rooms) == "table" then
      for _, rm in ipairs(area.rooms) do
        local from_id = Mapper.path_to_id[rm.path]
        if from_id and type(rm.exits) == "table" then
          for _, ex in ipairs(rm.exits) do
            local to_id = Mapper.path_to_id[ex.target]
            if to_id then
              local k, is_cross = bind_exit(from_id, to_id, ex)
              if k == "std" then std_cnt = std_cnt + 1 else sp_cnt = sp_cnt + 1 end
              if is_cross then cross_cnt = cross_cnt + 1 end
            end
          end
        end
      end
    end
  end

  -- 2. 其他已加载区域指向本次重建区域的跨区入边（确保单区重建后跨区双通不断链）
  for other_key, other_area in pairs(Mapper.area_data_cache) do
    if not rebuilt_set[other_key] and type(other_area.rooms) == "table" then
      for _, rm in ipairs(other_area.rooms) do
        local from_id = Mapper.path_to_id[rm.path]
        if from_id and type(rm.exits) == "table" then
          for _, ex in ipairs(rm.exits) do
            local to_id = Mapper.path_to_id[ex.target]
            if to_id and rebuilt_set[Mapper.room_area_key[to_id]] then
              bind_exit(from_id, to_id, ex)
              cross_cnt = cross_cnt + 1
            end
          end
        end
      end
    end
  end

  return std_cnt, sp_cnt, cross_cnt
end

local function recount_total_rooms()
  local cnt = 0
  for _ in pairs(Mapper.path_to_id) do cnt = cnt + 1 end
  Mapper.total_rooms = cnt
  if Mapper.path_to_id["/d/city/center"] then
    Mapper.default_room_id = Mapper.path_to_id["/d/city/center"]
  elseif not Mapper.default_room_id or not Mapper.id_to_path[Mapper.default_room_id] then
    for _, rid in pairs(Mapper.path_to_id) do
      Mapper.default_room_id = rid
      break
    end
  end
end

-- 将房名工具栏挂载到右侧面板的 map_box 顶部（下方画布交由原生 createMapper 精确渲染）
function Mapper.mount(container)
  if not container then return end
  if Mapper.mounted and Mapper.host == container then return end
  if type(Geyser) ~= "table" then
    XYJ.log("ERROR", "[Map] 当前环境缺少 Geyser，无法挂载地图工具栏")
    return
  end

  _G._XYJ_MAPPER_SEQ = (_G._XYJ_MAPPER_SEQ or 0) + 1
  local pfx = "xyj_m" .. _G._XYJ_MAPPER_SEQ .. "_"

  local header = Geyser.Label:new({
    name   = pfx .. "header",
    x      = 0,
    y      = 0,
    width  = "100%",
    height = 38,
  }, container)
  header:setStyleSheet([[
    background-color: #0f172a;
    border-left: 2px solid #334155;
    border-bottom: 1px solid #334155;
  ]])

  local title = Geyser.Label:new({
    name   = pfx .. "title",
    x      = 6,
    y      = 4,
    width  = "100%-102px",
    height = 30,
  }, header)
  title:setStyleSheet("background-color: transparent;")

  local btn_style = [[
    QLabel {
      background-color: #1e293b;
      color: #e2e8f0;
      border: 1px solid #475569;
      border-radius: 4px;
      font-size: 11px;
    }
    QLabel::hover {
      background-color: #334155;
      color: #38bdf8;
    }
  ]]

  local btn_center = Geyser.Label:new({
    name   = pfx .. "btn_center",
    x      = "-92px",
    y      = 7,
    width  = 42,
    height = 24,
  }, header)
  btn_center:setStyleSheet(btn_style)
  btn_center:echo("<center>居中</center>")
  btn_center:setClickCallback(function() Mapper.center() end)

  local btn_build = Geyser.Label:new({
    name   = pfx .. "btn_build",
    x      = "-46px",
    y      = 7,
    width  = 42,
    height = 24,
  }, header)
  btn_build:setStyleSheet(btn_style)
  btn_build:echo("<center>重建</center>")
  btn_build:setClickCallback(function() Mapper.build(true) end)

  Mapper.host = container
  Mapper.mounted = true
  Mapper.widgets = {
    header     = header,
    title      = title,
    btn_center = btn_center,
    btn_build  = btn_build,
  }
  _G._XYJ_MAPPER_WIDGETS = Mapper.widgets
  update_header()
end

-- 构建全部区域（#map build）或仅重建单个区域（#map build <area_key>）
function Mapper.build(force, target_area_arg)
  local single_key = nil
  if type(target_area_arg) == "string" and target_area_arg ~= "" then
    single_key = resolve_area_key(target_area_arg)
    if not single_key then
      XYJ.log("WARN", "[Map] 未找到区域: " .. target_area_arg .. "（可用 #map build city / chechi / tianzhu）")
      return false
    end
  end

  if Mapper.built and not force and not single_key then
    return true
  end

  local t0 = os.clock()
  local idx = load_index()
  if not idx then return false end

  -- 1. 注册自定义 Environment 配色
  if type(idx.envs) == "table" and type(setCustomEnvColor) == "function" then
    for eid, c in pairs(idx.envs) do
      pcall(setCustomEnvColor, eid, c.r, c.g, c.b, c.a or 255)
    end
  end

  local overrides = load_overrides()
  local target_entries = {}
  if single_key then
    table.insert(target_entries, Mapper.area_index[single_key])
  else
    for _, e in ipairs(idx.areas) do
      table.insert(target_entries, e)
    end
  end

  local rebuilt_keys = {}
  local built_rooms = 0
  local override_applied = 0

  -- 2. 清理目标区域旧房间并重建节点（应用 map_overrides.lua）
  for _, entry in ipairs(target_entries) do
    local fp = XYJ.root .. "/" .. entry.file
    local ok, area = pcall(dofile, fp)
    if not ok or type(area) ~= "table" or type(area.rooms) ~= "table" then
      XYJ.log("ERROR", "[Map] 加载区域文件失败 (" .. fp .. "): " .. tostring(area))
    else
      local area_table = (type(getAreaTable) == "function" and getAreaTable()) or {}
      local old_aid = area_table[area.name]
      if old_aid then
        local old_rooms = getAreaRooms(old_aid)
        if type(old_rooms) == "table" then
          for _, rid in pairs(old_rooms) do
            local old_path = Mapper.id_to_path[rid]
            if old_path then
              Mapper.path_to_id[old_path] = nil
              Mapper.default_coords[old_path] = nil
            end
            Mapper.id_to_path[rid] = nil
            Mapper.room_coords[rid] = nil
            Mapper.room_area_key[rid] = nil
            pcall(deleteRoom, rid)
          end
        end
      end

      area_table = getAreaTable() or {}
      local aid = area_table[area.name] or addAreaName(area.name)
      Mapper.managed_areas[area.key] = aid
      Mapper.area_data_cache[area.key] = area
      table.insert(rebuilt_keys, area.key)

      for _, rm in ipairs(area.rooms) do
        local rid = createRoomID()
        addRoom(rid)
        setRoomArea(rid, aid)

        Mapper.default_coords[rm.path] = { x = rm.x, y = rm.y, z = rm.z }
        local ov = overrides[rm.path]
        local rx, ry, rz = rm.x, rm.y, rm.z
        if type(ov) == "table" and type(ov.x) == "number" and type(ov.y) == "number" then
          rx, ry, rz = ov.x, ov.y, ov.z or rm.z
          override_applied = override_applied + 1
        end

        setRoomCoordinates(rid, rx, ry, rz)
        setRoomName(rid, rm.short)
        setRoomEnv(rid, rm.env or 257)
        setRoomUserData(rid, "path", rm.path)
        setRoomUserData(rid, "area", area.id)
        setRoomUserData(rid, "area_key", area.key)
        if type(rm.boundary) == "table" and #rm.boundary > 0 then
          setRoomUserData(rid, "boundary", table.concat(rm.boundary, ", "))
          pcall(setRoomChar, rid, "出")
        elseif rm.env == 259 then
          pcall(setRoomChar, rid, "★")
        end

        Mapper.path_to_id[rm.path] = rid
        Mapper.id_to_path[rid] = rm.path
        Mapper.room_coords[rid] = { x = rx, y = ry, z = rz }
        Mapper.room_area_key[rid] = area.key
        built_rooms = built_rooms + 1
      end
    end
  end

  -- 3. Pass 2：统一绑定全部区内边与跨区边，末尾仅刷新一次画布
  local std_edges, special_edges, cross_edges = link_exits_for_areas(rebuilt_keys)
  recount_total_rooms()

  if type(updateMap) == "function" then
    pcall(updateMap)
  end

  Mapper.built = true
  local elapsed_ms = math.floor((os.clock() - t0) * 1000)
  local scope_label = single_key and ("单区 [" .. Mapper.area_index[single_key].name .. "]") or ("全服 " .. #rebuilt_keys .. " 区")
  XYJ.log("OK", string.format(
    "[Map] %s 构建完成：%d 间房（标准边 %d / 特殊边 %d / 跨区边 %d / 手工覆盖 %d），耗时 %d ms",
    scope_label, built_rooms, std_edges, special_edges, cross_edges, override_applied, elapsed_ms
  ))

  if Mapper.current_path then
    Mapper.current_id = Mapper.path_to_id[Mapper.current_path]
    update_header()
  end
  center_current_or_default()
  return true
end

-- 保存玩家在画布上手动拖动修改过的局部房间坐标差异至 data/map_overrides.lua
function Mapper.save_overrides(target_area_arg)
  if not Mapper.built then
    XYJ.log("WARN", "[Map] 尚未建图，请先执行 #map build")
    return false
  end

  local keys = {}
  if type(target_area_arg) == "string" and target_area_arg ~= "" then
    local k = resolve_area_key(target_area_arg)
    if not k then
      XYJ.log("WARN", "[Map] 未找到区域: " .. target_area_arg)
      return false
    end
    table.insert(keys, k)
  else
    for k in pairs(Mapper.area_data_cache) do
      table.insert(keys, k)
    end
    table.sort(keys)
  end

  local overrides = load_overrides()
  local changed_cnt = 0
  local cleared_cnt = 0

  for _, akey in ipairs(keys) do
    local area = Mapper.area_data_cache[akey]
    if area and type(area.rooms) == "table" then
      for _, rm in ipairs(area.rooms) do
        local rid = Mapper.path_to_id[rm.path]
        local def = Mapper.default_coords[rm.path]
        if rid and def then
          local cx, cy, cz = getRoomCoordinates(rid)
          if cx and cy and cz then
            Mapper.room_coords[rid] = { x = cx, y = cy, z = cz }
            if cx ~= def.x or cy ~= def.y or cz ~= def.z then
              overrides[rm.path] = { x = cx, y = cy, z = cz }
              changed_cnt = changed_cnt + 1
            else
              if overrides[rm.path] ~= nil then
                overrides[rm.path] = nil
                cleared_cnt = cleared_cnt + 1
              end
            end
          end
        end
      end
    end
  end

  if write_overrides(overrides) then
    local scope = (target_area_arg and target_area_arg ~= "") and target_area_arg or "全部已加载区域"
    XYJ.log("OK", string.format(
      "[Map] 已保存 [%s] 局部坐标微调至 data/map_overrides.lua（记录差异 %d 房，回正清理 %d 房）",
      scope, changed_cnt, cleared_cnt
    ))
    return true
  end
  return false
end

-- 清除某区（或全区）手工覆盖并恢复默认编译坐标
function Mapper.reset_overrides(target_area_arg)
  if not Mapper.built then
    XYJ.log("WARN", "[Map] 尚未建图，请先执行 #map build")
    return false
  end

  local keys = {}
  if type(target_area_arg) == "string" and target_area_arg ~= "" then
    local k = resolve_area_key(target_area_arg)
    if not k then
      XYJ.log("WARN", "[Map] 未找到区域: " .. target_area_arg)
      return false
    end
    table.insert(keys, k)
  else
    for k in pairs(Mapper.area_data_cache) do
      table.insert(keys, k)
    end
  end

  local overrides = load_overrides()
  local restored = 0
  for _, akey in ipairs(keys) do
    local area = Mapper.area_data_cache[akey]
    if area and type(area.rooms) == "table" then
      for _, rm in ipairs(area.rooms) do
        if overrides[rm.path] ~= nil then
          overrides[rm.path] = nil
          restored = restored + 1
        end
        local rid = Mapper.path_to_id[rm.path]
        local def = Mapper.default_coords[rm.path]
        if rid and def then
          setRoomCoordinates(rid, def.x, def.y, def.z)
          Mapper.room_coords[rid] = { x = def.x, y = def.y, z = def.z }
        end
      end
    end
  end

  write_overrides(overrides)
  if type(updateMap) == "function" then pcall(updateMap) end
  local scope = (target_area_arg and target_area_arg ~= "") and target_area_arg or "全部区域"
  XYJ.log("OK", string.format("[Map] 已清除 [%s] 手工坐标覆盖（恢复 %d 房默认坐标）", scope, restored))
  return true
end

function Mapper.locate(path, short, area)
  if type(path) ~= "string" or path == "" then return end
  path = path:gsub("%.c$", "")
  Mapper.current_path = path
  if short and short ~= "" then Mapper.current_short = short end
  if area and area ~= "" then Mapper.current_area = area end

  local rid = Mapper.path_to_id[path]
  Mapper.current_id = rid
  update_header()

  if rid and type(centerview) == "function" then
    pcall(centerview, rid)
  end
end

function Mapper.center()
  if not Mapper.built then
    Mapper.build(false)
  end
  if Mapper.current_id then
    pcall(centerview, Mapper.current_id)
    XYJ.log("INFO", string.format("[Map] 已居中至当前房间：%s (%s)",
      tostring(Mapper.current_short or "-"), tostring(Mapper.current_path or "-")))
  elseif Mapper.default_room_id then
    pcall(centerview, Mapper.default_room_id)
    XYJ.log("WARN", "[Map] 当前房间未收录 (" .. tostring(Mapper.current_path or "-") .. ")，已居中至默认枢纽（长安十字街头）")
  else
    XYJ.log("INFO", "[Map] 尚未建图，请先执行 #map build")
  end
end

function Mapper.on_tab_show(container)
  pcall(setBorderLeft, 0)
  Mapper.mount(container)
  if not Mapper.built then
    Mapper.build(false)
  end
  Mapper.visible = true
  update_header()
  show_native_mapper()
  XYJ.reg_timer(tempTimer(0.05, function()
    if Mapper.visible then
      show_native_mapper()
      center_current_or_default()
    end
  end))
end

function Mapper.on_tab_hide()
  Mapper.visible = false
  hide_native_mapper()
end

function Mapper.set_visible(show)
  pcall(setBorderLeft, 0)
  if XYJ.ui and XYJ.ui.set_tab then
    if show then
      XYJ.ui.set_tab("map")
      XYJ.log("OK", "[Map] 已切换右侧面板至 [地图] 页（双击房间即可自动寻路）")
    else
      XYJ.ui.set_tab("status")
      XYJ.log("INFO", "[Map] 已切回右侧面板 [状态] 页")
    end
  else
    XYJ.log("WARN", "[Map] 右侧面板未初始化，无法切换地图页")
  end
end

function Mapper.toggle()
  local is_map_open = (XYJ.ui and XYJ.ui.visible and XYJ.ui.active_tab == "map")
  Mapper.set_visible(not is_map_open)
end

function Mapper.help()
  local hr = string.rep("=", 76)
  local lines = {
    "\n<cyan>" .. hr .. "<reset>",
    "  <yellow>【XYJ 2D 图形地图指令手册（全服 96 区 · 右侧面板双 Tab）】<reset>",
    "  <green>●<reset> <white>#map / #map on / #map off<reset>      <light_grey>切换右侧面板 [状态] / [地图] Tab（或点击顶栏 Tab）<reset>",
    "  <green>●<reset> <white>#map build<reset>                     <light_grey>全服 96 区重建（2948 房，自动加载手工微调覆盖）<reset>",
    "  <green>●<reset> <white>#map build <area_key><reset>          <light_grey>单区重建并自动重连跨区边（如 city / chechi / tianzhu）<reset>",
    "  <green>●<reset> <white>#map save [area_key]<reset>           <light_grey>保存画布手工拖拽坐标差异至 data/map_overrides.lua<reset>",
    "  <green>●<reset> <white>#map reset [area_key]<reset>          <light_grey>清除指定区域（或全服）手工坐标覆盖，恢复默认布局<reset>",
    "  <green>●<reset> <white>#map center<reset>                    <light_grey>居中定位至当前 GMCP 房间（未收录区默认居中长安）<reset>",
    "  <green>●<reset> <white>#map status<reset>                    <light_grey>诊断当前 Tab、path/roomID、画布坐标与背景隐藏状态<reset>",
    "  <yellow>【使用与防冲突说明】<reset>",
    "  <cyan>1. 开启 GMCP：<reset><light_grey>Mudlet -> Settings -> Connection -> Game protocols 勾选 Enable GMCP。<reset>",
    "  <cyan>2. 双击寻路：<reset><light_grey>空闲时双击房间自动持 Runner 锁步进；任务/战斗运行中自动拦截（先 #stop）。<reset>",
    "<cyan>" .. hr .. "<reset>\n",
  }
  local out = table.concat(lines, "\n")
  tempTimer(0, function() cecho(out) end)
end

function Mapper.status()
  local winW, winH = 0, 0
  if type(getMainWindowSize) == "function" then
    winW, winH = getMainWindowSize()
  end
  local r = Mapper.last_rect or { x = 0, y = 0, w = 0, h = 0 }
  local bg_hidden = (XYJ.ui and XYJ.ui.status_bg_hidden == true) and "是" or "否"
  local ov_cnt = 0
  for _ in pairs(load_overrides()) do ov_cnt = ov_cnt + 1 end
  XYJ.log("INFO", string.format(
    "[Map] tab=%s | 已建房=%d | 手工覆盖=%d | win=%dx%d | createMapper=(%d,%d,%d,%d) | panel背景已隐藏=%s",
    (XYJ.ui and XYJ.ui.active_tab) or "-",
    Mapper.total_rooms or 0,
    ov_cnt,
    winW, winH,
    r.x or 0, r.y or 0, r.w or 0, r.h or 0,
    bg_hidden
  ))
  XYJ.log("INFO", string.format(
    "[Map] 当前房间=%s (%s) | roomID=%s",
    tostring(Mapper.current_short or "-"),
    tostring(Mapper.current_path or "-"),
    tostring(Mapper.current_id or "未收录")
  ))
end

function Mapper.destroy()
  cleanup_old()
  pcall(setBorderLeft, 0)
  Mapper.visible = false
end

local function on_gmcp_room_info()
  if type(gmcp) ~= "table" or type(gmcp.Room) ~= "table" or type(gmcp.Room.Info) ~= "table" then
    return
  end
  local info = gmcp.Room.Info
  if type(info.path) == "string" and info.path ~= "" then
    Mapper.locate(info.path, info.short, info.area)
  end
end

local function on_window_resize()
  if Mapper.visible and XYJ.ui and XYJ.ui.visible and XYJ.ui.active_tab == "map" then
    show_native_mapper()
  end
end

cleanup_old()
pcall(setBorderLeft, 0)

if type(registerAnonymousEventHandler) == "function" then
  local eid1 = registerAnonymousEventHandler("gmcp.Room.Info", on_gmcp_room_info)
  if eid1 then table.insert(Mapper.event_ids, eid1) end
  local eid2 = registerAnonymousEventHandler("sysWindowResizeEvent", on_window_resize)
  if eid2 then table.insert(Mapper.event_ids, eid2) end
  _G._XYJ_MAPPER_EVTS = Mapper.event_ids
end

-- Mudlet 双击房间寻路回调（接入 Runner 互斥锁 + XYJ.walker 自动开门/清障）
function _G.doSpeedWalk()
  if type(speedWalkDir) ~= "table" or #speedWalkDir == 0 then
    XYJ.log("WARN", "[Map] 目标房间与当前位置不连通或已在当前房间")
    return
  end

  if XYJ.runner and XYJ.runner.is_running() then
    XYJ.log("WARN", "[Map] 当前有模块运行中，请先 #stop")
    return
  end

  local steps = {}
  for _, raw_dir in ipairs(speedWalkDir) do
    local s = normalize_step(raw_dir)
    if s then table.insert(steps, s) end
  end
  if #steps == 0 then return end

  local dest_id = (type(speedWalkPath) == "table" and speedWalkPath[#speedWalkPath]) or nil
  local dest_name = (dest_id and getRoomName(dest_id)) or "目标房间"

  XYJ.runner.acquire("mapwalk", function()
    if XYJ.walker then XYJ.walker.stop() end
  end)

  XYJ.log("INFO", string.format("[Map] 开始自动寻路 -> 【%s】（共 %d 步）", dest_name, #steps))
  XYJ.walker.walk(steps, function(ok, reason)
    if XYJ.runner and XYJ.runner.is_running("mapwalk") then
      XYJ.runner.release(ok and ("抵达 " .. dest_name) or ("寻路中止: " .. tostring(reason)))
    end
    if ok then
      XYJ.log("OK", "[Map] 已抵达目标房间：【" .. dest_name .. "】")
    else
      XYJ.log("WARN", "[Map] 寻路中断: " .. tostring(reason))
    end
  end)
end

return Mapper
