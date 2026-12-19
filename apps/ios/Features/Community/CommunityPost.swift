import SwiftUI

enum CommunityScope: String, CaseIterable, Codable {
    case following = "关注", recommended = "推荐", circles = "圈子"

    init(from decoder: Decoder) throws {
        let value = try decoder.singleValueContainer()
        switch try value.decode(String.self) {
        case "好友", Self.following.rawValue: self = .following
        case "社区", Self.recommended.rawValue: self = .recommended
        case Self.circles.rawValue: self = .circles
        default: throw DecodingError.dataCorruptedError(in: value, debugDescription: "未知的社群分区")
        }
    }
}

/// 目录本身不接收投稿，只有选定的圈子才是发帖去向。
enum CommunityFeed: Hashable {
    case following, recommended, circle(TrainingCircle)

    var destination: String {
        switch self {
        case .following: "关注动态"
        case .recommended: "推荐"
        case .circle(let circle): circle.title
        }
    }
}

extension PhoneAccount {
    func author(nickname: String) -> PostAuthor {
        PostAuthor(identity != nil && !nickname.isEmpty ? nickname : "我")
    }
}

/// 帖子的可见范围。私密帖只出现在「我的帖子」里。
enum PostVisibility: String, CaseIterable {
    case everyone = "全部可见", friends = "朋友可见", privateOnly = "私密"

    var symbol: String {
        switch self {
        case .everyone: "globe"
        case .friends: "person.2"
        case .privateOnly: "lock"
        }
    }
}

struct PostAuthor: Hashable {
    let name: String
    let avatar: String?
    let portrait: TrainingCover?
    var isLocal: Bool { avatar == nil && portrait == nil }

    init(_ name: String, avatar: String? = nil, portrait: TrainingCover? = nil) {
        self.name = name
        self.avatar = avatar
        self.portrait = portrait
    }

    static let ye = PostAuthor("叶子", avatar: "08")
    static let ji = PostAuthor("吉米", avatar: "09")
    static let chen = PostAuthor("老陈", avatar: "10")
}

extension FrontendSession {
    func posts(in feed: CommunityFeed, bookmarksOnly: Bool = false) -> [CommunityPost] {
        posts.filter { post in
            guard post.visibility != .privateOnly else { return false }
            guard !bookmarksOnly || post.bookmarked else { return false }
            switch feed {
            case .following:
                return post.author.isLocal ? post.feed == .following : followedAuthors.contains(post.author)
            case .recommended:
                return post.feed == .recommended
            case .circle(let circle):
                return post.circle == circle
            }
        }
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
    /// 本人从相册或相机选的照片，仅保存在内存里。
    let photos: [UIImage]
    let feed: CommunityFeed
    let circle: TrainingCircle?
    private let originalLikes: Int
    var comments: [PostComment]
    var liked = false
    var bookmarked = false
    var visibility: PostVisibility

    var likes: Int { originalLikes + (liked ? 1 : 0) }
    var headline: String { title.isEmpty ? text : title }

    init(id: String = UUID().uuidString, author: PostAuthor, title: String, text: String,
         cover: TrainingCover?, photos: [UIImage] = [], feed: CommunityFeed = .recommended,
         alsoIn circle: TrainingCircle? = nil, likes: Int = 0, comments: [PostComment] = [],
         visibility: PostVisibility = .everyone) {
        self.id = id
        self.author = author
        self.title = title
        self.text = text
        self.cover = cover
        self.photos = photos
        self.feed = feed
        // 预置故事在不同入口共用同一实例。用户选用的配图不决定发布去向。
        if case .circle(let destination) = feed { self.circle = destination }
        else { self.circle = circle }
        originalLikes = likes
        self.comments = comments
        self.visibility = visibility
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
    var photos: [UIImage] = []
    var visibility = PostVisibility.everyone

    var canPreview: Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !photos.isEmpty }

    @MainActor func preview(by author: PostAuthor, in feed: CommunityFeed) -> CommunityPost? {
        guard canPreview else { return nil }
        return CommunityPost(author: author, title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                             text: text.trimmingCharacters(in: .whitespacesAndNewlines),
                             cover: cover, photos: photos, feed: feed, visibility: visibility)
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
        let ye = PostAuthor.ye
        let ji = PostAuthor.ji
        let yu = PostAuthor("小鱼", avatar: "11")
        let yang = PostAuthor("杨杨", avatar: "12")
        let chen = PostAuthor.chen
        let che = PostAuthor("林澈", portrait: .sprinter)
        let ning = PostAuthor("夏宁", portrait: .climber)
        return [
            CommunityPost(id: "studio", author: nan, title: "窗边的一平米健身房",
                text: "早上把茶几往旁边挪了一点，正好铺开一张垫子。\n\n今天练了单臂划船和弯举。最后一组换了轻一点的重量，动作反而更稳了。练完正好晒到太阳，差点在垫子上睡着。\n\n你们在家都在哪儿练？",
                cover: .studio, alsoIn: .strength, likes: 12, comments: [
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
                cover: .coast, alsoIn: .cycling, likes: 57),
            CommunityPost(id: "core", author: lu, title: "趁咖啡还在滴，练一会儿核心",
                text: "今天只有十分钟。厨房里煮着咖啡，我在窗边轮换着做了平板支撑和死虫式。\n\n一开始总忍不住抬头看计时器。后来索性把手机反扣，听着滴答声练完了。",
                cover: .core, alsoIn: .strength, likes: 19),
            CommunityPost(id: "court", author: hao, title: "球场亮灯前的最后一投",
                text: "好久没凑齐人了，今晚刚好能打三对三。说好先进五球就散，结果输了的那边总说再来一局。\n\n照片里的球弹框了。补篮进了，也算赢。",
                cover: .basketball, likes: 64),
            CommunityPost(id: "jog", author: ye, title: "边聊边跑，五公里",
                text: "约好六点在操场门口碰面。她还带了两根发绳，说上次看我跑到一半，一直在跟头发较劲。\n\n从第一圈就开始聊周末去哪儿，聊到操场亮灯。手表上刚好五公里，地方还没定下来。",
                cover: .jog, feed: .following, alsoIn: .running, likes: 8, comments: [
                    PostComment(ji, "下次来球馆吧，拍子我带！"),
                    PostComment(chen, "明晚我也能赶上最后两圈。")
                ]),
            CommunityPost(id: "table", author: ji, title: "今晚球台见",
                text: "今天下班早，抢到了靠窗这张球台。两块球拍，一盒新球，都准备好了。\n\n上回说好打到十一分就换人，结果捡球的时间比打球还长。今晚咱们先试试能不能对拉十个？",
                cover: .table, feed: .following, alsoIn: .racket, likes: 6, comments: [PostComment(ye, "给我留那块红色的！")]),
            CommunityPost(id: "trail", author: ye, title: "翻过山脊，云在脚下",
                text: "雾大的时候连前面的人都快看不见了。我们干脆在岔路口停了一会儿，分完面包，风把雾吹开了。\n\n后面这段山脊走得特别慢。每走几十步，大家就又掏出了相机。",
                cover: .trail, feed: .following, likes: 14, comments: [PostComment(chen, "这段路看起来太舒服了。")]),
            CommunityPost(id: "shuttle", author: ji, title: "从接不到球，到连续对拉 20 拍",
                text: "这次和搭档约好，先不计分，看看一颗球能在空中待多久。\n\n第一个球打了三拍就落地，最后一次我们一起数到了二十。开心得比赢一局还大声。",
                cover: .badminton, feed: .following, alsoIn: .racket, likes: 12),
            CommunityPost(id: "stretch", author: ye, title: "把垫子搬到树下",
                text: "跑完没急着回去，找了块树荫坐下来拉伸。风一吹，树影也跟着在垫子上晃。\n\n下次得多带一张垫子。今天有人陪着我坐在草地上，起来时背后全是草。",
                cover: .stretch, feed: .following, alsoIn: .running, likes: 9),
            CommunityPost(id: "coffee", author: chen, title: "骑到海边喝杯咖啡",
                text: "早上六点出发，沿着海边一直往东骑。过了灯塔，那家小店刚好开门。\n\n两辆车靠在栏杆上，我们坐着听了一整首歌的海浪。回程换我在前面挡风。",
                cover: .coffee, feed: .following, alsoIn: .cycling, likes: 11, comments: [PostComment(ji, "下周日还走这条线吗？")]),
            CommunityPost(id: "boxing", author: yu, title: "拳馆里的一分钟",
                text: "第一次跟着铃声练沙袋，前半分钟打得特别起劲，后半分钟光顾着找节奏了。\n\n最后一轮我只练了前手直拳。听到几下清脆的声音，教练在旁边也笑了。",
                cover: .boxing, likes: 61),
            CommunityPost(id: "rope", author: yang, title: "一根跳绳，三首老歌",
                text: "从抽屉里翻出以前的跳绳，带去操场才发现手柄还缠着旧胶带。\n\n第一首歌磕磕绊绊，第二首开始能跟上鼓点，第三首终于又跳出了久违的交叉步。",
                cover: .rope, likes: 23),
            CommunityPost(id: "pull", author: chen, title: "我的第一个完整引体向上",
                text: "上个月还得借助弹力带。今天热完身，想试试自己能拉多高，没想到下巴真的过杠了。\n\n第二次只到一半，还是把第一次的视频看了八遍。",
                cover: .pull, feed: .following, alsoIn: .strength, likes: 18),
            CommunityPost(id: "tennis", author: nan, title: "练了半筐球，终于发进内角",
                text: "今天给自己定了个小目标，把发球落点放在内角。开始不是下网就是出界，后来把抛球放慢，终于连着进了三个。\n\n捡完球才发现，今天在底线站了快一个小时。",
                cover: .tennis, alsoIn: .racket, likes: 44),
            CommunityPost(id: "sprint", author: che, title: "今天只跑了直道",
                text: "起跑器往前挪了半格。第一趟还有点别扭，第二趟终于没抢着抬头。\n\n收队前和队友对着手机看慢放，才发现这次头十步，我们几乎踩在同一个拍子上。",
                cover: .sprint, feed: .circle(.sprint), likes: 72, comments: [PostComment(ye, "下一场接力你跑第几棒？")]),
            CommunityPost(id: "relay", author: che, title: "交接棒，终于没回头",
                text: "搭档这周刚归队。以前每次听到他喊，我总忍不住回头看一眼。今天练到最后一趟，手一伸，棒就落进来了。\n\n他笑我跑得太急，差点忘了停。",
                cover: .sprinter, feed: .circle(.sprint), likes: 38),
            CommunityPost(id: "boulder", author: ning, title: "换个落脚点，过了紫线",
                text: "第三次从同一个地方掉下来的时候，我坐在垫子上歇了好一会儿。再抬头，才看见左边还藏着一个很小的脚点。\n\n换脚之后，够了两晚上的那只手点就在眼前。",
                cover: .boulder, feed: .circle(.climb), likes: 59, comments: [PostComment(qiao, "原来在转角那里！我也卡在这一步。")]),
            CommunityPost(id: "route", author: ning, title: "这次换我来定线",
                text: "每次新线出来，大家都抢着上墙。今天第一次跟着师傅摆点，才知道一只手点转半圈，整段动作就变了。\n\n开馆后坐在旁边看了半小时，已经有人走出了我没想过的路线。",
                cover: .climber, feed: .circle(.climb), likes: 31),
            CommunityPost(id: "spikes", author: yang, title: "第一次跑第二棒，鞋带系了两遍",
                text: "集合才知道今天让我跑第二棒。站在接力区听见后面有人喊，脑子里背好的口令全忘了。\n\n好在棒稳稳到了手里。跑完回去找队友，大家都在看我的新鞋。",
                cover: .spikes, feed: .circle(.sprint), likes: 15, comments: [PostComment(che, "远远就能认出来，亮得像两颗柠檬。")]),
            CommunityPost(id: "blocks", author: che, title: "六点的第一道",
                text: "清晨到得早，整个看台只有一只猫。把起跑器摆好，借着斜过来的阳光，正好能从影子里看到自己出发时的姿势。",
                cover: .blocks, feed: .circle(.sprint), likes: 46),
            CommunityPost(id: "chalk", author: qiao, title: "每次出发前，先看一遍脚点",
                text: "以前一上墙就只顾着找手点。今天站在垫子上，一边搓镁粉一边看别人怎么换脚。\n\n记住三个落脚的地方，再上去，第一次没在中途停下来问路。",
                cover: .chalk, feed: .circle(.climb), likes: 27),
            CommunityPost(id: "gym", author: hao, title: "第一次进岩馆，待到关门",
                text: "本来约好去打球，球场下雨，临时跟朋友进了旁边的岩馆。到家才发现，手机里全是同一面墙的照片，连一张合影都没拍。",
                cover: .gym, feed: .circle(.climb), likes: 12),
            CommunityPost(id: "riverside", author: he, title: "今天的配速由聊天决定",
                text: "第一次跟夜跑团出门，怕自己掉队，提前到了半小时。领跑的姐姐一路聊到江边，故事还没讲完，折返点已经到了。",
                cover: .nightRun, feed: .circle(.running), likes: 24),
            CommunityPost(id: "rain", author: kai, title: "雨停了，再绕公园一圈",
                text: "在门口等雨停，差点打道回府。路灯亮起来之后，树下的路像铺了一层金箔。今晚没开计时，慢慢绕了一圈。",
                cover: .rain, feed: .circle(.running), likes: 17),
            CommunityPost(id: "pass", author: chuan, title: "山口再见，等到了全队",
                text: "爬坡的时候我们各骑各的，先到的人就在山口摆好相机。最后一辆车露头，刚好云也散开。回去翻照片，最喜欢这一张。",
                cover: .descent, feed: .circle(.cycling), likes: 41),
            CommunityPost(id: "bike", author: yu, title: "旧车换了新把带",
                text: "周六把车推到楼下，擦干净车架，终于换掉了磨破的把带。原本只想骑到街口试试，结果沿河骑到了桥的另一头。",
                cover: .bike, feed: .circle(.cycling), likes: 16),
            CommunityPost(id: "rally", author: hao, title: "和爸爸又打了一场",
                text: "小时候接不住他发的球。今天在老球馆连打了三局，最后总算猜到他要往哪个角落发了。下回轮到我带拍子。",
                cover: .rally, feed: .circle(.racket), likes: 21),
            CommunityPost(id: "shuttlecock", author: yang, title: "新搭档的第一场双打",
                text: "第一局两个人都冲着同一个球跑。第二局约好谁接就喊一声，终于能连着打上好几个回合。已经约好下周再来。",
                cover: .shuttle, feed: .circle(.racket), likes: 13),
            CommunityPost(id: "bell", author: lu, title: "客厅多了一只壶铃",
                text: "朋友搬家，把壶铃留给了我。今天第一次拿它做硬拉，练完就放在窗边，和弹力带一块儿晒太阳。",
                cover: .bell, feed: .circle(.strength), likes: 26),
            CommunityPost(id: "push", author: kai, title: "从桌边练到了地垫上",
                text: "最开始我扶着书桌练俯卧撑，后来换成沙发扶手。今早在垫子上试了一次，竟然自己推起来了。赶紧给一起练的朋友发了条语音。",
                cover: .push, feed: .circle(.strength), likes: 32)
        ]
    }
}
