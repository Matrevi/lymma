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
    var today = Date.now
    @Environment(FrontendSession.self) private var session
    @Environment(\.dynamicTypeSize) private var size
    @Environment(\.scenePhase) private var phase
    @State private var backgroundDay: String?
    @State private var refreshID = UUID()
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
        let intake = IntakeHistory(endingAt: today, food: session.food).day(today)
        let title = intake.incomplete ? "已统计摄入" : "今日摄入"
        let loading = session.mealLoadState == .loading && intake.total.kcal == nil
        ScrollView {
            VStack(spacing: 14) {
                header(title)
                if loading {
                    ProgressView("正在读取摄入").frame(maxWidth: .infinity, minHeight: 110)
                } else {
                    IntakeSummary(title: title, total: intake.total, goal: session.food.goal) { panel = .goal }
                }
                if session.mealLoadState == .failed {
                    HStack {
                        Text("餐食记录未能同步").foregroundStyle(Palette.muted)
                        Spacer(minLength: 6)
                        Button("重试") {
                            Task { await session.reloadMealsFromNutritionStore(today: today) }
                        }
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("retryMeals")
                    }
                }
                logging
                records(intake)
                MealRecommendationCard(today: today, open: { panel = .recipe($0) },
                                       filters: { panel = .filters }, catalog: { panel = .catalog })
                let meals = session.food.dailyMealRecommendations(on: today)
                if !meals.isEmpty { aiMealRecommendationsCard(meals) }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 18)
        }
        .background(Palette.homeCanvas.ignoresSafeArea())
        .navigationTitle(inProfile ? "饮食记录" : "")
        .toolbar(inProfile ? .visible : .hidden, for: .navigationBar)
        .task(id: SportDates.key(today) + refreshID.uuidString) {
            await session.reloadMealsFromNutritionStore(today: today)
        }
        .onChange(of: phase) {
            if phase == .background {
                backgroundDay = SportDates.key(today)
            } else if phase == .active {
                // 跨日已有日期触发的读取；同日从后台回来也要刷新。
                if backgroundDay == SportDates.key(.now) { refreshID = UUID() }
                backgroundDay = nil
            }
        }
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
        case .entry(let entry):
            if entry.unloadedPhotoNames.isEmpty {
                MealEditor(entry: entry, editing: true) { panel = nil }
            } else {
                StoredMealEditor(entry: entry) { panel = nil }
            }
        case .water: HydrationPlanEditor(plan: session.waterPlan, today: today)
        case .calendar: MealPlanner(servings: session.preferences.servings)
        case .shopping: ShoppingList()
        case .filters: MealFilters()
        case .catalog: RecipeList()
        case .recipe(let dish): RecipeDetail(dish: dish, servings: session.preferences.servings)
        }
    }

    private func header(_ title: String) -> some View {
        let stacked = size.isAccessibilitySize
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout())
        return layout {
            Text(title).font(.title2.bold()).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            if !stacked { Spacer(minLength: 4) }
            HStack(spacing: 0) {
                NavigationLink(value: PhoneRoute.mealDay(today)) {
                    Label("摄入历史", systemImage: "clock.arrow.circlepath")
                        .labelStyle(.iconOnly).frame(width: 48, height: 44)
                }.accessibilityIdentifier("intakeHistory")
                Divider().frame(height: 20)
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
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var logging: some View {
        Button { panel = .record } label: {
            Label("记录", systemImage: "plus.circle")
        }
        .buttonStyle(PrimaryAction())
        .accessibilityIdentifier("recordMeal")
    }

    private func records(_ intake: IntakeHistory.Day) -> some View {
        let records = session.food.records(on: today)
        return VStack(spacing: 0) {
            VStack(spacing: 0) {
                if !records.isEmpty { mealRows(records) }
                if !intake.independentPortions.isEmpty {
                    if !records.isEmpty { Divider() }
                    IntakeBreakdown(intake: intake, compact: true, independentOnly: true)
                } else if records.isEmpty && session.mealLoadState == .ready {
                    Label("暂无餐食记录", systemImage: "fork.knife")
                        .font(.body).foregroundStyle(Palette.muted)
                        .accessibilityIdentifier("emptyMeals")
                }
            }
            .frame(maxWidth: .infinity, minHeight: intake.portions.isEmpty ? 0 : 140)
            Divider()
            waterControls
        }
        .padding(.horizontal, 12)
        .background(Palette.group, in: .rect(cornerRadius: 20))
    }

    private func mealRows(_ records: [MealEntry]) -> some View {
        let meals = MealSlot.allCases.flatMap { slot in records.filter { $0.slot == slot } }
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
        let amount = session.food.hydration.reading(on: today, endingAt: today)
        let label = amount.map { "\($0) mL" } ?? "—"
        let stacked = size >= .xxLarge
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
        return layout {
            Button { panel = .water } label: {
                HStack(spacing: 12) {
                    WaterGlass(amount: amount ?? 0, plan: session.waterPlan, showsLevel: amount != nil)
                        .frame(width: 58)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 4) {
                            Text("饮水").font(.headline)
                            Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(Palette.muted)
                        }
                        Text(verbatim: label)
                            .font(.subheadline).foregroundStyle(Palette.muted).monospacedDigit()
                            .rollingNumber(amount)
                    }
                }
                .frame(minHeight: 48).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("饮水计划")
            .accessibilityValue(Text(verbatim: label))
            .accessibilityHint("设置每日目标和提醒时间")
            .accessibilityIdentifier("waterPlan")
            if !stacked { Spacer(minLength: 0) }
            HStack(spacing: 0) {
                Button { session.food.addWater(250, today: today) } label: {
                    Text("+250 mL").font(.subheadline.weight(.semibold))
                        .frame(minHeight: 44).padding(.horizontal, 12)
                }
                .accessibilityIdentifier("water250")
                Menu {
                    Button("增加 500 mL") { session.food.addWater(500, today: today) }
                    Button("撤销上次饮水") { session.food.undoDrink(on: today) }
                        .disabled(!session.food.hydration.hasDrink(on: today))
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

    private func aiMealRecommendationsCard(_ meals: [ScheduledDish]) -> some View {
        let total = Nutrients.sum(meals.map { $0.dish.base.scaled(by: Double($0.servings)) })
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Label("今日排餐与推荐", systemImage: "sparkles")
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
                Text("蛋白质 \(Nutrients.grams(total.protein)) · 碳水 \(Nutrients.grams(total.carbs)) · 脂肪 \(Nutrients.grams(total.fat))")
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

/// 重启后列表只保留附件名。旧照片未读全时不开放保存，避免编辑文字时覆盖附件。
struct StoredMealEditor: View {
    let entry: MealEntry
    let finish: () -> Void
    @Environment(FrontendSession.self) private var session
    @State private var loaded: MealEntry?
    @State private var failed = false
    @State private var attempt = 0

    var body: some View {
        Group {
            if let loaded {
                MealEditor(entry: loaded, editing: true, finish: finish)
            } else if failed {
                ContentUnavailableView {
                    Label("未能读取这餐的照片", systemImage: "photo")
                } actions: {
                    Button("重试") { attempt += 1 }
                        .accessibilityIdentifier("retryMealPhotos")
                }
            } else {
                ProgressView("正在读取这餐的照片")
            }
        }
        .task(id: attempt) {
            guard loaded == nil else { return }
            failed = false
            do {
                let ready = try await session.mealForEditing(entry)
                guard !Task.isCancelled else { return }
                loaded = ready
            } catch {
                if !Task.isCancelled { failed = true }
            }
        }
        .onChange(of: ObjectIdentifier(session)) { finish() }
    }
}

private struct IntakeSummary: View {
    let title: String
    let total: Nutrients
    let goal: Int?
    let edit: () -> Void
    @ScaledMetric(relativeTo: .largeTitle) private var numberSize = 44.0
    @Environment(\.dynamicTypeSize) private var size

    private var energyReading: some View {
        let target = goal.map { "/" + String($0) } ?? ""
        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(verbatim: total.energy).font(.system(size: numberSize, weight: .heavy, design: .rounded))
                    .monospacedDigit()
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
            .accessibilityLabel(Text(verbatim: title + " " + total.energy + " 大卡"))
            .accessibilityValue(Text(verbatim: goal.map { "目标 " + String($0) + " 大卡" } ?? "未设置目标"))
            if let goal, goal > 0, let energy = total.kcal {
                Capsule().fill(.white.opacity(0.22)).frame(height: 9)
                    .overlay(alignment: .leading) {
                        GeometryReader { proxy in
                            Capsule().fill(Palette.sun)
                                .frame(width: proxy.size.width * min(1, energy / Double(goal)))
                        }
                    }
                    .accessibilityHidden(true)
            }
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
