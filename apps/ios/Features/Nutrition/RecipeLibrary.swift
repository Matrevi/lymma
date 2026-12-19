import SwiftUI

struct MealFilters: View {
    @Environment(FrontendSession.self) private var session

    var body: some View {
        @Bindable var session = session
        Form {
            Section("饮食选择") {
                Toggle("纯素", isOn: $session.food.filters.veganOnly)
                TextField("不吃的食材，用逗号分隔", text: $session.food.filters.avoiding)
                    .accessibilityIdentifier("avoidIngredients")
            }
            Section("时间与厨具") {
                Picker("最多用时", selection: $session.food.filters.minutes) {
                    Text("不限").tag(0)
                    ForEach([5, 10, 15, 20], id: \.self) { Text("\($0) 分钟").tag($0) }
                }
                Picker("厨具", selection: $session.food.filters.tools) {
                    Text("不限").tag("")
                    ForEach(Set(Dish.catalog.map(\.tools)).sorted(), id: \.self) { Text($0).tag($0) }
                }
            }
            Section {
                ForEach(FoodLimit.allCases, id: \.self) { item in
                    Toggle(item.label, isOn: Binding {
                        session.food.filters.excluded.contains(item)
                    } set: { excluded in
                        if excluded { session.food.filters.excluded.insert(item) }
                        else { session.food.filters.excluded.remove(item) }
                    })
                    .accessibilityIdentifier("exclude." + item.rawValue)
                }
            } header: {
                Text("排除食材")
            } footer: {
                Text("仅按已列配料筛选。请核对包装、调料及可能的交叉接触。")
            }
        }
        .navigationTitle("饮食筛选")
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear { session.syncFoodFiltersToNutritionStore() }
    }
}

struct RecipeList: View {
    @Environment(FrontendSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    var onSelect: ((Dish) -> Void)?
    @State private var query = ""
    @State private var slot: MealSlot?

    var body: some View {
        let dishes = session.food.choices(for: slot).filter { dish in
            query.isEmpty || dish.name.contains(query) || dish.ingredients.contains { $0.name.contains(query) }
        }
        List {
            Picker("餐次", selection: $slot) {
                Text("全部").tag(nil as MealSlot?)
                ForEach(MealSlot.allCases, id: \.self) { Text($0.label).tag(Optional($0)) }
            }
            if dishes.isEmpty {
                ContentUnavailableView("没有匹配的菜谱", systemImage: "fork.knife",
                                       description: Text("已保留排除项，请调整搜索或筛选。"))
            }
            ForEach(dishes) { dish in
                if let onSelect {
                    Button {
                        onSelect(dish)
                        dismiss()
                    } label: { DishLabel(dish: dish) }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("pick." + dish.id)
                } else {
                    NavigationLink {
                        RecipeDetail(dish: dish, servings: session.preferences.servings)
                    } label: { DishLabel(dish: dish) }
                    .accessibilityIdentifier("dish." + dish.id)
                }
            }
        }
        .searchable(text: $query, prompt: "搜索菜名或食材")
        .navigationTitle("菜谱库")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                NavigationLink { MealFilters() } label: {
                    Label("筛选", systemImage: "slider.horizontal.3")
                }
            }
        }
    }
}

struct DishLabel: View {
    let dish: Dish

    var body: some View {
        HStack(spacing: 12) {
            MealPhoto(dish: dish)
                .frame(width: 66, height: 66).clipShape(.rect(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 4) {
                Text(dish.name).font(.headline)
                Text("\(dish.minutes) 分钟 · \(dish.base.energy) 大卡").font(.subheadline)
                Text(dish.warning).font(.subheadline).foregroundStyle(Palette.muted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}

struct RecipeDetail: View {
    let dish: Dish
    @State var servings: Int
    @Environment(FrontendSession.self) private var session
    @Environment(\.dynamicTypeSize) private var size
    @State private var plan: ScheduledDish?
    @State private var recording = false
    @State private var feedback = ""

    var body: some View {
        List {
            Section {
                MealPhoto(dish: dish)
                    .frame(height: 200).listRowInsets(EdgeInsets())
                Label(dish.warning, systemImage: "info.circle")
                LabeledContent("用时", value: "\(dish.minutes) 分钟 · \(dish.tools)")
                LabeledContent("每份", value: "\(dish.base.energy) 大卡")
                Text("蛋白质 \(Nutrients.grams(dish.base.protein)) · 碳水 \(Nutrients.grams(dish.base.carbs)) · 脂肪 \(Nutrients.grams(dish.base.fat))")
                    .foregroundStyle(Palette.muted).font(.subheadline)
            } footer: {
                Text("按菜谱配料估算，请另核对包装和调料。")
            }
            Section("食材") {
                Stepper("\(servings) 人份", value: $servings, in: PhonePreferences.portionRange)
                ForEach(dish.ingredients) { item in
                    LabeledContent(item.name, value: "\(item.grams * servings) 克 · \(item.basis)")
                }
            }
            Section("做法") { Text(dish.directions) }
        }
        .navigationTitle(dish.name)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 8) {
                if !feedback.isEmpty { Text(feedback).font(.subheadline) }
                let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout())
                layout {
                    Button("加入排餐") {
                        plan = ScheduledDish(dish: dish, day: 0, servings: servings)
                    }
                    .accessibilityIdentifier("planRecipe")
                    .modifier(FloatingAction())
                    Button("记入今天") { recording = true }
                        .buttonStyle(PrimaryAction())
                        .accessibilityIdentifier("recordRecipe")
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            .background(.background)
        }
        .sheet(item: $plan) { draft in
            ScheduleForm(plan: draft) { feedback = "已加入排餐" }
        }
        .sheet(isPresented: $recording) {
            NavigationStack {
                MealEditor(entry: MealEntry(dish)) {
                    feedback = "已记入今天"
                    recording = false
                }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("取消") { recording = false }
                    }
                }
            }
        }
    }
}
