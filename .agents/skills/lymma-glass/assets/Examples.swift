// 只在预览中使用合成数据，不建立日记或计时服务。
import SwiftUI

#if DEBUG && os(iOS)
private struct PhoneSample: View {
    @State private var showHistory = false
    var value: Int? = 335
    var forceSolid = false

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                HStack {
                    Text("Lymma").font(.largeTitle.weight(.black)).italic()
                    Spacer()
                    LymmaHistoryButton(forceSolid: forceSolid) { showHistory = true }
                }
                LymmaGoalRing(title: "今日消耗", progress: .init(value: value, goal: 500), unit: "大卡")
            }.padding()
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .sheet(isPresented: $showHistory) {
            NavigationStack {
                ContentUnavailableView("暂无训练记录", systemImage: "clock")
                    .navigationTitle("训练记录")
                    .toolbar { Button("完成") { showHistory = false } }
            }
        }
    }
}

#Preview("iPhone · 浅色") { PhoneSample().preferredColorScheme(.light) }
#Preview("iPhone · 超额") { PhoneSample(value: 620).preferredColorScheme(.dark) }
#Preview("iPhone · 大字与实底") {
    PhoneSample(value: nil, forceSolid: true).dynamicTypeSize(.accessibility2)
}
#endif

#if DEBUG && os(watchOS)
private struct WatchSample: View {
    @State private var paused = false
    let seconds: Int?
    var forceSolid = false
    var body: some View {
        ScrollView {
            LymmaWatchTimer(seconds: seconds, paused: paused, pending: false, forceSolid: forceSolid) {
                paused.toggle()
            }
        }
    }
}

#Preview("手表 · 分钟") { WatchSample(seconds: 3599) }
#Preview("手表 · 跨小时") { WatchSample(seconds: 3600).dynamicTypeSize(.accessibility1) }
#Preview("手表 · 实底与缺测") {
    WatchSample(seconds: nil, forceSolid: true)
}
#endif
