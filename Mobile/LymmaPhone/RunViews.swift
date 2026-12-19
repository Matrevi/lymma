import Charts
import MapKit
import MotionKit
import SwiftUI

/// 地图路线：按速度分段着色（绿快 → 橙慢），标出起点 / 当前位置（终点）。
struct RouteMapView: View {
    let points: [RoutePoint]
    /// 实时模式：镜头持续跟随最新位置
    var follow = false

    @State private var position: MapCameraPosition = .automatic
    @State private var userMoved = false

    private struct Segment: Identifiable { let id: Int; let coords: [CLLocationCoordinate2D]; let color: Color }

    var body: some View {
        let valid = RouteAnalyzer.valid(points)
        let segs = segments(valid)
        Map(position: $position) {
            ForEach(segs) { s in
                MapPolyline(coordinates: s.coords).stroke(s.color, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
            }
            if let first = valid.first {
                Annotation("起点", coordinate: coord(first)) {
                    Circle().fill(.green).frame(width: 12, height: 12).overlay(Circle().stroke(.white, lineWidth: 2))
                }
            }
            if let last = valid.last, valid.count > 1 {
                Annotation(follow ? "当前" : "终点", coordinate: coord(last)) {
                    Circle().fill(follow ? .blue : .red).frame(width: 14, height: 14).overlay(Circle().stroke(.white, lineWidth: 2))
                }
            }
        }
        .mapStyle(.standard(pointsOfInterest: .excludingAll))
        .onMapCameraChange(frequency: .onEnd) { ctx in
            // 用户手动拖动后不再自动跟随，双击“定位”按钮恢复
            if follow, let last = valid.last {
                let c = ctx.region.center
                userMoved = abs(c.latitude - last.lat) > ctx.region.span.latitudeDelta * 0.45
                    || abs(c.longitude - last.lon) > ctx.region.span.longitudeDelta * 0.45
            }
        }
        .onChange(of: points.count) { _, _ in
            guard follow, !userMoved, let last = valid.last else { return }
            withAnimation(.easeOut(duration: 0.4)) {
                position = .region(MKCoordinateRegion(center: coord(last), latitudinalMeters: 400, longitudinalMeters: 400))
            }
        }
        .overlay(alignment: .topTrailing) {
            if follow && userMoved {
                Button {
                    userMoved = false
                    if let last = valid.last {
                        position = .region(MKCoordinateRegion(center: coord(last), latitudinalMeters: 400, longitudinalMeters: 400))
                    }
                } label: { Image(systemName: "location.fill").padding(8) }
                .buttonStyle(.borderedProminent)
                .padding(8)
            }
        }
        .overlay {
            if valid.count < 2 {
                VStack(spacing: 6) {
                    ProgressView()
                    Text(points.isEmpty ? "等待手表 GPS 定位…" : "GPS 信号较弱，继续移动即可").font(.footnote)
                }
                .padding(12)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            }
        }
    }

    private func coord(_ p: RoutePoint) -> CLLocationCoordinate2D { .init(latitude: p.lat, longitude: p.lon) }

    private func segments(_ p: [RoutePoint]) -> [Segment] {
        guard p.count >= 2 else { return [] }
        let step = max(4, p.count / 120)
        var speeds: [Double] = []
        var out: [(Int, [CLLocationCoordinate2D], Double)] = []
        var i = 0, k = 0
        while i < p.count - 1 {
            let j = min(p.count - 1, i + step)
            var d = 0.0
            for m in i..<j { d += RouteAnalyzer.haversine(p[m], p[m + 1]) }
            let v = d / max(0.1, p[j].t - p[i].t)
            speeds.append(v)
            out.append((k, p[i...j].map(coord), v))
            i = j; k += 1
        }
        let sorted = speeds.sorted()
        let lo = sorted[Int(Double(sorted.count - 1) * 0.1)], hi = sorted[Int(Double(sorted.count - 1) * 0.9)]
        return out.map { id, coords, v in
            let u = hi > lo ? min(1, max(0, (v - lo) / (hi - lo))) : 0.5
            return Segment(id: id, coords: coords, color: Color(hue: 0.08 + 0.25 * u, saturation: 0.85, brightness: 0.9))
        }
    }
}

/// 跑步 / 步行记录详情：地图路线、配速、分段、海拔。
struct RunDetailView: View {
    let report: SessionReport

    @State private var points: [RoutePoint] = []
    @State private var summary = RouteSummary()
    @State private var loaded = false
    @State private var sharing = false

    private let cols = [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())]
    private var meta: SessionMeta { report.meta }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                RouteMapView(points: points)
                    .frame(height: 320)
                    .clipShape(RoundedRectangle(cornerRadius: 16))

                LazyVGrid(columns: cols, spacing: 8) {
                    StatTile(title: "距离", value: Fmt.km(max(summary.distance, meta.distanceMeters)), unit: "公里", color: .green)
                    StatTile(title: "用时", value: Fmt.duration(meta.duration))
                    StatTile(title: "平均配速", value: RouteAnalyzer.formatPace(summary.averagePace), color: .orange)
                    StatTile(title: "最快 1 公里", value: RouteAnalyzer.formatPace(summary.bestSplitPace))
                    StatTile(title: "移动时间", value: Fmt.duration(summary.movingTime))
                    StatTile(title: "累计爬升", value: "\(Int(summary.elevationGain))", unit: "米")
                    StatTile(title: "平均心率", value: meta.averageHeartRate.map { "\(Int($0))" } ?? "—", color: .red)
                    StatTile(title: "步数", value: "\(meta.steps)", color: .cyan)
                    StatTile(title: "平均步频", value: summary.movingTime > 0 && meta.steps > 0 ? "\(Int(Double(meta.steps) / summary.movingTime * 60))" : "—", unit: "步/分")
                }

                if !summary.splits.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("每公里配速").font(.title3.bold())
                        let maxPace = summary.splits.map(\.pace).max() ?? 1
                        ForEach(summary.splits) { s in
                            HStack {
                                Text(s.meters >= 1000 ? "第 \(s.index) 公里" : String(format: "最后 %.0f 米", s.meters))
                                    .font(.callout).frame(width: 96, alignment: .leading)
                                GeometryReader { g in
                                    Capsule().fill(s.pace == summary.bestSplitPace ? Color.green : Color.orange.opacity(0.7))
                                        .frame(width: max(8, g.size.width * s.pace / maxPace))
                                }
                                .frame(height: 10)
                                Text(RouteAnalyzer.formatPace(s.pace)).font(.callout.monospacedDigit()).frame(width: 64, alignment: .trailing)
                            }
                        }
                    }
                }

                if points.count > 10 {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("海拔").font(.title3.bold())
                        let valid = RouteAnalyzer.valid(points)
                        Chart(Array(valid.enumerated()), id: \.offset) { _, p in
                            AreaMark(x: .value("时间", p.t / 60), y: .value("海拔", p.alt))
                                .foregroundStyle(.linearGradient(colors: [.green.opacity(0.4), .green.opacity(0.05)], startPoint: .top, endPoint: .bottom))
                        }
                        .chartXAxisLabel("分钟")
                        .chartYScale(domain: .automatic(includesZero: false))
                        .frame(height: 140)
                    }
                }

                Text("GPS 点：\(summary.validPoints) 个有效 / \(summary.totalPoints) 个").font(.caption).foregroundStyle(.secondary)
            }
            .padding()
        }
        .navigationTitle(meta.activityName)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $sharing) { ComposePostView(workout: WorkoutSummary(report: report)) }
        .toolbar {
            Button { sharing = true } label: { Label("分享到朋友圈", systemImage: "person.2") }
            ShareLink(items: [SessionLibrary.routeURL(report.id), SessionLibrary.metaURL(report.id)]
                .filter { FileManager.default.fileExists(atPath: $0.path) }) {
                Image(systemName: "square.and.arrow.up")
            }
        }
        .task {
            guard !loaded else { return }
            let p = await SessionLibrary.loadRoute(report.id)
            points = p
            summary = RouteAnalyzer.summarize(p)
            loaded = true
        }
    }
}
