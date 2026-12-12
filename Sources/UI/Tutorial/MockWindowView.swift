import SwiftUI

struct MockWindowView: View {
    let step: TutorialStep
    let progress: TutorialProgress
    let transcript: String
    let speechStatus: String?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 5) {
                ForEach([Color.red, .yellow, .green], id: \.self) { color in
                    Circle().fill(color.opacity(0.75)).frame(width: 7, height: 7)
                }
                Spacer()
                Text(windowTitle).font(.caption.monospaced()).foregroundStyle(.secondary)
                Spacer()
                Image(systemName: "macwindow").foregroundStyle(.secondary).font(.caption)
            }
            .padding(12)
            .background(.white.opacity(0.055))
            GeometryReader { geometry in
                let size = geometry.size
                ZStack {
                    GridSurface()
                    switch step {
                    case .point: pointTarget(size)
                    case .pinch: dragWindow(size)
                    case .fist: document(size)
                    case .thumb: desktops(size)
                    case .speak, .send: message(size)
                    }
                    if [.point, .pinch, .speak].contains(step), let pointer = progress.pointer {
                        Circle()
                            .strokeBorder(progress.dragging || progress.speaking ? Theme.gold : Theme.cyan, lineWidth: 2)
                            .frame(width: 23, height: 23)
                            .shadow(color: .black.opacity(0.7), radius: 2)
                            .position(at(pointer, in: size))
                    }
                }
                .clipped()
            }
        }
        .background(.white.opacity(0.045))
        .clipShape(RoundedRectangle(cornerRadius: 15))
        .overlay(RoundedRectangle(cornerRadius: 15).strokeBorder(.white.opacity(0.12)))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(windowTitle)
        .accessibilityValue(accessibleStatus)
    }

    private var windowTitle: String {
        switch step {
        case .point: "Pointer practice"
        case .pinch: "Window practice"
        case .fist: "Practice document"
        case .thumb: "Practice desktops"
        case .speak, .send: "Practice messages"
        }
    }

    private var accessibleStatus: String {
        if progress.complete { return "Step complete" }
        if let speechStatus { return speechStatus }
        if !transcript.isEmpty && (step == .speak || step == .send) { return transcript }
        return "Waiting for gesture"
    }

    private func pointTarget(_ size: CGSize) -> some View {
        ZStack {
            Circle().fill(Theme.cyan.opacity(0.16)).frame(width: 64, height: 64)
            Circle().strokeBorder(Theme.cyan.opacity(0.80), style: StrokeStyle(lineWidth: 1, dash: [3, 4]))
                .frame(width: 64, height: 64)
            Image(systemName: progress.complete ? "checkmark" : "plus")
                .font(.title2.weight(.medium)).foregroundStyle(Theme.cyan)
        }
        .position(at(TutorialProgress.pointTarget, in: size))
    }

    private func dragWindow(_ size: CGSize) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(Theme.cyan.opacity(0.55), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
                .frame(width: size.width * 0.40, height: size.height * 0.30)
                .position(at(TutorialProgress.windowTarget, in: size))
            VStack(spacing: 0) {
                HStack {
                    Image(systemName: "line.3.horizontal").font(.caption2)
                    Text("Drag here").font(.caption.weight(.semibold))
                    Spacer()
                }
                .padding(.horizontal, 8)
                .frame(height: size.height * 0.105)
                .background(Theme.gold)
                .foregroundStyle(.black)
                Spacer()
                Image(systemName: progress.complete ? "checkmark.circle" : "rectangle.on.rectangle")
                    .foregroundStyle(Theme.cyan)
                Spacer()
            }
            .frame(width: size.width * 0.40, height: size.height * 0.30)
            .background(Color(red: 0.15, green: 0.19, blue: 0.23))
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .position(at(progress.window, in: size))
        }
    }

    private func document(_ size: CGSize) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Field notes").font(.headline).foregroundStyle(Theme.cyan)
            ForEach(0..<18) { line in
                Capsule().fill(.white.opacity(line % 3 == 0 ? 0.22 : 0.12))
                    .frame(width: size.width * (line % 4 == 3 ? 0.42 : 0.62), height: 5)
            }
        }
        .padding(22)
        .frame(width: size.width, alignment: .leading)
        .offset(y: CGFloat(progress.scroll) * size.height * 2)
        .frame(width: size.width, height: size.height, alignment: .top)
    }

    private func desktops(_ size: CGSize) -> some View {
        HStack(spacing: 8) {
            ForEach(0..<3) { index in
                VStack(spacing: 8) {
                    Image(systemName: index == progress.desktop ? "macwindow" : "rectangle")
                        .font(.title2).foregroundStyle(index == progress.desktop ? Theme.cyan : .secondary)
                    Text("Space \(index + 1)").font(.caption.monospaced())
                }
                .frame(maxWidth: .infinity)
                .frame(height: size.height * 0.36)
                .background(.white.opacity(index == progress.desktop ? 0.12 : 0.04),
                            in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(index == progress.desktop ? Theme.cyan.opacity(0.8) : .clear))
            }
        }
        .padding(16)
    }

    private func message(_ size: CGSize) -> some View {
        let field = TutorialProgress.messageField
        let sent = step == .send && progress.complete
        let displayed = transcript.isEmpty ? (step == .send ? "Hello from Midair!" : "Message") : transcript
        return ZStack {
            if sent {
                Label(displayed, systemImage: "checkmark.circle.fill")
                    .font(.callout)
                    .lineLimit(4)
                    .padding(12)
                    .background(Theme.cyan.opacity(0.20), in: RoundedRectangle(cornerRadius: 10))
                    .padding()
            } else {
                HStack {
                    Text(displayed).lineLimit(2)
                        .foregroundStyle(transcript.isEmpty && step == .speak ? .secondary : .primary)
                    Spacer()
                    Image(systemName: progress.speaking ? "waveform" : "arrow.up.circle.fill")
                        .foregroundStyle(progress.speaking ? Theme.gold : Theme.cyan)
                }
                .font(.callout)
                .padding(.horizontal, 12)
                .frame(width: size.width * field.width, height: size.height * field.height)
                .background(Color(red: 0.13, green: 0.17, blue: 0.21), in: RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Theme.cyan.opacity(0.45)))
                .position(x: size.width * field.midX, y: size.height * field.midY)
                if let speechStatus {
                    Text(speechStatus).font(.caption.monospaced()).foregroundStyle(Theme.gold)
                        .position(x: size.width / 2, y: size.height * 0.56)
                }
            }
        }
    }

    private func at(_ point: SIMD2<Float>, in size: CGSize) -> CGPoint {
        CGPoint(x: CGFloat(point.x) * size.width, y: CGFloat(point.y) * size.height)
    }
}

private struct GridSurface: View {
    var body: some View {
        Canvas { context, size in
            var grid = Path()
            for x in stride(from: CGFloat.zero, to: size.width, by: 22) {
                grid.move(to: CGPoint(x: x, y: 0))
                grid.addLine(to: CGPoint(x: x, y: size.height))
            }
            for y in stride(from: CGFloat.zero, to: size.height, by: 22) {
                grid.move(to: CGPoint(x: 0, y: y))
                grid.addLine(to: CGPoint(x: size.width, y: y))
            }
            context.stroke(grid, with: .color(.white.opacity(0.045)), lineWidth: 1)
        }
    }
}
