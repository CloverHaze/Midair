import SwiftUI

/// Dots-and-bones hand drawing. Give it one pose, or a sequence to loop through.
/// Respects Reduce Motion by showing the first pose only.
struct LandmarkHandView: View {
    var poses: [HandPose]
    var secondsPerPose: Double = 1.2
    var color: Color = Theme.cyan
    var highlight: Set<Int> = []
    var lineWidth: CGFloat = 2

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(pose: HandPose, color: Color = Theme.cyan, highlight: Set<Int> = []) {
        self.poses = [pose]
        self.color = color
        self.highlight = highlight
    }

    init(poses: [HandPose], secondsPerPose: Double = 1.2, color: Color = Theme.cyan, highlight: Set<Int> = []) {
        self.poses = poses
        self.secondsPerPose = secondsPerPose
        self.color = color
        self.highlight = highlight
    }

    var body: some View {
        if poses.count < 2 || reduceMotion {
            HandCanvas(pose: poses.first ?? .open, color: color, highlight: highlight, lineWidth: lineWidth)
        } else {
            TimelineView(.animation) { context in
                HandCanvas(pose: pose(at: context.date), color: color, highlight: highlight, lineWidth: lineWidth)
            }
        }
    }

    private func pose(at date: Date) -> HandPose {
        let t = date.timeIntervalSinceReferenceDate / secondsPerPose
        let i = Int(t) % poses.count
        let frac = t - floor(t)
        // Hold each pose for 60% of its slot, then ease into the next.
        let blend = frac < 0.6 ? 0 : smoothstep((frac - 0.6) / 0.4)
        return poses[i].interpolated(to: poses[(i + 1) % poses.count], CGFloat(blend))
    }

    private func smoothstep(_ x: Double) -> Double { x * x * (3 - 2 * x) }
}

struct HandCanvas: View {
    var pose: HandPose
    var color: Color
    var highlight: Set<Int> = []
    var lineWidth: CGFloat = 2

    var body: some View {
        Canvas { ctx, size in
            let side = min(size.width, size.height)
            let ox = (size.width - side) / 2, oy = (size.height - side) / 2
            func pt(_ i: Int) -> CGPoint {
                CGPoint(x: ox + pose.points[i].x * side, y: oy + pose.points[i].y * side)
            }
            var bones = Path()
            for (a, b) in HandPose.bones {
                bones.move(to: pt(a))
                bones.addLine(to: pt(b))
            }
            ctx.stroke(bones, with: .color(color.opacity(0.55)), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
            let r = max(2.5, side * 0.018)
            for i in 0..<21 {
                let c = pt(i)
                let isHot = highlight.contains(i)
                let rr = isHot ? r * 1.6 : (HandPose.fingertips.contains(i) ? r * 1.2 : r)
                let rect = CGRect(x: c.x - rr, y: c.y - rr, width: rr * 2, height: rr * 2)
                if isHot {
                    ctx.fill(Path(ellipseIn: rect.insetBy(dx: -rr, dy: -rr)), with: .color(Theme.gold.opacity(0.25)))
                }
                ctx.fill(Path(ellipseIn: rect), with: .color(isHot ? Theme.gold : color))
            }
        }
        .accessibilityHidden(true)
    }
}

#Preview {
    LandmarkHandView(poses: [.open, .pinch, .fist, .thumbSideways, .thumbsUp, .peace])
        .frame(width: 240, height: 240)
        .background(Theme.tutorialBackground)
}
