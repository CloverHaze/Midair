import AppKit
import Observation
import QuartzCore

@MainActor
@Observable
final class CorrectionTracker {
    struct Offer {
        let gesture: String
        let samples: [LandmarkSample]
    }

    private(set) var offer: Offer?
    @ObservationIgnored var onUndo: ((String) -> Void)?
    private(set) var enabled = false
    private(set) var permissionMissing = false
    @ObservationIgnored private var tap: CFMachPort?
    @ObservationIgnored private var source: CFRunLoopSource?
    @ObservationIgnored private var recent: [HandFrame] = []
    @ObservationIgnored private var fired: (gesture: String, time: Double, frames: [HandFrame])?

    func setEnabled(_ on: Bool) {
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let tap { CFMachPortInvalidate(tap) }
        tap = nil
        source = nil
        clear()
        enabled = false
        permissionMissing = false
        guard on else { return }
        let callback: CGEventTapCallBack = { _, type, event, context in
            guard let context else { return Unmanaged.passUnretained(event) }
            let tracker = Unmanaged<CorrectionTracker>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated {
                if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                    if let tap = tracker.tap { CGEvent.tapEnable(tap: tap, enable: true) }
                } else if type == .keyDown,
                          event.flags.intersection([.maskCommand, .maskShift, .maskAlternate, .maskControl]) == .maskCommand,
                          event.getIntegerValueField(.keyboardEventKeycode) == 6,
                          event.getIntegerValueField(.keyboardEventAutorepeat) == 0,
                          event.getIntegerValueField(.eventSourceUnixProcessID) != Int64(ProcessInfo.processInfo.processIdentifier) {
                    tracker.undo(at: CACurrentMediaTime())
                }
            }
            return Unmanaged.passUnretained(event)
        }
        guard CGPreflightListenEventAccess() || CGRequestListenEventAccess(),
              let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .listenOnly,
                                          eventsOfInterest: 1 << CGEventType.keyDown.rawValue, callback: callback,
                                          userInfo: Unmanaged.passUnretained(self).toOpaque()),
              let source = CFMachPortCreateRunLoopSource(nil, tap, 0) else {
            permissionMissing = true
            return
        }
        self.tap = tap
        self.source = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        enabled = true
    }

    func append(_ frame: HandFrame?) {
        guard enabled else { return }
        guard let frame else { recent.removeAll(); return }
        if let fired, frame.timestamp - fired.time > 1 { self.fired = nil }
        recent.append(frame)
        if recent.count > 30 { recent.removeFirst(recent.count - 30) }
    }

    func didFire(_ gesture: String, at time: Double) {
        guard enabled else { return }
        fired = (gesture, time, recent.filter { time - $0.timestamp <= 1 })
    }

    func clearHistory() {
        recent = []
        fired = nil
    }

    func clear() {
        clearHistory()
        offer = nil
    }

    func dismiss() { offer = nil }

    private func undo(at time: Double) {
        guard let fired, (0...1).contains(time - fired.time) else { return }
        self.fired = nil
        onUndo?(fired.gesture)
        let session = UUID()
        let samples = fired.frames.map { LandmarkSample(frame: $0, label: .none, sessionID: session) }
            .filter { $0.features != nil }
        if samples.count >= 8 { offer = Offer(gesture: fired.gesture, samples: samples) }
    }
}
