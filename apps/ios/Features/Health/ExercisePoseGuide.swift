import SwiftUI

/// 精编库中暂时没有实拍或渲染短片的动作，按支撑点和器械位置展示关键姿势。
struct ExercisePoseGuide: View {
    let exerciseID: String
    @Environment(\.colorScheme) private var appearance

    static func supports(_ id: String) -> Bool { Movement(rawValue: id) != nil }

    var body: some View {
        if let movement = Movement(rawValue: exerciseID) {
            let poses = movement.poses
            let dark = appearance == .dark
            HStack(alignment: .top, spacing: 0) {
                ForEach(poses.indices, id: \.self) { index in
                    let pose = poses[index]
                    VStack(spacing: 1) {
                        Canvas { context, size in
                            // 共用 160 × 180 的关节坐标。地面动作裁去头顶多余空间。
                            let scale = size.width / 160
                            context.scaleBy(x: scale, y: scale)
                            context.translateBy(x: 0, y: -movement.inset)
                            Illustration(context: context, dark: dark).draw(pose)
                        }
                        .aspectRatio(160 / (180 - movement.inset), contentMode: .fit)
                        .overlay(alignment: .leading) {
                            if index != 0 {
                                Image(systemName: "chevron.right")
                                    .font(.caption.bold())
                                    .foregroundStyle(.secondary)
                                    .offset(x: -4)
                            }
                        }
                        Text(pose.caption)
                            .font(.subheadline.weight(.medium))
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 12)
            .background(dark ? Color(white: 0.14) : Color(red: 0.96, green: 0.96, blue: 0.94),
                        in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(poses.map(\.caption).joined(separator: "，然后"))
            .accessibilityIdentifier("exercisePoseGuide.\(exerciseID)")
        }
    }
}

private func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

private struct Arm {
    let elbow: CGPoint
    let hand: CGPoint
    init(_ x: CGFloat, _ y: CGFloat, _ u: CGFloat, _ v: CGFloat) {
        elbow = p(x, y)
        hand = p(u, v)
    }
}

private struct Leg {
    let knee: CGPoint
    let ankle: CGPoint
    let angle: CGFloat
    init(_ x: CGFloat, _ y: CGFloat, _ u: CGFloat, _ v: CGFloat, _ angle: CGFloat = 0) {
        knee = p(x, y)
        ankle = p(u, v)
        self.angle = angle
    }
}

private struct Arrow {
    let start: CGPoint
    let end: CGPoint
    let bend: CGFloat
    init(_ x: CGFloat, _ y: CGFloat, _ u: CGFloat, _ v: CGFloat, _ bend: CGFloat = 0) {
        start = p(x, y)
        end = p(u, v)
        self.bend = bend
    }
}

private enum Gear { case none, bells, extensionBell, ropeAbove, ropeBelow, mat }

private struct Pose {
    let caption: String
    var hip = p(80, 96)
    var shoulder = p(80, 54)
    var arm = Arm(80, 75, 84, 94)
    var leg = Leg(81, 129, 80, 161)
    var otherArm: Arm?
    var otherLeg: Leg?
    var front = false
    var gear = Gear.none
    var arrow: Arrow?
}

private enum Movement: String {
    case crunch, plank, burpee
    case pushUp = "push_up", calf = "standing_calf_raise", squat = "dumbbell_squat"
    case hinge = "dumbbell_romanian_deadlift", extensionLift = "dumbbell_overhead_tricep_extension"
    case jack = "jumping_jack", press = "dumbbell_shoulder_press", skip = "jump_rope"
    case run = "outdoor_running", knees = "high_knees"

    var inset: CGFloat {
        switch self {
        case .crunch, .pushUp, .plank: 84
        default: 0
        }
    }

    var poses: [Pose] {
        switch self {
        case .crunch:
            [Pose(caption: "屈膝仰卧", hip: p(87, 157), shoulder: p(45, 157), arm: Arm(65, 151, 84, 146),
                  leg: Leg(106, 129, 127, 161), gear: .mat),
             Pose(caption: "呼气卷肩", hip: p(87, 157), shoulder: p(49, 137), arm: Arm(69, 135, 89, 133),
                  leg: Leg(106, 129, 127, 161), gear: .mat, arrow: Arrow(13, 149, 37, 108, -12))]
        case .plank:
            [Pose(caption: "屈膝肘撑", hip: p(80, 143), shoulder: p(119, 141), arm: Arm(119, 163, 136, 163),
                  leg: Leg(52, 161, 23, 145, 127), gear: .mat),
             Pose(caption: "伸腿保持", hip: p(80, 146), shoulder: p(119, 141), arm: Arm(119, 163, 136, 163),
                  leg: Leg(49, 150, 18, 154, 100), gear: .mat, arrow: Arrow(75, 119, 34, 124))]
        case .pushUp:
            [Pose(caption: "屈肘下放", hip: p(82, 148), shoulder: p(124, 144), arm: Arm(104, 143, 114, 162),
                  leg: Leg(49, 151, 17, 154, 99), gear: .mat),
             Pose(caption: "推起身体", hip: p(76, 131), shoulder: p(115, 120), arm: Arm(114, 141, 114, 162),
                  leg: Leg(46, 143, 17, 154, 99), gear: .mat, arrow: Arrow(87, 112, 87, 91))]
        case .calf:
            [Pose(caption: "全脚掌着地"),
             Pose(caption: "脚跟抬起", hip: p(87, 87), shoulder: p(87, 45), arm: Arm(87, 66, 91, 85),
                  leg: Leg(88, 120, 87, 152, 48), arrow: Arrow(68, 164, 68, 139))]
        case .squat:
            [Pose(caption: "持铃下蹲", hip: p(58, 126), shoulder: p(79, 89), arm: Arm(79, 110, 80, 130),
                  leg: Leg(91, 130, 80, 161), gear: .bells),
             Pose(caption: "蹬地站起", gear: .bells, arrow: Arrow(48, 124, 48, 80))]
        case .hinge:
            [Pose(caption: "屈髋后移", hip: p(61, 101), shoulder: p(100, 85), arm: Arm(101, 106, 102, 126),
                  leg: Leg(86, 127, 80, 161), gear: .bells),
             Pose(caption: "伸髋站直", arm: Arm(88, 74, 92, 94), gear: .bells, arrow: Arrow(129, 95, 107, 56, 12))]
        case .extensionLift:
            [Pose(caption: "屈肘放下", arm: Arm(78, 31, 60, 43), gear: .extensionBell),
             Pose(caption: "固定上臂伸肘", arm: Arm(78, 31, 78, 13), gear: .extensionBell, arrow: Arrow(45, 44, 60, 12, -11))]
        case .jack:
            [Pose(caption: "并脚站立", arm: Arm(100, 74, 103, 94), leg: Leg(86, 129, 86, 161), front: true),
             Pose(caption: "跳开举臂", hip: p(80, 102), shoulder: p(80, 60), arm: Arm(104, 41, 88, 23),
                  leg: Leg(105, 131, 121, 161, 8), front: true, arrow: Arrow(137, 92, 119, 27, 20))]
        case .press:
            [Pose(caption: "肩上持铃", arm: Arm(113, 63, 113, 42), leg: Leg(92, 129, 96, 161), front: true, gear: .bells),
             Pose(caption: "向上推举", arm: Arm(101, 34, 99, 14), leg: Leg(92, 129, 96, 161), front: true,
                  gear: .bells, arrow: Arrow(132, 54, 132, 15))]
        case .skip:
            [Pose(caption: "手腕摇绳", arm: Arm(98, 74, 111, 88), leg: Leg(86, 129, 86, 161), front: true, gear: .ropeAbove),
             Pose(caption: "轻跳过绳", hip: p(80, 86), shoulder: p(80, 44), arm: Arm(98, 64, 111, 78),
                  leg: Leg(86, 119, 86, 151), front: true, gear: .ropeBelow, arrow: Arrow(110, 149, 110, 124))]
        case .run:
            [Pose(caption: "轻落脚", shoulder: p(88, 55), arm: Arm(70, 67, 85, 82),
                  leg: Leg(99, 123, 88, 160, 7), otherArm: Arm(95, 75, 114, 67), otherLeg: Leg(59, 120, 30, 106, 106)),
             Pose(caption: "蹬地送髋", hip: p(76, 96), shoulder: p(85, 55), arm: Arm(93, 74, 112, 65),
                  leg: Leg(58, 123, 41, 152, 51), otherArm: Arm(65, 68, 76, 85),
                  otherLeg: Leg(106, 109, 93, 140, 18), arrow: Arrow(111, 36, 145, 36))]
        case .knees:
            [Pose(caption: "屈肘准备", arm: Arm(91, 72, 109, 63), otherArm: Arm(62, 66, 72, 84)),
             Pose(caption: "交替抬膝", arm: Arm(63, 66, 75, 82), leg: Leg(113, 95, 112, 128),
                  otherArm: Arm(87, 73, 105, 63), otherLeg: Leg(78, 129, 78, 161), arrow: Arrow(136, 119, 136, 88))]
        case .burpee:
            [Pose(caption: "蹲下撑地", hip: p(55, 143), shoulder: p(90, 120), arm: Arm(97, 140, 103, 161),
                  leg: Leg(82, 122, 70, 152, 49)),
             Pose(caption: "向后跳伸", hip: p(76, 131), shoulder: p(115, 120), arm: Arm(114, 141, 114, 162),
                  leg: Leg(46, 143, 17, 154, 99), arrow: Arrow(52, 113, 14, 113)),
             Pose(caption: "收腿跳起", hip: p(80, 87), shoulder: p(80, 45), arm: Arm(105, 27, 112, 8),
                  leg: Leg(90, 120, 92, 151), front: true, arrow: Arrow(133, 89, 133, 47))]
        }
    }
}

private struct Illustration {
    let context: GraphicsContext
    let dark: Bool
    private let skin = Color(red: 0.81, green: 0.48, blue: 0.32)
    private let shade = Color(red: 0.57, green: 0.28, blue: 0.20)
    private var ink: Color { dark ? Color(red: 0.20, green: 0.27, blue: 0.36) : Color(red: 0.10, green: 0.13, blue: 0.19) }
    private var shorts: Color { dark ? Color(red: 0.31, green: 0.41, blue: 0.52) : Color(red: 0.19, green: 0.25, blue: 0.34) }
    private let gold = Color(red: 1, green: 0.72, blue: 0.12)
    private let orange = Color(red: 0.95, green: 0.42, blue: 0.05)
    private var accent: Color { dark ? gold : Color(red: 0.81, green: 0.30, blue: 0.01) }

    private func local(_ origin: CGPoint, _ radians: CGFloat = 0, mirror: Bool = false,
                       draw: (Illustration) -> Void) {
        var c = context
        c.translateBy(x: origin.x, y: origin.y)
        c.rotate(by: .radians(radians))
        if mirror { c.scaleBy(x: -1, y: 1) }
        draw(Illustration(context: c, dark: dark))
    }

    private func shape(_ points: [CGPoint], _ color: Color) {
        var path = Path()
        path.addLines(points)
        path.closeSubpath()
        context.fill(path, with: .color(color))
    }

    private func oval(_ center: CGPoint, _ x: CGFloat, _ y: CGFloat, _ color: Color) {
        let box = CGRect(x: center.x - x, y: center.y - y, width: 2*x, height: 2*y)
        context.fill(Path(ellipseIn: box), with: .color(color))
    }

    private func line(_ a: CGPoint, _ b: CGPoint, _ width: CGFloat, _ color: Color) {
        var path = Path()
        path.move(to: a)
        path.addLine(to: b)
        context.stroke(path, with: .color(color), style: .init(lineWidth: width, lineCap: .round))
    }

    /// 以两关节为长轴，近端和远端采用不同宽度。四肢中段有弧度，端点用圆弧衔接。
    private func limb(_ a: CGPoint, _ b: CGPoint, _ start: CGFloat, _ end: CGFloat, _ color: Color) {
        let delta = p(b.x-a.x, b.y-a.y)
        let d = hypot(delta.x, delta.y)
        local(a, atan2(delta.y, delta.x)) { layer in
            var path = Path()
            path.move(to: p(0, -start))
            path.addQuadCurve(to: p(d, -end), control: p(d * 0.4, -start - 1))
            path.addArc(center: p(d, 0), radius: end, startAngle: .degrees(-90), endAngle: .degrees(90), clockwise: false)
            path.addQuadCurve(to: p(0, start), control: p(d * 0.45, start + 1.2))
            path.addArc(center: .zero, radius: start, startAngle: .degrees(90), endAngle: .degrees(270), clockwise: false)
            layer.context.fill(path, with: .color(color))
        }
    }

    private func shoe(_ leg: Leg, far: Bool, front: Bool) {
        local(leg.ankle, leg.angle * .pi / 180) { layer in
            let toe: CGFloat = front ? 7 : 15
            layer.shape([p(-4,-1), p(3,-2), p(toe-2,2), p(toe,4), p(toe,6), p(-5,6)], far ? shorts : ink)
            layer.line(p(-4,6), p(toe-1,6), 2, .white)
            layer.line(p(1,1), p(4,2), 1.5, gold)
        }
    }

    private func leg(_ limb: Leg, hip: CGPoint, far: Bool, front: Bool) {
        let k = limb.knee, a = limb.ankle
        let tone = far ? shade : skin
        self.limb(hip, k, 9, 5.3, tone)
        self.limb(k, a, 5.1, 3.2, tone)
        let hem = p(hip.x * 0.42 + k.x * 0.58, hip.y * 0.42 + k.y * 0.58)
        self.limb(hip, hem, 10, 7.2, far ? ink : shorts)
        line(p(hem.x + 2, hem.y-2), p(hip.x+2, hip.y+2), 1.6, .white.opacity(0.27))
        line(p(a.x*0.8+k.x*0.2, a.y*0.8+k.y*0.2), a, 7, .white)
        shoe(limb, far: far, front: front)
    }

    private func bell(_ hand: CGPoint, endOn: Bool, vertical: Bool) {
        if endOn {
            oval(hand, 8.4, 8.4, ink)
            oval(hand, 6.5, 6.5, shorts)
            oval(hand, 3.6, 3.6, ink)
            oval(hand, 1.8, 1.8, .white)
        } else {
            local(hand, vertical ? .pi/2 : 0) { layer in
                layer.line(p(-10,0), p(10,0), 3, .gray)
                for x: CGFloat in [-9, 9] {
                    layer.line(p(x,-5), p(x,5), 6, ink)
                    layer.line(p(x,-4), p(x,3), 2.5, shorts)
                }
                layer.oval(.zero, 4, 3.6, skin)
            }
        }
    }

    private func arm(_ arm: Arm, shoulder: CGPoint, pose: Pose, far: Bool) {
        let e = arm.elbow, h = arm.hand
        let tone = far ? shade : skin
        limb(shoulder, e, 5.2, 3.8, tone)
        limb(e, h, 3.8, 2.7, tone)
        let hem = p(shoulder.x * 0.7 + e.x * 0.3, shoulder.y * 0.7 + e.y * 0.3)
        limb(shoulder, hem, 6.5, 5.6, far ? orange : gold)
        if h.y >= 161 {
            line(p(h.x-1,165), p(h.x+8,165), 5, tone)
        } else {
            oval(h, 3.8, 4.2, tone)
        }
        switch pose.gear {
        case .bells: bell(h, endOn: !pose.front, vertical: false)
        case .extensionBell: if !far { bell(h, endOn: false, vertical: true) }
        case .ropeBelow, .ropeAbove:
            let side: CGFloat = far ? -1 : 1
            line(p(h.x+side, h.y), p(h.x+side*7, h.y+3), 3, ink)
        default: break
        }
    }

    private func torso(_ pose: Pose) {
        let a = pose.hip, b = pose.shoulder
        let d = hypot(a.x-b.x, a.y-b.y)
        local(b, atan2(b.x-a.x, a.y-b.y)) { layer in
            let shoulder: CGFloat = pose.front ? 15 : 10
            let waist: CGFloat = pose.front ? 12 : 9
            let neck: CGFloat = pose.gear == .extensionBell ? 7 : 0
            layer.line(p(neck,-13), .zero, 8, shade)
            layer.oval(p(0,d), waist+1.5, 10, shorts)
            var shirt = Path()
            shirt.move(to: p(-shoulder, 0))
            shirt.addQuadCurve(to: p(shoulder,0), control: p(0,-14))
            shirt.addCurve(to: p(waist,d-4), control1: p(shoulder+4,16), control2: p(waist-4,21))
            shirt.addQuadCurve(to: p(-waist,d-4), control: p(0,d))
            shirt.addCurve(to: p(-shoulder,0), control1: p(-waist+2,16), control2: p(-shoulder-4,10))
            layer.context.fill(shirt, with: .linearGradient(.init(colors: [orange, gold]),
                                                           startPoint: p(-shoulder,25), endPoint: p(shoulder,10)))
            layer.shape([p(-waist,d-4), p(-waist-1,10), p(-waist+3,22), p(2,d-3)], ink.opacity(0.12))
            layer.line(p(4,3), p(7,3), 1.8, .white)
            layer.local(p(neck,-17)) { $0.head(front: pose.front) }
        }
    }

    private func head(front: Bool) {
        oval(.zero, 8, 10, skin)
        if front {
            oval(p(0,-6), 8.7, 5.6, ink)
            oval(p(-7,-3), 2.4, 5.3, ink)
            oval(p(7,-3), 2.4, 5.3, ink)
            for x: CGFloat in [-3,3] { oval(p(x,1), 0.9, 1.1, ink) }
        } else {
            shape([p(6,-2), p(10,3), p(6,4)], skin)
            oval(p(-4,-3), 5.4, 8, ink)
            oval(p(0,-7), 8.8, 4.8, ink)
            oval(p(-1,2), 2.6, 3, skin)
            oval(p(5,0), 0.9, 1, ink)
        }
    }

    private func arrow(_ arrow: Arrow) {
        let a = arrow.start, b = arrow.end
        let angle = atan2(b.y-a.y, b.x-a.x)
        let control = p((a.x+b.x)/2 - sin(angle)*arrow.bend, (a.y+b.y)/2 + cos(angle)*arrow.bend)
        var path = Path()
        path.move(to: a)
        path.addQuadCurve(to: b, control: control)
        let angleAtEnd = atan2(b.y-control.y, b.x-control.x)
        for delta: CGFloat in [-0.65,0.65] {
            path.move(to: b)
            path.addLine(to: p(b.x-8*cos(angleAtEnd+delta), b.y-8*sin(angleAtEnd+delta)))
        }
        context.stroke(path, with: .color(accent), style: .init(lineWidth: 2.8, lineCap: .round))
    }

    func draw(_ pose: Pose) {
        let front = pose.front, hip = pose.hip, shoulder = pose.shoulder
        let limb = pose.leg, arm = pose.arm
        let rearArm = pose.otherArm ?? (front ? Arm(160-arm.elbow.x, arm.elbow.y, 160-arm.hand.x, arm.hand.y)
            : Arm(arm.elbow.x+5, arm.elbow.y-2, arm.hand.x+6, arm.hand.y-2))
        let rearLeg = pose.otherLeg ?? (front ? Leg(160-limb.knee.x, limb.knee.y, 160-limb.ankle.x, limb.ankle.y)
            : Leg(limb.knee.x-5, limb.knee.y-2, limb.ankle.x-6, limb.ankle.y-2, limb.angle))
        if pose.gear == .mat {
            line(p(8,169), p(151,169), 4.5, dark ? .gray : shorts.opacity(0.5))
        } else {
            oval(p(80,168), 49, 3, (dark ? Color.white : Color.black).opacity(0.13))
        }
        if pose.gear == .ropeAbove || pose.gear == .ropeBelow {
            let y: CGFloat = pose.gear == .ropeAbove ? -20 : 195
            var rope = Path()
            rope.move(to: p(rearArm.hand.x-7, rearArm.hand.y+3))
            rope.addCurve(to: p(arm.hand.x+7, arm.hand.y+3), control1: p(-8,y), control2: p(168,y))
            context.stroke(rope, with: .color(accent), lineWidth: 2)
        }
        let width: CGFloat = front ? 14 : 0
        self.arm(rearArm, shoulder: p(shoulder.x-width, shoulder.y), pose: pose, far: true)
        leg(rearLeg, hip: p(hip.x-(front ? 7 : 0),hip.y), far: true, front: front)
        leg(limb, hip: p(hip.x+(front ? 7 : 0),hip.y), far: false, front: front)
        torso(pose)
        self.arm(arm, shoulder: p(shoulder.x+width, shoulder.y), pose: pose, far: false)
        if let arrow = pose.arrow { self.arrow(arrow) }
    }
}
