# Architecture

| Directory | Responsibility |
| --- | --- |
| `Sources/Capture`, `Sources/Tracking` | AVFoundation camera sessions, Vision hand poses, normalized camera coordinates |
| `Sources/Features`, `Sources/Gestures` | Rotation- and size-aware features, rule scores, and gesture timing |
| `Sources/Pipeline`, `Sources/Mapping` | Frame processing, One Euro filtering, calibration, and display mapping |
| `Sources/Actions`, `Sources/Overlay` | System event posting, remaps, and the click-through ring |
| `Sources/Dictation` | On-device speech and text insertion |
| `Sources/Training`, `Sources/Persistence` | Landmark samples, personal classification, and local settings |
| `Sources/App`, `Sources/UI`, `Sources/Tutorial`, `Sources/Stats` | App state, screens, practice, and local measurements |
| `Tests` | Pure-stage tests, event-posting simulations, and optional landmark fixtures |

## Processing and state

Camera configuration runs on its own queue. The video output discards late frames and feeds the capture pipeline on a dedicated serial queue. Vision converts one detected hand into 21 points and the pipeline derives gesture scores. Main-actor deliveries contain value snapshots and landmarks. Capture output uses a session generation to discard callbacks from a retired camera.

Continuous pointer and mouse actions stay on the pipeline queue. App opening, menu updates, and gesture remaps dispatch on the main actor. Drag holds, entry and release thresholds, and velocity guards sit between recognition and actions. Camera stalls, shutdown, and display changes release held input.

The tutorial uses the production recognizer with its own practice state and in-window effect handlers. A practice transcript is directed to the mock message field. Gesture Test mode suppresses system events while reporting what was recognized.

## Local data and privacy

Camera frames and audio are processed in memory. Training takes store landmark coordinates and capture metadata. SwiftData stores those takes with model parameters and usage counts, and UserDefaults holds preferences. Training and usage have separate deletion controls. The diagnostics screen can explicitly export landmark fixtures, and fixtures never contain camera images.

The optional correction listener matches ⌘Z against a recent gesture. It offers a bounded, in-memory landmark sample for review. The user chooses whether to save it as training data.
