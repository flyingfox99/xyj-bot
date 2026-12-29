#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
XYJ2026 Mudlet 2D 地图全服分区域离线拓扑编译器 (build_map_data.py)

特性：
- 全服自动发现与二级子区拆分（qujing/*, dntg/*, ourhome/*, southern/*）
- 不传参或传 --all 编译全服；传 --areas city,qujing_chechi 仅重编指定单区/多区
- 每个区域独立输出至 ~/xyj-bot/data/areas/<area_key>.lua，自动更新 areas_index.lua
- 方向保真 + 全 Z 层联动半平面插行/插列推挤（STEP = 2，严格 0 三维坐标重叠）
- 仅提取房间自身的 set("exits", ...) / set("exits/...", ...)，过滤 other_obj->set(...)
- 可配置忽略列表 EXCLUDE_ROOMS（如废弃孤儿房 /d/city/hanyang、/d/city/misc/ji_shi）
"""

import argparse
import glob
import os
import re
import sys
from collections import defaultdict, deque

DEFAULT_WORLD = "/Volumes/Game/xyj2026-ultimate/world"
DEFAULT_DATA_DIR = os.path.expanduser("~/xyj-bot/data")

SKIP_DIRS = {"npc", "obj", "doc", "DOC", "backup", "bak", "not_used", "npc_bak", "obj_bak"}
MULTI_LEVEL_DIRS = {"qujing", "dntg", "ourhome", "southern"}

# 可配置白名单：即使全服静态入度 = 0 也强制保留的房间（如真实玩法暗门/传送入口/特殊剧情房）
KEEP_ROOMS = {
    "/d/qujing/bibotan/furong",  # 碧波潭八卦阵中心芙蓉亭（由八卦房 jump 跳入，藏佛宝舍利子）
    "/d/qujing/pansi/yuanwai1",  # 黄花观院内铜丹炉 enter danlu 暗门入口（蝎公刷怪房）
    "/d/qujing/pansi/yuanwai2",  # 黄花观院内铜丹炉 enter danlu 暗门入口（蝎公刷怪房）
    "/d/qujing/biqiu/dong",      # 清华洞（由清华庄西侧杨树 yang2 绕树推树进入，国丈逃往 BOSS 房）
    "/d/qujing/wudidong/mishi",     # 无底洞暗室（由 gongshi 暗门进入，门派支线密室）
    "/d/qujing/wudidong/biyaoshi",  # 无底洞避妖室（由 dragon-room 骸骨按钮进入，门派支线密室）
    "/d/qujing/baotou/midong1",     # 虎口洞密洞1（由 houdong climb 随机进入，藏太乙竹刀）
    "/d/qujing/baotou/midong2",     # 虎口洞密洞2（由 houdong climb 随机进入，藏小金箍棒）
    "/d/qujing/baotou/midong3",     # 虎口洞密洞3（由 houdong climb 随机进入，藏小九齿钯）
    "/d/qujing/baotou/midong4",     # 虎口洞密洞4（由 houdong climb 随机进入，藏小降妖杖）
    "/d/qujing/baotou/midong5",     # 虎口洞密洞5（由 houdong climb 随机进入）
    "/d/qujing/qinglong/jian1",     # 青龙山山涧暗房1（由 shanjian jump 跳入，刷牛角大王）
    "/d/qujing/qinglong/jian2",     # 青龙山山涧暗房2（由 shanjian jump 跳入，刷牛角大王）
    "/d/qujing/maoying/tuxue1",     # 毛颖山三连穴1（由 shanpo10 enter 钻入，假公主逃跑 BOSS 房）
    "/d/qujing/maoying/tuxue2",     # 毛颖山三连穴2（由 shanpo10 enter 钻入，假公主逃跑 BOSS 房）
    "/d/qujing/maoying/tuxue3",     # 毛颖山三连穴3（由 shanpo10 enter 钻入，假公主逃跑 BOSS 房）
    "/d/gao/shandong",              # 高老庄山洞（由 shidong za door 开启东门进入，猪八戒最终 BOSS 房）
    "/d/gao/bed_yashi",             # 高老庄雅室床铺（由 yashi gobed 进入）
}

# 可配置忽略列表：强制排除的废弃冗余房（不改动服务端源文件；静态入度=0 的节点也会自动剪除）
EXCLUDE_ROOMS = {
    "/d/city/hanyang",      # 汉阳城：全服 0 入口，questd.c 明确跳过
    "/d/city/misc/ji_shi",  # 长安黑市：全服 0 引用、无任何隐藏入口
}

EXCLUDE_AREAS = {
    "qujing/wuji2",         # 乌鸡国历史废弃副本目录
}

NON_ROOM_INHERIT_RE = re.compile(
    r'\binherit\s+(?:NPC|ITEM|WEAPON|ARMOR|CLOTH|EQUIP|MONEY|FOOD|LIQUID|COMBINED_ITEM|F_CLEAN_UP|DAEMON)\b'
)
ROOM_INHERIT_RE = re.compile(
    r'\binherit\s+(?:ROOM|HOCKSHOP|BANK|"/std/room|"/d/[^"]+")'
)

STD_11 = {
    "north", "south", "east", "west",
    "northeast", "northwest", "southeast", "southwest",
    "up", "down", "out",
}

ORTHO_DIRS = {"north", "south", "east", "west"}
STEP = 2

DIR_DELTA = {
    "north": (0, STEP, 0),
    "south": (0, -STEP, 0),
    "east": (STEP, 0, 0),
    "west": (-STEP, 0, 0),
    "northeast": (STEP, STEP, 0),
    "northwest": (-STEP, STEP, 0),
    "southeast": (STEP, -STEP, 0),
    "southwest": (-STEP, -STEP, 0),
    "up": (0, 0, 1),
    "down": (0, 0, -1),
    # XYJ 8 斜坡：同层平面展开
    "northup": (0, STEP, 0),
    "northdown": (0, STEP, 0),
    "southup": (0, -STEP, 0),
    "southdown": (0, -STEP, 0),
    "eastup": (STEP, 0, 0),
    "eastdown": (STEP, 0, 0),
    "westup": (-STEP, 0, 0),
    "westdown": (-STEP, 0, 0),
    # C 类常见动词
    "left": (-STEP, 0, 0),
    "right": (STEP, 0, 0),
    "frontyard": (0, -STEP, 0),
    "backyard": (0, STEP, 0),
    "cave": (0, STEP, 0),
}

AREA_NAMES = {
    # 核心城池与大唐干道
    "city": "长安城",
    "huanggong": "大唐皇宫",
    "changan": "长安南郊",
    "eastway": "长安城东",
    "westway": "长安城西",
    "kaifeng": "开封城",
    "jz": "江州城",
    "gao": "高老庄",
    "meishan": "梅山",
    "wuguan": "武馆",
    # 门派与三界仙山
    "lingtai": "方寸山",
    "moon": "月宫",
    "nanhai": "普陀山",
    "sea": "龙宫",
    "death": "阴曹地府",
    "jjf": "将军府",
    "xueshan": "大雪山",
    "pansi": "盘丝洞",
    "shushan": "蜀山剑派",
    "kunlun": "昆仑山",
    "penglai": "蓬莱仙岛",
    "sanxian": "三仙岛",
    "sky": "天宫",
    "33tian": "三十三天",
    "pantao": "蟠桃园",
    "erlang": "二郎神庙",
    "emei": "峨眉山",
    "wutai": "五台山",
    "cloud": "云海",
    "liandan": "神农炼丹岛",
    # 大闹天宫子区
    "dntg/hgs": "花果山",
    "dntg/donghai": "东海龙宫(闹海)",
    "dntg/hell": "地府(闹冥)",
    "dntg/sky": "南天门天宫",
    "dntg/bmw": "御马监",
    "dntg/pantao": "蟠桃园(天宫)",
    "dntg/yaochi": "瑶池",
    "dntg/laojun": "兜率宫",
    "dntg/laojunlu": "八卦炉",
    "dntg/lijing": "托塔天王府",
    "dntg/yunlou": "云楼宫",
    # 南瞻部洲子区
    "southern/emei": "南洲峨眉",
    "southern/jinghe": "泾河",
    "southern/shaolin": "少林寺",
    "southern/wutai": "南洲五台山",
    # 红楼与家园
    "ourhome/honglou": "红楼一梦",
    "ourhome": "荒郊野外",
    # 西天取经全线子区
    "qujing/baigudong": "白骨洞",
    "qujing/baihuling": "白虎岭",
    "qujing/baotou": "豹头山",
    "qujing/baoxiang": "宝象国",
    "qujing/bibotan": "碧波潭",
    "qujing/biqiu": "比丘国",
    "qujing/chechi": "车迟国",
    "qujing/dudi": "毒敌山",
    "qujing/fengxian": "凤仙郡",
    "qujing/firemount": "火焰山",
    "qujing/guanyin": "观音禅院",
    "qujing/heifeng": "黑风山",
    "qujing/heishui": "黑水河",
    "qujing/huangfeng": "黄风岭",
    "qujing/jilei": "积雷山",
    "qujing/jindou": "金兜山",
    "qujing/jingjiling": "荆棘岭",
    "qujing/jinping": "金平府",
    "qujing/jisaiguo": "祭赛国",
    "qujing/kusong": "枯松涧",
    "qujing/lingshan": "灵山",
    "qujing/liusha": "流沙河",
    "qujing/maoying": "毛颖山",
    "qujing/nuerguo": "女儿国",
    "qujing/pansi": "盘丝岭",
    "qujing/pingding": "平顶山",
    "qujing/qilin": "麒麟山",
    "qujing/qinfa": "钦法国",
    "qujing/qinglong": "青龙山",
    "qujing/qujingren": "取经人试炼",
    "qujing/sanda": "三打白骨精",
    "qujing/shuangcha": "双叉岭",
    "qujing/tianzhu": "天竺国",
    "qujing/tongtian": "通天河",
    "qujing/village": "西行村庄",
    "qujing/wudidong": "无底洞",
    "qujing/wuji": "乌鸡国",
    "qujing/wuzhuang": "五庄观",
    "qujing/xiaoxitian": "小西天",
    "qujing/xihai": "西海龙宫",
    "qujing/yingjian": "鹰愁涧",
    "qujing/yinwu": "隐雾山",
    "qujing/yuhua": "玉华县",
    "qujing/yunzhan": "云栈洞",
    "qujing/zhujie": "竹节山",
    "qujing/zhuzi": "朱紫国",
    # 副本、活动与特殊区域
    "12gong": "黄金十二宫",
    "shendian": "神殿",
    "xiuluo": "修罗界",
    "zhuxian": "诛仙阵",
    "guzhanchang": "古战场",
    "zhanchang": "战场",
    "migong": "迷宫",
    "zhaoze": "火沼死域",
    "shulin": "树林",
    "wiz": "巫师圣殿",
    "g_quest": "任务秘境",
    "job": "历练场",
    "newjob": "新历练场",
    "quest": "奇遇秘境",
}

AREA_SEEDS = {
    "city": "/d/city/center",
    "huanggong": "/d/huanggong/dadian",
    "qujing/chechi": "/d/qujing/chechi/shizi",
    "qujing/tianzhu": "/d/qujing/tianzhu/shizi",
    "qujing/baoxiang": "/d/qujing/baoxiang/gongmen",
    "qujing/wuji": "/d/qujing/wuji/square",
    "qujing/wuzhuang": "/d/qujing/wuzhuang/guangchang",
    "qujing/jisaiguo": "/d/qujing/jisaiguo/cross1",
    "qujing/zhuzi": "/d/qujing/zhuzi/gulou",
    "kaifeng": "/d/kaifeng/tieta",
}

ENV_COLORS = {
    257: {"name": "街道/城墙", "r": 96,  "g": 110, "b": 128, "a": 255},
    258: {"name": "城门/店铺", "r": 20,  "g": 184, "b": 166, "a": 255},
    259: {"name": "地标/宫殿", "r": 250, "g": 204, "b": 21,  "a": 255},
    260: {"name": "跨区边界",  "r": 249, "g": 115, "b": 22,  "a": 255},
}

LANDMARK_KW = (
    "十字街头", "中心", "大殿", "皇宫", "宫门", "金銮", "正殿", "三清观",
    "国师", "祭坛", "斗法", "祈雨", "王宫", "宝殿", "灵台", "广场", "钟楼",
    "鼓楼", "大雁塔", "拍卖", "驿站", "天竺皇宫", "御花园", "昭泽殿", "雷音",
    "南天门", "灵霄", "水晶宫", "阎罗殿",
)

SHOP_GATE_KW = (
    "城门", "东门", "西门", "南门", "北门", "客栈", "钱庄", "当铺", "药铺",
    "酒楼", "茶馆", "铁匠", "兵器", "布庄", "绸缎", "书院", "武馆", "驿",
    "店铺", "杂货", "粮店", "首饰", "花店", "乐坊", "赌场", "庙", "寺",
    "观", "桥", "渡口", "驿馆", "瓦砾", "山门", "洞口",
)


def strip_comments(text: str) -> str:
    out = []
    i, n = 0, len(text)
    in_str = False
    while i < n:
        c = text[i]
        if in_str:
            out.append(c)
            if c == "\\" and i + 1 < n:
                out.append(text[i + 1])
                i += 2
                continue
            if c == '"':
                in_str = False
            i += 1
        else:
            if c == '"':
                in_str = True
                out.append(c)
                i += 1
            elif c == "/" and i + 1 < n and text[i + 1] == "/":
                while i < n and text[i] != "\n":
                    i += 1
            elif c == "/" and i + 1 < n and text[i + 1] == "*":
                i += 2
                while i + 1 < n and not (text[i] == "*" and text[i + 1] == "/"):
                    i += 1
                i += 2
            else:
                out.append(c)
                i += 1
    return "".join(out)


def area_key_of(path: str) -> str:
    parts = [p for p in path.strip("/").split("/") if p]
    if len(parts) >= 2 and parts[0] == "d":
        if parts[1] in MULTI_LEVEL_DIRS and len(parts) >= 4:
            return f"{parts[1]}/{parts[2]}"
        return parts[1]
    return parts[0] if parts else "unknown"


def file_key_of(area_id: str) -> str:
    return area_id.strip("/").replace("/", "_")


def normalize_area_arg(arg: str) -> str:
    s = arg.strip().strip("/")
    if s.startswith("d/"):
        return "/" + s
    for prefix in MULTI_LEVEL_DIRS:
        if s.startswith(prefix + "_"):
            s = prefix + "/" + s[len(prefix) + 1:]
            break
    return "/d/" + s


def discover_all_areas(world: str) -> list:
    d_root = os.path.join(world, "d")
    areas = []
    for name in sorted(os.listdir(d_root)):
        p = os.path.join(d_root, name)
        if not os.path.isdir(p) or name in SKIP_DIRS or name == "misc":
            continue
        if name in MULTI_LEVEL_DIRS:
            # 先看父目录下是否有直属 .c 文件（如 ourhome/ 自身）
            has_direct_c = any(fn.endswith(".c") for fn in os.listdir(p) if os.path.isfile(os.path.join(p, fn)))
            if has_direct_c and name not in EXCLUDE_AREAS:
                areas.append("/d/" + name)
            for sub in sorted(os.listdir(p)):
                sp = os.path.join(p, sub)
                if not os.path.isdir(sp) or sub in SKIP_DIRS or sub == "misc":
                    continue
                aid = f"{name}/{sub}"
                if aid not in EXCLUDE_AREAS:
                    areas.append("/d/" + aid)
        else:
            if name not in EXCLUDE_AREAS:
                areas.append("/d/" + name)
    return areas


def normalize_target(raw_expr: str, cur_dir: str):
    expr = raw_expr.strip()
    m = re.match(r'^__DIR__\s*(?:\+\s*)?"([^"]+)"$', expr)
    if m:
        rel = m.group(1)
        joined = os.path.normpath(os.path.join(cur_dir, rel))
        if joined.endswith(".c"):
            joined = joined[:-2]
        return joined, True
    m = re.match(r'^"([^"]+)"$', expr)
    if m:
        p = m.group(1).strip()
        if p.startswith("d/"):
            p = "/" + p
        if not p.startswith("/"):
            p = os.path.normpath(os.path.join(cur_dir, p))
        else:
            p = os.path.normpath(p)
        if p.endswith(".c"):
            p = p[:-2]
        return p, True
    return expr, False


def parse_short(code: str, fallback: str) -> str:
    m = re.search(r'set\s*\(\s*"short"\s*,\s*([^;]+)\)\s*;', code)
    if not m:
        return fallback
    expr = m.group(1)
    lits = re.findall(r'"((?:[^"\\]|\\.)*)"', expr)
    if not lits:
        return fallback
    s = "".join(lits)
    s = re.sub(r'\x1b\[[0-9;]*[A-Za-z]', '', s)
    s = re.sub(r'\$[A-Z]{2,4}\$', '', s)
    s = s.replace("\\n", "").replace("\\t", "").strip()
    return s or fallback


def parse_exits(code: str, cur_dir: str):
    exits = {}
    # 仅匹配当前房间自身的 set("exits", ([ ... ]))，过滤 other_obj->set(...)
    for m in re.finditer(r'(?<!->)\bset\s*\(\s*"exits"\s*,\s*\(\[', code):
        start = m.end()
        depth = 1
        i, n = start, len(code)
        in_str = False
        while i < n and depth > 0:
            c = code[i]
            if in_str:
                if c == "\\":
                    i += 2
                    continue
                if c == '"':
                    in_str = False
            else:
                if c == '"':
                    in_str = True
                elif code[i:i + 2] == "([":
                    depth += 1
                    i += 1
                elif code[i:i + 2] == "])":
                    depth -= 1
                    if depth == 0:
                        break
                    i += 1
            i += 1
        block = code[start:i]
        for em in re.finditer(r'"([^"]+)"\s*:\s*([^,\n]+)', block):
            k = em.group(1).strip()
            v = em.group(2).strip().rstrip(",")
            target, resolved = normalize_target(v, cur_dir)
            if resolved:
                exits[k] = target

    for m in re.finditer(r'(?<!->)\bset\s*\(\s*"exits/([^"]+)"\s*,\s*([^)]+)\)', code):
        k = m.group(1).strip()
        v = m.group(2).strip()
        target, resolved = normalize_target(v, cur_dir)
        if resolved and k not in exits:
            exits[k] = target

    return exits


def scan_area_rooms(world: str, area_rel: str, excluded_hits: list = None):
    area_rel = "/" + area_rel.strip("/")
    abs_dir = os.path.join(world, area_rel.lstrip("/"))
    if not os.path.isdir(abs_dir):
        return {}

    area_top = area_rel.strip("/").split("/")
    # 若扫描多子区父目录本身（如 /d/ourhome），不递归进入其独立子区目录
    is_multi_parent = (len(area_top) == 2 and area_top[0] == "d" and area_top[1] in MULTI_LEVEL_DIRS)

    rooms = {}
    for root, dirs, files in os.walk(abs_dir):
        if is_multi_parent and root == abs_dir:
            dirs[:] = [d for d in sorted(dirs) if d == "misc"]
        else:
            dirs[:] = sorted(d for d in dirs if d not in SKIP_DIRS)
        for fn in sorted(files):
            if not fn.endswith(".c"):
                continue
            fpath = os.path.join(root, fn)
            rel = "/" + os.path.relpath(fpath, world).replace(os.sep, "/")
            room_id = rel[:-2]
            if room_id in EXCLUDE_ROOMS:
                if excluded_hits is not None:
                    excluded_hits.append(room_id)
                continue
            cur_dir = os.path.dirname(rel)
            try:
                raw = open(fpath, "r", encoding="utf-8", errors="replace").read()
            except OSError:
                continue
            if '"exits"' not in raw and '"exits/' not in raw:
                continue
            code = strip_comments(raw)
            if NON_ROOM_INHERIT_RE.search(code) and not ROOM_INHERIT_RE.search(code):
                continue
            exits = parse_exits(code, cur_dir)
            if not exits:
                continue
            short = parse_short(code, os.path.basename(room_id))
            valid_exits = {}
            for d, tgt in exits.items():
                if tgt in EXCLUDE_ROOMS:
                    continue
                if os.path.isfile(os.path.join(world, tgt.lstrip("/") + ".c")):
                    valid_exits[d] = tgt
            if not valid_exits:
                continue
            rooms[room_id] = {
                "path": room_id,
                "short": short,
                "area": area_key_of(room_id),
                "exits": valid_exits,
            }
    return rooms


def classify_env(room: dict, has_external: bool) -> int:
    if has_external:
        return 260
    short = room["short"]
    for kw in LANDMARK_KW:
        if kw in short:
            return 259
    for kw in SHOP_GATE_KW:
        if kw in short:
            return 258
    return 257


def shift_half_plane(coords: dict, occupied: set, axis: str, threshold: int, delta: int):
    moved = []
    for r, (x, y, rz) in coords.items():
        if axis == "x":
            if (delta > 0 and x >= threshold) or (delta < 0 and x <= threshold):
                moved.append((r, (x, y, rz), (x + delta, y, rz)))
        else:
            if (delta > 0 and y >= threshold) or (delta < 0 and y <= threshold):
                moved.append((r, (x, y, rz), (x, y + delta, rz)))
    for _, old_c, _ in moved:
        occupied.discard(old_c)
    for r, _, new_c in moved:
        coords[r] = new_c
        occupied.add(new_c)


def place_with_push(coords: dict, occupied: set, tgt: str, parent_coord: tuple, dx: int, dy: int, dz: int):
    cx, cy, cz = parent_coord
    tx, ty, tz = cx + dx, cy + dy, cz + dz

    if (tx, ty, tz) in occupied:
        if dz == 0:
            if dx > 0 and dy == 0:
                shift_half_plane(coords, occupied, "x", tx, STEP)
            elif dx < 0 and dy == 0:
                shift_half_plane(coords, occupied, "x", tx, -STEP)
            elif dy > 0 and dx == 0:
                shift_half_plane(coords, occupied, "y", ty, STEP)
            elif dy < 0 and dx == 0:
                shift_half_plane(coords, occupied, "y", ty, -STEP)
            elif dx != 0 and dy != 0:
                shift_half_plane(coords, occupied, "x", tx, STEP if dx > 0 else -STEP)
        else:
            shift_half_plane(coords, occupied, "x", tx, STEP)

    coords[tgt] = (tx, ty, tz)
    occupied.add((tx, ty, tz))


def pick_enter_coord(coords: dict, occupied: set, tgt: str, x: int, y: int, z: int):
    for dx, dy in ((STEP, 0), (0, STEP), (-STEP, 0), (0, -STEP)):
        if (x + dx, y + dy, z) not in occupied:
            coords[tgt] = (x + dx, y + dy, z)
            occupied.add((x + dx, y + dy, z))
            return
    place_with_push(coords, occupied, tgt, (x, y, z), STEP, 0, 0)


def compact_ortho_leaves(coords: dict, occupied: set, adj: dict):
    xy_counts = defaultdict(int)
    for x, y, _ in coords.values():
        xy_counts[(x, y)] += 1

    for _ in range(4):
        changed = False
        for r, nbs in adj.items():
            if len(nbs) != 1:
                continue
            rx, ry, rz = coords[r]
            if xy_counts[(rx, ry)] > 1:
                continue
            nb = next(iter(nbs))
            nx, ny, nz = coords[nb]
            if rz != nz:
                continue
            if rx == nx and abs(ry - ny) > STEP:
                step_y = STEP if ry > ny else -STEP
                best_y = ry
                y_try = ny + step_y
                while y_try != ry:
                    if (rx, y_try, rz) not in occupied and xy_counts[(rx, y_try)] == 0:
                        best_y = y_try
                        break
                    y_try += step_y
                if best_y != ry:
                    occupied.discard((rx, ry, rz))
                    xy_counts[(rx, ry)] -= 1
                    coords[r] = (rx, best_y, rz)
                    occupied.add((rx, best_y, rz))
                    xy_counts[(rx, best_y)] += 1
                    changed = True
            elif ry == ny and abs(rx - nx) > STEP:
                step_x = STEP if rx > nx else -STEP
                best_x = rx
                x_try = nx + step_x
                while x_try != rx:
                    if (x_try, ry, rz) not in occupied and xy_counts[(x_try, ry)] == 0:
                        best_x = x_try
                        break
                    x_try += step_x
                if best_x != rx:
                    occupied.discard((rx, ry, rz))
                    xy_counts[(rx, ry)] -= 1
                    coords[r] = (best_x, ry, rz)
                    occupied.add((best_x, ry, rz))
                    xy_counts[(best_x, ry)] += 1
                    changed = True
        if not changed:
            break


def layout_area(area_id: str, area_rooms: dict):
    coords = {}
    occupied = set()

    in_area = set(area_rooms.keys())
    adj = defaultdict(set)
    in_edges = defaultdict(list)
    for r, info in area_rooms.items():
        for d, tgt in info["exits"].items():
            if tgt in in_area and tgt != r:
                adj[r].add(tgt)
                adj[tgt].add(r)
                in_edges[tgt].append((d, r))

    remaining = set(in_area)
    comp_offset_x = 0

    while remaining:
        preferred = AREA_SEEDS.get(area_id)
        if preferred and preferred in remaining:
            seed = preferred
        else:
            seed = max(remaining, key=lambda r: (len(adj[r]), len(area_rooms[r]["exits"]), r))

        start_coord = (comp_offset_x, 0, 0)
        while start_coord in occupied:
            start_coord = (start_coord[0] + STEP, start_coord[1], start_coord[2])

        coords[seed] = start_coord
        occupied.add(start_coord)
        remaining.discard(seed)

        ortho_q = deque([seed])
        other_q = deque([seed])
        ortho_seen = {seed}

        while ortho_q or other_q:
            while ortho_q:
                cur = ortho_q.popleft()
                ortho_exits = [
                    (d, tgt) for d, tgt in sorted(area_rooms[cur]["exits"].items())
                    if d in ORTHO_DIRS and tgt in remaining
                ]
                ortho_exits.sort(key=lambda item: (-len(adj[item[1]]), item[0]))
                for d, tgt in ortho_exits:
                    if tgt not in remaining:
                        continue
                    dx, dy, dz = DIR_DELTA[d]
                    place_with_push(coords, occupied, tgt, coords[cur], dx, dy, dz)
                    remaining.discard(tgt)
                    if tgt not in ortho_seen:
                        ortho_seen.add(tgt)
                        ortho_q.append(tgt)
                    other_q.append(tgt)

            if not other_q:
                break
            cur = other_q.popleft()
            for d, tgt in sorted(area_rooms[cur]["exits"].items()):
                if tgt not in remaining:
                    continue
                cx, cy, cz = coords[cur]
                if d == "enter":
                    pick_enter_coord(coords, occupied, tgt, cx, cy, cz)
                elif d == "out":
                    if cz < 0:
                        place_with_push(coords, occupied, tgt, (cx, cy, cz), 0, 0, 1)
                    else:
                        place_with_push(coords, occupied, tgt, (cx, cy, cz), 0, -STEP, 0)
                else:
                    dx, dy, dz = DIR_DELTA.get(d, (STEP, 0, 0))
                    place_with_push(coords, occupied, tgt, (cx, cy, cz), dx, dy, dz)
                remaining.discard(tgt)
                if tgt not in ortho_seen:
                    ortho_seen.add(tgt)
                    ortho_q.append(tgt)
                other_q.append(tgt)

            for od, src in in_edges[cur]:
                if src not in remaining:
                    continue
                dx, dy, dz = DIR_DELTA.get(od, (STEP, 0, 0))
                place_with_push(coords, occupied, src, coords[cur], -dx, -dy, -dz)
                remaining.discard(src)
                if src not in ortho_seen:
                    ortho_seen.add(src)
                    ortho_q.append(src)
                other_q.append(src)

        max_x = max(c[0] for c in occupied)
        comp_offset_x = ((max_x // STEP) + 3) * STEP

    compact_ortho_leaves(coords, occupied, adj)
    return coords


def lua_str(s: str) -> str:
    s = s.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n").replace("\r", "")
    return f'"{s}"'


def emit_area_lua(out_path: str, area: dict):
    os.makedirs(os.path.dirname(os.path.abspath(out_path)), exist_ok=True)
    lines = [
        "-- Auto-generated by build_map_data.py — DO NOT EDIT MANUALLY",
        "return {",
        f'  key = {lua_str(area["key"])},',
        f'  id = {lua_str(area["id"])},',
        f'  name = {lua_str(area["name"])},',
        f'  room_count = {len(area["rooms"])},',
        "  rooms = {",
    ]
    for rm in area["rooms"]:
        ex_parts = [
            f'{{ dir = {lua_str(ex["dir"])}, target = {lua_str(ex["target"])}, kind = {lua_str(ex["kind"])} }}'
            for ex in rm["exits"]
        ]
        bnd_parts = [lua_str(b) for b in rm["boundary"]]
        lines.append(
            f'    {{ path = {lua_str(rm["path"])}, short = {lua_str(rm["short"])}, '
            f'x = {rm["x"]}, y = {rm["y"]}, z = {rm["z"]}, env = {rm["env"]}, '
            f'boundary = {{ {", ".join(bnd_parts)} }}, exits = {{ {", ".join(ex_parts)} }} }},'
        )
    lines.append("  },")
    lines.append("}")
    with open(out_path, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(lines) + "\n")


def rebuild_areas_index(data_dir: str):
    areas_dir = os.path.join(data_dir, "areas")
    index_path = os.path.join(data_dir, "areas_index.lua")
    entries = []
    for fp in sorted(glob.glob(os.path.join(areas_dir, "*.lua"))):
        txt = open(fp, "r", encoding="utf-8").read()
        km = re.search(r'^\s*key\s*=\s*"([^"]+)"', txt, re.M)
        im = re.search(r'^\s*id\s*=\s*"([^"]+)"', txt, re.M)
        nm = re.search(r'^\s*name\s*=\s*"([^"]+)"', txt, re.M)
        cm = re.search(r'^\s*room_count\s*=\s*(\d+)', txt, re.M)
        if km and im and nm:
            entries.append({
                "key": km.group(1),
                "id": im.group(1),
                "name": nm.group(1),
                "file": "data/areas/" + os.path.basename(fp),
                "room_count": int(cm.group(1)) if cm else 0,
            })

    lines = [
        "-- Auto-generated by build_map_data.py — DO NOT EDIT MANUALLY",
        "return {",
        '  version = "2.1-world",',
        "  envs = {",
    ]
    for eid, info in sorted(ENV_COLORS.items()):
        lines.append(
            f'    [{eid}] = {{ name = {lua_str(info["name"])}, r = {info["r"]}, g = {info["g"]}, b = {info["b"]}, a = {info["a"]} }},'
        )
    lines.append("  },")
    lines.append("  areas = {")
    for e in entries:
        lines.append(
            f'    {{ key = {lua_str(e["key"])}, id = {lua_str(e["id"])}, name = {lua_str(e["name"])}, '
            f'file = {lua_str(e["file"])}, room_count = {e["room_count"]} }},'
        )
    lines.append("  },")
    lines.append("}")
    with open(index_path, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(lines) + "\n")
    return index_path, entries


def prune_zero_indegree(all_rooms: dict, keep_rooms: set, external_incoming: set = None):
    """基于全服静态 exits 迭代剪除所有入度 = 0 且不在 KEEP_ROOMS 白名单中的孤儿/只出不进节点。"""
    active = dict(all_rooms)
    ext_in = external_incoming or set()
    pruned = []
    round_no = 0

    while True:
        round_no += 1
        indeg = {r: (1 if r in ext_in else 0) for r in active}
        for r, info in active.items():
            for d, tgt in info["exits"].items():
                if tgt in indeg and tgt != r:
                    indeg[tgt] += 1
        zeros = sorted(r for r, deg in indeg.items() if deg == 0 and r not in keep_rooms)
        if not zeros:
            break
        for r in zeros:
            info = active.pop(r)
            pruned.append((round_no, r, info["area"], info["short"], dict(info["exits"])))

    # 清理剩余房间中指向已剪除节点的出口（理论上入度=0 节点无入边，但防自引用或白名单边界残留）
    for r, info in active.items():
        info["exits"] = {d: tgt for d, tgt in info["exits"].items() if tgt in active or tgt not in all_rooms}

    return active, pruned


def write_pruned_report(data_dir: str, pruned: list, excluded_hits: list):
    out_path = os.path.join(data_dir, "pruned_rooms.txt")
    lines = [
        "# XYJ2026 2D 地图全服静态入度=0 自动剪枝清单",
        f"# 自动剪除: {len(pruned)} 间 | 显式 EXCLUDE_ROOMS: {len(excluded_hits)} 间",
        "# 如需保留某间具有隐藏暗门/传送入口的房间，将其路径加入 build_map_data.py 的 KEEP_ROOMS 白名单后重编即可。",
        "",
    ]
    if excluded_hits:
        lines.append("=== 显式 EXCLUDE_ROOMS 排除 ===")
        for rp in sorted(set(excluded_hits)):
            lines.append(f"  [EXCLUDE] {rp}")
        lines.append("")
    lines.append("=== 全服静态入度=0 迭代自动剪除 ===")
    for rnd, rp, ar, sh, exs in sorted(pruned, key=lambda x: (x[2], x[0], x[1])):
        ex_s = ", ".join(f"{d}->{t}" for d, t in sorted(exs.items()))
        lines.append(f"  [R{rnd:02d}] [{ar}] {rp} ({sh}) | exits: {ex_s}")
    with open(out_path, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(lines) + "\n")
    return out_path


def collect_external_incoming(data_dir: str, target_area_keys: set) -> set:
    """单区重编时，从其他已编译的 data/areas/*.lua 中收集指向当前目标区的跨区入边目标，防止误剪跨区入口房（如 /d/city/jitan）。"""
    incoming = set()
    areas_dir = os.path.join(data_dir, "areas")
    for fp in glob.glob(os.path.join(areas_dir, "*.lua")):
        fkey = os.path.splitext(os.path.basename(fp))[0]
        if fkey in target_area_keys:
            continue
        try:
            txt = open(fp, "r", encoding="utf-8").read()
        except OSError:
            continue
        for m in re.finditer(r'target = "([^"]+)"', txt):
            incoming.add(m.group(1))
    return incoming


def main():
    ap = argparse.ArgumentParser(description="XYJ2026 Mudlet 2D 地图全服分区域离线拓扑编译器")
    ap.add_argument("--world", default=DEFAULT_WORLD, help="mudlib world 根目录")
    ap.add_argument("--areas", nargs="*", default=None, help="指定重编区域（支持逗号或空格分隔，如 city,qujing_chechi）；留空编译全服")
    ap.add_argument("--all", action="store_true", help="显式编译全服全部区域")
    ap.add_argument("--data-dir", default=DEFAULT_DATA_DIR, help="输出 data 目录（默认 ~/xyj-bot/data）")
    args = ap.parse_args()

    areas_dir = os.path.join(args.data_dir, "areas")
    os.makedirs(areas_dir, exist_ok=True)

    full_mode = bool(args.all or not args.areas)
    if full_mode:
        target_areas = discover_all_areas(args.world)
    else:
        raw_list = []
        for tok in args.areas:
            raw_list.extend(t.strip() for t in tok.split(",") if t.strip())
        target_areas = [normalize_area_arg(t) for t in raw_list]

    # 第一步：全量扫描待编译区域房间
    all_scanned = {}
    excluded_hits = []
    empty_dirs = []
    for area_rel in target_areas:
        scanned = scan_area_rooms(args.world, area_rel, excluded_hits)
        if not scanned:
            empty_dirs.append(area_rel)
            continue
        all_scanned.update(scanned)

    # 第二步：全服静态入度=0 迭代自动剪枝
    ext_in = set()
    if not full_mode:
        target_fkeys = {file_key_of(area_key_of(r)) for r in all_scanned}
        ext_in = collect_external_incoming(args.data_dir, target_fkeys)

    active_rooms, pruned = prune_zero_indegree(all_scanned, KEEP_ROOMS, ext_in)
    pruned_file = None
    if full_mode:
        pruned_file = write_pruned_report(args.data_dir, pruned, excluded_hits)

    # 按区域分组布局并写出
    by_area = defaultdict(dict)
    for rpath, info in active_rooms.items():
        by_area[info["area"]][rpath] = info

    totals = {"areas": 0, "rooms": 0, "std": 0, "special": 0, "cross": 0, "overlaps": 0}
    compiled_summary = []
    written_fkeys = set()

    for area_id in sorted(by_area.keys()):
        area_rooms = by_area[area_id]
        coords = layout_area(area_id, area_rooms)

        overlaps = len(coords) - len(set(coords.values()))
        totals["overlaps"] += overlaps
        assert overlaps == 0, f"检测到三维坐标重叠: {area_id} ({overlaps})"

        rooms_out = []
        std_cnt, sp_cnt, cross_cnt = 0, 0, 0
        for rpath in sorted(area_rooms.keys()):
            info = area_rooms[rpath]
            x, y, z = coords[rpath]
            exits_out = []
            boundary = []
            for d, tgt in sorted(info["exits"].items()):
                if tgt == rpath:
                    continue
                tgt_area = area_key_of(tgt)
                kind = "std" if d in STD_11 else "special"
                exits_out.append({"dir": d, "target": tgt, "kind": kind})
                if kind == "std":
                    std_cnt += 1
                else:
                    sp_cnt += 1
                if tgt_area != area_id:
                    cross_cnt += 1
                    boundary.append(f"{d}->{AREA_NAMES.get(tgt_area, tgt_area)}")

            env_id = classify_env(info, has_external=bool(boundary))
            rooms_out.append({
                "path": rpath,
                "short": info["short"],
                "x": x, "y": y, "z": z,
                "env": env_id,
                "boundary": boundary,
                "exits": exits_out,
            })

        fkey = file_key_of(area_id)
        out_file = os.path.join(areas_dir, f"{fkey}.lua")
        area_name = AREA_NAMES.get(area_id, area_id)
        area_payload = {
            "key": fkey,
            "id": area_id,
            "name": area_name,
            "rooms": rooms_out,
        }
        emit_area_lua(out_file, area_payload)
        written_fkeys.add(fkey)

        totals["areas"] += 1
        totals["rooms"] += len(rooms_out)
        totals["std"] += std_cnt
        totals["special"] += sp_cnt
        totals["cross"] += cross_cnt
        compiled_summary.append((fkey, area_name, len(rooms_out), std_cnt, sp_cnt, cross_cnt))

    # 全服模式下清理已因剪枝清空的陈旧分区文件（如 dntg_donghai / dntg_laojunlu）
    removed_stale = []
    if full_mode:
        for fp in sorted(glob.glob(os.path.join(areas_dir, "*.lua"))):
            fkey = os.path.splitext(os.path.basename(fp))[0]
            if fkey not in written_fkeys:
                os.remove(fp)
                removed_stale.append(fkey)

    index_path, entries = rebuild_areas_index(args.data_dir)
    print("=" * 76)
    print(f"[OK] 编译完成 | 区域: {totals['areas']} | 总房间: {totals['rooms']} | "
          f"标准边: {totals['std']} | 特殊边: {totals['special']} | 跨区边: {totals['cross']} | 坐标重叠: {totals['overlaps']}")
    print(f"[OK] 自动剪枝: {len(pruned)} 间 (入度=0) + 显式排除 {len(set(excluded_hits))} 间" +
          (f" -> {pruned_file}" if pruned_file else ""))
    print(f"[OK] 索引更新 -> {index_path}（总计收录 {len(entries)} 个区域）")
    if removed_stale:
        print(f"[INFO] 剪枝后清空并移除的纯单向区 ({len(removed_stale)}): {', '.join(removed_stale)}")
    if pruned:
        from collections import Counter
        by_ar = Counter(x[2] for x in pruned)
        top_str = ", ".join(f"{a}({c})" for a, c in by_ar.most_common(12))
        print(f"[INFO] 剪枝各区分布 Top 12: {top_str}")
    print("-" * 76)
    for fkey, name, rcnt, sc, spc, cc in sorted(compiled_summary, key=lambda x: -x[2])[:15]:
        print(f"  {fkey:24s} ({name:10s}): {rcnt:4d} 房 | 标准边 {sc:4d} | 特殊边 {spc:3d} | 跨区边 {cc:3d}")


if __name__ == "__main__":
    main()
