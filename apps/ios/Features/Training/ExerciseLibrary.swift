import SwiftUI

struct ExerciseLibrary: View {
    let start: () -> Void
    @Environment(FrontendSession.self) private var session
    @Environment(\.dynamicTypeSize) private var size
    @State private var query = ""
    @State private var category = ExerciseCategory.frequent
    @State private var region: String?
    @FocusState private var searching: Bool

    private var matching: [Exercise] {
        Exercise.filtered(query, category: category).filter { region == nil || region == $0.region }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                PageHeading(title: "运动") {
                    NavigationLink(value: PhoneRoute.week) {
                        Label("周计划", systemImage: "calendar").font(.headline)
                    }.buttonStyle(.plain)
                }
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(Palette.muted)
                    TextField("搜索动作或器械", text: $query, prompt: Text("搜索动作或器械").foregroundStyle(Palette.muted))
                        .focused($searching).submitLabel(.search)
                        .accessibilityIdentifier("exerciseSearch")
                    if !query.isEmpty {
                        Button { query = ""; searching = false } label: {
                            Image(systemName: "xmark.circle.fill").frame(width: 44, height: 44)
                        }
                        .accessibilityLabel("清空搜索").accessibilityIdentifier("clearSearch")
                    }
                }
                .padding(.leading, 14).frame(minHeight: 48)
                .background(Color(uiColor: .secondarySystemBackground), in: Capsule())
                quickActions
                HStack {
                    Text("动作库").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    Spacer()
                    Menu {
                        Button("全部部位") { region = nil }
                        ForEach(Exercise.allCases) { exercise in
                            Button(exercise.region) { region = exercise.region }
                        }
                    } label: {
                        Label(region ?? "筛选", systemImage: "slider.horizontal.3")
                            .frame(minHeight: 44)
                    }
                }
                Picker("器械类型", selection: $category) {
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
                                ExerciseLabel(exercise: exercise, detail: "\(exercise.region) · \(exercise.equipment.rawValue)")
                            }.buttonStyle(.plain)
                            let added = session.cart.entries.contains { $0.exercise == exercise }
                            Button {
                                searching = false
                                session.cart.add(exercise)
                            } label: {
                                Image(systemName: added ? "checkmark.circle.fill" : "plus.circle")
                                    .font(.title2).foregroundStyle(added ? Palette.success : .primary)
                                    .frame(width: 44, height: 44)
                            }
                            .disabled(added).accessibilityIdentifier("add." + exercise.rawValue)
                            .accessibilityLabel(exercise.title + (added ? "已加入计划车" : "加入计划车"))
                        }.padding(.vertical, 9)
                        Divider()
                    }
                }
                NavigationLink(value: PhoneRoute.cart) {
                    HStack {
                        Label("训练计划车", systemImage: "bag")
                        Spacer()
                        if !session.cart.entries.isEmpty {
                            Text("\(session.cart.entries.count) 个动作").foregroundStyle(Palette.muted)
                        }
                        Image(systemName: "chevron.right").font(.footnote)
                    }.font(.headline).frame(minHeight: 48).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityIdentifier("openCart")
            }
            .padding(.horizontal, 20).padding(.vertical, 14)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private var quickActions: some View {
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            NavigationLink(value: PhoneRoute.preparation(PlanEntry(exercise: .squat))) {
                Label("相机计次", systemImage: "viewfinder")
                    .frame(maxWidth: .infinity, minHeight: 62)
                    .background(Palette.ink, in: .rect(cornerRadius: 16)).foregroundStyle(.white)
            }
            .accessibilityHint("进入徒手深蹲准备，可预览合成计次")
            Button(action: start) {
                Label("手动记录", systemImage: "square.and.pencil")
                    .frame(maxWidth: .infinity, minHeight: 62)
                    .background(Color(uiColor: .secondarySystemBackground), in: .rect(cornerRadius: 16))
            }
        }.font(.headline).buttonStyle(.plain)
    }
}
