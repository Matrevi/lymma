import SwiftUI

private func dayLabel(_ day: Int) -> String {
    let date = Calendar.current.date(byAdding: .day, value: day, to: .now) ?? .now
    return day == 0 ? "今天" : date.formatted(.dateTime.month(.defaultDigits).day().weekday(.abbreviated).locale(Locale(identifier: "zh_CN")))
}

struct MealPlanner: View {
    @State var servings: Int
    @Environment(FrontendSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var draft: ScheduledDish?

    var body: some View {
        List {
            Section {
                Stepper("\(servings) 人份", value: $servings, in: PhonePreferences.portionRange)
                Button {
                    dismiss()
                    session.conversation.askMochi("帮我定制今天的安全高蛋白健康餐并写入排餐")
                } label: {
                    Label("让墨驰定制健康餐", systemImage: "sparkles")
                }
                .accessibilityIdentifier("plannerAskMochi")
                NavigationLink { ShoppingList() } label: {
                    Label("采购清单", systemImage: "basket")
                }
                if session.food.canUndoPlan {
                    Button("撤销上次排餐") { session.undoMealScheduleAndSync() }
                }
            }
            if session.food.choices().isEmpty {
                NavigationLink("没有匹配的菜谱，调整筛选") { MealFilters() }
            }
            ForEach(0..<7, id: \.self) { day in
                Section(dayLabel(day)) {
                    ForEach(session.food.plans.filter { $0.day == day }) { meal in
                        Button {
                            draft = meal
                        } label: {
                            HStack {
                                MealPhoto(dish: meal.dish)
                                    .frame(width: 50, height: 50).clipShape(.rect(cornerRadius: 10))
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(meal.dish.name).font(.headline)
                                    Text("\(meal.slot.label) · \(meal.servings) 人份").font(.subheadline)
                                    if !session.food.filters.allows(meal.dish) {
                                        Text("与排除项冲突，未计入采购").foregroundStyle(.red)
                                    }
                                }
                                Spacer()
                                Image(systemName: "pencil")
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .swipeActions {
                            Button("移除", role: .destructive) { session.unscheduleMealAndSync(meal.id) }
                        }
                    }
                    if let first = session.food.choices(for: session.food.selectedSlot).first ?? session.food.choices().first {
                        Button("添加餐食", systemImage: "plus") {
                            draft = ScheduledDish(dish: first, day: day, servings: servings)
                        }
                        .accessibilityIdentifier("schedule.day\(day)")
                    }
                }
            }
        }
        .navigationTitle("一周排餐")
        .task { await session.reloadMealsFromNutritionStore() }
        .sheet(item: $draft) { meal in ScheduleForm(plan: meal) {} }
    }
}

struct ScheduleForm: View {
    @State var plan: ScheduledDish
    let saved: () -> Void
    @Environment(FrontendSession.self) private var session
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let allowed = session.food.filters.allows(plan.dish)
        let existing = session.food.plans.first(where: { $0.id == plan.id })
        NavigationStack {
            Form {
                Section {
                    NavigationLink {
                        RecipeList { selected in
                            plan = ScheduledDish(dish: selected, day: plan.day, servings: plan.servings)
                        }
                    } label: { DishLabel(dish: plan.dish) }
                    .accessibilityIdentifier("replaceDish")
                    Picker("日期", selection: $plan.day) {
                        ForEach(0..<7, id: \.self) { Text(dayLabel($0)).tag($0) }
                    }
                    Picker("餐次", selection: $plan.slot) {
                        ForEach(MealSlot.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                    Stepper("\(plan.servings) 人份", value: $plan.servings, in: PhonePreferences.portionRange)
                        .accessibilityIdentifier("scheduledServings")
                } footer: {
                    if !allowed { Text("与排除项冲突，请更换菜品。") }
                    else if let existing { Text("保存将替换这餐的\(existing.dish.name)，选择其他日期可以复制到当天。") }
                }
                if let existing {
                    Button("移除这餐", role: .destructive) {
                        session.unscheduleMealAndSync(existing.id)
                        dismiss()
                    }
                }
            }
            .navigationTitle("安排餐食")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(existing == nil ? "保存" : "替换") {
                        session.scheduleMealAndSync(plan)
                        saved()
                        dismiss()
                    }
                    .disabled(!allowed)
                    .accessibilityIdentifier("confirmSchedule")
                }
            }
        }
    }
}

struct ShoppingList: View {
    @Environment(FrontendSession.self) private var session

    var body: some View {
        let items = session.food.shopping
        List {
            if session.food.plans.contains(where: { !session.food.filters.allows($0.dish) }) {
                Label("已略过与排除项冲突的餐食", systemImage: "exclamationmark.triangle")
            }
            if items.isEmpty {
                ContentUnavailableView("暂无采购项", systemImage: "basket",
                    description: Text("将菜谱加入一周排餐后，在这里查看所需食材。"))
            }
            ForEach([false, true], id: \.self) { cooked in
                let rows = items.filter { $0.cooked == cooked }
                if !rows.isEmpty {
                    Section(cooked ? "熟重" : "生重与干重") {
                        ForEach(rows) { item in
                            let checked = session.food.checked.contains(item.id)
                            Button {
                                if checked { session.food.checked.remove(item.id) }
                                else { session.food.checked.insert(item.id) }
                            } label: {
                                HStack {
                                    Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(checked ? Palette.success : Palette.muted)
                                    Text(item.name).strikethrough(checked)
                                    Spacer()
                                    Text("\(item.grams) 克").monospacedDigit()
                                }
                                .frame(minHeight: 44).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("buy." + item.id)
                            .accessibilityAddTraits(checked ? .isSelected : [])
                        }
                    }
                }
            }
        }
        .navigationTitle("采购清单")
    }
}
