#if DEBUG
// 与私有内容库共用同一份资料。每周七格从首次打开的前一天向前排列，0 代表留白。
extension BuiltInCommunity {
    static let catalogue = #"""
    {
        "following": ["叶子","吉米","老陈","小禾","阿南","露西","大浩","乔乔","杨杨"],
        "joined": ["running","cycling","strength"],
        "badges": [1,2,5,6,8,9,11],
        "weeks": ["2300102","1030204","0302140","3200301","1013020","2400203","0021000","1032020","2300401","1303020","2100430","3203100","4010201","0230103","1030203","2030104","1302030","0001200","1040202","3021020","2400302","3040210","0310204","1200340","2040301","0230120","1030202","1300202","0201000","1020301","0201030","3010201"],
        "chats": [
            {"name":"叶子","unread":2,"messages":[{"minutes":92,"text":"今晚跑老路线吗？"},{"minutes":78,"text":"想从桥南边出发，跑完正好买面包。","mine":true},{"minutes":11,"text":"那我在面包店门口等你"},{"minutes":8,"text":"六点半见！"}]},
            {"name":"吉米","unread":1,"messages":[{"minutes":166,"text":"你上次说的那个球馆，有空场了。"},{"minutes":150,"text":"周六下午两点可以吗？","mine":true},{"minutes":36,"text":"订好了，三号场。球我带，你带拍子就行。"}]},
            {"name":"小禾","unread":0,"messages":[{"minutes":303,"text":"今天第一次一口气跑完五公里！"},{"minutes":296,"text":"看到你发的照片了，桥那段风挺大吧？","mine":true},{"minutes":281,"text":"回程顺风，最后一公里居然最快。"},{"minutes":262,"text":"下次一起去跑江边那条线吧。","mine":true}]},
            {"name":"阿南","unread":1,"messages":[{"minutes":600,"text":"门口那块地垫换了吗？","mine":true},{"minutes":574,"text":"换了，铺在哑铃架下面刚刚好。"},{"minutes":513,"text":"我把尺寸发在居家力量圈里了，你看看。"}]},
            {"name":"老陈","unread":0,"messages":[{"minutes":1571,"text":"上次骑到海边那条线还有吗？","mine":true},{"minutes":1568,"text":"有啊，这回换个方向，先去灯塔。"},{"minutes":1533,"text":"行，我负责找沿途的咖啡店。","mine":true}]},
            {"name":"露西","unread":0,"messages":[{"minutes":2110,"text":"你那只小壶铃是什么颜色的？"},{"minutes":2104,"text":"深绿色，平时放在窗边。","mine":true},{"minutes":2101,"text":"哈哈，我看照片还以为是盆栽。"}]},
            {"name":"大浩","unread":0,"messages":[{"minutes":3271,"text":"下周有一场三对三，还差一个人。"},{"minutes":3260,"text":"我可以，周三下班就过来。","mine":true},{"minutes":3160,"text":"好，球场东门碰头。"}]},
            {"name":"乔乔","unread":0,"messages":[{"minutes":6012,"text":"上回那条橙线，今天终于爬完了！"},{"minutes":6006,"text":"恭喜！最后那一步怎么过的？","mine":true},{"minutes":5988,"text":"换了左脚。下回一起去，我指给你看。"}]}
        ],
        "requests": [
            {"name":"林川","minutes":16,"text":"你好，我也常骑灯塔那条线。这周末想约几个人一起去，你有空吗？"},
            {"name":"小鱼","minutes":73,"text":"在居家力量圈看到你的留言，我也刚装好单杠，想找个搭子一起练。"},
            {"name":"杨杨","minutes":241,"text":"嗨，吉米说你也打羽毛球。我们周六有场双打，要不要来？"},
            {"name":"阿凯","minutes":1610,"text":"你和小禾也是从南桥起跑吗？我住在附近，下次想跟你们跑一圈。"},
            {"name":"夏宁","minutes":3112,"text":"乔乔说你也喜欢抱石，周末岩馆换线了，一起去看看吧。"}
        ],
        "stories": [
            {"id":"lantern","circle":"running","author":"叶子","text":"江边的灯全亮了。从南桥跑到旧码头，刚好能听完一张专辑。有人也喜欢晚上跑这段吗？","likes":36,"replyBy":"小禾","reply":"我从另一头出发，没准路上遇到过。"},
            {"id":"ferry","circle":"cycling","author":"老陈","text":"周末往返灯塔的路线我重新画了一遍。从东堤走少两个路口，回程还能赶上末班渡船。","likes":27,"replyBy":"林川","reply":"渡口旁的咖啡摊又开了，周日见。"},
            {"id":"double","circle":"racket","author":"吉米","text":"周六下午三号场还差一位双打搭子。我们轮换上场，第一次来也欢迎，球已经备好。","likes":15,"replyBy":"杨杨","reply":"算我一个！上次借的拍子我也带来。"},
            {"id":"mat","circle":"strength","author":"阿南","text":"窗边的哑铃角又添了块软垫，量了下是 60 × 90 厘米。两只哑铃并排放，正好还能给猫留个窝。","likes":48,"replyBy":"露西","reply":"我家的猫只肯睡在瑜伽垫正中间。"},
            {"id":"bridge","circle":"running","author":"小禾","text":"第一次当领跑员，出门前还把沿途每个路口都记在手心。回来一看，全被汗擦掉了。","likes":58,"replyBy":"叶子","reply":"好在我们谁也没走错，哈哈。"},
            {"id":"breakfast","circle":"cycling","author":"小鱼","text":"今天这趟晨骑最难选的，是终点吃热豆花还是小馄饨。最后我们四个人各点了一份，坐在河边慢慢吃。","likes":39,"replyBy":"老陈","reply":"下次带我去吃那家小馄饨。"},
            {"id":"return","circle":"racket","author":"大浩","text":"把手机放在球台侧面，才发现打完一拍我就站住看球了。今天只和搭档玩一个小游戏，打完球就回到白线。","likes":21,"replyBy":"吉米","reply":"这回最后那几个长回合打得特别过瘾。"},
            {"id":"playlist","circle":"strength","author":"露西","text":"练完才发现，今天一整套动作听了三遍同一首歌。大家在家训练都听什么？想换个歌单了。","likes":42,"replyBy":"阿南","reply":"我最近在听老电影原声，意外地合拍。"},
            {"id":"park","circle":"running","author":"阿凯","text":"跑到公园西门时飘起小雨。大家躲到长廊下聊天，原来有两个人每天和我坐同一班地铁。","likes":24,"replyBy":"小禾","reply":"下次不用隔着车厢打招呼了。"},
            {"id":"camera","circle":"cycling","author":"林川","text":"骑了两个小时，停了九次。不是车出了问题，是今天路边的银杏太好看了。","likes":71,"replyBy":"叶子","reply":"有一段金黄的弯道是不是在水库边？"},
            {"id":"serve","circle":"racket","author":"杨杨","text":"今天的羽毛球局有人带了一个小本子。我们没记比分，专门记谁打出了全场最离谱的一球。","likes":30,"replyBy":"大浩","reply":"我那球撞网又翻过去的必须上榜。"},
            {"id":"morningBell","circle":"strength","author":"小鱼","text":"终于把收起来半年的单杠装回去了。每天出门前都能看到，今天第一次在上面挂完了一首歌的前奏。","likes":33,"replyBy":"阿南","reply":"恭喜重新开始，我的单杠还在当衣架。"},
            {"id":"quiet","circle":"running","author":"乔乔","text":"岩馆临时闭馆，索性去附近的操场慢跑。跑到第三圈时碰上乐队排练，最后多听了两首才回家。","likes":18,"replyBy":"叶子","reply":"周四傍晚经常有乐队，我也听过。"},
            {"id":"stamp","circle":"cycling","author":"老陈","text":"这家小店给骑车来的客人备了沿途盖章地图。今天拿到第六枚，最后一枚在山顶。","likes":46,"replyBy":"小鱼","reply":"我还差海边那一枚，周末一起？"},
            {"id":"pocket","circle":"racket","author":"吉米","text":"失物招领。周六晚场结束以后，多出了一条橘色吸汗带，放在前台的透明盒子里了。","likes":9,"replyBy":"杨杨","reply":"是我的！明天练球的时候去拿，谢谢。"},
            {"id":"corner","circle":"strength","author":"阿凯","text":"把书桌往墙边挪了十厘米，瑜伽垫终于可以完整铺开了。小房间也能有自己的训练角。","likes":54,"replyBy":"露西","reply":"我的秘诀是选一张可以折起来的茶几。"}
        ]
    }
    """#
}
#endif
