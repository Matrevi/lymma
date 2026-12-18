import SwiftUI

struct ProfileView: View {
    let records: [SavedSet]?
    let today: Date
    @Environment(FrontendSession.self) private var session
    @State private var monthOffset = 0
    @State private var editing = false
    @State private var name = ""

    private func month(_ offset: Int) -> Date {
        Calendar.current.date(byAdding: .month, value: offset, to: today) ?? today
    }
    private var summary: TrainingSummary? {
        guard let records, let period = Calendar.current.dateInterval(of: .month, for: month(monthOffset))
        else { return nil }
        return TrainingSummary(records, during: period)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Button {
                    name = session.nickname
                    editing = true
                } label: {
                    HStack(spacing: 16) {
                        ExercisePhoto(exercise: .raise, portrait: true)
                            .frame(width: 112, height: 112).clipShape(Circle())
                            .overlay(alignment: .bottomTrailing) {
                                Image(systemName: "pencil").font(.headline)
                                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                                    .frame(width: 44, height: 44)
                                    .actionSurface(in: Circle(), interactive: true, overPhoto: true)
                                    .accessibilityHidden(true)
                            }
                        Text(session.nickname).font(.title.bold())
                    }.frame(minHeight: 44)
                }.buttonStyle(.plain).accessibilityHint("修改显示昵称")
                Divider()
                SectionHeading(title: monthOffset == 0 ? "本月训练" : "月度训练") {
                    Menu {
                        Picker("训练月份", selection: $monthOffset) {
                            ForEach((0..<12).map { -$0 }, id: \.self) { offset in
                                Text(month(offset), format: .dateTime.year().month()).tag(offset)
                            }
                        }
                    } label: {
                        HStack {
                            Text(month(monthOffset), format: .dateTime.month(.defaultDigits))
                            Image(systemName: "chevron.down").font(.footnote)
                        }
                        .padding(.horizontal, 16).frame(minHeight: 44)
                        .actionSurface(interactive: true)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("选择月份")
                }
                SummaryRow(summary: summary)
                Divider()
                VStack(spacing: 0) {
                    link("训练记录", "calendar", .history).accessibilityIdentifier("profileHistory")
                    link("我的计划", "square.stack.3d.up", .week)
                    link("饮食记录", "fork.knife", .meals)
                    link("角色装扮", "tshirt", .wardrobe)
                    link("数据与隐私", "checkmark.shield", .privacy)
                }
            }.padding(.horizontal, 20).padding(.vertical, 14)
        }
        .navigationTitle("我的")
        .toolbarTitleDisplayMode(.inlineLarge)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink(value: PhoneRoute.settings) {
                    Label("设置", systemImage: "gearshape")
                }
            }
        }
        .alert("编辑昵称", isPresented: $editing) {
            TextField("昵称", text: $name)
            Button("取消", role: .cancel) {}
            Button("确定") { session.nickname = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(16)) }
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        } message: { Text("仅在本次预览中使用，最多 16 个字。") }
    }

    private func link(_ title: String, _ symbol: String, _ route: PhoneRoute) -> some View {
        NavigationLink(value: route) {
            HStack(spacing: 14) {
                Image(systemName: symbol).font(.title3).frame(width: 28)
                Text(title).font(.headline)
                Spacer()
                Image(systemName: "chevron.right").font(.footnote).foregroundStyle(Palette.muted)
            }.frame(minHeight: 64).contentShape(Rectangle())
        }.buttonStyle(.plain)
        .overlay(alignment: .bottom) { Divider().padding(.leading, 42) }
    }
}

struct PreferencesView: View {
    var body: some View {
        Form {
            NavigationLink("训练目标", value: PhoneRoute.goals)
            NavigationLink("数据与隐私", value: PhoneRoute.privacy)
            LabeledContent("应用", value: "Lymma")
        }.navigationTitle("设置")
    }
}

struct PrivacyView: View {
    var body: some View {
        List {
            Section("本机日记") {
                NavigationLink("查看与删除本机记录", value: PhoneRoute.history)
                Text("手记仅在确认保存后写入本机日记。删除本机记录不会影响 Apple 健康。")
            }
            Section("演示与权限") {
                Label("计次演示使用合成画面，不访问摄像头。", systemImage: "camera")
                Label("未接入 Apple 健康或私有备份。", systemImage: "lock")
                Label("小队动态、饮食与装扮仅在本次会话中预览，不上传。", systemImage: "person.2")
            }
        }.navigationTitle("数据与隐私")
    }
}

struct MealPreview: View {
    @Environment(FrontendSession.self) private var session
    @State private var servings = 1
    @State private var excludeSoy = false

    var body: some View {
        Form {
            Section("今日预览") {
                LabeledContent("番茄豆腐饭", value: "\(session.mealCount) 份")
                Toggle("排除大豆", isOn: $excludeSoy)
            }
            if excludeSoy {
                ContentUnavailableView("没有匹配的菜谱", systemImage: "fork.knife",
                    description: Text("已保留大豆排除项。"))
            } else {
                Section("番茄豆腐饭") {
                    Label("含大豆，酱料请另核配料", systemImage: "exclamationmark.triangle")
                    Stepper("\(servings) 人份", value: $servings, in: 1...6)
                    LabeledContent("熟米饭", value: "\(servings * 150) 克")
                    LabeledContent("番茄", value: "\(servings * 180) 克")
                    LabeledContent("豆腐", value: "\(servings * 120) 克")
                    LabeledContent("葱", value: "\(servings * 5) 克")
                    Text("番茄炒出汁后加入切块豆腐，按包装要求加热，搭配米饭。")
                    Button("确认预览 \(servings) 份") { session.mealCount = servings }
                }
            }
            DemoNotice(text: "仅更新本次预览，不保存餐食或上传照片。")
        }.navigationTitle("饮食记录")
    }
}

struct OutfitPreview: View {
    @Environment(FrontendSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var size
    @State private var selection = "经典黑"
    var body: some View {
        Form {
            Section {
                Image(systemName: "tshirt.fill").resizable().scaledToFit()
                    .foregroundStyle(selection == "经典黑" ? Palette.ink : Palette.sun)
                    .padding(32).frame(maxWidth: .infinity, maxHeight: 240)
                    .background(Color(white: 0.92)).accessibilityLabel(selection + "训练衫")
                Picker("试穿", selection: $selection) {
                    Text("经典黑").tag("经典黑")
                    Text("日光黄").tag("日光黄")
                }.adaptiveSegments(size)
            } footer: { Text("试穿仅本次可见，不会发布到社群。") }
            Button("使用这套装扮") { session.outfit = selection; dismiss() }
                .buttonStyle(PrimaryAction()).listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
        }
        .navigationTitle("角色装扮")
        .onAppear { selection = session.outfit }
    }
}
