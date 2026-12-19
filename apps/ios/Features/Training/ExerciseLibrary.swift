import SwiftUI

struct ExerciseLibrary: View {
    let start: (Exercise) -> Void
    @Environment(FrontendSession.self) private var session
    @Environment(\.dynamicTypeSize) private var size
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var cartFrame: CGRect = .zero
    @State private var drop: CartDrop?
    @State private var arrivals = 0
    @State private var query = ""
    @State private var category = ExerciseCategory.frequent
    @State private var region: String?
    @FocusState private var searching: Bool

    private var matching: [Exercise] {
        Exercise.filtered(query, category: category).filter { region == nil || region == $0.region }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                searchAndPlan
                quickActions
                SectionHeading(title: "动作库") {
                    Menu {
                        Button("全部部位") { region = nil }
                        ForEach(Set(Exercise.allCases.map(\.region)).sorted(), id: \.self) { part in
                            Button(part) { region = part }
                        }
                    } label: {
                        Label(region ?? "筛选", systemImage: "slider.horizontal.3")
                            .font(.subheadline.weight(.medium))
                            .padding(.horizontal, 16).frame(minHeight: 44)
                            .actionSurface(interactive: true)
                    }
                    .buttonStyle(.plain)
                }
                Picker("运动分类", selection: $category) {
                    ForEach(ExerciseCategory.allCases, id: \.self) { item in Text(item.rawValue).tag(item) }
                }
                .adaptiveSegments(size)
                if matching.isEmpty {
                    ContentUnavailableView {
                        Label("没有匹配的动作", systemImage: "magnifyingglass")
                    } actions: {
                        Button("清除筛选") { query = ""; category = .frequent; region = nil }
                    }
                }
                VStack(spacing: 0) {
                    ForEach(matching) { exercise in
                        HStack {
                            NavigationLink(value: PhoneRoute.preparation(PlanEntry(exercise: exercise))) {
                                ExerciseLabel(exercise: exercise, detail: exercise.detail)
                            }.buttonStyle(.plain)
                            addButton(for: exercise)
                        }.padding(.vertical, 9)
                        Divider()
                    }
                }
            }
            .padding(.horizontal, 20).padding(.vertical, 12)
        }
        .toolbar(.hidden, for: .navigationBar)
        .scrollDismissesKeyboard(.interactively)
        .cartBar {
            if !searching {
                cartLink
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { cartFrame = $0 }
                    .padding(.bottom, 8)
            }
        }
        .overlay {
            if let drop, !reduceMotion {
                CartDropOverlay(drop: drop) { id in
                    guard self.drop?.id == id else { return }
                    self.drop = nil
                    arrivals += 1
                }
                .id(drop.id)
            }
        }
        .onChange(of: reduceMotion) { drop = nil }
        .onChange(of: searching) { if searching { drop = nil } }
        .onDisappear { drop = nil }
    }

    private func addButton(for exercise: Exercise) -> some View {
        let added = session.cart.entries.contains { $0.exercise == exercise }
        return GeometryReader { frame in
            Button {
                let before = session.cart.entries.count
                let destination = searching ? CGRect.zero : cartFrame
                searching = false
                session.cart.add(exercise)
                guard session.cart.entries.count > before else { return }
                drop = CartDrop(source: frame.frame(in: .global), target: destination, reduceMotion: reduceMotion)
            } label: {
                Image(systemName: added ? "checkmark.circle.fill" : "plus.circle")
                    .font(.title2).foregroundStyle(added ? Palette.success : .primary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .disabled(added).accessibilityIdentifier("add." + exercise.rawValue)
            .accessibilityLabel(exercise.title + (added ? "已加入计划车" : "加入计划车"))
        }
        .frame(width: 44, height: 44)
    }

    private var searchAndPlan: some View {
        HStack(spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(Palette.muted)
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                TextField("搜索动作或器械", text: $query,
                          prompt: Text(size.isAccessibilitySize ? "搜索" : "搜索动作或器械").foregroundStyle(Palette.muted))
                    .focused($searching).submitLabel(.search)
                    .accessibilityIdentifier("exerciseSearch")
                if !query.isEmpty {
                    Button { query = ""; searching = false } label: {
                        Image(systemName: "xmark.circle.fill").frame(width: 44, height: 44)
                            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    }
                    .accessibilityLabel("清空搜索").accessibilityIdentifier("clearSearch")
                }
            }
            .padding(.leading, 14).padding(.trailing, query.isEmpty ? 12 : 4)
            .frame(minHeight: 48)
            .background(Color(uiColor: .secondarySystemBackground), in: Capsule())

            NavigationLink(value: PhoneRoute.week) {
                HStack(spacing: 6) {
                    Image(systemName: "calendar").dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    if size < .xLarge { Text("周计划") }
                }
                .font(.headline)
                .padding(.horizontal, size < .xLarge ? 14 : 0)
                .frame(minWidth: 48, minHeight: 48)
                .fixedSize()
                .actionSurface(interactive: true)
            }
            .accessibilityLabel("周计划")
        }
    }

    private var cartLink: some View {
        let count = session.cart.entries.count
        return NavigationLink(value: PhoneRoute.cart) {
            HStack(spacing: 10) {
                if size.isAccessibilitySize {
                    Text("训练计划车")
                } else {
                    Label {
                        Text("训练计划车")
                    } icon: {
                        SelectionMark(kind: .bag, selected: true, trigger: arrivals)
                    }
                }
                if count > 0 {
                    Text("\(count)").monospacedDigit()
                        .rollingNumber(count)
                        .foregroundStyle(Palette.ink)
                        .padding(.horizontal, 7).frame(minWidth: 26, minHeight: 26)
                        .background(Palette.sun, in: Capsule())
                }
            }
            .font(.headline)
            .foregroundStyle(.primary)
            .frame(minHeight: 28)
        }
        .modifier(FloatingAction())
        .accessibilityIdentifier("openCart")
        .accessibilityLabel("训练计划车")
        .accessibilityValue("\(count) 个动作")
    }

    private var quickActions: some View {
        let stacked = size >= .xxLarge
        let layout = stacked ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
        return layout {
            Menu {
                ForEach(Exercise.allCases) { exercise in
                    NavigationLink(exercise.title, value: PhoneRoute.preparation(PlanEntry(exercise: exercise)))
                }
            } label: {
                Label("相机计次", systemImage: "viewfinder")
                    .frame(maxWidth: .infinity, minHeight: 56).contentShape(Rectangle())
            }
            .accessibilityIdentifier("chooseCamera")
            .accessibilityHint("选择动作，进入计次准备")
            if stacked {
                Divider().padding(.horizontal, 16)
            } else {
                Rectangle().fill(.secondary.opacity(0.35)).frame(width: 1, height: 24)
            }
            Menu {
                ForEach(Exercise.allCases) { exercise in
                    Button(exercise.title) { start(exercise) }
                        .accessibilityIdentifier(exercise.journalID == nil ? "manual." + exercise.id : "manual.journal")
                }
            } label: {
                Label("手动记录", systemImage: "square.and.pencil")
                    .frame(maxWidth: .infinity, minHeight: 56).contentShape(Rectangle())
            }
            .accessibilityIdentifier("startManual")
        }
        .font(.headline)
        .buttonStyle(.plain)
        .actionSurface(in: .rect(cornerRadius: stacked ? 24 : 32))
    }
}

private extension View {
    @ViewBuilder func cartBar(@ViewBuilder content: () -> some View) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26, *) {
            safeAreaBar(edge: .bottom, spacing: 8, content: content)
        } else {
            safeAreaInset(edge: .bottom, spacing: 8, content: content)
        }
        #else
        safeAreaInset(edge: .bottom, spacing: 8, content: content)
        #endif
    }
}
