import SwiftUI
import PhotosUI
import ImageIO
import AVFoundation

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
                    session.food.goal = nil
                    dismiss()
                }
            }
        }
        .navigationTitle("摄入目标")
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("完成") {
                    session.food.goal = goal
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
    var image: UIImage?
    let finish: () -> Void
    @State private var included = true
    @State private var deleting = false
    @State private var weight: String?
    @State private var numbers: [String: String] = [:]

    private var checked: MealEntry? {
        var draft = entry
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

    private var mealSection: some View {
        Section {
            if let image {
                Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 180)
                    .frame(maxWidth: .infinity).accessibilityLabel("本次选取的照片")
            }
            NavigationLink {
                RecipeList { choice in
                    entry.dish = choice
                    entry.slot = choice.slot
                    entry.name = choice.name
                    entry.base = choice.base
                    entry.grams = choice.grams
                    weight = nil
                    numbers.removeAll()
                }
            } label: {
                if let dish = entry.dish { DishLabel(dish: dish) }
                else { Label("从菜谱选取", systemImage: "book") }
            }
            .accessibilityIdentifier("chooseDish")
            if entry.dish == nil {
                TextField("餐食名称", text: $entry.name)
                    .accessibilityIdentifier("mealName")
            }
            Picker("餐次", selection: $entry.slot) {
                ForEach(MealSlot.allCases, id: \.self) { Text($0.label).tag($0) }
            }
        }
    }

    @ViewBuilder private var nutrientsSection: some View {
        if entry.dish == nil {
            Section("每 100 克") {
                ForEach(nutrientFields, id: \.0) { field, key in
                    HStack {
                        Text(field)
                        TextField(field == "能量" ? "必填" : "选填", text: input(for: field, value: entry.base[keyPath: key]))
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
            if let checked {
                LabeledContent("本餐能量", value: "\(checked.amount.energy) 大卡")
                let retained = session.food.records.filter { $0.id != checked.id }.map(\.amount)
                let total = Nutrients.sum(retained + [checked.amount])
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
            nutrientsSection
            amountSection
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
        .navigationTitle(editing ? "核对餐食" : "记录餐食")
        .navigationBarTitleDisplayMode(.inline)
        .scrollDismissesKeyboard(.interactively)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("确认") {
                    guard let checked else { return }
                    session.food.save(checked)
                    finish()
                }
                .accessibilityIdentifier("confirmMeal")
                .disabled(checked == nil)
            }
        }
        .alert("删除这条餐食记录？", isPresented: $deleting) {
            Button("删除", role: .destructive) {
                session.food.remove(entry.id)
                finish()
            }
            Button("取消", role: .cancel) {}
        }
    }
}

struct MealCamera: View {
    let finish: () -> Void
    @Environment(FrontendSession.self) private var session
    @Environment(\.dynamicTypeSize) private var size
    @State private var selected: PhotosPickerItem?
    @State private var image: UIImage?
    @State private var choice: Dish?
    @State private var loading = false
    @State private var failed = false
    @State private var checking = false
    @State private var takingPhoto = false
    @State private var cameraUnavailable = false

    var body: some View {
        let dishes = session.food.choices()
        let current = choice ?? session.food.choices(for: session.food.selectedSlot).first ?? dishes.first
        ScrollView {
            VStack(spacing: 18) {
                Color.black
                    .aspectRatio(1, contentMode: .fit)
                    .overlay {
                        if loading { ProgressView().tint(.white) }
                        else if let image {
                            Image(uiImage: image).resizable().scaledToFit()
                        } else if let current { MealPhoto(dish: current) }
                        else { Image(systemName: "photo").font(.largeTitle).foregroundStyle(.white) }
                    }
                    .clipShape(.rect(cornerRadius: 24))
                    .accessibilityLabel(image == nil ? (current?.name ?? "未选照片") : "选取的照片")
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 10) {
                        ForEach(dishes) { dish in
                            Button {
                                selected = nil
                                image = nil
                                choice = dish
                                failed = false
                            } label: {
                                MealPhoto(dish: dish)
                                    .frame(width: 66, height: 66)
                                    .clipShape(.rect(cornerRadius: 14))
                                    .overlay {
                                        if image == nil && current?.id == dish.id {
                                            RoundedRectangle(cornerRadius: 14).strokeBorder(Palette.sun, lineWidth: 4)
                                        }
                                    }
                            }
                            .accessibilityLabel(dish.name)
                        }
                    }
                }.scrollIndicators(.hidden)
                if failed { Text("无法打开照片，请重新选择或手动记录。").foregroundStyle(Palette.muted) }
                let controls = size >= .xxLarge ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
                controls {
                    Button {
                        #if targetEnvironment(simulator)
                        cameraUnavailable = true
                        #else
                        Task {
                            guard UIImagePickerController.isSourceTypeAvailable(.camera),
                                  await AVCaptureDevice.requestAccess(for: .video) else {
                                cameraUnavailable = true
                                return
                            }
                            takingPhoto = true
                        }
                        #endif
                    } label: {
                        Label("拍一张", systemImage: "camera").frame(minHeight: 44)
                    }
                    .accessibilityIdentifier("takeMealPhoto")
                    .disabled(loading)
                    PhotosPicker(selection: $selected, matching: .images) {
                        Label("选图", systemImage: "photo.on.rectangle").frame(minHeight: 44)
                    }
                    if size < .xxLarge { Spacer(minLength: 0) }
                    Button("核对餐食") { checking = true }
                        .buttonStyle(PrimaryAction(fillsWidth: false))
                        .disabled(loading || (image == nil && current == nil) || failed)
                        .accessibilityIdentifier("reviewPhoto")
                }
                Text("照片仅供本机核对，不上传。").font(.subheadline).foregroundStyle(Palette.muted)
            }.padding(16)
        }
        .navigationTitle("拍照记录")
        .fullScreenCover(isPresented: $takingPhoto) {
            MealCapture { captured in
                selected = nil
                image = captured
                failed = false
            }
            .ignoresSafeArea()
        }
        .alert("无法使用相机", isPresented: $cameraUnavailable) {
            Button("好", role: .cancel) {}
        } message: {
            Text("可在系统设置检查相机权限，也可以选取照片或手动记录。")
        }
        .navigationDestination(isPresented: $checking) {
            MealEditor(entry: image == nil ? current.map(MealEntry.init) ?? MealEntry(slot: .current)
                                           : MealEntry(slot: .current), image: image, finish: finish)
        }
        .task(id: selected) {
            guard let selected else { loading = false; return }
            loading = true
            failed = false
            let data = try? await selected.loadTransferable(type: Data.self)
            guard !Task.isCancelled else { return }
            image = data.flatMap(Self.thumbnail)
            failed = image == nil
            loading = false
        }
    }

    private static func thumbnail(_ data: Data) -> UIImage? {
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                       kCGImageSourceCreateThumbnailWithTransform: true,
                       kCGImageSourceThumbnailMaxPixelSize: 1200] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else { return nil }
        return UIImage(cgImage: thumbnail)
    }
}

private struct MealCapture: UIViewControllerRepresentable {
    let onPhoto: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let camera = UIImagePickerController()
        camera.sourceType = .camera
        camera.cameraCaptureMode = .photo
        camera.delegate = context.coordinator
        return camera
    }

    func updateUIViewController(_ camera: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let capture: MealCapture
        init(_ capture: MealCapture) { self.capture = capture }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { capture.dismiss() }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage { capture.onPhoto(image) }
            capture.dismiss()
        }
    }
}
