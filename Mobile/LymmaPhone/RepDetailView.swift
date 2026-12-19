import Charts
import MotionKit
import SwiftUI

/// 单次动作：3D 手部轨迹 + 速度/加速度曲线 + 爆发指标 + 原始波形还原。
struct RepDetailView: View {
    let report: SessionReport
    let set: SetReport
    let rep: RepReport

    @State private var raw: [MotionSample] = []
    @State private var savingStandard = false
    @State private var replay = 0

    private let cols = [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("手部轨迹").font(.title3.bold())
                        Spacer()
                        Button { replay += 1 } label: { Label("回放", systemImage: "play.circle.fill") }
                    }
                    TrajectoryReplay(rep: rep, axis: set.axis, replayToken: replay)
                        .frame(height: 300)
                    Text("拖动旋转视角 · 双指缩放。绿色为起点，颜色由浅到深表示时间。")
                        .font(.caption).foregroundStyle(.secondary)
                }

                LazyVGrid(columns: cols, spacing: 8) {
                    StatTile(title: "行程", value: Fmt.cm(rep.rangeOfMotion), unit: "cm", color: .orange)
                    StatTile(title: "轨迹长度", value: Fmt.cm(rep.pathLength), unit: "cm")
                    StatTile(title: "用时", value: Fmt.f2(rep.duration), unit: "s")
                    StatTile(title: "峰值速度", value: Fmt.f2(rep.peakVelocity), unit: "m/s", color: .green)
                    StatTile(title: "向心均速", value: Fmt.f2(rep.meanConcentricVelocity), unit: "m/s")
                    StatTile(title: "达峰用时", value: Fmt.f2(rep.timeToPeakVelocity), unit: "s")
                    StatTile(title: "峰值加速度", value: Fmt.f1(rep.peakAcceleration), unit: "m/s²", color: .red)
                    StatTile(title: "爆发率", value: Fmt.f1(rep.rateOfForce), unit: "m/s³")
                    StatTile(title: "峰值功率", value: Fmt.f1(rep.peakPowerPerKg), unit: "W/kg")
                    StatTile(title: "峰值角速度", value: "\(Int(rep.peakAngularVelocity))", unit: "°/s", color: .cyan)
                    StatTile(title: "前臂抬角幅度", value: "\(Int(rep.elevationRange))", unit: "°")
                    StatTile(title: "腕部旋转幅度", value: "\(Int(rep.rollRange))", unit: "°")
                }

                HStack {
                    Text("爆发评分").font(.headline)
                    Spacer()
                    ExplosiveBadge(score: rep.explosiveness).scaleEffect(1.3)
                }

                curveChart(title: "主轴速度", values: rep.velocityCurve, unit: "m/s", color: .green)
                curveChart(title: "主轴加速度", values: rep.accelerationCurve, unit: "m/s²", color: .red)

                VStack(alignment: .leading, spacing: 6) {
                    Text("原始波形还原（\(Int(report.meta.sampleRate)) Hz）").font(.title3.bold())
                    if raw.isEmpty {
                        ProgressView().frame(maxWidth: .infinity, minHeight: 160)
                    } else {
                        RawRepChart(samples: raw).frame(height: 200)
                    }
                }
            }
            .padding()
        }
        .navigationTitle("第 \(set.index) 组 · 第 \(rep.index) 次")
        .toolbar {
            Button { savingStandard = true } label: { Label("设为标准动作", systemImage: "scope") }
        }
        .sheet(isPresented: $savingStandard) { SaveStandardView(report: report, set: set, rep: rep) }
        .navigationBarTitleDisplayMode(.inline)
        .task {
            let all = await SessionLibrary.loadSamples(report.id)
            raw = all.filter { $0.t >= rep.startTime && $0.t <= rep.endTime }
        }
    }

    private func curveChart(title: String, values: [Double], unit: String, color: Color) -> some View {
        let dt = rep.duration / Double(max(1, values.count - 1))
        return VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.headline)
            Chart {
                ForEach(Array(values.enumerated()), id: \.offset) { i, v in
                    AreaMark(x: .value("s", Double(i) * dt), y: .value(unit, v))
                        .foregroundStyle(color.opacity(0.15))
                    LineMark(x: .value("s", Double(i) * dt), y: .value(unit, v))
                        .foregroundStyle(color)
                }
                RuleMark(y: .value("0", 0)).foregroundStyle(.secondary.opacity(0.4))
            }
            .chartXAxisLabel("秒")
            .chartYAxisLabel(unit)
            .frame(height: 140)
        }
    }
}

struct RawRepChart: View {
    let samples: [MotionSample]

    private struct Pt: Identifiable { let id: Int; let t: Double; let v: Double; let s: String }

    private var points: [Pt] {
        guard let t0 = samples.first?.t else { return [] }
        var out: [Pt] = []
        for (i, s) in samples.enumerated() {
            out.append(Pt(id: i * 4, t: s.t - t0, v: s.userAcceleration.x, s: "加速度X"))
            out.append(Pt(id: i * 4 + 1, t: s.t - t0, v: s.userAcceleration.y, s: "加速度Y"))
            out.append(Pt(id: i * 4 + 2, t: s.t - t0, v: s.userAcceleration.z, s: "加速度Z"))
            out.append(Pt(id: i * 4 + 3, t: s.t - t0, v: s.rotationRate.length / 10, s: "角速度/10"))
        }
        return out
    }

    var body: some View {
        Chart(points) { p in
            LineMark(x: .value("s", p.t), y: .value("g", p.v))
                .foregroundStyle(by: .value("通道", p.s))
                .lineStyle(StrokeStyle(lineWidth: 1))
        }
        .chartForegroundStyleScale(domain: ["加速度X", "加速度Y", "加速度Z", "角速度/10"],
                                   range: [Color.red, .green, .blue, .cyan])
        .chartXAxisLabel("秒")
    }
}

/// 简易 3D 轨迹视图：正交投影 + 拖动旋转 + 缩放。
