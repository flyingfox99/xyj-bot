# XYJ Bot (Mudlet 5.1.2) 使用手册

定位：**半自动辅助 + 人工随时接管**。全面适配「西游记2026 · 午憩驿站」封板 Mudlib 与经典九大门派。所有机器人指令统一以 `#` 开头，与游戏原生指令完全隔离。

## 0. Mac / Windows 跨平台部署与 Mudlet 加载指南

- **环境要求**：
  - Mudlet 中打开 `Settings -> General -> Server data encoding`，必须设为 **UTF-8**；
  - 如需使用全服 2D 图形地图实时定位，请在 Mudlet 中打开 `Settings -> Connection -> Game protocols`，勾选 **Enable GMCP** 后保存并重连。
- **路径要求**：Windows 端务必将 `xyj-bot` 放在**纯英文目录**（推荐 `D:/xyj-bot` 或 `C:/xyj-bot`），避免中文用户名/中文路径导致 Mudlet 内置 Lua 5.1 文件读取失败。
- **Mudlet 入口脚本**（打开 Mudlet `Scripts`，新建 1 条 Script，填入以下任意一种即可；`init.lua` 会自动反推自身根目录，无需手动设置 `XYJ_ROOT`）：

  **macOS 极简写法**：
  ```lua
  dofile(os.getenv("HOME") .. "/xyj-bot/init.lua")
  ```

  **Windows 极简写法**（路径用 `/` 或 `\\` 均可）：
  ```lua
  dofile("D:/xyj-bot/init.lua")
  ```

  **Mac / Windows 通用自适应写法**（双端共用同一份配置零修改）：
  ```lua
  local candidates = {
    os.getenv("XYJ_BOT_DIR"),
    os.getenv("HOME") and (os.getenv("HOME") .. "/xyj-bot"),
    os.getenv("USERPROFILE") and (os.getenv("USERPROFILE") .. "/xyj-bot"),
    "D:/xyj-bot",
    "C:/xyj-bot",
  }
  for _, dir in ipairs(candidates) do
    if dir and dir ~= "" then
      local f = dir:gsub("\\", "/"):gsub("/+$", "") .. "/init.lua"
      local fh = io.open(f, "r")
      if fh then fh:close(); dofile(f); break end
    end
  end
  ```

- **日常重载与验证**：保存脚本后屏幕输出 `[XYJ] [OK] XYJ Bot v1.0.0 加载完成` 即代表加载成功；后续拉取或修改代码，直接在游戏内输入 `#reload` 即可无感热重载。

## 1. 日常启动流程

1. 登录游戏后，在室外安全区（推荐 `fly changan`）输入 `#sync`，同步当前角色的门派、技能、激发与气血数据（**每次换门派、重激发技能或重新登录后建议执行一次**）。
2. 输入 `#stat` 查看 76 列角色档案，输入 `#moves` 查看当前装配下的可用招式；如需固定出招顺序，用 `#combo set 招式1,招式2` 自定义并自动保存。
3. 右侧 360px 面板默认开启（随时用 `#panel` / `#ui [on|off]` 显隐），顶部提供 **`[ 状态 ]` / `[ 地图 ]`** 双 Tab 切换：`[ 状态 ]` 页含一键同步、恢复、急停与 12 键日常快捷入口；`[ 地图 ]` 页内置全服 96 区 2D 图形地图与 GMCP 实时定位（也可用 `#map` 一键切换）。
4. 需要恢复状态时输入 `#rec`；任何时候想接管操作，直接输入 `#stop`。

## 2. 指令速查表

| 分类 | 指令 | 说明 |
| :--- | :--- | :--- |
| 基础 | `#help [分类]` | 显示 76 列游戏内帮助（支持 `core`/`assist`/`nav`/`combat`/`train`/`task`） |
| 基础 | `#reload` | 热重载 `xyj-bot` 目录下所有 Lua 脚本并无残影重建 HUD 面板 |
| 基础 | `#stop` | **全局急停**：立即清空发包队列、停止恢复与所有任务状态机 |
| 基础 | `#sync` | 依次发送 `score`/`skills`/`enable`/`hp` 刷新角色档案 |
| 基础 | `#stat` | 展示 76 列双栏对齐的角色状态卡片 |
| 基础 | `#moves` | 结合门派限制、技能等级与激发槽位，列出当前可用法术/绝招（经典 9 大门派全覆盖） |
| 基础 | `#task` | 查看当前独占运行的任务模块与已运行时长 |
| 基础 | `#panel / #ui [on\|off]` | 显示、隐藏或切换右侧 360px 双 Tab 面板（顶部 `[ 状态 ]` / `[ 地图 ]` 切换） |
| 恢复 | `#rec` / `#rec stop` | 自动执行疗伤、回血回神、打坐、冥思直到满状态 |
| 导航 | `#fly <地名>` / `#back` | 安全腾云飞行与回长安复位 |
| 导航 | `#map [on\|off\|build\|save\|reset\|center\|status\|help]` | 全服 96 区 2D 地图：切换 `[ 地图 ]` Tab、全服/单区重建、手工坐标保存/重置、居中与诊断（详见第 5 节） |
| 导航 | `#walk <路径\|stop>` | 按逗号 `,` 分隔步进（支持自动开门、机关交互、守卫战力校验与清障） |
| 导航 | `#patrol <区域名>` | 原地测试指定区域的纯区内 DFS 巡逻路径（已内置 38 区） |
| 战斗 | `#fight [目标\|stop]` | 能力驱动半自动战斗辅助（自动 `follow`/追击逃跑/补刀/战中回血） |
| 战斗 | `#combo [set 招1,招2\|auto]` | 查看或自定义战斗连招顺序（逗号分隔持久化保存，`auto` 切回全自动） |
| 修炼 | `#dz [目标上限\|stop]` | 自动打坐提升内力上限（自适应永动与自动回血） |
| 修炼 | `#ms [目标上限\|stop]` | 自动冥思提升法力上限（自适应永动与自动睡眠） |
| 修炼 | `#read <书ID> [目标级\|stop]` | 循环读书（自动回神、打坐、睡眠续航） |
| 修炼 | `#learn <师父> <技能:级,...>` | 循环向师父学艺（支持逗号分隔多技能队列） |
| 修炼 | `#train chunk/sleep ...` | 设置单次打坐/冥思步长或门派睡房往返路径 |
| 任务 | `#baihua [go\|loop\|stop]` | 蓬莱百花谷入谷与吃花循环（自动卸装/战中运功/满血恢复/还原装配） |
| 任务 | `#ytg [loop\|cancel\|search\|stop]` | 袁天罡灭妖（低中阶，道行武学均值 ≤ 50 万） |
| 任务 | `#lijing [loop\|cancel\|search\|stop]` | 天廷李靖灭妖（全阶通用，自动开门登台/精准界内巡逻/自动循环） |
| 任务 | `#mp [loop\|cancel\|stop\|简码]` | 经典 9 大门派灭妖（自动识别，可选 `wzg`/`fc`/`moon`/`putuo`/`ghost`/`dragon`/`wdd`/`xs`/`jjf`） |
| 任务 | `#rulai [loop\|cancel\|chan\|stop]` | 灵山如来任务（杀/擒/降/劝 + 禅房参悟闭环） |
| 任务 | `#kf [loop\|reward\|cancel\|stop]` | 开封府 8 大买物 Quest、三心宫洗牌与长安皇宫请赏 |
| 任务 | `#xue [loop\|cancel\|stop]` | 长安薛仁贵捉拿逃犯（需持刀/剑、武学 ≥ 10 万、官职 ≤ 300；自动割头交差） |
| 任务 | `#zk / #zhongkui [loop\|cancel\|stop]` | 长安钟馗捉鬼（领符巡逻，按 `■` 遮罩房描滑窗匹配并 `burn seal` 交差） |
| 任务 | `#ld / #liandan [loop\|stop]` | 神农岛炼丹（需武学 ≥ 30 万、已学潜能 ≥ 20 万与 50 两银；买药锄/采药/清百草仙/炼丹） |
| 任务 | `#farm gold [片区] [loop [分]]` | 片区刷金卖装存钱（默认5区：`changan` 秦安 / `putuo` 3怪 / `gao` 2怪 / `meishan` 集仙坡双将卖兵器 / `sea` 东海龙宫3怪需避水咒；剧情门槛区 `tianzhu` 需接绣球、`huangfeng` 需定风丹+变花脚蚊子，默认跳过支持单刷） |
| 任务 | `#farm gear <代号>` / `#farm list` | 定点刷 9 档经典穿戴装（如白羊圣衣、兽皮裙、青锋剑、蟠龙拐等）；`#farm list` 查看全部代号，`#farm stop` 停止 |
| 任务 | `#poem / #duishi [go\|stop]` | 乐府诗社/蘅芜院自动对诗（内置 319 首 0 碰撞离线题库 + 精神低于 50% 自动回神） |
| 任务 | `#bet <单注> <轮数> [止盈] [止损] [币种] [押项]` | 长安乐坊 4 房风控博彩（纯平注，默认 `silver`；`#bet go <1~4>` 直达，`#bet stop` 结算后安全停机） |

## 3. 执行位置与操作注意事项

| 指令 | 执行位置要求 | 说明 |
| :--- | :--- | :--- |
| `#ytg` / `#lijing` / `#mp` / `#rulai` / `#kf` / `#xue` / `#zk` / `#ld` / `#farm` / `#baihua go` | **任意室外可 `fly` 房间** | 启动首步自动腾云；推荐先 `fly changan` 再开循环 |
| `#baihua` / `#baihua loop` | **必须已在百花谷内部** | 启动后直接卸防并随机向四向漫步，谷外执行会乱走且遇不到花仙子 |
| `#walk` / `#patrol` | **必须站在对应起点房间** | 路径均为相对步进（如 `#patrol 荆棘岭` 须先 `fly jingjiling`） |
| `#fight [目标]` | **目标所在非安全区房间** | 直接开怪或接管当前交战对象 |
| `#rec` | **建议在安全区执行** | 疗伤/打坐/冥思期间无法闪避，避免在主动怪房间恢复 |

**避坑要点**：
- **禁飞区域**：室内、洞穴、大殿、水下及特殊禁飞区（如女儿国 `greenyard`、迎客厅 `/d/wiz/guest`）无法起飞，需先 `out` / `down` 走到室外。
- **分隔符规范**：`#combo` 与 `#walk` 在 Mudlet 输入框中**统一使用逗号 `,` 分隔**，不要使用分号 `;`（Mudlet 会提前将分号拆成多条游戏原生指令发给服务端）。
- **任务互斥**：客户端所有任务受 `core/runner.lua` 单任务互斥锁管控；服务端门派灭妖（`#mp`）与李靖灭妖（`#lijing`）共用 `mieyao` 存档键，不可同时挂起。
- **经典 9 大门派覆盖**：方寸山三星洞(`fc`)、月宫(`moon`)、南海普陀山(`putuo`)、阎罗地府(`ghost`)、东海龙宫(`dragon`)、陷空山无底洞(`wdd`)、大雪山(`xs`)、五庄观(`wzg`)、将军府(`jjf`)。

## 4. 安全与防呆机制

- **单任务互斥锁（`runner`）**：启动新任务时自动释放旧任务，防止多状态机抢占走步与发包队列。
- **守卫战力校验（`threat`）**：`walker` 遇把守 NPC 拦路时，先比对角色与守卫的武学、道行、有效技能与气血上限；稳杀才自动清障，打不过或属门派师父/高危守卫则安全中止交还人工。
- **防刷屏节流**：发包队列固定 180ms 间隔（约 5.5 条/秒）；触发服务端防刷屏警告时自动静默 6 秒后恢复。
- **防发呆保活**：空闲超过 6 分钟自动发一次 `hp`，远离服务端 15 分钟发呆踢出线。
- **判师与跨场冷却兼容**：按 `skills` + `enable` 动态判定招式可用性，并跨场保留 `cast sanqing` 等长冷却计时。

## 5. 全服 2D 图形地图与离线编译器

- **前置要求**：在 Mudlet 打开 `Settings -> Connection -> Game protocols`，勾选 **Enable GMCP** 并重连服务器。
- **右侧双 Tab 切换**：不占用左侧边界（`setBorderLeft(0)` 恒成立，主文本与命令输入栏保持左对齐），点击右侧面板顶部 `[ 状态 ]` / `[ 地图 ]` 或输入 `#map` / `#map on` / `#map off` 即可切换。
- **游戏内常用指令**（输入 `#map help` 可随时查阅）：
  - `#map build`：两阶段全服 96 区重建（2,948 房，自动打通跨区边并加载手工覆盖层）；
  - `#map build <area_key>`：单区重建并自动重连相邻区域跨区边（如 `#map build city` / `chechi` / `tianzhu`）；
  - `#map save [area_key]`：在画布上手动拖拽微调房间后执行，仅将坐标差异持久化写入 `data/map_overrides.lua`；
  - `#map reset [area_key]`：清除指定区域（或全服）手工坐标覆盖，一键恢复默认编译布局；
  - `#map center` / `#map status`：居中当前 GMCP 房间 / 查看当前 Tab、`path`、`roomID`、画布坐标与背景状态。
- **双击寻路防冲突**：空闲时在画布双击目标房间自动持 `Runner` 锁（`mapwalk`）交由 `XYJ.walker` 步进（支持自动开门与清障）；若当前已有任务或 `#fight` 运行中，自动拦截并提示先 `#stop`。
- **离线拓扑编译器（`tools/build_map_data.py`）**：
  - 全服编译：`python3 ~/xyj-bot/tools/build_map_data.py --all`（不传参默认全服）；
  - 单区/多区重编：`python3 ~/xyj-bot/tools/build_map_data.py --areas city,qujing_chechi`（不改动其他区域文件）；
  - **自动剪枝与白名单**：编译前自动基于全服静态 `exits` 迭代剪除所有「入度 = 0」的只出不进孤儿房（剪除清单写入 `data/pruned_rooms.txt` 备查）；如需保留某间具隐藏暗门/传送入口的房间，将其路径加入 `build_map_data.py` 顶部的 `KEEP_ROOMS` 白名单后重编即可。

## 6. 目录结构

- `init.lua`：入口加载器、热重载资源托管、指令别名与全局急停
- `HELP.md`：仓库离线使用手册（本文件）
- `core/`：事件总线(`events`)、状态机(`fsm`)、单任务锁(`runner`)、发包队列(`sender`)、76 列帮助(`help`)、状态(`status`)、9 门派技能(`skills`)、战力评估(`threat`)、自动恢复(`recovery`)
- `nav/`：腾云飞行(`fly`)、跨图归位(`fly_homing`)、步进与清障(`walker`)、38 区精准巡逻(`regions`)、机关与守卫档案(`obstacles`)、开封府物品库(`kf_db`)、319 首离线诗库(`poem_db`)
- `combat/`：能力驱动与自定义连招战斗引擎(`engine`)
- `tasks/`：百花谷(`baihua`)、袁天罡/李靖灭妖(`mieyao`)、经典 9 大门派灭妖(`menpai`)、如来(`rulai`)、开封府(`kaifeng`)、薛仁贵逃犯(`xue`)、钟馗捉鬼(`zhongkui`)、神农炼丹(`liandan`)、刷金卖装与定点刷装(`farm`)、乐府对诗(`poetry`)、乐坊风控博彩(`duchang`)、打坐修炼(`train`)
- `ui/`：右侧 360px 双 Tab 面板（`panel.lua` 状态监控 + `mapper.lua` 全服 96 区 2D 地图与 GMCP 定位）
- `tools/`：全服 2D 地图离线拓扑编译器（`build_map_data.py`）
- `data/`：分区域地图数据（`areas/*.lua`）、区域总索引（`areas_index.lua`）、手工坐标覆盖层（`map_overrides.lua`）与入度=0 自动剪枝清单（`pruned_rooms.txt`）
