-- ~/xyj-bot/nav/obstacles.lua
-- 全图可交互机关 + 38 区把守 NPC 战力档案（供 walker.lua 与 threat.lua 调用）
local Obstacles = {}

-- 1. 纯指令交互拦截（命中 msg 关键词后自动发送 cmd，延迟后重走当前步）
Obstacles.interactive = {
  { msg = "乌鸦先生喝道：干嘛的", cmd = "answer 0", delay = 0.8, desc = "大雪山乌鸦先生盘问" },
  { msg = "秦安喝道：将军府岂是你乱闯之地", cmd = "answer 拜师", delay = 0.8, desc = "将军府秦安盘问" },
}

-- 2. 38 区 valid_leave 把守 NPC 战力档案
Obstacles.guards = {
  -- 长安城 / 长安城西 / 高老庄
  { region="长安城",   room="/d/city/kezhan",      block_msg="店小二满脸堆笑地挡住了你",       id="xiao er",        name="店小二",   exp=1000,    dx_years=0,    max_kee=0,    eff_skill=10,  exempt_family=nil,          killable=false },
  { region="长安城西", room="/d/westway/jiayu",    block_msg="边关守将嚷到：那不是你该去的地方", id="wu jiang",       name="边关守将", exp=200000,  dx_years=0,    max_kee=800,  eff_skill=110, exempt_family=nil,          killable=true },
  { region="长安城西", room="/d/westway/yinma",    block_msg="马盗喊叫着：不给钱我要杀人啦",     id="ma dao",         name="马盗",     exp=15000,   dx_years=0,    max_kee=0,    eff_skill=50,  exempt_family="五庄观",     killable=true },
  { region="高老庄",   room="/d/gao/room",         block_msg="夏鹏展一个箭步闪到你前面",       id="xia pengzhan",   name="夏鹏展",   exp=60000,   dx_years=0,    max_kee=700,  eff_skill=90,  exempt_family=nil,          killable=true },

  -- 门派区域
  { region="方寸山",   room="/d/lingtai/cave1",    block_msg="老狼猛的跳到你前面拦住你",       id="wolf",           name="老狼",     exp=10000,   dx_years=0,    max_kee=300,  eff_skill=0,   exempt_family=nil,          killable=true },
  { region="方寸山",   room="/d/lingtai/inside2",  block_msg="掌门大弟子嚷到：那不是你该去的地方", id="zhang men",    name="大弟子",   exp=0,       dx_years=0,    max_kee=0,    eff_skill=0,   exempt_family=nil,          killable=true },
  { region="方寸山",   room="/d/lingtai/jingge",   block_msg="广羲子对你说到：上面是我道家弟子清修之地", id="guang xizi", name="广羲子", exp=180000, dx_years=250, max_kee=800, eff_skill=150, exempt_family=nil,          killable=false },
  { region="方寸山",   room="/d/lingtai/jingtang", block_msg="云阳真人说道：祖师清修，少见外人", id="master yunyang", name="云阳真人", exp=800000,  dx_years=0,    max_kee=1100, eff_skill=180, exempt_family=nil,          killable=false },
  { region="月宫",     room="/d/moon/ontop2",      block_msg="桂花树后转出吴刚，伸出一把大板斧拦住你", id="wu gang",  name="吴刚",     exp=100000,  dx_years=300,  max_kee=500,  eff_skill=100, exempt_family=nil,          killable=false },
  { region="普陀山",   room="/d/nanhai/zoulang",   block_msg="黑熊怪笑嘻嘻地对你说道：你是谁呀", id="bear monster",   name="黑熊怪",   exp=30000,   dx_years=50,   max_kee=850,  eff_skill=120, exempt_family="南海普陀山", killable=false },
  { region="普陀山",   room="/d/nanhai/zoulang2",  block_msg="掌厨僧伸手拦住你：里面是本派厨房", id="zhangchu seng",  name="掌厨僧",   exp=5000,    dx_years=10,   max_kee=200,  eff_skill=45,  exempt_family="南海普陀山", killable=false },
  { region="大雪山",   room="/d/xueshan/restroom", block_msg="冰谷巡使喝道：女弟子卧房，男子严禁入内", id="xunshi",   name="冰谷巡使", exp=25000,   dx_years=20,   max_kee=300,  eff_skill=45,  exempt_family=nil,          killable=false },
  { region="大雪山",   room="/d/xueshan/zhuwang",  block_msg="五彩蜘蛛庞大的身躯挡住了去路",     id="wucai zhizhu",   name="五彩蜘蛛", exp=300000,  dx_years=300,  max_kee=0,    eff_skill=135, exempt_family=nil,          killable=true },
  { region="蓬莱仙岛", room="/d/penglai/hongyandong", block_msg="不是月宫的人不许进",           id="baihua xianzi",  name="百花仙子", exp=800000,  dx_years=1200, max_kee=3000, eff_skill=300, exempt_family="月宫",       killable=false },
  { region="蓬莱仙岛", room="/d/penglai/road1",    block_msg="白猿舞动手中长剑，好象不愿让你过去", id="bai yuan",     name="白猿",     exp=999000,  dx_years=1200, max_kee=1600, eff_skill=255, exempt_family=nil,          killable=true },
  { region="蓬莱仙岛", room="/d/penglai/undertree", block_msg="寿星伸手拦住你：里面是老夫卧室",  id="shou xing",      name="寿星",     exp=800000,  dx_years=1500, max_kee=0,    eff_skill=180, exempt_family=nil,          killable=true },
  { region="阴曹地府", room="/d/death/gateway",    block_msg="黑无常对你喝道：不许乱闯",       id="black gargoyle", name="黑无常",   exp=120000,  dx_years=200,  max_kee=800,  eff_skill=120, exempt_family="阎罗地府",   killable=false },
  { region="阴曹地府", room="/d/death/new-walk5",  block_msg="牛头鬼暴喝几声：擅闯阎罗殿",     id="niutou gui",     name="牛头鬼",   exp=90000,   dx_years=0,    max_kee=800,  eff_skill=80,  exempt_family="阎罗地府",   killable=true },
  { region="阴曹地府", room="/d/death/new-walk5",  block_msg="牛头鬼暴喝几声：擅闯阎罗殿",     id="mamian gui",     name="马面鬼",   exp=90000,   dx_years=0,    max_kee=800,  eff_skill=80,  exempt_family="阎罗地府",   killable=true },
  { region="阴曹地府", room="/d/death/walk7",      block_msg="好象身后有个人抱住了你，你动也动不了", id="qingmian gui", name="青面鬼", exp=35000,   dx_years=20,   max_kee=550,  eff_skill=45,  exempt_family="阎罗地府",   killable=false },

  -- 取经区域 / 梅山 / 灵山
  { region="豹头山",   room="/d/qujing/baotou/qiandong",    block_msg="妖王对你喝道：哪里逃",               id="yao wang",        name="妖王",     exp=560000,  dx_years=600,  max_kee=1000, eff_skill=195, exempt_family=nil, killable=false },
  { region="宝象国",   room="/d/qujing/baoxiang/longfeng",  block_msg="阁门大使向你摇了摇手",               id="da shi",          name="大使",     exp=300000,  dx_years=0,    max_kee=600,  eff_skill=80,  exempt_family=nil, killable=true },
  { region="宝象国",   room="/d/qujing/baoxiang/yelu8",     block_msg="你眼前身影一晃，似乎有谁挡住了你的路", id="nu zi",           name="女子",     exp=400000,  dx_years=800,  max_kee=700,  eff_skill=75,  exempt_family=nil, killable=false },
  { region="碧波潭",   room="/d/qujing/bibotan/yuemen",     block_msg="天波儿笑喝道：后院是禁地",           id="tianboer xiao",   name="天波儿笑", exp=400000,  dx_years=500,  max_kee=1200, eff_skill=180, exempt_family=nil, killable=true },
  { region="碧波潭",   room="/d/qujing/bibotan/yuemen",     block_msg="天波儿笑喝道：后院是禁地",           id="xiaoboer tian",   name="笑波儿天", exp=350000,  dx_years=450,  max_kee=1000, eff_skill=180, exempt_family=nil, killable=true },
  { region="碧波潭",   room="/d/qujing/bibotan/yujie",      block_msg="西波儿古嚷道：宫中有贵客，闲人免进", id="xiboer gu",       name="西波儿古", exp=50000,   dx_years=10,   max_kee=500,  eff_skill=60,  exempt_family=nil, killable=true },
  { region="碧波潭",   room="/d/qujing/bibotan/yujie",      block_msg="西波儿古嚷道：宫中有贵客，闲人免进", id="guboer xi",       name="古波儿西", exp=45000,   dx_years=60,   max_kee=500,  eff_skill=60,  exempt_family=nil, killable=true },
  { region="荆棘岭",   room="/d/qujing/jingjiling/ping",    block_msg="赤身鬼使一挺手中钢叉，挡住了你的去路", id="guard",           name="赤身鬼使", exp=100000,  dx_years=100,  max_kee=800,  eff_skill=90,  exempt_family=nil, killable=true },
  { region="祭赛国",   room="/d/qujing/jisaiguo/yunqi",     block_msg="黄门官举起手中弯刀，挡住了你的去路", id="huangmen guan",   name="黄门官",   exp=105000,  dx_years=0,    max_kee=800,  eff_skill=75,  exempt_family=nil, killable=true },
  { region="青龙山",   room="/d/qujing/qinglong/tongdao1",  block_msg="守门牛精一晃两只大牛角抵住你",       id="shoumen niujing", name="守门牛精", exp=20000,   dx_years=0,    max_kee=0,    eff_skill=20,  exempt_family=nil, killable=true },
  { region="无底洞",   room="/d/qujing/wudidong/dragon-room", block_msg="恶龙挡住了你的去路",               id="dragon",          name="恶龙",     exp=50000,   dx_years=500,  max_kee=500,  eff_skill=150, exempt_family=nil, killable=false },
  { region="无底洞",   room="/d/qujing/wudidong/jail",      block_msg="狱守喊道：",                         id="ward",            name="狱守",     exp=100000,  dx_years=150,  max_kee=550,  eff_skill=112, exempt_family=nil, killable=true },
  { region="乌鸡国",   room="/d/qujing/wuji/temple",        block_msg="寺院恕不接客，请回",                 id="shousi seng",     name="守寺僧",   exp=1000,    dx_years=50,   max_kee=600,  eff_skill=30,  exempt_family=nil, killable=true },
  { region="隐雾山",   room="/d/qujing/yinwu/bopiting",     block_msg="守亭妖精一把将你劈胸揪住死活不让你过", id="yao jing",       name="妖精",     exp=20000,   dx_years=0,    max_kee=0,    eff_skill=20,  exempt_family=nil, killable=true },
  { region="隐雾山",   room="/d/qujing/yinwu/lukou",        block_msg="山妖呲牙咧嘴地死活不让你过",         id="shan yao",        name="山妖",     exp=500000,  dx_years=400,  max_kee=0,    eff_skill=80,  exempt_family=nil, killable=true },
  { region="梅山",     room="/d/meishan/jixian",            block_msg="郭申一横手中青锋剑，喝道：此为我梅山要地", id="guo shen",   name="郭申",     exp=800000,  dx_years=0,    max_kee=1000, eff_skill=217, exempt_family=nil, killable=true },
  { region="梅山",     room="/d/meishan/jixian",            block_msg="直健将黄铜禅杖提了起来，对着你说：先问问它答应不！", id="zhi jian", name="直健", exp=790000, dx_years=0, max_kee=1000, eff_skill=217, exempt_family=nil, killable=true },
  { region="天竺国",   room="/d/qujing/tianzhu/wumen",      block_msg="皇宫伺卫将枪一横，威严地喝了一声：禁行！", id="si wei", name="皇宫伺卫", exp=160000, dx_years=0, max_kee=1600, eff_skill=160, exempt_family=nil, killable=false },
  { region="灵山",     room="/d/qujing/lingshan/siqian",    block_msg="阿傩将你轻拦：我佛祖暂不待客也",     id="anuo zunzhe",     name="阿傩尊者", exp=1200000, dx_years=2500, max_kee=2000, eff_skill=135, exempt_family=nil, killable=false },
}

-- 查找命中该拦路文案的全部守卫（支持同房双守卫）
function Obstacles.match_guards(line)
  local hits = {}
  for _, g in ipairs(Obstacles.guards) do
    if g.block_msg and g.block_msg ~= "" and line:find(g.block_msg, 1, true) then
      table.insert(hits, g)
    end
  end
  return hits
end

function Obstacles.match_interactive(line)
  for _, rule in ipairs(Obstacles.interactive) do
    if line:find(rule.msg, 1, true) then return rule end
  end
  return nil
end

return Obstacles
