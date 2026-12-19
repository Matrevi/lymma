import SwiftUI

enum TrainingCover: String, CaseIterable {
    case studio = "窗边训练", river = "江边晨跑", climb = "抱石", pool = "游泳"
    case coast = "海岸骑行", core = "平板支撑", basketball = "篮球", trail = "徒步"
    case badminton = "羽毛球", boxing = "拳击", rope = "跳绳", pull = "引体向上", tennis = "网球"
    case jog = "结伴夜跑", table = "乒乓球", coffee = "骑行小憩", stretch = "公园拉伸"
    case sprinter = "接力训练", climber = "定线", sprint = "短跑", boulder = "攀岩"

    case spikes = "接力棒", blocks = "起跑器", chalk = "镁粉", gym = "岩馆"
    case nightRun = "滨江夜跑", rain = "雨后慢跑", descent = "山路骑行", bike = "公路车"
    case rally = "球台对练", shuttle = "羽球拍", bell = "壶铃", push = "俯卧撑"

    struct Source {
        let name: String
        let tile: Int?
        var columns = 2
        var rows = 2

        static func circle(_ tile: Int) -> Self {
            Self(name: "lymma-posts-circles", tile: tile, columns: 4, rows: 3)
        }
    }

    var source: Source {
        switch self {
        case .spikes: .circle(0)
        case .blocks: .circle(1)
        case .chalk: .circle(2)
        case .gym: .circle(3)
        case .nightRun: .circle(4)
        case .rain: .circle(5)
        case .descent: .circle(6)
        case .bike: .circle(7)
        case .rally: .circle(8)
        case .shuttle: .circle(9)
        case .bell: .circle(10)
        case .push: .circle(11)
        case .sprinter: .init(name: "lymma-posts-athletes", tile: 0)
        case .climber: .init(name: "lymma-posts-athletes", tile: 1)
        case .sprint: .init(name: "lymma-posts-athletes", tile: 2)
        case .boulder: .init(name: "lymma-posts-athletes", tile: 3)
        case .jog: .init(name: "lymma-posts-friends", tile: 0)
        case .table: .init(name: "lymma-posts-friends", tile: 1)
        case .coffee: .init(name: "lymma-posts-friends", tile: 2)
        case .stretch: .init(name: "lymma-posts-friends", tile: 3)
        case .studio: .init(name: "lymma-studio", tile: nil)
        case .river: .init(name: "lymma-posts-outdoor", tile: 0)
        case .climb: .init(name: "lymma-posts-outdoor", tile: 1)
        case .pool: .init(name: "lymma-posts-outdoor", tile: 2)
        case .coast: .init(name: "lymma-posts-outdoor", tile: 3)
        case .core: .init(name: "lymma-posts-movement", tile: 0)
        case .basketball: .init(name: "lymma-posts-movement", tile: 1)
        case .rope: .init(name: "lymma-posts-movement", tile: 2)
        case .trail: .init(name: "lymma-posts-movement", tile: 3)
        case .badminton: .init(name: "lymma-posts-court", tile: 0)
        case .boxing: .init(name: "lymma-posts-court", tile: 1)
        case .tennis: .init(name: "lymma-posts-court", tile: 2)
        case .pull: .init(name: "lymma-posts-court", tile: 3)
        }
    }

    var ratio: CGFloat {
        switch self {
        case .studio: 1.5
        case .river, .boxing, .basketball, .jog, .rain, .bell: 0.8
        case .climb, .badminton, .pull, .sprinter, .climber, .spikes, .gym, .rally: 0.9
        case .coast, .tennis, .coffee, .chalk, .nightRun, .shuttle: 1.15
        case .pool, .core, .trail, .table, .blocks, .descent, .push: 1.35
        case .rope, .stretch, .sprint, .boulder, .bike: 1
        }
    }
}

struct PostPhoto: View {
    let cover: TrainingCover
    var square = false

    var body: some View {
        Color.clear.aspectRatio(square ? 1 : cover.ratio, contentMode: .fit)
            .overlay {
                GeometryReader { proxy in
                    let source = cover.source
                    let size = proxy.size
                    if let tile = source.tile {
                        // 以正方形单格定位，向内收一点，避免相邻照片露出细边。
                        let side = max(size.width, size.height) * 1.02
                        Image(source.name).resizable()
                            .frame(width: side * CGFloat(source.columns), height: side * CGFloat(source.rows))
                            .offset(x: (size.width - side) / 2 - CGFloat(tile % source.columns) * side,
                                    y: (size.height - side) / 2 - CGFloat(tile / source.columns) * side)
                    } else {
                        Image(source.name).resizable().scaledToFill()
                            .frame(width: size.width, height: size.height)
                    }
                }
            }
            .clipped()
            .allowsHitTesting(false)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(cover.rawValue)
    }
}

struct PostAvatar: View {
    let author: PostAuthor
    var size: CGFloat = 24

    var body: some View {
        Group {
            if author.isLocal {
                ProfileAvatar(size: size)
            } else if let portrait = author.portrait {
                PostPhoto(cover: portrait, square: true)
            } else if let avatar = author.avatar {
                Image("avatar-community-\(avatar)").resizable().scaledToFill()
            } else {
                ExercisePhoto(exercise: .raise, portrait: true)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// 帖子配图：优先显示本人照片（多张可左右翻页），否则显示内置示例图。
struct PostMedia: View {
    let post: CommunityPost
    var paged = false

    var body: some View {
        if let first = post.photos.first {
            let ratio = min(max(first.size.width / max(first.size.height, 1), 0.75), 1.33)
            Color.clear.aspectRatio(ratio, contentMode: .fit)
                .overlay {
                    if paged && post.photos.count > 1 {
                        TabView {
                            ForEach(Array(post.photos.enumerated()), id: \.offset) { _, image in
                                Image(uiImage: image).resizable().scaledToFill()
                            }
                        }
                        .tabViewStyle(.page)
                    } else {
                        Image(uiImage: first).resizable().scaledToFill()
                    }
                }
                .clipped()
                .overlay(alignment: .topTrailing) {
                    if !paged && post.photos.count > 1 {
                        Image(systemName: "square.on.square.fill")
                            .font(.caption).foregroundStyle(.white).padding(8)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(post.photos.count) 张照片")
        } else if let cover = post.cover {
            PostPhoto(cover: cover)
        }
    }
}
