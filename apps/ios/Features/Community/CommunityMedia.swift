import SwiftUI

enum TrainingCover: String, CaseIterable {
    case studio = "窗边训练", river = "江边晨跑", climb = "抱石", pool = "游泳"
    case coast = "海岸骑行", core = "平板支撑", basketball = "篮球", trail = "徒步"
    case badminton = "羽毛球", boxing = "拳击", rope = "跳绳", pull = "引体向上", tennis = "网球"
    case jog = "结伴夜跑", table = "乒乓球", coffee = "骑行小憩", stretch = "公园拉伸"

    var source: (name: String, tile: Int?) {
        switch self {
        case .jog: ("lymma-posts-friends", 0)
        case .table: ("lymma-posts-friends", 1)
        case .coffee: ("lymma-posts-friends", 2)
        case .stretch: ("lymma-posts-friends", 3)
        case .studio: ("lymma-studio", nil)
        case .river: ("lymma-posts-outdoor", 0)
        case .climb: ("lymma-posts-outdoor", 1)
        case .pool: ("lymma-posts-outdoor", 2)
        case .coast: ("lymma-posts-outdoor", 3)
        case .core: ("lymma-posts-movement", 0)
        case .basketball: ("lymma-posts-movement", 1)
        case .rope: ("lymma-posts-movement", 2)
        case .trail: ("lymma-posts-movement", 3)
        case .badminton: ("lymma-posts-court", 0)
        case .boxing: ("lymma-posts-court", 1)
        case .tennis: ("lymma-posts-court", 2)
        case .pull: ("lymma-posts-court", 3)
        }
    }

    var ratio: CGFloat {
        switch self {
        case .studio: 1.5
        case .river, .boxing, .basketball, .jog: 0.8
        case .climb, .badminton, .pull: 0.9
        case .coast, .tennis, .coffee: 1.15
        case .pool, .core, .trail, .table: 1.35
        case .rope, .stretch: 1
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
                        // 每张图集为两行两列，向内收一点，避免相邻照片露出细边。
                        let side = max(size.width, size.height) * 1.02
                        Image(source.name).resizable()
                            .frame(width: side * 2, height: side * 2)
                            .offset(x: (size.width - side) / 2 - CGFloat(tile % 2) * side,
                                    y: (size.height - side) / 2 - CGFloat(tile / 2) * side)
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
            if let avatar = author.avatar {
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
