# Contributing

Midair is a native SwiftUI app for macOS 14 and newer. Use the current stable Xcode with the macOS 26 SDK or newer, plus XcodeGen. The project has no third-party runtime dependencies.

```sh
brew install xcodegen
xcodegen generate
xcodebuild -project Midair.xcodeproj -scheme Midair -destination 'platform=macOS' test
```

Use the test target for changes to classification, state transitions, coordinate mapping, and permissions. If a change affects the camera, Accessibility, global input, or speech, exercise it on a Mac and record the result in the pull request. For event posting, check that a held mouse button is released on hand loss and when tracking stops.

- Keep Vision and classification off the main actor. Route app UI changes through the main actor.
- Store only the data needed for the documented local feature. Keep camera frames and audio in memory.
- Test recognition with synthetic landmarks where possible. For a real-data fixture, contribute only a sequence you recorded and consent to publish. Review the sample JSON and remove private metadata before sharing.
- Keep changes focused and include a concise description and verification steps.

For a public bug report, remove local paths, device identifiers and any personal information from logs. See [SECURITY.md](SECURITY.md) for private reporting.
