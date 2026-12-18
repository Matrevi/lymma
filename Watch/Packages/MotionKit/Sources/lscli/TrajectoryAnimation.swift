import Foundation
import MotionKit

/// 生成动态轨迹页 trajectory.html：按真实时间回放每次动作的三维手部轨迹（按速度着色）、
/// 由姿态四元数驱动的手表模型、波形时间轴。单文件、零依赖、可离线打开，并可在页面内录制成视频。
enum TrajectoryAnimation {
    static func render(report: SessionReport, samples: [MotionSample], poses: [WristPose],
                       deviceToWorld d2w: Bool, title: String) -> String {
        guard let first = samples.first else { return "" }
        let fs = SessionAnalyzer.estimateSampleRate(samples, fallback: report.meta.sampleRate)
        let step = max(1, Int((fs / 50).rounded()))
        let k = 180 / Double.pi

        var t: [Double] = [], q: [Double] = [], el: [Double] = [], ro: [Double] = [], gy: [Double] = []
        for i in stride(from: 0, to: samples.count, by: step) {
            let s = samples[i]
            let a = (d2w ? s.attitude : s.attitude.conjugate).normalized
            t.append(r(s.t, 3))
            q += [r(a.w, 4), r(a.x, 4), r(a.y, 4), r(a.z, 4)]
            el.append(r(poses[i].elevation, 1)); ro.append(r(poses[i].roll, 1))
            gy.append(r(s.rotationRate.length * k, 1))
        }

        let sets: [[String: Any]] = report.sets.map { set in
            [
                "i": set.index, "s": r(set.startTime, 3), "e": r(set.endTime, 3),
                "kind": set.signalKind.rawValue, "loss": r(set.velocityLossPercent, 1),
                "reps": set.reps.map { rep -> [String: Any] in
                    [
                        "i": rep.index, "s": r(rep.startTime, 3), "e": r(rep.endTime, 3),
                        "rom": r(rep.rangeOfMotion, 4), "path": r(rep.pathLength, 3),
                        "pv": r(rep.peakVelocity, 3), "pa": r(rep.peakAcceleration, 2),
                        "sc": r(rep.explosiveness, 0),
                        "p": rep.trajectory.flatMap { [r($0.x, 4), r($0.y, 4), r($0.z, 4)] },
                        "v": rep.velocityCurve.map { r($0, 3) },
                    ]
                },
            ]
        }

        let df = DateFormatter(); df.dateFormat = "yyyy-MM-dd HH:mm:ss"
        let payload: [String: Any] = [
            "title": title, "activity": report.meta.activityName,
            "start": df.string(from: report.meta.startDate),
            "t0": r(first.t, 3), "dur": r((samples.last?.t ?? first.t) - first.t, 2),
            "fs": r(fs, 1), "live": report.meta.liveRepCount, "totalReps": report.totalReps,
            "crown": report.meta.crownTowardHand,
            "f": ["t": t, "q": q, "el": el, "ro": ro, "gy": gy],
            "sets": sets,
        ]
        let json = (try? JSONSerialization.data(withJSONObject: payload)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        return template
            .replacingOccurrences(of: "__TITLE__", with: esc(title))
            .replacingOccurrences(of: "__DATA__", with: json.replacingOccurrences(of: "</", with: "<\\/"))
    }

    private static func r(_ v: Double, _ d: Int) -> Double {
        guard v.isFinite else { return 0 }
        let p = pow(10, Double(d)); return (v * p).rounded() / p
    }
    private static func esc(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
    }

    // MARK: - 页面模板（遵循 ui-motion：去边框分层、暗色字重 −40、tabular-nums、过阻尼弹簧、反馈自熄、尊重减弱动效）

    private static let template = #"""
<!doctype html><html lang="zh-CN"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>动态轨迹 · __TITLE__</title>
<style>
:root{--bg-base:#f5f5f3;--bg-raised:#fcfcfb;--bg-sunken:#efefed;--text:#1c1c1a;--text-dim:#6b6b66;--accent:#3b6cff;--ring-gap:var(--bg-raised);
--fw-regular:400;--fw-medium:500;--fw-semibold:600;--fw-bold:700;--grid:rgb(0 0 0 / .07);--glow:rgb(59 108 255 / .35);color-scheme:light}
@media (prefers-color-scheme:dark){:root{--bg-base:#0b0b0a;--bg-sunken:#151515;--bg-raised:#1a1a19;--bg-float:#20201e;--text:#ececea;--text-dim:#9a9a95;
--fw-regular:360;--fw-medium:460;--fw-semibold:560;--fw-bold:660;--grid:rgb(255 255 255 / .07);--glow:rgb(90 130 255 / .45);color-scheme:dark}}
*{box-sizing:border-box}
body{margin:0;background:var(--bg-base);color:var(--text);font:var(--fw-regular) 14px/1.45 -apple-system,BlinkMacSystemFont,"SF Pro Text","PingFang SC",sans-serif}
.wrap{max-width:1280px;margin:0 auto;padding:20px}
h1{margin:0;font-size:22px;font-weight:var(--fw-bold);text-wrap:balance}
.sub{color:var(--text-dim);margin:4px 0 16px;text-wrap:pretty}
.num{font-variant-numeric:tabular-nums}
.grid{display:grid;grid-template-columns:minmax(0,1fr) 320px;gap:12px}
@media (max-width:900px){.grid{grid-template-columns:1fr}}
.panel{background:var(--bg-raised);border-radius:14px;padding:12px;position:relative}
.stage{height:min(62vh,620px);padding:0;overflow:hidden;cursor:grab;touch-action:none}
.stage.dragging{cursor:grabbing}
canvas{display:block;width:100%;height:100%}
.hud{position:absolute;left:14px;top:12px;pointer-events:none}
.hud b{font-size:18px;font-weight:var(--fw-semibold)}
.hud small{display:block;color:var(--text-dim)}
.legend{position:absolute;right:14px;bottom:12px;display:flex;align-items:center;gap:6px;color:var(--text-dim);font-size:12px;pointer-events:none}
.legend i{width:90px;height:6px;border-radius:3px;background:linear-gradient(90deg,#3b6cff,#18b6a4,#f5b400,#ef4b3c)}
.hint{position:absolute;right:14px;top:12px;color:var(--text-dim);font-size:12px;pointer-events:none}
.watch{height:230px;padding:0}
.stats{display:grid;grid-template-columns:1fr 1fr;gap:6px;margin-top:10px}
.stat{background:var(--bg-sunken);border-radius:10px;padding:8px 10px}
.stat small{display:block;color:var(--text-dim);font-size:12px}
.stat b{font-size:18px;font-weight:var(--fw-semibold);font-variant-numeric:tabular-nums}
.bar{display:flex;align-items:center;gap:8px;flex-wrap:wrap;margin:12px 0}
button,select{font:inherit;font-weight:var(--fw-medium);color:var(--text);background:var(--bg-raised);border:0;border-radius:10px;padding:7px 12px;cursor:pointer;
box-shadow:0 0 0 1px var(--grid);transition:box-shadow 160ms,background 160ms}
button:hover{background:var(--bg-sunken)}
button:focus-visible,select:focus-visible{outline:none;box-shadow:0 0 0 2px var(--ring-gap),0 0 0 4px var(--accent)}
button[aria-pressed="true"]{background:var(--accent);color:#fcfcfb;box-shadow:none}
.icon{width:1em;height:1em;vertical-align:-0.125em}
.seg{display:inline-flex;background:var(--bg-sunken);border-radius:10px;padding:2px}
.seg button{box-shadow:none;background:transparent;padding:5px 10px}
.seg button[aria-pressed="true"]{background:var(--bg-raised);color:var(--text);box-shadow:0 1px 2px rgb(0 0 0 / .08)}
.time{margin-left:auto;color:var(--text-dim)}
.tl{height:120px;padding:0;cursor:pointer;touch-action:none}
.reps{display:flex;flex-direction:column;gap:10px;margin-top:12px}
.reps h3{margin:0 0 6px;font-size:13px;font-weight:var(--fw-semibold);color:var(--text-dim)}
.chips{display:flex;flex-wrap:wrap;gap:6px}
.chips button{padding:4px 10px;font-variant-numeric:tabular-nums}
.toast{position:fixed;left:50%;bottom:24px;transform:translateX(-50%) translateY(8px);opacity:0;background:var(--bg-float,#20201e);color:#ececea;
padding:8px 14px;border-radius:10px;transition:opacity 200ms,transform 200ms;pointer-events:none}
.toast.on{opacity:1;transform:translateX(-50%) translateY(0)}
.tlLegend{display:flex;flex-wrap:wrap;gap:14px;margin-top:6px;color:var(--text-dim);font-size:12px}
.tlLegend i{display:inline-block;width:10px;height:10px;border-radius:3px;margin-right:5px;vertical-align:-0.125em}
.empty{color:var(--text-dim);padding:40px;text-align:center}
@media (prefers-reduced-motion:reduce){.toast{transition:none}}
</style></head><body>
<div class="wrap">
  <h1>动态手部轨迹</h1>
  <p class="sub" id="sub"></p>
  <div class="grid">
    <div class="panel stage" id="stage"><canvas id="cv"></canvas>
      <div class="hud"><b id="hudTitle" class="num">—</b><small id="hudSub" class="num"></small></div>
      <div class="hint">拖动旋转 · 滚轮缩放 · 双击复位</div>
      <div class="legend">慢<i></i>快</div>
    </div>
    <div>
      <div class="panel watch"><canvas id="wv"></canvas></div>
      <div class="stats">
        <div class="stat"><small>主轴速度 m/s</small><b id="sV">—</b></div>
        <div class="stat"><small>本次行程 cm</small><b id="sRom">—</b></div>
        <div class="stat"><small>前臂抬角 °</small><b id="sEl">—</b></div>
        <div class="stat"><small>腕部旋转 °</small><b id="sRo">—</b></div>
        <div class="stat"><small>角速度 °/s</small><b id="sGy">—</b></div>
        <div class="stat"><small>爆发评分</small><b id="sSc">—</b></div>
      </div>
    </div>
  </div>
  <div class="bar">
    <button id="play" aria-label="播放"></button>
    <div class="seg" id="speed" role="group" aria-label="播放速度"></div>
    <button id="overlay" aria-pressed="true">叠加本组其它次</button>
    <button id="reset">复位视角</button>
    <button id="rec">录制本组视频</button>
    <span class="time num" id="time"></span>
  </div>
  <div class="panel tl" id="tlBox"><canvas id="tl"></canvas></div>
  <div class="tlLegend"><span><i style="background:#f5a524"></i>前臂抬角</span><span><i style="background:rgba(59,108,255,.7)"></i>角速度</span><span><i style="background:rgba(59,108,255,.18)"></i>识别出的组</span><span>点击或拖动时间轴跳转 · 空格播放 · ←/→ 上一次/下一次</span></div>
  <div class="reps" id="reps"></div>
</div>
<div class="toast" id="toast" role="status" aria-live="polite"></div>
<script id="data" type="application/json">__DATA__</script>
<script>
"use strict";
const D = JSON.parse(document.getElementById('data').textContent);
const RM = matchMedia('(prefers-reduced-motion: reduce)').matches;
const $ = id => document.getElementById(id);
const css = n => getComputedStyle(document.documentElement).getPropertyValue(n).trim();
const F = D.f, NF = F.t.length;
const T0 = F.t[0] ?? 0, T1 = F.t[NF - 1] ?? 0;

/* ---------- 过阻尼弹簧（1200/80，拖拽/视角复位：零回弹咬死目标） ---------- */
function spring(v, k = 1200, c = 80) { return { x: v, v: 0, to: v, k, c }; }
function stepSpring(s, dt) {
  if (RM) { s.x = s.to; s.v = 0; return; }
  const n = Math.max(1, Math.ceil(dt / 0.004)), h = dt / n;
  for (let i = 0; i < n; i++) { const a = -s.k * (s.x - s.to) - s.c * s.v; s.v += a * h; s.x += s.v * h; }
  if (Math.abs(s.x - s.to) < 1e-4 && Math.abs(s.v) < 1e-3) { s.x = s.to; s.v = 0; }
}

/* ---------- 状态 ---------- */
const VIEW = { yaw: -0.6, pitch: 0.42 };
const cam = { yaw: spring(VIEW.yaw), pitch: spring(VIEW.pitch), zoom: spring(1), cx: spring(0), cy: spring(0), cz: spring(0), ext: spring(0.4), zg: spring(0) };
let t = T0, playing = !RM, speed = 1, overlay = true, last = performance.now();
const reps = []; D.sets.forEach(s => s.reps.forEach(r => reps.push({ set: s, rep: r })));

/* ---------- 工具 ---------- */
const STOPS = [[59,108,255],[24,182,164],[245,180,0],[239,75,60]];
function speedColor(u, a = 1) {
  u = Math.min(1, Math.max(0, u)) * (STOPS.length - 1);
  const i = Math.min(STOPS.length - 2, Math.floor(u)), f = u - i, A = STOPS[i], B = STOPS[i + 1];
  return `rgba(${A.map((c, j) => Math.round(c + (B[j] - c) * f)).join(',')},${a})`;
}
function frameAt(time) {
  let lo = 0, hi = NF - 1;
  while (lo < hi) { const m = (lo + hi + 1) >> 1; if (F.t[m] <= time) lo = m; else hi = m - 1; }
  return lo;
}
function setAt(time) { return D.sets.find(s => time >= s.s && time <= s.e) || null; }
function repAt(time) { return reps.find(x => time >= x.rep.s && time <= x.rep.e) || null; }
function lastRepBefore(time, set) { let r = null; (set ? set.reps : []).forEach(x => { if (x.e <= time) r = x; }); return r; }
function nearestSet(time) {
  let best = null, d = Infinity;
  D.sets.forEach(s => { const dd = time < s.s ? s.s - time : time > s.e ? time - s.e : 0; if (dd < d) { d = dd; best = s; } });
  return best;
}
function rotQ(q, v) { // q=[w,x,y,z] 设备→世界
  const [w, x, y, z] = q, [vx, vy, vz] = v;
  const tx = 2 * (y * vz - z * vy), ty = 2 * (z * vx - x * vz), tz = 2 * (x * vy - y * vx);
  return [vx + w * tx + (y * tz - z * ty), vy + w * ty + (z * tx - x * tz), vz + w * tz + (x * ty - y * tx)];
}
function fmt(v, d = 2) { if (!Number.isFinite(v)) return '—'; const s = v.toFixed(d); return /^-0(\.0+)?$/.test(s) ? s.slice(1) : s; }
function fmtT(s) { s = Math.max(0, s); const m = Math.floor(s / 60); return `${m}:${(s - m * 60).toFixed(1).padStart(4, '0')}`; }

/* ---------- 画布 ---------- */
function fit(c) {
  const r = c.getBoundingClientRect(), d = devicePixelRatio || 1;
  if (c.width !== Math.round(r.width * d) || c.height !== Math.round(r.height * d)) { c.width = Math.round(r.width * d); c.height = Math.round(r.height * d); }
  const g = c.getContext('2d'); g.setTransform(d, 0, 0, d, 0, 0); return { g, w: r.width, h: r.height };
}
function projector(w, h, ox = 0, oy = 0, oz = 0, scale = 1) {
  const cy = Math.cos(cam.yaw.x), sy = Math.sin(cam.yaw.x), cp = Math.cos(cam.pitch.x), sp = Math.sin(cam.pitch.x);
  return p => {
    const x0 = p[0] - ox, y0 = p[1] - oy, z0 = p[2] - oz;
    const x = x0 * cy - y0 * sy, y = x0 * sy + y0 * cy;
    const v = z0 * cp + y * sp, depth = y * cp - z0 * sp;
    return [w / 2 + x * scale, h / 2 - v * scale, depth];
  };
}

/* ---------- 主视图：三维轨迹 ---------- */
const cv = $('cv'), stage = $('stage');
function repExtent(r) { let e = 0; for (let i = 0; i < r.p.length; i += 3) e = Math.max(e, Math.hypot(r.p[i], r.p[i + 1], r.p[i + 2])); return e; }
function setBounds(set) {
  let mn = [Infinity, Infinity, Infinity], mx = [-Infinity, -Infinity, -Infinity];
  // 稳健取景：积分漂移特别大的个别次不参与定框，避免把其它次压得很小
  const ex = set.reps.map(repExtent), med = ex.slice().sort((a, b) => a - b)[Math.floor(ex.length / 2)] || 0;
  set.reps.filter((r, i) => ex[i] <= Math.max(0.05, med * 2.5)).forEach(r => { for (let i = 0; i < r.p.length; i += 3) for (let k = 0; k < 3; k++) { mn[k] = Math.min(mn[k], r.p[i + k]); mx[k] = Math.max(mx[k], r.p[i + k]); } });
  if (!isFinite(mn[0])) { mn = [-.2, -.2, -.2]; mx = [.2, .2, .2]; }
  return { mn, mx, c: mn.map((v, k) => (v + mx[k]) / 2), ext: Math.max(0.08, ...mx.map((v, k) => v - mn[k])) };
}
const bounds = new Map(D.sets.map(s => [s, setBounds(s)]));
function repBounds(r) { const one = { reps: [r] }; return setBounds(one); }
const rb = new Map(reps.map(x => [x.rep, repBounds(x.rep)]));
// 积分漂移明显的次：最大偏移超过本组中位数 2.5 倍，叠加显示时略过
const drift = new Set();
D.sets.forEach(s => { const ex = s.reps.map(repExtent), med = ex.slice().sort((a, b) => a - b)[Math.floor(ex.length / 2)] || 0;
  s.reps.forEach((r, i) => { if (ex[i] > Math.max(0.05, med * 2.5)) drift.add(r); }); });
let framed = null;

function drawPath(g, P, r, upto, alpha, width, colorBySpeed, vmax) {
  const n = r.p.length / 3, m = Math.min(n - 1, upto);
  for (let i = 1; i <= m; i++) {
    const a = P([r.p[i * 3 - 3], r.p[i * 3 - 2], r.p[i * 3 - 1]]), b = P([r.p[i * 3], r.p[i * 3 + 1], r.p[i * 3 + 2]]);
    g.strokeStyle = colorBySpeed ? speedColor(Math.abs(r.v[i] ?? 0) / vmax, alpha) : `rgba(140,140,135,${alpha})`;
    g.lineWidth = width; g.beginPath(); g.moveTo(a[0], a[1]); g.lineTo(b[0], b[1]); g.stroke();
  }
}

function drawStage() {
  const { g, w, h } = fit(cv); g.clearRect(0, 0, w, h);
  const cur = repAt(t), set = cur ? cur.set : (setAt(t) || nearestSet(t));
  if (!set) { g.fillStyle = css('--text-dim'); g.font = '14px -apple-system'; g.textAlign = 'center'; g.fillText('这次训练没有识别到成组的重复动作', w / 2, h / 2); return; }
  const active = cur ? cur.rep : lastRepBefore(t, set);
  const target = active || set;
  if (target !== framed) { // 取景跟随当前次（过阻尼弹簧平滑过渡，零回弹）
    const fb = active ? rb.get(active) : bounds.get(set);
    cam.cx.to = fb.c[0]; cam.cy.to = fb.c[1]; cam.cz.to = fb.c[2]; cam.ext.to = Math.max(0.25, fb.ext); cam.zg.to = fb.mn[2] - 0.03;
    if (!framed) ['cx', 'cy', 'cz', 'ext', 'zg'].forEach(k => cam[k].x = cam[k].to);
    framed = target;
  }
  const scale = Math.min(w, h) * 0.62 / cam.ext.x * cam.zoom.x;
  const P = projector(w, h, cam.cx.x, cam.cy.x, cam.cz.x, scale);
  const vmax = Math.max(0.2, ...set.reps.map(r => r.pv));

  // 地面网格（10 cm）+ 轴向
  const zg = cam.zg.x, half = cam.ext.x * 0.8, stepG = 0.1, gcx = cam.cx.x, gcy = cam.cy.x;
  const gx0 = Math.floor((gcx - half) / stepG) * stepG, gy0 = Math.floor((gcy - half) / stepG) * stepG;
  g.lineWidth = 1; g.strokeStyle = css('--grid');
  for (let x = gx0; x <= gcx + half + 1e-9; x += stepG) { const a = P([x, gy0, zg]), c = P([x, gcy + half, zg]); g.beginPath(); g.moveTo(a[0], a[1]); g.lineTo(c[0], c[1]); g.stroke(); }
  for (let y = gy0; y <= gcy + half + 1e-9; y += stepG) { const a = P([gx0, y, zg]), c = P([gcx + half, y, zg]); g.beginPath(); g.moveTo(a[0], a[1]); g.lineTo(c[0], c[1]); g.stroke(); }
  const o = P([gx0, gy0, zg]), ax = [[stepG, 0, 0, 'x', '#ef4b3c'], [0, stepG, 0, 'y', '#18b6a4'], [0, 0, stepG, 'z↑', '#3b6cff']];
  ax.forEach(([dx, dy, dz, n, col]) => { const e = P([gx0 + dx, gy0 + dy, zg + dz]); g.strokeStyle = col; g.lineWidth = 2; g.beginPath(); g.moveTo(o[0], o[1]); g.lineTo(e[0], e[1]); g.stroke(); g.fillStyle = col; g.font = '11px -apple-system'; g.fillText(n, e[0] + 3, e[1] - 3); });

  // 本组其它次（淡显）
  if (overlay) set.reps.forEach(r => { if (r !== active && !drift.has(r)) drawPath(g, P, r, 1e9, 0.16, 1.5, false, vmax); });
  if (active && drift.has(active)) { g.fillStyle = css('--text-dim'); g.font = '12px -apple-system'; g.fillText('这一次积分漂移较大，轨迹仅供参考', 14, h - 16); }
  if (!active) { g.fillStyle = css('--text-dim'); g.font = '13px -apple-system'; g.textAlign = 'center'; g.fillText('组开始前', w / 2, h - 18); g.textAlign = 'start'; return; }

  const n = active.p.length / 3, u = cur ? (t - active.s) / Math.max(1e-6, active.e - active.s) : 1;
  const upto = Math.max(0, Math.min(n - 1, Math.floor(u * (n - 1))));
  // 地面投影（帮助判断深度）
  g.strokeStyle = css('--grid'); g.lineWidth = 3; g.beginPath();
  for (let i = 0; i <= upto; i++) { const s = P([active.p[i * 3], active.p[i * 3 + 1], zg]); i ? g.lineTo(s[0], s[1]) : g.moveTo(s[0], s[1]); } g.stroke();
  // 未走完的部分（虚线预示）+ 已走过部分（按速度着色）
  if (cur) { g.setLineDash([3, 5]); drawPath(g, P, { p: active.p.slice(upto * 3), v: active.v.slice(upto) }, 1e9, 0.22, 1.5, false, vmax); g.setLineDash([]); }
  drawPath(g, P, active, upto, cur ? 1 : 0.55, 3.5, true, vmax);
  // 手腕位置
  const hp = P([active.p[upto * 3], active.p[upto * 3 + 1], active.p[upto * 3 + 2]]), sp = P([active.p[upto * 3], active.p[upto * 3 + 1], zg]);
  g.strokeStyle = css('--grid'); g.lineWidth = 1; g.setLineDash([2, 3]); g.beginPath(); g.moveTo(sp[0], sp[1]); g.lineTo(hp[0], hp[1]); g.stroke(); g.setLineDash([]);
  g.save(); if (!RM && cur) { g.shadowColor = css('--glow'); g.shadowBlur = 16; }
  g.fillStyle = speedColor(Math.abs(active.v[upto] ?? 0) / vmax); g.beginPath(); g.arc(hp[0], hp[1], cur ? 7 : 5, 0, Math.PI * 2); g.fill(); g.restore();
}

/* ---------- 手表姿态模型 ---------- */
const wv = $('wv');
const BOX = [0.019, 0.0225, 0.0054]; // 半尺寸（m）：宽 38 × 高 45 × 厚 10.8 mm
const FACES = [[[1,0,0],'side'],[[-1,0,0],'side'],[[0,1,0],'side'],[[0,-1,0],'side'],[[0,0,1],'screen'],[[0,0,-1],'back']];
function faceVerts(nrm, half) {
  const k = nrm.findIndex(v => v !== 0), s = nrm[k], o = [0, 1, 2].filter(i => i !== k);
  return [[-1,-1],[1,-1],[1,1],[-1,1]].map(([a, b]) => { const v = [0, 0, 0]; v[k] = s * half[k]; v[o[0]] = a * half[o[0]]; v[o[1]] = b * half[o[1]]; return v; });
}
function drawWatch() {
  const { g, w, h } = fit(wv); g.clearRect(0, 0, w, h);
  const i = frameAt(t), q = [F.q[i * 4], F.q[i * 4 + 1], F.q[i * 4 + 2], F.q[i * 4 + 3]];
  const P = projector(w, h, 0, 0, 0, Math.min(w, h) * 4.4);
  const light = [0.3, -0.5, 0.8], L = Math.hypot(...light);
  const polys = [];
  const addBox = (half, off, kind) => FACES.forEach(([n, role]) => {
    const wn = rotQ(q, n), vs = faceVerts(n, half).map(v => rotQ(q, [v[0] + off[0], v[1] + off[1], v[2] + off[2]]));
    const pv = vs.map(P), depth = pv.reduce((a, p) => a + p[2], 0) / 4;
    const facing = -(wn[0] * Math.sin(cam.yaw.x) + wn[1] * Math.cos(cam.yaw.x)) * Math.cos(cam.pitch.x) + wn[2] * Math.sin(cam.pitch.x);
    if (facing <= 0) return;
    const lit = 0.55 + 0.45 * Math.max(0, (wn[0] * light[0] + wn[1] * light[1] + wn[2] * light[2]) / L);
    polys.push({ pv, depth, lit, role: kind || role });
  });
  addBox(BOX, [0, 0, 0]);
  addBox([0.0022, 0.0035, 0.0025], [BOX[0] + 0.0022, 0.006, 0], 'crown');
  addBox([0.012, 0.03, 0.0012], [0, BOX[1] + 0.03, -0.002], 'band');
  addBox([0.012, 0.03, 0.0012], [0, -BOX[1] - 0.03, -0.002], 'band');
  polys.sort((a, b) => b.depth - a.depth);
  const dark = matchMedia('(prefers-color-scheme: dark)').matches;
  polys.forEach(({ pv, lit, role }) => {
    const base = role === 'screen' ? [24, 26, 32] : role === 'crown' ? [239, 75, 60] : role === 'band' ? (dark ? [70, 72, 78] : [176, 180, 190]) : (dark ? [150, 152, 158] : [196, 199, 206]);
    g.fillStyle = `rgb(${base.map(c => Math.round(c * lit)).join(',')})`;
    g.beginPath(); pv.forEach((p, j) => j ? g.lineTo(p[0], p[1]) : g.moveTo(p[0], p[1])); g.closePath(); g.fill();
    if (role === 'screen') { // 表盘上的 12 点方向标记（设备 +y）
      const c = pv.reduce((a, p) => [a[0] + p[0] / 4, a[1] + p[1] / 4], [0, 0]), top = P(rotQ(q, [0, BOX[1] * 0.7, BOX[2]]));
      g.strokeStyle = '#3b6cff'; g.lineWidth = 2.5; g.lineCap = 'round'; g.beginPath(); g.moveTo(c[0], c[1]); g.lineTo(top[0], top[1]); g.stroke();
    }
  });
  // 重力方向
  const gO = P([-0.045, 0, 0.03]), gE = P([-0.045, 0, 0.005]);
  g.strokeStyle = css('--text-dim'); g.fillStyle = css('--text-dim'); g.lineWidth = 1.5; g.beginPath(); g.moveTo(gO[0], gO[1]); g.lineTo(gE[0], gE[1]); g.stroke();
  g.font = '11px -apple-system'; g.fillText('重力', gO[0] - 12, gO[1] - 6);
  g.fillText('手表姿态（红色为表冠，蓝线指向 12 点）', 10, h - 10);
}

/* ---------- 时间轴 ---------- */
const tl = $('tl'); let tlCache = null;
function drawTimeline() {
  const { g, w, h } = fit(tl);
  if (!tlCache || tlCache.w !== w || tlCache.h !== h) {
    const off = document.createElement('canvas'), d = devicePixelRatio || 1; off.width = w * d; off.height = h * d;
    const o = off.getContext('2d'); o.setTransform(d, 0, 0, d, 0, 0);
    const X = s => (s - T0) / Math.max(1e-6, T1 - T0) * (w - 20) + 10;
    D.sets.forEach(s => { o.fillStyle = 'rgba(59,108,255,.09)'; o.fillRect(X(s.s), 6, X(s.e) - X(s.s), h - 12);
      o.fillStyle = css('--text-dim'); o.font = '11px -apple-system'; o.fillText(`第${s.i}组`, X(s.s) + 4, 18);
      s.reps.forEach(r => { o.fillStyle = 'rgba(59,108,255,.35)'; o.fillRect(X(r.s), h - 12, 1, 6); }); });
    const line = (arr, lo, hi, col) => { o.strokeStyle = col; o.lineWidth = 1.2; o.beginPath();
      for (let i = 0; i < NF; i++) { const x = X(F.t[i]), y = h - 14 - (arr[i] - lo) / Math.max(1e-6, hi - lo) * (h - 32); i ? o.lineTo(x, y) : o.moveTo(x, y); } o.stroke(); };
    const gmax = Math.max(60, ...F.gy.slice().sort((a, b) => a - b).slice(Math.floor(NF * .99)));
    line(F.gy.map(v => Math.min(v, gmax)), 0, gmax, 'rgba(59,108,255,.55)');
    line(F.el, Math.min(...F.el), Math.max(...F.el), '#f5a524');
    tlCache = { w, h, off, X };
  }
  g.clearRect(0, 0, w, h); g.drawImage(tlCache.off, 0, 0, w, h);
  const x = tlCache.X(t); g.fillStyle = css('--text'); g.fillRect(x - 1, 4, 2, h - 8);
  g.beginPath(); g.arc(x, 4, 4, 0, Math.PI * 2); g.fill();
}

/* ---------- 读数与列表 ---------- */
let activeChip = null;
function updateReadouts() {
  const cur = repAt(t), i = frameAt(t), set = cur ? cur.set : setAt(t);
  $('time').textContent = `${fmtT(t - T0)} / ${fmtT(T1 - T0)}`;
  $('sEl').textContent = fmt(F.el[i], 0); $('sRo').textContent = fmt(F.ro[i], 0); $('sGy').textContent = fmt(F.gy[i], 0);
  if (cur) {
    const r = cur.rep, n = r.v.length, k = Math.min(n - 1, Math.max(0, Math.floor((t - r.s) / Math.max(1e-6, r.e - r.s) * (n - 1))));
    $('hudTitle').textContent = `第 ${cur.set.i} 组 · 第 ${r.i} 次`;
    $('hudSub').textContent = `行程 ${fmt(r.rom * 100, 1)} cm · 峰速 ${fmt(r.pv)} m/s · 峰加速 ${fmt(r.pa, 1)} m/s²`;
    $('sV').textContent = fmt(Math.abs(r.v[k])); $('sRom').textContent = fmt(r.rom * 100, 1); $('sSc').textContent = fmt(r.sc, 0);
  } else {
    $('hudTitle').textContent = set ? `第 ${set.i} 组 · 次间` : '休息 / 未在动作中';
    $('hudSub').textContent = set ? `计次依据：${set.kind} · 速度损失 ${fmt(set.loss, 0)}%` : `${D.sets.length} 组 · ${D.totalReps} 次（手表实时 ${D.live} 次）`;
    $('sV').textContent = '0.00'; $('sRom').textContent = '—'; $('sSc').textContent = '—';
  }
  const chip = cur ? chips.get(cur.rep) : null;
  if (chip !== activeChip) { activeChip?.setAttribute('aria-pressed', 'false'); chip?.setAttribute('aria-pressed', 'true'); activeChip = chip; }
}
const chips = new Map();
function buildList() {
  $('sub').textContent = `${D.activity} · ${D.start} · 时长 ${fmtT(D.dur)} · ${D.fs} Hz · 识别 ${D.sets.length} 组 ${D.totalReps} 次（手表实时 ${D.live} 次）· ${D.title}`;
  const box = $('reps');
  D.sets.forEach(s => {
    const sec = document.createElement('div'), h = document.createElement('h3'), row = document.createElement('div');
    h.textContent = `第 ${s.i} 组 · ${s.reps.length} 次 · 计次依据 ${s.kind}`; row.className = 'chips';
    s.reps.forEach(r => { const b = document.createElement('button'); b.textContent = `#${r.i} · ${fmt(r.rom * 100, 0)}cm · ${fmt(r.pv)}m/s`;
      b.setAttribute('aria-pressed', 'false'); b.onclick = () => { seek(r.s - 0.15); setPlaying(true); }; chips.set(r, b); row.appendChild(b); });
    sec.append(h, row); box.appendChild(sec);
  });
  if (!D.sets.length) box.innerHTML = '<div class="empty">没有识别到成组的重复动作：试试先静止 3 秒，再连续做 8~10 次</div>';
}

/* ---------- 控件 ---------- */
const ICON = { play: '<svg class="icon" viewBox="0 0 16 16" aria-hidden="true"><path fill="currentColor" d="M4 2.5v11l9-5.5z"/></svg>',
  pause: '<svg class="icon" viewBox="0 0 16 16" aria-hidden="true"><path fill="currentColor" d="M4 2.5h3v11H4zM9 2.5h3v11H9z"/></svg>' };
function setPlaying(p) { playing = p; $('play').innerHTML = (p ? ICON.pause + ' 暂停' : ICON.play + ' 播放'); $('play').setAttribute('aria-label', p ? '暂停' : '播放'); last = performance.now(); }
function seek(time) { t = Math.min(T1, Math.max(T0, time)); }
$('play').onclick = () => { if (t >= T1) t = T0; setPlaying(!playing); };
[0.25, 0.5, 1, 2, 4].forEach(v => { const b = document.createElement('button'); b.textContent = `${v}×`; b.setAttribute('aria-pressed', String(v === speed));
  b.onclick = () => { speed = v; [...$('speed').children].forEach(c => c.setAttribute('aria-pressed', String(c === b))); }; $('speed').appendChild(b); });
$('overlay').onclick = e => { overlay = !overlay; e.currentTarget.setAttribute('aria-pressed', String(overlay)); };
function resetView() { cam.yaw.to = VIEW.yaw; cam.pitch.to = VIEW.pitch; cam.zoom.to = 1; }
$('reset').onclick = resetView; stage.ondblclick = resetView;

// 拖动旋转：直接跟手（目标与当前值同步），松手不惯性
let drag = null;
stage.addEventListener('pointerdown', e => { drag = { x: e.clientX, y: e.clientY }; stage.setPointerCapture(e.pointerId); stage.classList.add('dragging'); });
stage.addEventListener('pointermove', e => { if (!drag) return;
  cam.yaw.to = cam.yaw.x = cam.yaw.x - (e.clientX - drag.x) * 0.008;
  cam.pitch.to = cam.pitch.x = Math.max(-1.45, Math.min(1.45, cam.pitch.x + (e.clientY - drag.y) * 0.008));
  cam.yaw.v = cam.pitch.v = 0; drag = { x: e.clientX, y: e.clientY }; });
stage.addEventListener('pointerup', () => { drag = null; stage.classList.remove('dragging'); });
stage.addEventListener('wheel', e => { e.preventDefault(); cam.zoom.to = Math.max(0.3, Math.min(6, cam.zoom.to * Math.exp(-e.deltaY * 0.0015))); }, { passive: false });

// 时间轴拖动定位
const tlBox = $('tlBox'); let scrub = false;
const scrubTo = e => { const r = tl.getBoundingClientRect(); seek(T0 + (e.clientX - r.left - 10) / Math.max(1, r.width - 20) * (T1 - T0)); };
tlBox.addEventListener('pointerdown', e => { scrub = true; tlBox.setPointerCapture(e.pointerId); scrubTo(e); });
tlBox.addEventListener('pointermove', e => scrub && scrubTo(e));
tlBox.addEventListener('pointerup', () => scrub = false);

addEventListener('keydown', e => {
  if (e.target.closest('button,select')) return;
  if (e.code === 'Space') { e.preventDefault(); $('play').click(); }
  if (e.code === 'ArrowRight' || e.code === 'ArrowLeft') {
    e.preventDefault(); const fwd = e.code === 'ArrowRight';
    const nxt = fwd ? reps.find(x => x.rep.s > t + 0.05) : [...reps].reverse().find(x => x.rep.s < t - 0.3);
    if (nxt) seek(nxt.rep.s - 0.15);
  }
});

// 反馈自熄：2.5 s 后淡出，重复触发重置计时
let toastTimer = 0;
function toast(msg) { const el = $('toast'); el.textContent = msg; el.classList.add('on'); clearTimeout(toastTimer); toastTimer = setTimeout(() => el.classList.remove('on'), 2500); }

// 录制：把主视图按当前组从头回放一遍，录成视频并下载
let recorder = null;
$('rec').onclick = () => {
  if (recorder) { if (recorder.state === 'recording') recorder.stop(); return; }
  const set = repAt(t)?.set || setAt(t) || nearestSet(t);
  if (!set || !cv.captureStream || !window.MediaRecorder) { toast('当前浏览器不支持录制'); return; }
  const type = ['video/mp4;codecs=avc1', 'video/webm;codecs=vp9', 'video/webm'].find(x => MediaRecorder.isTypeSupported(x)) || '';
  const chunks = []; recorder = new MediaRecorder(cv.captureStream(60), type ? { mimeType: type, videoBitsPerSecond: 8e6 } : {});
  recorder.ondataavailable = e => e.data.size && chunks.push(e.data);
  recorder.onstop = () => {
    const ext = (recorder.mimeType || type).includes('mp4') ? 'mp4' : 'webm', a = document.createElement('a');
    a.href = URL.createObjectURL(new Blob(chunks, { type: recorder.mimeType || type })); a.download = `LuckyStar-轨迹-第${set.i}组.${ext}`; a.click();
    recorder = null; $('rec').textContent = '录制本组视频'; $('rec').setAttribute('aria-pressed', 'false'); toast(`已保存第 ${set.i} 组轨迹视频`);
  };
  recorder.recStop = set.e + 0.4; seek(set.s - 0.3); setPlaying(true); recorder.start(250);
  $('rec').textContent = '停止录制'; $('rec').setAttribute('aria-pressed', 'true'); toast(`正在录制第 ${set.i} 组…`);
};

/* ---------- 主循环 ---------- */
function frame(now) {
  const dt = Math.min(0.1, (now - last) / 1000); last = now;
  if (playing) { t += dt * speed; if (t >= T1) { t = T1; setPlaying(false); } }
  if (recorder && recorder.state === 'recording' && t >= recorder.recStop) recorder.stop();
  Object.values(cam).forEach(s => stepSpring(s, dt));
  drawStage(); drawWatch(); drawTimeline(); updateReadouts();
  requestAnimationFrame(frame);
}
buildList(); setPlaying(playing);
if (D.sets[0]) seek(D.sets[0].s - 0.3);
addEventListener('resize', () => { tlCache = null; });
matchMedia('(prefers-color-scheme: dark)').addEventListener('change', () => { tlCache = null; });
requestAnimationFrame(frame);
</script></body></html>
"""#
}
