import SwiftUI

/// 浏览推荐只更新本卡片的选择。记餐和排餐沿用现有的菜谱详情。
struct MealRecommendationCard: View {
    let today: Date
    let open: (Dish) -> Void
    let filters: () -> Void
    let catalog: () -> Void
    @Environment(FrontendSession.self) private var session
    @Environment(\.dynamicTypeSize) private var size
    @State private var index = 0

    var body: some View {
        @Bindable var session = session
        let slot = session.food.selectedSlot
        let options = session.food.recommendationOptions(on: today)
        let current = options.indices.contains(index) ? index : 0
        let dish = options.isEmpty ? nil : options[current]
        VStack(spacing: 6) {
            let controls = size.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                : AnyLayout(HStackLayout(spacing: 14))
            controls {
                Menu {
                    Picker("推荐餐次", selection: $session.food.selectedSlot) {
                        ForEach(MealSlot.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                    Button("按当前时间") { session.food.selectedSlot = .current }
                } label: {
                    HStack(spacing: 5) {
                        Text(slot.label + "推荐").font(.headline)
                        Image(systemName: "chevron.down").font(.caption.bold())
                    }
                    .frame(minHeight: 44)
                }
                .foregroundStyle(.primary)
                .accessibilityIdentifier("mealSlot")
                if !size.isAccessibilitySize { Spacer(minLength: 0) }
                if slot != .dinner {
                    Button("看晚餐") { session.food.selectedSlot = .dinner }
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("showDinner")
                }
                if options.count > 1 {
                    Button { index = (current + 1) % options.count } label: {
                        Label("换一道", systemImage: "arrow.triangle.2.circlepath").frame(minHeight: 44)
                    }
                    .accessibilityIdentifier("nextMealRecommendation")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .font(.subheadline.weight(.medium))
            .padding(.horizontal, 4)

            Button {
                if let dish { open(dish) } else { filters() }
            } label: {
                if let dish {
                    details(dish)
                } else {
                    HStack(spacing: 12) {
                        Image(systemName: "slider.horizontal.3").font(.title2)
                        VStack(alignment: .leading, spacing: 5) {
                            Text("没有符合条件的" + slot.label).font(.headline)
                            Text("调整筛选条件").font(.subheadline).foregroundStyle(Palette.muted)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").foregroundStyle(Palette.muted)
                    }
                    .padding(18).contentShape(Rectangle())
                }
            }
            .buttonStyle(.plain)
            .background(Palette.group)
            .clipShape(.rect(cornerRadius: 20))
            .accessibilityIdentifier("mealRecommendation")
            .accessibilityLabel(accessibilityTitle(dish, slot: slot))
            .accessibilityHint(dish == nil ? "调整饮食筛选" : "查看食材与做法")

            HStack(spacing: 18) {
                Button(action: filters) {
                    Label("筛选", systemImage: "slider.horizontal.3").frame(minHeight: 44)
                }
                .accessibilityIdentifier("foodFilters")
                Spacer(minLength: 0)
                Button(action: catalog) {
                    Label("菜谱库", systemImage: "book").frame(minHeight: 44)
                }
                .accessibilityIdentifier("catalog")
            }
            .font(.subheadline.weight(.medium))
            .padding(.horizontal, 5)
        }
        .onChange(of: options.map(\.id)) { index = 0 }
        .onChange(of: slot) { index = 0 }
    }

    private func details(_ dish: Dish) -> some View {
        let vertical = size >= .xxLarge
        let layout = vertical ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
        return layout {
            VStack(alignment: .leading, spacing: 7) {
                Text(dish.name).font(.title3.bold())
                Text("每份 \(dish.base.energy) 大卡").font(.subheadline.weight(.semibold))
                Text("蛋白质 \(Nutrients.grams(dish.base.protein))").font(.subheadline)
                Label("\(dish.minutes) 分钟", systemImage: "clock")
                Label(dish.warning, systemImage: "info.circle")
                    .foregroundStyle(Palette.muted)
            }
            .font(.subheadline)
            .fixedSize(horizontal: false, vertical: true)
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            MealPhoto(dish: dish)
                .frame(maxWidth: .infinity, minHeight: vertical ? 186 : 164)
        }
        .contentShape(Rectangle())
    }

    private func accessibilityTitle(_ dish: Dish?, slot: MealSlot) -> String {
        guard let dish else { return "没有符合条件的\(slot.label)，调整筛选条件" }
        return "\(slot.label)推荐，\(dish.name)，每份 \(dish.base.energy) 大卡，蛋白质 \(Nutrients.grams(dish.base.protein))，\(dish.minutes) 分钟，\(dish.warning)"
    }
}
