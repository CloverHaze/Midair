import SwiftUI

struct PermissionRow: View {
    var kind: PermissionKind
    @Environment(PermissionsCenter.self) private var permissions

    var body: some View {
        let state = permissions.state(kind)
        HStack(spacing: 14) {
            Image(systemName: kind.symbol)
                .font(.title2)
                .frame(width: 32)
                .foregroundStyle(Theme.cyan)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(kind.title).font(.headline)
                    if !kind.isRequired {
                        Text("for dictation").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Text(kind.purpose).font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if kind == .accessibility, state != .granted {
                    Text("Already switched on in System Settings? Remove Midair from the list with −, then add it again. This happens after Midair is rebuilt or updated.")
                        .font(.caption).foregroundStyle(.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 12)
            if state == .granted {
                Label("Allowed", systemImage: "checkmark.circle.fill")
                    .labelStyle(.titleAndIcon)
                    .foregroundStyle(.green)
                    .font(.callout.weight(.medium))
            } else {
                Button(buttonTitle(state)) {
                    Task { await permissions.request(kind) }
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.gold)
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(kind.title): \(state.label)")
    }

    private func buttonTitle(_ state: PermissionState) -> String {
        switch (kind, state) {
        case (.accessibility, _): "Open Settings"
        case (_, .notDetermined): "Allow"
        default: "Open Settings"
        }
    }
}
