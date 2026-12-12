import os

/// Local unified logging only. Nothing is collected or sent anywhere.
enum Log {
    static let app = Logger(subsystem: "io.github.midair.Midair", category: "app")
    static let capture = Logger(subsystem: "io.github.midair.Midair", category: "capture")
    static let gestures = Logger(subsystem: "io.github.midair.Midair", category: "gestures")
}
