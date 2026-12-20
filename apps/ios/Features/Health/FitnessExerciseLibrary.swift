import SwiftUI
import TrainingCore

/// 精编动作与上游动作共用稳定 ID。上游步骤保留原文，缺步骤的条目只能回看已有记录。
struct FitnessGuide: Identifiable, Sendable {
    let id: String
    let displayName: String
    let primaryZone: AvatarMuscleZone
    let equipment: EquipmentKind
    let cues: [String]
    let commonMistakes: [String]

    var equipmentName: String {
        switch equipment {
        case .bodyOnly: "徒手"
        case .barbell: "杠铃"
        case .other: "其他器械"
        case .dumbbell: "哑铃"
        case .cable: "绳索"
        case .machine: "固定器械"
        case .kettlebells: "壶铃"
        case .bands: "弹力带"
        case .medicineBall: "药球"
        case .exerciseBall: "健身球"
        case .foamRoll: "泡沫轴"
        case .ezCurlBar: "曲杆杠铃"
        }
    }

    var regionName: String { FitnessReport.Region.title(for: primaryZone) }

    private static let catalog: [FitnessGuide] = {
        let curated = ExerciseCatalog.all.map {
            FitnessGuide(id: $0.id, displayName: $0.displayName, primaryZone: $0.primaryZone,
                         equipment: $0.equipment, cues: $0.cues, commonMistakes: $0.commonMistakes)
        }
        let others = FreeExerciseCatalog.all.compactMap { record -> FitnessGuide? in
            guard record.mappedInternalDefinition == nil, let zone = record.primaryZones.first else { return nil }
            return FitnessGuide(id: record.id, displayName: record.displayName, primaryZone: zone,
                                equipment: record.equipment, cues: record.instructions, commonMistakes: [])
        }
        return curated + others
    }()

    private static let indexed = Dictionary(uniqueKeysWithValues: catalog.map { ($0.id, $0) })

    static func lookup(_ id: String) -> FitnessGuide? {
        indexed[FitnessReport.Movement.canonicalID(id)]
    }

    static func matches(region: AvatarMuscleZone?, query: String) -> [FitnessGuide] {
        let words = query.split(whereSeparator: \.isWhitespace)
        return catalog.filter { guide in
            guard !guide.cues.isEmpty, region == nil || guide.primaryZone == region else { return false }
            if words.isEmpty { return true }
            let text = [guide.displayName, guide.id, guide.equipmentName, guide.regionName].joined(separator: " ")
            return words.allSatisfy { text.localizedCaseInsensitiveContains(String($0)) }
        }
    }
}

struct FitnessExerciseLibrary: View {
    @State var region: AvatarMuscleZone?
    let select: (String) -> Void
    @State private var query = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let results = FitnessGuide.matches(region: region, query: query)
        NavigationStack {
            List {
                Picker("训练部位", selection: $region) {
                    Text("全部部位").tag(AvatarMuscleZone?.none)
                    ForEach(AvatarMuscleZone.allCases, id: \.self) { zone in
                        Text(FitnessReport.Region.title(for: zone)).tag(Optional(zone))
                    }
                }
                .accessibilityIdentifier("analysisLibraryRegion")
                if results.isEmpty {
                    ContentUnavailableView("没有匹配的动作", systemImage: "magnifyingglass",
                                           description: Text("可换个关键词或选择全部部位。"))
                } else {
                    ForEach(results) { guide in
                        Button {
                            select(guide.id)
                            dismiss()
                        } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(guide.displayName).font(.body.weight(.medium))
                                Text(guide.regionName + " · " + guide.equipmentName)
                                    .font(.subheadline).foregroundStyle(Palette.muted)
                            }
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("analysisGuide." + guide.id)
                    }
                }
            }
            .navigationTitle("动作库")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "搜索动作、部位或器械")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } } }
        }
    }
}
