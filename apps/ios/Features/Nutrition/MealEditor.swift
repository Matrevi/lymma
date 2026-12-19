import SwiftUI

struct IntakeGoalEditor: View {
    @Environment(FrontendSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var input: String

    init(goal: Int?) {
        _input = State(initialValue: goal.map(String.init) ?? "")
    }

    var body: some View {
        let goal = Int(input)
        Form {
            Section("每日摄入目标") {
                HStack {
                    TextField("目标", text: $input)
                        .keyboardType(.numberPad).accessibilityIdentifier("goalInput")
                    Text("大卡")
                }
                if !input.isEmpty && (goal ?? 0) <= 0 { Text("请输入正整数").foregroundStyle(.red) }
                Button("清除目标") {
                    session.setCalorieGoalAndSync(nil)
                    dismiss()
                }
            }
        }
        .navigationTitle("摄入目标")
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("完成") {
                    session.setCalorieGoalAndSync(goal)
                    dismiss()
                }
                .disabled((goal ?? 0) <= 0 || input.count > 6)
            }
        }
    }
}

struct MealEditor: View {
    @Environment(FrontendSession.self) private var session
    @State var entry: MealEntry
    var editing = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var loading = false
    @State private var showNutrition = false
    @FocusState private var typing: Bool
    let finish: () -> Void
    @State private var included = true
    @State private var deleting = false
    @State private var weight: String?
    @State private var numbers: [String: String] = [:]

    private var checked: MealEntry? {
        guard !loading else { return nil }
        var draft = entry
        draft.name = entry.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if let weight {
            guard let grams = Int(weight) else { return nil }
            draft.grams = grams
        }
        if draft.dish == nil {
            for (field, key) in nutrientFields {
                if let value = numbers[field] {
                    if value.isEmpty { draft.base[keyPath: key] = nil }
                    else if let number = Double(value.replacingOccurrences(of: ",", with: ".")) {
                        draft.base[keyPath: key] = number
                    } else { return nil }
                }
            }
        }
        return draft.valid && included ? draft : nil
    }

    private var nutrientFields: [(String, WritableKeyPath<Nutrients, Double?>)] {
        [("能量", \.kcal), ("蛋白质", \.protein), ("碳水", \.carbs), ("脂肪", \.fat)]
    }

    private func input(for field: String, value: Double?) -> Binding<String> {
        let initial = value.map { $0.rounded() == $0 ? String(Int($0)) : String($0) } ?? ""
        return Binding(get: { numbers[field] ?? initial }, set: { numbers[field] = $0 })
    }

    @ViewBuilder private var mealSection: some View {
        Section {
            TextField("这餐吃了什么？", text: $entry.name, axis: .vertical)
                .focused($typing)
                .lineLimit(4...9)
                .accessibilityIdentifier("mealName")
                .listRowSeparator(.hidden)
            MealPhotos(photos: $entry.photos, loading: $loading)
        }
        Section {
            Picker(selection: $entry.slot) {
                ForEach(MealSlot.allCases, id: \.self) { Text($0.label).tag($0) }
            } label: { Label("餐次", systemImage: "fork.knife") }
            NavigationLink {
                RecipeList { choice in
                    if entry.name.isEmpty || entry.name == entry.dish?.name { entry.name = choice.name }
                    entry.dish = choice
                    entry.slot = choice.slot
                    entry.base = choice.base
                    entry.grams = choice.grams
                    included = true
                    weight = nil
                    numbers.removeAll()
                }
            } label: {
                if let dish = entry.dish { DishLabel(dish: dish) }
                else { Label("从菜谱选取", systemImage: "book") }
            }
            .accessibilityIdentifier("chooseDish")
            .disabled(loading)
            if entry.dish == nil {
                Button {
                    typing = false
                    withAnimation(reduceMotion ? nil : .snappy(duration: 0.3)) { showNutrition.toggle() }
                } label: {
                    HStack {
                        Label("营养信息", systemImage: "chart.bar")
                        Spacer()
                        Image(systemName: "chevron.right").font(.subheadline.bold())
                            .rotationEffect(.degrees(showNutrition ? 90 : 0))
                            .foregroundStyle(.secondary)
                    }.contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(showNutrition ? "已展开" : "已收起")
                .accessibilityIdentifier("showNutrients")
            }
        }
    }

    @ViewBuilder private var nutrientsSection: some View {
        if entry.dish == nil {
            Section("每 100 克") {
                ForEach(nutrientFields, id: \.0) { field, key in
                    HStack {
                        Text(field)
                        TextField("选填", text: input(for: field, value: entry.base[keyPath: key]))
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .accessibilityIdentifier("food." + field)
                        Text(field == "能量" ? "大卡" : "克")
                    }
                }
            }
        }
    }

    private var amountSection: some View {
        Section {
            HStack {
                Text("实际重量")
                TextField("克数", text: Binding {
                    weight ?? String(entry.grams)
                } set: { weight = $0 })
                .keyboardType(.numberPad).multilineTextAlignment(.trailing)
                .accessibilityIdentifier("foodWeight")
                Text("克")
            }
            if entry.dish != nil {
                let grams = weight.flatMap { Int($0) } ?? entry.grams
                let factor = Double(grams) / Double(entry.baseWeight)
                Stepper(value: Binding<Double> {
                    min(2, max(0.5, factor))
                } set: { value in
                    weight = String(Int((value * Double(entry.baseWeight)).rounded()))
                }, in: 0.5...2, step: 0.1) {
                    Text("份量 \(factor.formatted(.number.precision(.fractionLength(1)))) 倍")
                }
            }
            Toggle("计入今天", isOn: $included)
                .accessibilityIdentifier("includeMeal")
            if let checked, checked.base.kcal != nil {
                LabeledContent("本餐能量", value: "\(checked.amount.energy) 大卡")
                let retained = session.food.records.filter { $0.id != checked.id }
                let total = MealDiary.intake(retained + [checked])
                LabeledContent("确认后摄入", value: "\(total.energy) 大卡")
                LabeledContent("确认后蛋白质", value: Nutrients.grams(total.protein))
            }
        } footer: {
            if let weight, !(1...10000).contains(Int(weight) ?? 0) {
                Text("请输入 1 到 10000 之间的整数克数。")
            } else if !included { Text("取消勾选后不计入，关闭可放弃修改。") }
        }
    }

    var body: some View {
        Form {
            mealSection
            if showNutrition || entry.dish != nil {
                nutrientsSection
                amountSection
                if included && checked == nil && !loading && (!numbers.isEmpty || weight != nil) {
                    Text("请检查餐食内容、克重和能量数值。").foregroundStyle(Palette.muted)
                }
            }
            if let dish = entry.dish {
                Section {
                    Text(dish.warning)
                    ForEach(dish.ingredients) { item in
                        LabeledContent(item.name, value: "\(item.grams) 克 · \(item.basis)")
                    }
                } header: {
                    Text("配料与过敏原")
                } footer: { Text("按原始一份列出，营养值按实际重量折算。") }
            }
            if editing {
                Button("删除记录", role: .destructive) { deleting = true }
            }
        }
        .navigationTitle(editing ? "编辑记录" : "记录")
        .onAppear {
            if editing && entry.dish == nil && entry.base.kcal != nil { showNutrition = true }
        }
        .navigationBarTitleDisplayMode(.inline)
        .scrollDismissesKeyboard(.interactively)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("保存", systemImage: "checkmark") {
                    guard let checked else { return }
                    session.saveMealEntryAndSync(checked)
                    finish()
                }
                .buttonStyle(.borderedProminent)
                .tint(Palette.sun)
                .foregroundStyle(checked == nil ? Color.secondary : Palette.ink)
                .accessibilityIdentifier("confirmMeal")
                .disabled(checked == nil)
            }
        }
        .alert("删除这条餐食记录？", isPresented: $deleting) {
            Button("删除", role: .destructive) {
                session.removeMealEntryAndSync(entry)
                finish()
            }
            Button("取消", role: .cancel) {}
        }
    }
}
