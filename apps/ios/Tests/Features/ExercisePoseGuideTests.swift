import SwiftUI
import Testing
import TrainingCore
@testable import LymmaPhone

@MainActor struct ExercisePoseGuideTests {
    @Test func coversEveryCuratedMovementWithoutVideo() {
        let videos: Set<String> = ["bodyweight-squat", "single_arm_dumbbell_row",
                                   "dumbbell_lateral_raise", "dumbbell_bench_press", "dumbbell_bicep_curl"]
        let ids = Set(ExerciseCatalog.all.map(\.id))
        let poses = ids.filter { ExercisePoseGuide.supports($0) }
        #expect(poses.count == 13)
        #expect(poses == ids.subtracting(videos))
        #expect(!ExercisePoseGuide.supports("unknown"))
    }

    @Test func captureAllExercisePoses() throws {
        let poses = ExerciseCatalog.all.filter { ExercisePoseGuide.supports($0.id) }
        let sheet = Grid(alignment: .top, horizontalSpacing: 10, verticalSpacing: 12) {
            ForEach(0..<((poses.count + 2) / 3), id: \.self) { row in
                GridRow {
                    ForEach(0..<3, id: \.self) { column in
                        let index = row * 3 + column
                        if index < poses.count {
                            VStack(spacing: 4) {
                                Text(poses[index].displayName).font(.headline).foregroundStyle(.black)
                                ExercisePoseGuide(exerciseID: poses[index].id)
                                    .environment(\.colorScheme, index.isMultiple(of: 2) ? .light : .dark)
                            }.frame(width: 330)
                        }
                    }
                }
            }
        }.padding(10).background(.white)
        let renderer = ImageRenderer(content: sheet)
        renderer.scale = 2
        let image = try #require(renderer.uiImage)
        #expect(image.size.width >= 990 && image.size.height > 800)
        Attachment.record(try #require(image.pngData()), named: "ExercisePoseGuide-All.png")
    }
}
