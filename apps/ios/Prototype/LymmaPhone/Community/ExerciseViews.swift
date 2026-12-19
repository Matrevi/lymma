import Charts
import MotionKit
import SwiftUI

/// 动作库：我的器械动作（常用重量 kg × 次数 × 组数、最佳重量、标准动作）。
struct ExerciseLibraryView: View {
    @EnvironmentObject private var community: CommunityStore
    @State private var adding = false
    @State private var search = ""

    var body: some View {
        NavigationStack {
            CommunityGate(title: "器械动作") {
                List {
                    if community.exercises.isEmpty {
                        ContentUnavailableView {
                            Label("还没有器械动作", systemImage: "dumbbell")
                        } description: {
                            Text("从内置动作库里挑选，或者自定义一个。")
                        } actions: {
                            Button("添加动作") { adding = true }.buttonStyle(.borderedProminent)
                        }
                    }
                    ForEach(grouped, id: \.0) { muscle, items in
                        Section(muscle) {
                            ForEach(items) { e in
                                NavigationLink(value: e.id) { ExerciseRow(exercise: e) }
                            }
                            .onDelete { idx in
                                for i in idx { let id = items[i].id; Task { await community.deleteExercise(id) } }
                            }
                        }
                    }
                }
                .searchable(text: $search, prompt: "搜索动作")
                .refreshable { await community.reloadExercises() }
                .navigationDestination(for: String.self) { id in ExerciseDetailView(exerciseId: id) }
                .toolbar {
                    Button { adding = true } label: { Image(systemName: "plus") }
                        .accessibilityLabel("添加动作")
                }
            }
            .navigationTitle("动作库")
            .sheet(isPresented: $adding) { AddExerciseView() }
        }
    }

    private var grouped: [(String, [Exercise])] {
        let list = community.exercises.filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) || $0.equipment.contains(search) }
        let dict = Dictionary(grouping: list) { $0.muscle.isEmpty ? "其他" : $0.muscle }
        return dict.keys.sorted().map { ($0, dict[$0]!) }
    }
}

struct ExerciseRow: View {
    let exercise: Exercise

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: exercise.equipmentSymbol)
                .font(.title3).foregroundStyle(.orange)
                .frame(width: 40, height: 40)
                .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 3) {
                Text(exercise.name).font(.headline)
                Text("\(exercise.equipment.isEmpty ? "" : exercise.equipment + " · ")\(exercise.plan)")
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 3) {
                if let best = exercise.bestKg, best > 0 {
                    Text("最佳 \(Fmt.kg(best)) kg").font(.caption.monospacedDigit().weight(.semibold)).foregroundStyle(.green)
                }
                if exercise.standardCount > 0 {
                    Label("\(exercise.standardCount)", systemImage: "scope").font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 2)
    }
}

/// 添加器械动作：内置动作库 / 自定义。
struct AddExerciseView: View {
    @EnvironmentObject private var community: CommunityStore
    @Environment(\.dismiss) private var dismiss

    @State private var search = ""
    @State private var custom = false
    @State private var name = ""
    @State private var equipment = "杠铃"
    @State private var muscle = ""
    @State private var kg = ""
    @State private var reps = "10"
    @State private var sets = "4"

    private let equipments = ["杠铃", "哑铃", "固定器械", "绳索", "壶铃", "自重", "药球", "其他"]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("方式", selection: $custom) {
                        Text("内置动作库").tag(false); Text("自定义").tag(true)
                    }
                    .pickerStyle(.segmented)
                }
                if custom || !name.isEmpty {
                    Section(custom ? "自定义动作" : "已选择") {
                        TextField("动作名称", text: $name)
                        Picker("器械", selection: $equipment) { ForEach(equipments, id: \.self) { Text($0) } }
                        TextField("主要肌群，例如 胸", text: $muscle)
                    }
                    Section("常用重量") {
                        HStack { TextField("重量", text: $kg).keyboardType(.decimalPad); Text("kg").foregroundStyle(.secondary) }
                        HStack { TextField("次数", text: $reps).keyboardType(.numberPad); Text("次 / 组").foregroundStyle(.secondary) }
                        HStack { TextField("组数", text: $sets).keyboardType(.numberPad); Text("组").foregroundStyle(.secondary) }
                    }
                }
                if !custom { presetSection }
            }
            .searchable(text: $search, prompt: "搜索内置动作")
            .navigationTitle("添加动作")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
        }
    }

    private var presetSection: some View {
                    Section("内置动作库") {
                        ForEach(presetGroups, id: \.0) { group, items in
                            DisclosureGroup(group) {
                                ForEach(items) { p in
                                    PresetRow(preset: p, added: isAdded(p), selected: name == p.name) {
                                        name = p.name; equipment = p.equipment; muscle = p.muscle
                                    }
                                }
                            }
                        }
                    }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("添加") {
                        Task {
                            let e = await community.addExercise(name: name.trimmingCharacters(in: .whitespaces), equipment: equipment,
                                                                muscle: muscle, kg: Double(kg), reps: Int(reps), sets: Int(sets))
                            if e != nil { dismiss() }
                        }
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
    }

    private func isAdded(_ p: ExercisePreset) -> Bool { community.exercises.contains { $0.name == p.name } }

    private var presetGroups: [(String, [ExercisePreset])] {
        let list = community.presets.filter { search.isEmpty || $0.name.contains(search) || $0.muscle.contains(search) || $0.equipment.contains(search) }
        var order: [String] = []
        var dict: [String: [ExercisePreset]] = [:]
        for p in list {
            let k = p.muscle.components(separatedBy: " / ").first ?? p.muscle
            if dict[k] == nil { order.append(k) }
            dict[k, default: []].append(p)
        }
        return order.map { ($0, dict[$0]!) }
    }
}

private struct PresetRow: View {
    let preset: ExercisePreset
    let added: Bool
    let selected: Bool
    let pick: () -> Void

    var body: some View {
        Button(action: pick) {
            HStack {
                Image(systemName: Exercise.symbol(for: preset.equipment)).foregroundStyle(.orange).frame(width: 24)
                Text(preset.name)
                Spacer()
                Text(added ? "已添加" : preset.equipment).font(.caption).foregroundStyle(.secondary)
                if selected { Image(systemName: "checkmark").foregroundStyle(.tint) }
            }
        }
        .foregroundStyle(.primary)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// 动作详情：常用重量、记一组、重量变化、标准动作。
struct ExerciseDetailView: View {
    @EnvironmentObject private var community: CommunityStore
    @Environment(\.dismiss) private var dismiss
    let exerciseId: String

    @State private var logs: [ExerciseLog] = []
    @State private var standards: [Standard] = []
    @State private var kg = 20.0
    @State private var reps = 10
    @State private var sets = 1
    @State private var saving = false
    @State private var confirmDelete = false

    private var exercise: Exercise? { community.exercises.first { $0.id == exerciseId } }

    var body: some View {
        Group {
            if let e = exercise {
                List {
                    Section {
                        HStack(spacing: 8) {
                            StatTile(title: "常用", value: e.defaultKg.map(Fmt.kg) ?? "—", unit: "kg", color: .orange)
                            StatTile(title: "最佳", value: e.bestKg.map(Fmt.kg) ?? "—", unit: "kg", color: .green)
                            StatTile(title: "计划", value: "\(e.defaultReps ?? 0)×\(e.defaultSets ?? 0)", unit: "次×组")
                        }
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                    }

                    Section {
                        Stepper(value: $kg, in: 0...500, step: 2.5) {
                            HStack { Text("重量"); Spacer(); Text("\(Fmt.kg(kg)) kg").monospacedDigit().bold() }
                        }
                        Stepper(value: $reps, in: 1...100) {
                            HStack { Text("次数"); Spacer(); Text("\(reps) 次").monospacedDigit() }
                        }
                        Stepper(value: $sets, in: 1...20) {
                            HStack { Text("组数"); Spacer(); Text("\(sets) 组").monospacedDigit() }
                        }
                        Button {
                            Task {
                                saving = true
                                if await community.addLog(exercise: e.id, kg: kg, reps: reps, sets: sets) {
                                    community.toast = "已记录 \(Fmt.kg(kg)) kg × \(reps) × \(sets)"
                                    logs = await community.logs(for: e.id)
                                }
                                saving = false
                            }
                        } label: {
                            Label("记一笔", systemImage: "plus.circle.fill").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(saving)
                    } header: {
                        Text("记录训练")
                    } footer: {
                        Text("记录后常用重量会自动更新为本次重量。")
                    }

                    if logs.count >= 2 {
                        Section("重量变化") {
                            Chart(logs.reversed()) { l in
                                LineMark(x: .value("日期", Date(timeIntervalSince1970: l.performedAt)), y: .value("kg", l.kg))
                                    .interpolationMethod(.monotone)
                                PointMark(x: .value("日期", Date(timeIntervalSince1970: l.performedAt)), y: .value("kg", l.kg))
                            }
                            .foregroundStyle(.orange)
                            .chartYScale(domain: .automatic(includesZero: false))
                            .frame(height: 160)
                        }
                    }

                    Section {
                        if standards.isEmpty {
                            Text("在训练记录里打开某一次动作，点右上角「设为标准动作」，就会出现在这里。")
                                .font(.callout).foregroundStyle(.secondary)
                        }
                        ForEach(standards) { s in
                            NavigationLink { StandardDetailView(standardId: s.id, fallback: s) } label: { StandardRow(standard: s) }
                        }
                        .onDelete { idx in
                            for i in idx {
                                let id = standards[i].id
                                standards.remove(at: i)
                                Task { await community.deleteStandard(id) }
                            }
                        }
                    } header: {
                        Text("标准动作 · \(standards.count)")
                    }

                    Section("历史记录 · \(logs.count)") {
                        ForEach(logs) { l in
                            HStack {
                                Text(Date(timeIntervalSince1970: l.performedAt).formatted(.dateTime.month().day().hour().minute()))
                                    .font(.callout).foregroundStyle(.secondary)
                                Spacer()
                                Text("\(Fmt.kg(l.kg)) kg × \(l.reps) × \(l.sets)").font(.callout.monospacedDigit())
                            }
                        }
                        .onDelete { idx in
                            for i in idx { let id = logs[i].id; logs.remove(at: i); Task { await community.deleteLog(id); await community.reloadExercises() } }
                        }
                    }

                    Section {
                        Button("删除这个动作", role: .destructive) { confirmDelete = true }
                    }
                }
                .navigationTitle(e.name)
                .confirmationDialog("删除「\(e.name)」？它的训练记录也会一起删除，无法恢复。", isPresented: $confirmDelete, titleVisibility: .visible) {
                    Button("删除", role: .destructive) { Task { await community.deleteExercise(e.id); dismiss() } }
                }
                .task {
                    kg = e.lastLog?.kg ?? e.defaultKg ?? 20
                    reps = e.lastLog?.reps ?? e.defaultReps ?? 10
                    async let l = community.logs(for: e.id)
                    async let s = community.standards(for: e.id)
                    logs = await l
                    standards = await s
                }
            } else {
                ContentUnavailableView("动作不存在", systemImage: "questionmark")
            }
        }
    }
}

struct StandardRow: View {
    let standard: Standard
    var body: some View {
        HStack {
            Image(systemName: "scope").foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text(standard.name)
                Text(Date(timeIntervalSince1970: standard.createdAt).formatted(.dateTime.year().month().day()))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                if let kg = standard.kg { Text("\(Fmt.kg(kg)) kg").font(.caption.monospacedDigit().weight(.semibold)) }
                if let rom = standard.metric("rom") { Text("行程 \(Fmt.cm(rom)) cm").font(.caption2.monospacedDigit()).foregroundStyle(.secondary) }
            }
        }
    }
}

/// 标准动作详情：三维轨迹 + 指标。
struct StandardDetailView: View {
    @EnvironmentObject private var community: CommunityStore
    let standardId: String
    let fallback: Standard
    @State private var full: Standard?
    @State private var failed = false

    private let cols = [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())]

    var body: some View {
        let s = full ?? fallback
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let traj = full?.trajectory, traj.count > 1 {
                    TrajectoryView(points: traj, axis: full?.axis ?? Vec3(0, 0, 1)).frame(height: 300)
                } else if failed {
                    Text("轨迹加载失败").foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 120)
                } else {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 300)
                }
                LazyVGrid(columns: cols, spacing: 8) {
                    tile("重量", s.kg.map(Fmt.kg), "kg", .orange)
                    tile("行程", s.metric("rom").map(Fmt.cm), "cm", .orange)
                    tile("用时", s.metric("duration").map(Fmt.f2), "s")
                    tile("峰值速度", s.metric("peak_velocity").map(Fmt.f2), "m/s", .green)
                    tile("向心均速", s.metric("mean_concentric_velocity").map(Fmt.f2), "m/s")
                    tile("峰值加速度", s.metric("peak_acceleration").map(Fmt.f1), "m/s²", .red)
                    tile("峰值功率", s.metric("peak_power_per_kg").map(Fmt.f1), "W/kg")
                    tile("前臂抬角", s.metric("elevation_range").map { "\(Int($0))" }, "°")
                    tile("爆发评分", s.metric("explosiveness").map { "\(Int($0))" }, "分", .yellow)
                }
                if let v = full?.velocity, v.count > 2 {
                    VStack(alignment: .leading) {
                        Text("主轴速度").font(.headline)
                        Chart(Array(v.enumerated()), id: \.offset) { i, y in
                            LineMark(x: .value("i", i), y: .value("m/s", y)).foregroundStyle(.green)
                        }
                        .chartXAxis(.hidden)
                        .frame(height: 120)
                    }
                }
                Text("以后同一个动作的每一次都可以和它对比行程、速度和轨迹形状。").font(.caption).foregroundStyle(.secondary)
            }
            .padding()
        }
        .navigationTitle(s.name)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            full = await community.standard(standardId)
            failed = full == nil
        }
    }

    @ViewBuilder private func tile(_ title: String, _ v: String?, _ unit: String, _ color: Color = .primary) -> some View {
        StatTile(title: title, value: v ?? "—", unit: unit, color: color)
    }
}

/// 从训练记录里把某一次动作保存为标准动作。
struct SaveStandardView: View {
    @EnvironmentObject private var community: CommunityStore
    @Environment(\.dismiss) private var dismiss
    let report: SessionReport
    let set: SetReport
    let rep: RepReport

    @State private var exerciseId: String?
    @State private var name = ""
    @State private var kg = ""
    @State private var share = false
    @State private var saving = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TrajectoryView(points: rep.trajectory, axis: set.axis).frame(height: 200)
                        .listRowInsets(EdgeInsets())
                    LabeledContent("行程", value: "\(Fmt.cm(rep.rangeOfMotion)) cm")
                    LabeledContent("峰值速度", value: "\(Fmt.f2(rep.peakVelocity)) m/s")
                }
                if community.isReady {
                    Section("对应的器械动作") {
                        Picker("动作", selection: $exerciseId) {
                            Text("不关联").tag(String?.none)
                            ForEach(community.exercises) { e in Text(e.name).tag(String?.some(e.id)) }
                        }
                        .onChange(of: exerciseId) { _, id in
                            if let e = community.exercises.first(where: { $0.id == id }) {
                                name = "\(e.name) 标准动作"
                                if kg.isEmpty, let k = e.defaultKg { kg = Fmt.kg(k) }
                            }
                        }
                        TextField("名称", text: $name)
                        HStack { TextField("重量", text: $kg).keyboardType(.decimalPad); Text("kg").foregroundStyle(.secondary) }
                        Toggle("同时分享到朋友圈", isOn: $share)
                    }
                } else {
                    Section {
                        Text("先在「我的」连接 Mac 服务器并创建账号。").foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("设为标准动作")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        Task {
                            saving = true
                            let n = name.trimmingCharacters(in: .whitespaces)
                            if let s = await community.saveStandard(name: n.isEmpty ? "\(report.meta.activityName) 标准动作" : n,
                                                                    exerciseId: exerciseId, kg: Double(kg), rep: rep, set: set, report: report) {
                                if share {
                                    _ = await community.publish(text: "新的标准动作：\(s.name)", images: [], workout: nil, standardId: s.id)
                                }
                                dismiss()
                            }
                            saving = false
                        }
                    }
                    .disabled(!community.isReady || saving)
                }
            }
        }
    }
}
