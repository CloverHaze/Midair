import AppKit
import CoreGraphics

enum InsertionMode: String, CaseIterable, Identifiable, Sendable {
    case type, paste
    var id: String { rawValue }
    var title: String {
        switch self {
        case .type: "Type the characters"
        case .paste: "Paste (clipboard is restored)"
        }
    }
}

/// Puts recognized text into the focused app.
@MainActor
protocol TextInserting: AnyObject {
    func insert(_ text: String, mode: InsertionMode)
}

/// Joins recognized phrases with sensible spacing. Pure (tested).
struct TextJoiner: Sendable {
    private var previous: String?

    init() {}

    /// The text to insert for the next recognized phrase ("" if there's nothing to add).
    mutating func next(_ phrase: String) -> String {
        let trimmed = phrase.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        defer { previous = trimmed }
        guard let previous, let last = previous.last, !last.isWhitespace else { return trimmed }
        if let first = trimmed.first, ".,!?;:)]}…%".contains(first) { return trimmed }
        return " " + trimmed
    }
}

final class TextInserter: TextInserting {
    /// Characters per synthetic key event. Some apps drop longer strings.
    nonisolated static let chunkSize = 20

    func insert(_ text: String, mode: InsertionMode) {
        guard !text.isEmpty else { return }
        switch mode {
        case .type: type(text)
        case .paste: paste(text)
        }
    }

    /// Splits into pieces of at most `size` UTF-16 units without breaking a character (emoji, accents). Pure.
    nonisolated static func chunks(_ text: String, size: Int = chunkSize) -> [String] {
        var out: [String] = []
        var current = ""
        var units = 0
        for ch in text {
            let n = ch.utf16.count
            if units + n > size, !current.isEmpty {
                out.append(current)
                current = ""
                units = 0
            }
            current.append(ch)
            units += n
        }
        if !current.isEmpty { out.append(current) }
        return out
    }

    private func type(_ text: String) {
        for chunk in Self.chunks(text) {
            let utf16 = Array(chunk.utf16)
            for down in [true, false] {
                guard let e = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: down) else { continue }
                e.keyboardSetUnicodeString(stringLength: utf16.count, unicodeString: utf16)
                e.post(tap: .cghidEventTap)
            }
        }
    }

    private func paste(_ text: String) {
        let pb = NSPasteboard.general
        // Save every item and type so the clipboard comes back exactly as it was.
        let saved: [[NSPasteboard.PasteboardType: Data]] = (pb.pasteboardItems ?? []).map { item in
            var d: [NSPasteboard.PasteboardType: Data] = [:]
            for t in item.types { if let data = item.data(forType: t) { d[t] = data } }
            return d
        }
        pb.clearContents()
        pb.setString(text, forType: .string)
        let changeCount = pb.changeCount
        for down in [true, false] {
            guard let e = CGEvent(keyboardEventSource: nil, virtualKey: 9, keyDown: down) else { continue } // V
            e.flags = .maskCommand
            e.post(tap: .cghidEventTap)
        }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(400))
            // Don't clobber something the user copied in the meantime.
            guard pb.changeCount == changeCount else { return }
            pb.clearContents()
            let items = saved.map { d -> NSPasteboardItem in
                let item = NSPasteboardItem()
                for (t, data) in d { item.setData(data, forType: t) }
                return item
            }
            if !items.isEmpty { pb.writeObjects(items) }
        }
    }
}
