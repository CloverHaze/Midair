# Midair

<p align="center">
  <img src="docs/assets/banner.png" width="1200" alt="Midair — control your Mac with a hand. Point, pinch, scroll, or speak.">
</p>

<p align="center">
  <a href="#install"><strong>Install</strong></a> ·
  <a href="#gestures"><strong>Gestures</strong></a> ·
  <a href="#architecture"><strong>Architecture</strong></a> ·
  <a href="CONTRIBUTING.md"><strong>Contribute</strong></a>
</p>

Midair turns a Mac’s camera into a touchless controller. Guide the cursor with an open hand, pinch to click and drag, and make a fist to scroll. Hold a pose to run a shortcut or switch desktops. Use an installed on-device speech model to dictate into a text field.

**macOS 14+ · Apple Silicon and Intel · Swift 6 · MIT**

Camera frames and microphone audio stay in memory. Midair makes no network calls. Tracking is visible in the menu bar and can be stopped at any time with **⌘T**.

## In the app

<p align="center">
  <img src="docs/assets/tutorial.png" width="56%" alt="Midair’s pinch practice step, with a gold draggable mock title bar and a cyan drop target.">
  <img src="docs/assets/gestures.png" width="41%" alt="Midair’s Gestures screen with pose illustrations, switches, sensitivity controls, and Test buttons.">
</p>

[See the six-step tutorial walkthrough](docs/assets/practice-walkthrough.gif). The GIF is a walkthrough of the actual interface with the camera off.

- **Start with rules.** Calibrate your comfortable range, then practice with the built-in gesture recognizer. The tutorial and gesture tests pause system actions.
- **Make held poses your own.** Assign a shortcut, app, media control, Space switch, or system action to a thumb or peace pose.
- **Train locally.** Record landmarks on purpose to fit the recognizer to your hand. Compare built-in and personal accuracy on held-out recording takes. Import, export, or delete your training data.
- **See the cost.** Home shows detection FPS, Vision inference time, and estimated hand-to-cursor latency. Lightweight mode limits detection to 20 FPS and is enabled by default on Intel.

## Install

### Build from source

Install [Xcode](https://developer.apple.com/xcode/) with the macOS 26 SDK or newer, and [XcodeGen](https://github.com/yonaskolb/XcodeGen). Use full Xcode as the active developer directory.

```sh
brew install xcodegen
xcodegen generate
xcodebuild -project Midair.xcodeproj -scheme Midair -configuration Debug \
  -destination 'platform=macOS' -derivedDataPath build build
open build/Build/Products/Debug/Midair.app
```

A standard macOS build uses local ad-hoc signing. For repeated development builds, copy [the signing example](Config/Signing.example.xcconfig) to `Config/Signing.local.xcconfig` and configure an Apple Development identity and team.

### Packages

A tagged release can provide a ZIP for both Apple Silicon and Intel. Use an asset marked **Notarized** for installation through Finder. Extract it, move `Midair.app` to Applications, then open it. When only source or an **AdHoc** package is available, use the build-from-source instructions. Ad-hoc packages are local testing artifacts and may be blocked by Gatekeeper.

Build and check a universal ZIP locally with `scripts/release.sh`. See [release packaging](docs/releasing.md) for signing, notarization and checksums.

## Quick start

1. Allow **Camera** for hand detection and **Accessibility** for system input.
2. Open **Calibration** and move your open hand to the four corners of its comfortable range.
3. Start **Tutorial** from Home or press a gesture’s **Test** button to practice before sending real actions.
4. Turn tracking on with **⌘T** or the menu bar switch. Open **Gestures** to set held-pose actions or adjust sensitivity.
5. For dictation, allow **Microphone** and **Speech Recognition** and choose a language with an installed speech model under **Settings → Dictation**.

## Gestures

| Pose | Default action |
| --- | --- |
| Open hand | Move the cursor using your index knuckle |
| Quick thumb-and-index pinch | Click |
| Hold pinch, then move | Drag |
| Fist, then move | Scroll without moving the cursor |
| Thumb held left or right | Switch Spaces using your macOS shortcut |
| Pinch and hold over an editable field | Dictate, then release to finish |
| Thumbs-up | Open Mission Control |
| Peace sign | Turn tracking off |

**⌘T** toggles tracking and **⌘Q** quits. Settings includes the preferred hand, camera, performance controls, and advanced gesture thresholds. **Stats** offers optional undo detection, which requires Input Monitoring.

## Architecture

```mermaid
flowchart LR
    C["AVFoundation camera"] --> V["Vision landmarks"]
    V --> F["Feature extraction"]
    F --> R["Built-in rules"]
    F --> P["Optional personal model"]
    R --> G["Blend + gesture state machine"]
    P --> G
    G --> A["Core Graphics and AppKit actions"]
    G --> U["SwiftUI preview and practice"]
    G --> S["On-device speech"]
    V -. "User records a take" .-> T["Local SwiftData store"]
    T --> P
```

Midair uses SwiftUI and AppKit for the interface, AVFoundation and Vision for camera input, Core Graphics for mouse and keyboard events, and SwiftData for local records. Browse [architecture and data flow](docs/architecture.md) for the source layout.

## Limitations and troubleshooting

- Midair follows one hand. Recognition varies with lighting, pose and camera angle. Calibrate and test a gesture before mapping it to a consequential shortcut.
- Spaces gestures require the corresponding Mission Control keyboard shortcuts to be enabled in macOS.
- On macOS 26 and newer, SpeechAnalyzer requires a speech model already installed on the Mac. Older systems use on-device SFSpeechRecognizer where supported.
- Timing on Home is an estimate and varies with the camera, processing load and display. It is useful for comparing settings on the same Mac.
- If Accessibility still looks enabled after a local rebuild, quit Midair, remove the previous entry in System Settings, and add the current app. If macOS disables removal, run `tccutil reset Accessibility io.github.midair.Midair` in Terminal and grant access again.
- If the camera is busy or disconnected, free it or pick a connected device, then use **Retry camera** on Home.

The current roadmap is to add opt-in real landmark fixtures, broaden hardware and VoiceOver testing, and validate signed distribution across both Mac architectures.

## Development

Run `xcodegen generate` after adding Swift files and use `xcodebuild -project Midair.xcodeproj -scheme Midair -destination 'platform=macOS' test` for the full XCTest suite. See [Contributing](CONTRIBUTING.md), [Security](SECURITY.md), and the [changelog](CHANGELOG.md).

Midair uses the One Euro filter by Géry Casiez, Nicolas Roussel, and Daniel Vogel. The project’s artwork and interface are maintained with the source. Midair is licensed under the [MIT License](LICENSE).
