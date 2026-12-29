-- Auto-generated Homing & Patrol table for all 23 random-landing fly hubs
return {
  ["baoxiang"] = {
    region = "宝象国",
    anchor = "/d/qujing/baoxiang/bei2",
    anchor_short = "北街",
    homing = {
      ["/d/qujing/baoxiang/bei1"] = { "south" }, -- 北城门
      ["/d/qujing/baoxiang/bei2"] = {}, -- 北街
      ["/d/qujing/baoxiang/bei3"] = { "north" }, -- 北街
      ["/d/qujing/baoxiang/bei4"] = { "north", "north" }, -- 北街
    },
    patrol = { "south", "east", "west", "south", "east", "west", "north", "north" }, -- 5 rooms, 8 steps
  },
  ["pingding"] = {
    region = "平顶山",
    anchor = "/d/qujing/pingding/ping1",
    anchor_short = "平顶山",
    homing = {
      ["/d/qujing/pingding/ping1"] = {}, -- 平顶山
      ["/d/qujing/pingding/ping2"] = { "northeast" }, -- 平顶山
      ["/d/qujing/pingding/ping3"] = { "northwest" }, -- 平顶山
      ["/d/qujing/pingding/ping4"] = { "north", "northwest" }, -- 平顶山
    },
    patrol = { "southeast", "south", "northwest", "south", "southeast", "southwest", "southeast", "south", "eastdown", "eastdown", "southeast", "northeast", "southwest", "northwest", "westup", "westup", "southwest", "southup", "southeast", "southwest", "southwest", "southeast", "westup", "southwest", "southeast", "south", "southwest", "east", "west", "southwest", "northeast", "northeast", "north", "northwest", "northeast", "eastdown", "northwest", "northeast", "northeast", "northwest", "northdown", "northeast", "north", "northwest", "northeast", "northwest", "north", "southwest", "westdown", "southwest", "northeast", "eastup", "northeast", "southeast", "north", "southeast", "southeast", "east", "east", "west", "west", "northeast", "southwest", "south", "north", "northwest", "northwest", "northwest" }, -- 35 rooms, 68 steps
  },
  ["yalong"] = {
    region = "压龙山",
    anchor = "/d/qujing/pingding/yalong1",
    anchor_short = "压龙山",
    homing = {
      ["/d/qujing/pingding/yalong1"] = {}, -- 压龙山
      ["/d/qujing/pingding/yalong2"] = { "northdown" }, -- 压龙山
      ["/d/qujing/pingding/yalong3"] = { "northwest" }, -- 压龙山
    },
    patrol = { "northeast", "northeast", "northwest", "northdown", "northeast", "eastdown", "eastdown", "southeast", "northeast", "southwest", "northwest", "westup", "westup", "north", "northwest", "northeast", "northwest", "north", "northeast", "southeast", "south", "north", "southeast", "southeast", "east", "east", "west", "west", "northeast", "southwest", "south", "north", "northwest", "northwest", "northwest", "southwest", "southwest", "westdown", "southwest", "northeast", "eastup", "northeast", "south", "southeast", "southwest", "southeast", "south", "southwest", "southup", "southeast", "southwest", "southwest", "southeast", "westup", "southwest", "southeast", "south", "southwest", "east", "west", "southwest", "northeast", "northeast", "north", "northwest", "northeast", "eastdown", "northwest" }, -- 35 rooms, 68 steps
  },
  ["chechi"] = {
    region = "车迟国",
    anchor = "/d/qujing/chechi/jieshi4",
    anchor_short = "街市",
    homing = {
      ["/d/qujing/chechi/jieshi1"] = { "south", "south", "west", "west" }, -- 街市
      ["/d/qujing/chechi/jieshi2"] = { "south", "east" }, -- 街市
      ["/d/qujing/chechi/jieshi3"] = { "south", "west", "west" }, -- 街市
      ["/d/qujing/chechi/jieshi4"] = {}, -- 街市
      ["/d/qujing/chechi/jieshi5"] = { "west" }, -- 街市
      ["/d/qujing/chechi/jieshi6"] = { "north", "north", "east" }, -- 街市
      ["/d/qujing/chechi/jieshi7"] = { "west", "west", "west", "west", "north", "north", "east" }, -- 街市
      ["/d/qujing/chechi/jieshi8"] = { "north", "north", "north", "east" }, -- 街市
      ["/d/qujing/chechi/jieshi9"] = { "north", "west", "west", "west", "west", "north", "north", "east" }, -- 街市
    },
    patrol = { "east", "east", "north", "north", "west", "east", "south", "west", "east", "south", "south", "north", "west", "west", "west", "north", "west", "east", "south", "south", "south", "east", "west", "south", "south", "north", "west", "east", "north", "west", "east", "north", "north", "west", "east", "east" }, -- 19 rooms, 36 steps
  },
  ["tongtian"] = {
    region = "通天河",
    anchor = "/d/qujing/tongtian/hedong3",
    anchor_short = "河东",
    homing = {
      ["/d/qujing/tongtian/hedong1"] = { "south", "south" }, -- 河东
      ["/d/qujing/tongtian/hedong2"] = { "south" }, -- 河东
      ["/d/qujing/tongtian/hedong3"] = {}, -- 河东
      ["/d/qujing/tongtian/hedong4"] = { "north" }, -- 河东
      ["/d/qujing/tongtian/hedong5"] = { "north", "north" }, -- 河东
      ["/d/qujing/tongtian/hedong6"] = { "north", "north", "north" }, -- 河东
    },
    patrol = { "north", "north", "south", "west", "south", "west", "north", "west", "north", "north", "south", "northwest", "southeast", "south", "south", "south", "south", "north", "north", "north", "east", "south", "east", "north", "east", "south", "south", "east", "northeast", "east", "east", "out", "north", "east", "northeast", "out", "northwest", "out", "southeast", "northwest", "west", "north", "out", "west", "out", "south", "south", "north", "southeast", "out", "west", "southwest", "west", "south", "south", "north", "north", "north" }, -- 30 rooms, 58 steps
  },
  ["jindou"] = {
    region = "金兜山",
    anchor = "/d/qujing/jindou/jindou2",
    anchor_short = "金兜山",
    homing = {
      ["/d/qujing/jindou/jindou1"] = { "south", "southeast", "southeast" }, -- 金兜山
      ["/d/qujing/jindou/jindou2"] = {}, -- 金兜山
      ["/d/qujing/jindou/jindou3"] = { "southwest", "north" }, -- 金兜山
      ["/d/qujing/jindou/jindou4"] = { "north" }, -- 金兜山
    },
    patrol = { "northwest", "northwest", "north", "southwest", "west", "southwest", "southdown", "westdown", "eastup", "northup", "northeast", "east", "northeast", "south", "southeast", "southwest", "south", "southwest", "southwest", "north", "south", "northeast", "northeast", "north", "northeast", "southeast", "south", "northeast", "eastdown", "northeast", "east", "west", "southwest", "westup", "southwest", "north" }, -- 19 rooms, 36 steps
  },
  ["nuerguo"] = {
    region = "女儿国",
    anchor = "/d/qujing/nuerguo/townb2",
    anchor_short = "儿女巷中",
    homing = {
      ["/d/qujing/nuerguo/towna1"] = { "east", "south" }, -- 安乐巷西
      ["/d/qujing/nuerguo/towna2"] = { "south" }, -- 安乐巷中
      ["/d/qujing/nuerguo/towna3"] = { "west", "south" }, -- 安乐巷东
      ["/d/qujing/nuerguo/townb1"] = { "east" }, -- 儿女巷西
      ["/d/qujing/nuerguo/townb2"] = {}, -- 儿女巷中
      ["/d/qujing/nuerguo/townb3"] = { "west" }, -- 儿女巷东
      ["/d/qujing/nuerguo/townc1"] = { "north", "east" }, -- 桑花巷西
      ["/d/qujing/nuerguo/townc2"] = { "north" }, -- 桑花巷中
      ["/d/qujing/nuerguo/townc3"] = { "north", "west" }, -- 桑花巷东
    },
    patrol = { "east", "north", "west", "north", "south", "west", "south", "south", "east", "east", "west", "west", "north", "north", "east", "east", "south", "west" }, -- 10 rooms, 18 steps
  },
  ["dudi"] = {
    region = "毒敌山",
    anchor = "/d/qujing/dudi/dudi2",
    anchor_short = "毒敌山",
    homing = {
      ["/d/qujing/dudi/dudi1"] = { "southwest" }, -- 毒敌山
      ["/d/qujing/dudi/dudi2"] = {}, -- 毒敌山
      ["/d/qujing/dudi/dudi3"] = { "northeast" }, -- 毒敌山
      ["/d/qujing/dudi/dudi4"] = { "northwest", "northeast" }, -- 毒敌山
    },
    patrol = { "northeast", "southwest", "southeast", "southwest", "southwest", "southeast", "southdown", "southeast", "westdown", "southeast", "eastdown", "southwest", "southeast", "northeast", "east", "west", "southwest", "northwest", "west", "east", "northeast", "westup", "northwest", "eastup", "northwest", "northup", "northwest", "northeast" }, -- 15 rooms, 28 steps
  },
  ["firemount"] = {
    region = "火焰山",
    anchor = "/d/qujing/firemount/cuiyun3",
    anchor_short = "翠云山",
    homing = {
      ["/d/qujing/firemount/cuiyun1"] = { "northdown", "eastdown" }, -- 翠云山
      ["/d/qujing/firemount/cuiyun2"] = { "eastdown" }, -- 翠云山
      ["/d/qujing/firemount/cuiyun3"] = {}, -- 翠云山
      ["/d/qujing/firemount/cuiyun4"] = { "southup" }, -- 翠云山
      ["/d/qujing/firemount/cuiyun5"] = { "westup", "southup" }, -- 翠云山
    },
    patrol = { "northdown", "eastdown", "north", "northup", "northup", "northup", "eastdown", "northdown", "northdown", "northeast", "northeast", "east", "east", "east", "east", "southeast", "northwest", "west", "north", "south", "south", "north", "west", "west", "west", "westup", "enter", "out", "eastdown", "southwest", "southwest", "southup", "southup", "westup", "southdown", "southdown", "southdown", "south", "westup", "southup", "westup", "southup", "east", "east", "west", "west", "northdown", "eastdown" }, -- 25 rooms, 48 steps
  },
  ["jilei"] = {
    region = "积雷山",
    anchor = "/d/qujing/jilei/jilei1",
    anchor_short = "积雷山",
    homing = {
      ["/d/qujing/jilei/jilei1"] = {}, -- 积雷山
      ["/d/qujing/jilei/jilei2"] = { "northeast" }, -- 积雷山
      ["/d/qujing/jilei/jilei3"] = { "northwest" }, -- 积雷山
    },
    patrol = { "northeast", "northdown", "west", "northwest", "northeast", "northdown", "northeast", "southeast", "northeast", "southwest", "northwest", "west", "northwest", "southeast", "east", "southwest", "southup", "southwest", "southeast", "east", "southup", "southwest", "southeast", "southwest", "north", "south", "southeast", "southwest", "southeast", "northwest", "west", "southwest", "northeast", "east", "northeast", "northwest", "northeast", "northwest" }, -- 20 rooms, 38 steps
  },
  ["jisaiguo"] = {
    region = "祭赛国",
    anchor = "/d/qujing/jisaiguo/east2",
    anchor_short = "金光寺东街",
    homing = {
      ["/d/qujing/jisaiguo/east1"] = { "south" }, -- 金光寺东街
      ["/d/qujing/jisaiguo/east2"] = {}, -- 金光寺东街
      ["/d/qujing/jisaiguo/east3"] = { "north" }, -- 金光寺东街
      ["/d/qujing/jisaiguo/east4"] = { "north", "north" }, -- 金光寺东街
    },
    patrol = { "north", "north", "east", "east", "northeast", "east", "eastup", "southeast", "northwest", "westdown", "west", "southwest", "west", "west", "west", "south", "north", "west", "north", "south", "south", "north", "west", "north", "south", "south", "north", "west", "south", "south", "south", "south", "east", "west", "north", "north", "north", "north", "west", "west", "west", "east", "east", "east", "east", "east", "east", "east", "south", "south", "south", "south", "west", "east", "north", "north" }, -- 29 rooms, 56 steps
  },
  ["zhuzi"] = {
    region = "朱紫国",
    anchor = "/d/qujing/zhuzi/zhuzi3",
    anchor_short = "朱紫街",
    homing = {
      ["/d/qujing/zhuzi/zhuzi1"] = { "south", "south", "south" }, -- 朱紫门
      ["/d/qujing/zhuzi/zhuzi2"] = { "south", "south" }, -- 朱紫街
      ["/d/qujing/zhuzi/zhuzi3"] = {}, -- 朱紫街
      ["/d/qujing/zhuzi/zhuzi4"] = { "north", "north" }, -- 朱紫街
      ["/d/qujing/zhuzi/zhuzi5"] = { "north", "north", "north" }, -- 朱紫街
    },
    patrol = { "north", "east", "east", "east", "south", "south", "west", "north", "south", "south", "east", "west", "south", "north", "north", "west", "north", "south", "west", "south", "south", "east", "west", "north", "north", "up", "down", "west", "north", "south", "south", "north", "west", "north", "north", "east", "west", "west", "east", "south", "south", "south", "north", "west", "north", "south", "south", "north", "east", "east", "east", "east", "east", "east", "north", "north", "west", "west", "west", "north", "south", "south" }, -- 32 rooms, 62 steps
  },
  ["biqiu"] = {
    region = "比丘国",
    anchor = "/d/qujing/biqiu/jie2",
    anchor_short = "街坊",
    homing = {
      ["/d/qujing/biqiu/jie1"] = { "east" }, -- 街坊
      ["/d/qujing/biqiu/jie2"] = {}, -- 街坊
      ["/d/qujing/biqiu/jie3"] = { "west" }, -- 街坊
      ["/d/qujing/biqiu/jie4"] = { "northeast", "east" }, -- 街坊
      ["/d/qujing/biqiu/jie5"] = { "northwest", "west" }, -- 街坊
      ["/d/qujing/biqiu/jie6"] = { "west", "northwest", "west" }, -- 街坊
      ["/d/qujing/biqiu/jie7"] = { "north", "northeast", "east" }, -- 街坊
      ["/d/qujing/biqiu/jie8"] = { "north", "northwest", "west" }, -- 街坊
      ["/d/qujing/biqiu/jie9"] = { "north", "north", "northeast", "east" }, -- 街坊
    },
    patrol = { "east", "east", "west", "south", "north", "southeast", "east", "west", "south", "southwest", "east", "west", "southeast", "southeast", "northwest", "west", "east", "northwest", "northeast", "north", "northwest", "west", "west", "southwest", "east", "south", "west", "south", "southeast", "northwest", "southwest", "north", "south", "northeast", "north", "east", "north", "west", "northwest", "southeast", "northeast", "east" }, -- 22 rooms, 42 steps
  },
  ["wudidong"] = {
    region = "无底洞",
    anchor = "/d/qujing/wudidong/firemount-wudidong2",
    anchor_short = "小山头",
    homing = {
      ["/d/qujing/wudidong/firemount-wudidong1"] = { "westup" }, -- 取经路
      ["/d/qujing/wudidong/firemount-wudidong2"] = {}, -- 小山头
      ["/d/qujing/wudidong/firemount-wudidong3"] = { "northup" }, -- 取经路
    },
    patrol = { "eastdown", "westup", "southdown", "southwest", "west", "north", "south", "south", "south", "north", "north", "west", "north", "south", "west", "north", "south", "south", "north", "west", "east", "east", "east", "east", "northeast", "northup" }, -- 14 rooms, 26 steps
  },
  ["qinfa"] = {
    region = "钦法国",
    anchor = "/d/qujing/qinfa/jiedao6",
    anchor_short = "街道",
    homing = {
      ["/d/qujing/qinfa/jiedao1"] = { "south", "south" }, -- 街道
      ["/d/qujing/qinfa/jiedao2"] = { "west", "south", "south" }, -- 街道
      ["/d/qujing/qinfa/jiedao3"] = { "south" }, -- 街道
      ["/d/qujing/qinfa/jiedao4"] = { "east", "east", "east" }, -- 街道
      ["/d/qujing/qinfa/jiedao5"] = { "east", "east" }, -- 街道
      ["/d/qujing/qinfa/jiedao6"] = {}, -- 街道
      ["/d/qujing/qinfa/jiedao7"] = { "west" }, -- 街道
      ["/d/qujing/qinfa/jiedao8"] = { "north", "north", "west", "west" }, -- 街道
    },
    patrol = { "east", "east", "north", "north", "north", "south", "west", "north", "south", "west", "south", "east", "west", "north", "east", "east", "south", "south", "south", "south", "east", "west", "west", "west", "east", "east", "north", "north", "west", "west", "west", "north", "south", "south", "north", "west", "north", "south", "west", "west", "east", "east", "east", "east" }, -- 23 rooms, 44 steps
  },
  ["fengxian"] = {
    region = "凤仙郡",
    anchor = "/d/qujing/fengxian/jiedao4",
    anchor_short = "街道",
    homing = {
      ["/d/qujing/fengxian/jiedao1"] = { "south", "west" }, -- 街道
      ["/d/qujing/fengxian/jiedao2"] = { "east", "east" }, -- 街道
      ["/d/qujing/fengxian/jiedao3"] = { "east" }, -- 街道
      ["/d/qujing/fengxian/jiedao4"] = {}, -- 街道
      ["/d/qujing/fengxian/jiedao5"] = { "west", "west" }, -- 街道
      ["/d/qujing/fengxian/jiedao6"] = { "west", "west", "west" }, -- 街道
      ["/d/qujing/fengxian/jiedao7"] = { "west", "west", "west", "west" }, -- 街道
      ["/d/qujing/fengxian/jiedao8"] = { "north", "east", "east" }, -- 街道
      ["/d/qujing/fengxian/jiedao9"] = { "north", "east" }, -- 街道
    },
    patrol = { "east", "east", "east", "east", "north", "north", "south", "south", "south", "west", "west", "east", "east", "north", "west", "west", "north", "south", "west", "north", "south", "south", "south", "southeast", "southwest", "northwest", "southeast", "northeast", "northwest", "north", "north", "up", "down", "west", "north", "south", "south", "west", "north", "north", "south", "west", "north", "south", "south", "north", "east", "south", "south", "north", "east", "north" }, -- 27 rooms, 52 steps
  },
  ["yuhua"] = {
    region = "玉华县",
    anchor = "/d/qujing/yuhua/xiaojie7",
    anchor_short = "小街",
    homing = {
      ["/d/qujing/yuhua/xiaojie1"] = { "south", "south", "south", "south" }, -- 小街
      ["/d/qujing/yuhua/xiaojie2"] = { "south", "south", "south" }, -- 小街
      ["/d/qujing/yuhua/xiaojie3"] = { "south", "south" }, -- 小街
      ["/d/qujing/yuhua/xiaojie4"] = { "south" }, -- 小街
      ["/d/qujing/yuhua/xiaojie5"] = { "east", "east" }, -- 小街
      ["/d/qujing/yuhua/xiaojie6"] = { "east" }, -- 小街
      ["/d/qujing/yuhua/xiaojie7"] = {}, -- 小街
      ["/d/qujing/yuhua/xiaojie8"] = { "west" }, -- 小街
      ["/d/qujing/yuhua/xiaojie9"] = { "west", "west" }, -- 小街
    },
    patrol = { "east", "east", "west", "south", "north", "west", "north", "north", "east", "west", "north", "north", "east", "west", "south", "west", "east", "south", "west", "east", "south", "south", "west", "south", "north", "west", "west", "east", "east", "east" }, -- 16 rooms, 30 steps
  },
  ["baotou"] = {
    region = "豹头山",
    anchor = "/d/qujing/baotou/shanlu6",
    anchor_short = "山路",
    homing = {
      ["/d/qujing/baotou/shanlu1"] = { "southdown", "southdown" }, -- 山路
      ["/d/qujing/baotou/shanlu2"] = { "southeast", "eastdown", "eastdown" }, -- 山路
      ["/d/qujing/baotou/shanlu3"] = { "southdown" }, -- 山路
      ["/d/qujing/baotou/shanlu4"] = { "eastdown", "eastdown" }, -- 山路
      ["/d/qujing/baotou/shanlu5"] = { "eastdown" }, -- 山路
      ["/d/qujing/baotou/shanlu6"] = {}, -- 山路
      ["/d/qujing/baotou/shanlu7"] = { "northwest" }, -- 山路
      ["/d/qujing/baotou/shanlu8"] = { "northwest", "northwest" }, -- 山路
      ["/d/qujing/baotou/shanlu9"] = { "northwest", "northwest", "northwest" }, -- 山路
    },
    patrol = { "northup", "northup", "southdown", "southdown", "southeast", "southeast", "southeast", "southdown", "northup", "northwest", "northwest", "northwest", "westup", "westup", "northwest", "southeast", "eastdown", "eastdown" }, -- 10 rooms, 18 steps
  },
  ["zhujie"] = {
    region = "竹节山",
    anchor = "/d/qujing/zhujie/shanlu13",
    anchor_short = "山路",
    homing = {
      ["/d/qujing/zhujie/shanlu11"] = { "west", "west", "southdown" }, -- 山路
      ["/d/qujing/zhujie/shanlu12"] = { "southwest", "northwest", "west", "west", "southdown" }, -- 山路
      ["/d/qujing/zhujie/shanlu13"] = {}, -- 山路
      ["/d/qujing/zhujie/shanlu14"] = { "northwest", "west", "west", "southdown" }, -- 山路
      ["/d/qujing/zhujie/shanlu15"] = { "northeast" }, -- 山路
      ["/d/qujing/zhujie/shanlu16"] = { "northwest", "northeast" }, -- 山路
      ["/d/qujing/zhujie/shanlu17"] = { "northup", "northwest", "northeast" }, -- 山路
      ["/d/qujing/zhujie/shanlu18"] = { "northeast", "northup", "northwest", "northeast" }, -- 山路
    },
    patrol = { "northup", "east", "east", "southeast", "northeast", "northup", "northeast", "northwest", "west", "west", "west", "southwest", "southwest", "northeast", "northeast", "east", "east", "east", "southeast", "southwest", "southdown", "southwest", "northwest", "west", "northeast", "east", "northeast", "southwest", "west", "northwest", "west", "southwest", "west", "northwest", "west", "southwest", "northeast", "east", "southeast", "east", "northeast", "east", "southeast", "southwest", "west", "southdown", "southwest", "southeast", "southdown", "southwest", "northeast", "northup", "northwest", "northeast" }, -- 28 rooms, 54 steps
  },
  ["jinping"] = {
    region = "金平府",
    anchor = "/d/qujing/jinping/xiaojie6",
    anchor_short = "小街",
    homing = {
      ["/d/qujing/jinping/xiaojie1"] = { "south", "south", "west" }, -- 小街
      ["/d/qujing/jinping/xiaojie2"] = { "south", "east", "east" }, -- 小街
      ["/d/qujing/jinping/xiaojie3"] = { "south", "west" }, -- 小街
      ["/d/qujing/jinping/xiaojie4"] = { "east", "east" }, -- 小街
      ["/d/qujing/jinping/xiaojie5"] = { "east" }, -- 小街
      ["/d/qujing/jinping/xiaojie6"] = {}, -- 小街
      ["/d/qujing/jinping/xiaojie7"] = { "west" }, -- 小街
    },
    patrol = { "north", "south", "west", "south", "north", "west", "north", "east", "west", "south", "west", "south", "north", "east", "east", "east" }, -- 9 rooms, 16 steps
  },
  ["qinglong"] = {
    region = "青龙山",
    anchor = "/d/qujing/qinglong/shanlu1",
    anchor_short = "山路",
    homing = {
      ["/d/qujing/qinglong/shanjian"] = { "northwest", "westup", "westup", "northwest" }, -- 山涧（fly qinglong 实际落点）
      ["/d/qujing/qinglong/shanlu1"] = {}, -- 山路
    },
    patrol = { "northup", "northeast", "northeast", "north", "northwest", "southeast", "south", "southwest", "southwest", "southdown", "southeast", "eastdown", "eastdown", "southeast", "southwest", "southeast", "southdown", "southeast" }, -- 14 rooms, 18 steps
  },
  ["tianzhu"] = {
    region = "天竺国",
    anchor = "/d/qujing/tianzhu/jiedao14",
    anchor_short = "街道",
    homing = {
      ["/d/qujing/tianzhu/jiedao11"] = { "east", "east", "east" }, -- 街道
      ["/d/qujing/tianzhu/jiedao12"] = { "east", "east" }, -- 街道
      ["/d/qujing/tianzhu/jiedao13"] = { "east" }, -- 街道
      ["/d/qujing/tianzhu/jiedao14"] = {}, -- 街道
      ["/d/qujing/tianzhu/jiedao15"] = { "west" }, -- 街道
      ["/d/qujing/tianzhu/jiedao16"] = { "west", "west" }, -- 街道
      ["/d/qujing/tianzhu/jiedao17"] = { "west", "west", "west" }, -- 街道
      ["/d/qujing/tianzhu/jiedao18"] = { "west", "west", "west", "west" }, -- 街道
    },
    patrol = { "east", "east", "east", "east", "east", "west", "north", "south", "south", "south", "south", "north", "west", "east", "north", "west", "east", "north", "west", "west", "north", "south", "west", "west", "west", "north", "south", "west", "south", "west", "north", "south", "south", "east", "west", "south", "west", "east", "north", "north", "west", "east", "east", "north", "east", "east" }, -- 24 rooms, 46 steps
  },
  ["maoying"] = {
    region = "毛颖山",
    anchor = "/d/qujing/maoying/shanpo1",
    anchor_short = "山坡",
    homing = {
      ["/d/qujing/maoying/shanpo1"] = {}, -- 山坡
      ["/d/qujing/maoying/shanpo2"] = { "westdown" }, -- 山坡
      ["/d/qujing/maoying/shanpo3"] = { "northeast" }, -- 山坡
      ["/d/qujing/maoying/shanpo4"] = { "northdown" }, -- 山坡
      ["/d/qujing/maoying/shanpo5"] = { "northwest", "westdown" }, -- 山坡
      ["/d/qujing/maoying/shanpo6"] = { "westdown", "northwest", "westdown" }, -- 山坡
      ["/d/qujing/maoying/shanpo7"] = { "northeast", "northeast" }, -- 山坡
      ["/d/qujing/maoying/shanpo8"] = { "northwest", "westdown", "northwest", "westdown" }, -- 山坡
      ["/d/qujing/maoying/shanpo9"] = { "northdown", "northeast", "northeast" }, -- 山坡
    },
    patrol = { "eastup", "southeast", "eastup", "southeast", "southeast", "southwest", "southup", "west", "west", "west", "northwest", "northwest", "northdown", "northeast", "southwest", "southup", "southeast", "southeast", "east", "east", "east", "northdown", "northeast", "northwest", "northwest", "westdown", "northwest", "westdown", "northeast", "northwest", "southeast", "southwest", "southup", "northdown" }, -- 18 rooms, 34 steps
  },
  ["lingshan"] = {
    region = "灵山",
    anchor = "/d/qujing/lingshan/dalu2",
    anchor_short = "大路",
    homing = {
      ["/d/qujing/lingshan/dalu1"] = { "east" }, -- 大路
      ["/d/qujing/lingshan/dalu2"] = {}, -- 大路
      ["/d/qujing/lingshan/dalu3"] = { "west" }, -- 大路
    },
    patrol = { "east", "west", "west", "south", "westup", "southwest", "northup", "westup", "northwest", "north", "northwest", "westup", "eastdown", "southeast", "south", "southeast", "eastdown", "southdown", "northeast", "eastdown", "north", "east" }, -- 12 rooms, 22 steps
  },
}
