import SwiftUI

struct MealPhoto: View {
    let dish: Dish

    var body: some View {
        Color.clear.overlay {
            GeometryReader { proxy in
                let side = max(proxy.size.width, proxy.size.height) * 1.025
                let index = dish.photo % 12
                Image(dish.photo < 12 ? "lymma-food-early" : "lymma-food-late")
                    .resizable().frame(width: side * 4, height: side * 3)
                    .offset(x: (proxy.size.width - side) / 2 - CGFloat(index % 4) * side,
                            y: (proxy.size.height - side) / 2 - CGFloat(index / 4) * side)
            }
        }
        .clipped()
        .accessibilityHidden(true)
    }
}

struct NutritionView: View {
    var inProfile = false
    @Environment(FrontendSession.self) private var session
    @Environment(\.dynamicTypeSize) private var size
    @State private var panel: Panel?

    private enum Panel: Identifiable {
        case goal, record, water, calendar, shopping, filters, catalog
        case entry(MealEntry), recipe(Dish)

        var id: String {
            switch self {
            case .entry(let entry): entry.id.uuidString
            case .recipe(let dish): dish.id
            case .goal: "goal"
            case .record: "record"
            case .water: "water"
            case .calendar: "calendar"
            case .shopping: "shopping"
            case .filters: "filters"
            case .catalog: "catalog"
            }
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                header
                IntakeSummary(total: session.food.total, goal: session.food.goal) { panel = .goal }
                logging
                records
                recommendation
                if !session.food.aiDailyMealRecommendations.isEmpty {
                    aiMealRecommendationsCard
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 18)
        }
        .background(Palette.homeCanvas.ignoresSafeArea())
        .navigationTitle(inProfile ? "饮食记录" : "")
        .toolbar(inProfile ? .visible : .hidden, for: .navigationBar)
        .task { await session.reloadMealsFromNutritionStore() }
        .sheet(item: $panel) { item in
            NavigationStack {
                sheetContent(item)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("关闭", systemImage: "xmark") { panel = nil }
                                .accessibilityIdentifier("closeFood")
                        }
                    }
            }
        }
    }

    @ViewBuilder private func sheetContent(_ item: Panel) -> some View {
        switch item {
        case .goal: IntakeGoalEditor(goal: session.food.goal)
        case .record: MealEditor(entry: MealEntry(slot: .current)) { panel = nil }
        case .entry(let entry): MealEditor(entry: entry, editing: true) { panel = nil }
        case .water: HydrationPlanEditor(plan: session.waterPlan)
        case .calendar: MealPlanner(servings: session.preferences.servings)
        case .shopping: ShoppingList()
        case .filters: MealFilters()
        case .catalog: RecipeList()
        case .recipe(let dish): RecipeDetail(dish: dish, servings: session.preferences.servings)
        }
    }

    private var header: some View {
        HStack {
            Text(session.food.records.contains { $0.base.kcal == nil } ? "已统计摄入" : "今日摄入").font(.title2.bold()).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 4)
            HStack(spacing: 0) {
                Button { panel = .calendar } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "calendar")
                        if size < .xxLarge { Text("排餐").font(.body.weight(.medium)) }
                    }
                    .padding(.horizontal, 14)
                    .frame(minWidth: 48, minHeight: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("排餐")
                .accessibilityIdentifier("mealPlanner")
                Divider().frame(height: 20)
                Button { panel = .shopping } label: {
                    Label("采购清单", systemImage: "basket").labelStyle(.iconOnly)
                        .frame(width: 54, height: 44).contentShape(Rectangle())
                }
                .accessibilityIdentifier("shopping")
            }
            .font(.title3)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .actionSurface()
        }
    }

    private var logging: some View {
        Button { panel = .record } label: {
            Label("记录", systemImage: "plus.circle")
        }
        .buttonStyle(PrimaryAction())
        .accessibilityIdentifier("recordMeal")
    }

    private var records: some View {
        VStack(spacing: 0) {
            // 两条常规餐食的高度，新增记录和大字号可自然扩展。
            VStack(spacing: 0) {
                if session.food.records.isEmpty {
                    Label("暂无餐食记录", systemImage: "fork.knife")
                        .font(.body).foregroundStyle(Palette.muted)
                        .accessibilityIdentifier("emptyMeals")
                } else {
                    mealRows
                }
            }
            .frame(maxWidth: .infinity, minHeight: 140)
            Divider()
            waterControls
        }
        .padding(.horizontal, 12)
        .background(Palette.group, in: .rect(cornerRadius: 20))
    }

    private var mealRows: some View {
        let meals = MealSlot.allCases.flatMap { slot in session.food.records.filter { $0.slot == slot } }
        return ForEach(meals) { entry in
            Button { panel = .entry(entry) } label: {
                HStack(spacing: 12) {
                    if let photo = entry.photos.first, let image = UIImage(data: photo.data) {
                        Image(uiImage: image).resizable().scaledToFill()
                            .frame(width: 58, height: 52)
                            .clipShape(.rect(cornerRadius: 12)).accessibilityHidden(true)
                    } else if let dish = entry.dish {
                        MealPhoto(dish: dish).frame(width: 58, height: 52)
                            .clipShape(.rect(cornerRadius: 12))
                    } else {
                        Image(systemName: "fork.knife").font(.title2).frame(width: 58, height: 52)
                            .background(Palette.homeCanvas, in: .rect(cornerRadius: 12))
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(entry.slot.label).font(.headline)
                        Text(entry.title).font(.subheadline).foregroundStyle(Palette.muted)
                            .lineLimit(size.isAccessibilitySize ? 3 : 2)
                        if size >= .xxLarge, entry.base.kcal != nil { Text("\(entry.amount.energy) 大卡") }
                    }
                    Spacer(minLength: 0)
                    if size < .xxLarge, entry.base.kcal != nil { Text("\(entry.amount.energy) 大卡").font(.body.weight(.medium)).fixedSize() }
                    Image(systemName: "chevron.right").font(.subheadline).foregroundStyle(Palette.muted)
                }
                .padding(.vertical, 9)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("logged." + (entry.dish?.id ?? entry.id.uuidString))
            if entry.id != meals.last?.id { Divider() }
        }
    }

    private var waterControls: some View {
        let stacked = size >= .xxLarge
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
        return layout {
            Button { panel = .water } label: {
                HStack(spacing: 12) {
                    WaterGlass(amount: session.food.water, plan: session.waterPlan, showsLevel: session.hasWaterPlan)
                        .frame(width: 58)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 4) {
                            Text("饮水").font(.headline)
                            Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(Palette.muted)
                        }
                        Text("\(session.food.water.formatted(.number.grouping(.never))) mL")
                            .font(.subheadline).foregroundStyle(Palette.muted).monospacedDigit()
                            .rollingNumber(session.food.water)
                    }
                }
                .frame(minHeight: 48).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("饮水计划")
            .accessibilityValue(Text(verbatim: "\(session.food.water) mL"))
            .accessibilityHint("设置每日目标和提醒时间")
            .accessibilityIdentifier("waterPlan")
            if !stacked { Spacer(minLength: 0) }
            HStack(spacing: 0) {
                Button { session.food.drink(250) } label: {
                    Text("+250 mL").font(.subheadline.weight(.semibold))
                        .frame(minHeight: 44).padding(.horizontal, 12)
                }
                .accessibilityIdentifier("water250")
                Menu {
                    Button("增加 500 mL") { session.food.drink(500) }
                    Button("撤销上次饮水") { session.food.undoDrink() }
                        .disabled(!session.food.hydration.hasDrink(on: .now))
                    Button("饮水计划") { panel = .water }
                } label: {
                    Image(systemName: "chevron.down").font(.subheadline.weight(.semibold))
                        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("更多饮水操作")
                .accessibilityIdentifier("waterMenu")
            }
            .buttonStyle(.plain)
            .actionSurface()
        }
        .padding(.vertical, 9)
    }

    private var recommendation: some View {
        @Bindable var session = session
        let slot = session.food.selectedSlot
        let dish = session.food.recommendation
        return VStack(spacing: 6) {
            Button {
                if let dish { panel = .recipe(dish) }
                else { panel = .catalog }
            } label: {
                let vertical = size >= .xxLarge
                let layout = vertical ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
                layout {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(dish == nil ? slot.label : slot.label + "推荐")
                            .font(.subheadline.weight(.medium)).foregroundStyle(Palette.muted)
                        if let dish {
                            Text(dish.name).font(.title3.bold()).fixedSize(horizontal: false, vertical: true)
                            Text("\(dish.minutes) 分钟 · \(dish.base.energy) 大卡").font(.subheadline)
                            Label(dish.warning, systemImage: "info.circle").font(.subheadline)
                                .foregroundStyle(Palette.muted)
                        } else {
                            Text("暂无推荐").font(.title3.bold())
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Group {
                        if let dish {
                            MealPhoto(dish: dish)
                        } else {
                            Color.secondary.opacity(0.06).overlay {
                                Image(systemName: "fork.knife.circle").font(.system(size: 46, weight: .light))
                                    .foregroundStyle(.tertiary)
                            }
                            .accessibilityHidden(true)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: vertical ? 186 : 138)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .background(Palette.group)
            .clipShape(.rect(cornerRadius: 20))
            .accessibilityIdentifier("mealRecommendation")
            .accessibilityHint(dish == nil ? "浏览菜谱库" : "查看菜谱")
            HStack {
                Menu {
                    Picker("推荐餐次", selection: $session.food.selectedSlot) {
                        ForEach(MealSlot.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                    Button("按当前时间") { session.food.selectedSlot = .current }
                } label: {
                    Label(slot.label, systemImage: "clock").frame(minHeight: 44)
                }
                .accessibilityIdentifier("mealSlot")
                Spacer()
                Button { panel = .filters } label: {
                    Label("筛选", systemImage: "slider.horizontal.3").frame(minHeight: 44)
                }
                .accessibilityIdentifier("foodFilters")
                Spacer()
                Button { panel = .catalog } label: {
                    Label("菜谱库", systemImage: "book").frame(minHeight: 44)
                }
                .accessibilityIdentifier("catalog")
            }
            .font(.subheadline.weight(.medium))
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .padding(.horizontal, 6)
        }
    }

    private var aiMealRecommendationsCard: some View {
        let meals = session.food.aiDailyMealRecommendations
        let total = session.food.aiMealsTotalNutrients
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Label("墨驰定制早中晚餐推荐", systemImage: "sparkles")
                    .font(.headline)
                Spacer(minLength: 4)
                if total.kcal != nil {
                    Text("共 \(total.energy) 大卡")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Palette.ink)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Palette.sun, in: Capsule())
                }
            }
            if total.kcal != nil {
                Text("三餐汇总：蛋白质 \(Nutrients.grams(total.protein)) · 碳水 \(Nutrients.grams(total.carbs)) · 脂肪 \(Nutrients.grams(total.fat))")
                    .font(.caption)
                    .foregroundStyle(Palette.muted)
            }
            ForEach(meals) { meal in
                let scaled = meal.dish.base.scaled(by: Double(meal.servings))
                VStack(alignment: .leading, spacing: 8) {
                    Button { panel = .recipe(meal.dish) } label: {
                        HStack(spacing: 12) {
                            MealPhoto(dish: meal.dish)
                                .frame(width: 54, height: 54)
                                .clipShape(.rect(cornerRadius: 12))
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 6) {
                                    Text(meal.slot.label)
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(HealthMetrics.berry)
                                        .padding(.horizontal, 6).padding(.vertical, 2)
                                        .background(HealthMetrics.berry.opacity(0.14), in: Capsule())
                                    Text(meal.dish.name)
                                        .font(.subheadline.weight(.semibold))
                                        .lineLimit(1)
                                }
                                Text("\(scaled.energy) 大卡 · \(meal.servings) 人份")
                                    .font(.caption.weight(.medium))
                                    .monospacedDigit()
                                Text("蛋白 \(Nutrients.grams(scaled.protein)) · 碳水 \(Nutrients.grams(scaled.carbs)) · 脂肪 \(Nutrients.grams(scaled.fat))")
                                    .font(.caption2)
                                    .foregroundStyle(Palette.muted)
                                    .lineLimit(2)
                            }
                            Spacer(minLength: 4)
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(Palette.muted)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    HStack {
                        Spacer()
                        Button {
                            var entry = MealEntry(meal.dish)
                            entry.slot = meal.slot
                            entry.grams = meal.dish.grams * meal.servings
                            session.saveMealEntryAndSync(entry)
                        } label: {
                            Label("记入今天", systemImage: "plus.circle.fill")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Palette.ink)
                                .padding(.horizontal, 10).padding(.vertical, 5)
                                .background(Palette.sun.opacity(0.9), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("logAIMeal." + meal.slot.rawValue)
                    }
                }
                .padding(12)
                .background(Palette.homeCanvas, in: .rect(cornerRadius: 16))
            }
        }
        .padding(14)
        .background(Palette.group, in: .rect(cornerRadius: 20))
        .accessibilityIdentifier("aiMealRecommendationsCard")
    }
}

private struct IntakeSummary: View {
    let total: Nutrients
    let goal: Int?
    let edit: () -> Void
    @ScaledMetric(relativeTo: .largeTitle) private var numberSize = 44.0
    @Environment(\.dynamicTypeSize) private var size

    private var energyReading: some View {
        let target = goal.map { "/" + String($0) } ?? ""
        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(total.energy).font(.system(size: numberSize, weight: .heavy, design: .rounded))
                    .rollingNumber(Int(total.energy))
                if goal != nil { Text(target).font(.title2.bold()) }
                Text("大卡").font(.headline)
            }
            .fixedSize()
            // 宽度不足时一起缩放，避免三个标签各自省略数字。
            Text(verbatim: total.energy + target + " 大卡")
                .font(.system(.title, design: .rounded, weight: .bold))
                .lineLimit(1).minimumScaleFactor(0.28)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button(action: edit) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    energyReading
                    Spacer(minLength: 4)
                    Image(systemName: "slider.horizontal.3").font(.body).fixedSize()
                }
                .contentShape(Rectangle())
                .frame(minHeight: 44)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("intakeGoal")
            .accessibilityLabel("今日摄入 \(total.energy) 大卡")
            .accessibilityValue(Text(verbatim: goal.map { "目标 " + String($0) + " 大卡" } ?? "未设置目标"))
            Capsule().fill(.white.opacity(0.22)).frame(height: 9)
                .overlay(alignment: .leading) {
                    if let goal, let energy = total.kcal {
                        GeometryReader { proxy in
                            Capsule().fill(Palette.sun)
                                .frame(width: proxy.size.width * min(1, energy / Double(goal)))
                        }
                    }
                }
                .accessibilityHidden(true)
            let vertical = size >= .xxLarge
            let layout = vertical ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
            layout {
                macro("蛋白质", total.protein)
                if !vertical { Divider().overlay(.white.opacity(0.16)) }
                macro("碳水", total.carbs)
                if !vertical { Divider().overlay(.white.opacity(0.16)) }
                macro("脂肪", total.fat)
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 18).padding(.vertical, 14)
        .background(Color(red: 0.115, green: 0.11, blue: 0.105), in: .rect(cornerRadius: 22))
    }

    private func macro(_ title: String, _ amount: Double?) -> some View {
        let vertical = size >= .xxLarge
        let layout = vertical ? AnyLayout(HStackLayout()) : AnyLayout(VStackLayout(spacing: 3))
        return layout {
            Text(title).font(.subheadline).foregroundStyle(.white.opacity(0.82))
            if vertical { Spacer() }
            Text(Nutrients.grams(amount)).font(.body.weight(.semibold)).monospacedDigit()
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}
