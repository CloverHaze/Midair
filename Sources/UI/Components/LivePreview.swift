import SwiftUI
import AVFoundation

/// Camera image (optional) with the tracked skeleton on top, at the camera's aspect ratio.
/// The image comes from an `AVCaptureVideoPreviewLayer`: its pixels never pass through Midair's code.
struct LivePreview: View {
    var session: AVCaptureSession?
    var hand: HandFrame?
    var imageSize: CGSize
    var showImage: Bool
    var lineWidth: CGFloat = 2.5

    var body: some View {
        ZStack {
            Color.black
            if showImage, let session {
                CameraPreviewLayerView(session: session)
            }
            LiveHandOverlay(hand: hand, lineWidth: lineWidth)
        }
        .aspectRatio(imageSize.width / max(imageSize.height, 1), contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .accessibilityElement()
        .accessibilityLabel(hand == nil ? "Camera preview, no hand detected" : "Camera preview, hand detected")
    }
}

/// Draws a `HandFrame` stretched over the full view (user space maps 1:1 onto the preview).
struct LiveHandOverlay: View {
    var hand: HandFrame?
    var color: Color = Theme.cyan
    var lineWidth: CGFloat = 2.5

    var body: some View {
        Canvas { ctx, size in
            guard let hand else { return }
            func pt(_ i: Int) -> CGPoint {
                CGPoint(x: CGFloat(hand.points[i].x) * size.width, y: CGFloat(hand.points[i].y) * size.height)
            }
            var bones = Path()
            for (a, b) in HandPose.bones {
                bones.move(to: pt(a))
                bones.addLine(to: pt(b))
            }
            ctx.stroke(bones, with: .color(color.opacity(0.7)), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
            let r = max(3, min(size.width, size.height) * 0.012)
            for i in 0..<HandFrame.landmarkCount {
                let c = pt(i)
                let rr = HandPose.fingertips.contains(i) ? r * 1.3 : r
                let conf = Double(hand.pointConfidences[i])
                ctx.fill(Path(ellipseIn: CGRect(x: c.x - rr, y: c.y - rr, width: rr * 2, height: rr * 2)),
                         with: .color(color.opacity(0.35 + 0.65 * conf)))
            }
        }
        .accessibilityHidden(true)
    }
}

/// Hosts an `AVCaptureVideoPreviewLayer`, mirrored so it matches user space.
struct CameraPreviewLayerView: NSViewRepresentable {
    var session: AVCaptureSession

    func makeNSView(context: Context) -> PreviewNSView {
        let view = PreviewNSView()
        view.previewLayer.session = session
        return view
    }

    func updateNSView(_ view: PreviewNSView, context: Context) {
        if view.previewLayer.session !== session { view.previewLayer.session = session }
        view.applyMirroring()
    }

    final class PreviewNSView: NSView {
        let previewLayer = AVCaptureVideoPreviewLayer()

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            previewLayer.videoGravity = .resizeAspectFill
            layer = previewLayer
        }

        required init?(coder: NSCoder) { fatalError("not used") }

        override func layout() {
            super.layout()
            applyMirroring()
        }

        func applyMirroring() {
            guard let c = previewLayer.connection, c.isVideoMirroringSupported else { return }
            if c.automaticallyAdjustsVideoMirroring { c.automaticallyAdjustsVideoMirroring = false }
            if !c.isVideoMirrored { c.isVideoMirrored = true }
        }
    }
}
