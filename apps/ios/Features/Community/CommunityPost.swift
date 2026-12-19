import SwiftUI

enum CommunityScope: String, CaseIterable, Codable {
    case friends = "好友", community = "社区"

    var destination: String { self == .friends ? "好友动态" : "社区" }
}

struct PostAuthor {
    let name: String
    let avatar: String?
    let isMutual: Bool

    init(_ name: String, avatar: String? = nil, isMutual: Bool = false) {
        self.name = name
        self.avatar = avatar
        self.isMutual = isMutual
    }
}

struct PostComment: Identifiable {
    let id = UUID()
    let author: PostAuthor
    let text: String

    init(_ author: PostAuthor, _ text: String) {
        self.author = author
        self.text = text
    }
}

/// 社群只在本次打开应用时共享这份展示状态，不关联本机训练日记。
@MainActor @Observable
final class CommunityPost: Identifiable {
    let id: String
    let author: PostAuthor
    let title: String
    let text: String
    let cover: TrainingCover?
    let scope: CommunityScope
    private let originalLikes: Int
    var comments: [PostComment]
    var liked = false
    var bookmarked = false

    var likes: Int { originalLikes + (liked ? 1 : 0) }
    var headline: String { title.isEmpty ? text : title }

    init(id: String = UUID().uuidString, author: PostAuthor, title: String, text: String,
         cover: TrainingCover?, previewScope: CommunityScope? = nil, likes: Int = 0,
         comments: [PostComment] = []) {
        self.id = id
        self.author = author
        self.title = title
        self.text = text
        self.cover = cover
        // 本人预览跟随发帖入口，预置故事按虚构作者的互关关系分区。
        scope = previewScope ?? (author.isMutual ? .friends : .community)
        originalLikes = likes
        self.comments = comments
    }

    @discardableResult
    func addComment(_ input: String, by author: PostAuthor) -> PostComment? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let comment = PostComment(author, text)
        comments.append(comment)
        return comment
    }
}

struct PostDraft {
    var title = ""
    var text = ""
    var cover: TrainingCover?

    var canPreview: Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    @MainActor func preview(by author: PostAuthor, in scope: CommunityScope) -> CommunityPost? {
        guard canPreview else { return nil }
        return CommunityPost(author: author, title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                             text: text.trimmingCharacters(in: .whitespacesAndNewlines),
                             cover: cover, previewScope: scope)
    }
}

extension CommunityPost {
    static var samples: [CommunityPost] {
        let nan = PostAuthor("阿南", avatar: "01")
        let he = PostAuthor("小禾", avatar: "03")
        let qiao = PostAuthor("乔乔", avatar: "04")
        let kai = PostAuthor("阿凯", avatar: "05")
        let chuan = PostAuthor("林川", avatar: "06")
        let lu = PostAuthor("露西", avatar: "07")
        let hao = PostAuthor("大浩", avatar: "02")
        let ye = PostAuthor("叶子", avatar: "08", isMutual: true)
        let ji = PostAuthor("吉米", avatar: "09", isMutual: true)
        let yu = PostAuthor("小鱼", avatar: "11")
        let yang = PostAuthor("杨杨", avatar: "12")
        let chen = PostAuthor("老陈", avatar: "10", isMutual: true)
        return [
            CommunityPost(id: "studio", author: nan, title: "窗边的一平米健身房",
                text: "早上把茶几往旁边挪了一点，正好铺开一张垫子。\n\n今天练了单臂划船和弯举。最后一组换了轻一点的重量，动作反而更稳了。练完正好晒到太阳，差点在垫子上睡着。\n\n你们在家都在哪儿练？",
                cover: .studio, likes: 12, comments: [
                    PostComment(he, "我也在客厅练，每次铺好垫子，猫就先躺上去了。"),
                    PostComment(kai, "阳台一角！我的哑铃平时还兼任门挡。"),
                    PostComment(qiao, "这束阳光太适合早练了。")
                ]),
            CommunityPost(id: "morning", author: he, title: "第一次不停下来跑完 5 公里",
                text: "上次跑到桥底就改走路了。今天出门时故意放慢了一点，跟着江边的路灯一盏一盏往前跑。\n\n过了桥，耳机里还有两首歌。等最后一首唱完，手表刚好震了一下。五公里，第一次全程没停！",
                cover: .river, likes: 86, comments: [PostComment(nan, "下次一起跑过第二座桥吧。")]),
            CommunityPost(id: "climb", author: qiao, title: "抱石，终于摸到顶了",
                text: "橙色这条线，我卡在最后两步整整三个晚上。今天换了只脚，先把重心移过去，伸手竟然就够到了。\n\n朋友只拍了这一张。平时总嫌她拍得慢，这次刚刚好。",
                cover: .climb, likes: 42, comments: [PostComment(he, "看你试过那么多次，隔着屏幕都替你开心。")]),
            CommunityPost(id: "swim", author: kai, title: "下班后，游了 800 米",
                text: "前四个来回一直在想白天没做完的事。游到一半，脑子里只剩换气和池底那条蓝线了。\n\n最后 100 米改成仰泳，慢慢看天色变暗。",
                cover: .pool, likes: 28),
            CommunityPost(id: "coast", author: chuan, title: "第七个弯，见到海了",
                text: "去程一路顶风，大家轮流带队。我跟在最后面数弯道，数到第七个弯，树林突然让开了一块。\n\n我们在观景台分了一袋橘子，回程竟然全是顺风。",
                cover: .coast, likes: 57),
            CommunityPost(id: "core", author: lu, title: "趁咖啡还在滴，练一会儿核心",
                text: "今天只有十分钟。厨房里煮着咖啡，我在窗边轮换着做了平板支撑和死虫式。\n\n一开始总忍不住抬头看计时器。后来索性把手机反扣，听着滴答声练完了。",
                cover: .core, likes: 19),
            CommunityPost(id: "court", author: hao, title: "球场亮灯前的最后一投",
                text: "好久没凑齐人了，今晚刚好能打三对三。说好先进五球就散，结果输了的那边总说再来一局。\n\n照片里的球弹框了。补篮进了，也算赢。",
                cover: .basketball, likes: 64),
            CommunityPost(id: "jog", author: ye, title: "边聊边跑，五公里",
                text: "约好六点在操场门口碰面。她还带了两根发绳，说上次看我跑到一半，一直在跟头发较劲。\n\n从第一圈就开始聊周末去哪儿，聊到操场亮灯。手表上刚好五公里，地方还没定下来。",
                cover: .jog, likes: 8, comments: [
                    PostComment(ji, "下次来球馆吧，拍子我带！"),
                    PostComment(chen, "明晚我也能赶上最后两圈。")
                ]),
            CommunityPost(id: "table", author: ji, title: "今晚球台见",
                text: "今天下班早，抢到了靠窗这张球台。两块球拍，一盒新球，都准备好了。\n\n上回说好打到十一分就换人，结果捡球的时间比打球还长。今晚咱们先试试能不能对拉十个？",
                cover: .table, likes: 6, comments: [PostComment(ye, "给我留那块红色的！")]),
            CommunityPost(id: "trail", author: ye, title: "翻过山脊，云在脚下",
                text: "雾大的时候连前面的人都快看不见了。我们干脆在岔路口停了一会儿，分完面包，风把雾吹开了。\n\n后面这段山脊走得特别慢。每走几十步，大家就又掏出了相机。",
                cover: .trail, likes: 14, comments: [PostComment(chen, "这段路看起来太舒服了。")]),
            CommunityPost(id: "shuttle", author: ji, title: "从接不到球，到连续对拉 20 拍",
                text: "这次和搭档约好，先不计分，看看一颗球能在空中待多久。\n\n第一个球打了三拍就落地，最后一次我们一起数到了二十。开心得比赢一局还大声。",
                cover: .badminton, likes: 12),
            CommunityPost(id: "stretch", author: ye, title: "把垫子搬到树下",
                text: "跑完没急着回去，找了块树荫坐下来拉伸。风一吹，树影也跟着在垫子上晃。\n\n下次得多带一张垫子。今天有人陪着我坐在草地上，起来时背后全是草。",
                cover: .stretch, likes: 9),
            CommunityPost(id: "coffee", author: chen, title: "骑到海边喝杯咖啡",
                text: "早上六点出发，沿着海边一直往东骑。过了灯塔，那家小店刚好开门。\n\n两辆车靠在栏杆上，我们坐着听了一整首歌的海浪。回程换我在前面挡风。",
                cover: .coffee, likes: 11, comments: [PostComment(ji, "下周日还走这条线吗？")]),
            CommunityPost(id: "boxing", author: yu, title: "拳馆里的一分钟",
                text: "第一次跟着铃声练沙袋，前半分钟打得特别起劲，后半分钟光顾着找节奏了。\n\n最后一轮我只练了前手直拳。听到几下清脆的声音，教练在旁边也笑了。",
                cover: .boxing, likes: 61),
            CommunityPost(id: "rope", author: yang, title: "一根跳绳，三首老歌",
                text: "从抽屉里翻出以前的跳绳，带去操场才发现手柄还缠着旧胶带。\n\n第一首歌磕磕绊绊，第二首开始能跟上鼓点，第三首终于又跳出了久违的交叉步。",
                cover: .rope, likes: 23),
            CommunityPost(id: "pull", author: chen, title: "我的第一个完整引体向上",
                text: "上个月还得借助弹力带。今天热完身，想试试自己能拉多高，没想到下巴真的过杠了。\n\n第二次只到一半，还是把第一次的视频看了八遍。",
                cover: .pull, likes: 18),
            CommunityPost(id: "tennis", author: nan, title: "练了半筐球，终于发进内角",
                text: "今天给自己定了个小目标，把发球落点放在内角。开始不是下网就是出界，后来把抛球放慢，终于连着进了三个。\n\n捡完球才发现，今天在底线站了快一个小时。",
                cover: .tennis, likes: 44)
        ]
    }
}
