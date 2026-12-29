# xyj-bot（Mudlet 客户端脚本与 2D 地图）

适配 **XYJ 2026 Ultimate** 的 Mudlet Lua 自动化脚本与 2D 地图工具集，涵盖区域导航、灭妖路线、UI 面板及地图数据构建。

## 当前里程碑

- **版本标签**：`v2026.12-qujing-done`
- **地图规模**：92 个区域（已消除 `ourhome/*` 英文碎片区，区域中文名与服务端 `find.map` 对齐）

## 目录结构

- `init.lua`：脚本入口与加载逻辑
- `data/`：生成的 Lua 地图数据与索引（含 `areas_index.lua`、`pruned_rooms.txt`）
- `nav/`：导航与路线模块
  - `mieyao_routes.lua`：灭妖直飞与巡逻路线（含已补齐的 `阴曹地府` 路线）
  - `mp_routes.lua`：门派灭妖路线（主名使用 `通天河`、`玉华县`，保留旧名兼容别名）
  - `regions.lua` / `fly_homing.lua` / `walker.lua`：区域遍历、落点归位与步进器
- `tasks/`：任务联动逻辑（如 `mieyao.lua`、`menpai.lua`、`kaifeng.lua`）
- `ui/`：Geyser 界面面板（`panel.lua`）与 2D 地图渲染（`mapper.lua`）
- `tools/`：离线构建工具（如 `build_map_data.py`）
- `HELP.md`：脚本指令与使用说明

## 常用维护指令

### Mudlet 游戏内

```text
#reload              # 重载 Lua 脚本
#map build           # 重建全部区域 2D 地图与下拉列表
#map build <区域键>   # 仅重建指定区域（如 qujing_qinglong、gao）
