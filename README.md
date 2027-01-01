# Carrom Aim Guide

A native iPhone app (SwiftUI + Vision + Core Graphics) that helps you aim in Carrom Pool by importing a
screenshot, auto-detecting the board, coins and pockets, and then planning ghost-ball shots with
collision and rebound prediction.

The app never overlays another app, never injects touches, and uses no private APIs.

## Requirements

- macOS with **Xcode 27 or later** (the project uses the iOS 27 SDK for the Screen Assist / Picture in
  Picture code paths; the app target still supports iOS 17+).
- An iPhone (Simulator or physical) running iOS 17+.
  - Screen Assist (the floating live guide on iOS 27+) needs **iOS 27+** for the device and the Xcode
    version that ships the iOS 27 SDK.
- Unit tests: `swift test` (Swift toolchain on macOS) or Xcode's test action.

## Getting started

1. Open `CarromAimGuide.xcodeproj` in Xcode.
2. Select an iPhone simulator or a connected device as the destination.
3. If the project does not build for signing, open **Target → Signing & Capabilities** and pick your
   development team (the bundle identifier is `com.carromguide.app`; change it if you want your own).
4. Run (⌘R). Build the test action (⌘U) to run the unit tests.

## Project layout

```
CarromAimGuide.xcodeproj/          Generated Xcode project (see Tools/generate-xcodeproj.mjs)
CarromAimGuide/                   App sources (33 Swift files)
  App/                           App entry, router and root view
  DesignSystem/                  Theme tokens and reusable UI components
  Models/                       AimSession (single source of truth) and ShotSummary
  Services/                     Image utilities, board/piece detection (Vision), rectification, settings store, demo renderer
  Rendering/                    GuidePlan, AimGuideBuilder (plan builder), renderers (SwiftUI Canvas + Core Graphics), image layout
  Features/                     Home, Import, Assistant, Calibration, Settings, Live screens
  Live/                         ScreenCaptureController, CameraAssistController, FrameAnalyzer, FrameCompositor, PiPManager, LiveAssistModel
  Resources/                   Info.plist, asset catalog (icon, colors), privacy manifest
Packages/CarromEngine/           Local Swift package: pure-Foundation physics engine (trajectory, auto-aim, auto-coach)
Tests/CarromAimGuideTests/      Test files used by the hosted unit-test target (copies of the engine tests)
Tools/                          Project/icon generators (Node)
```

## Screens

1. **Home** — dashboard with a hero diagram, quick actions, and navigation to every screen.
2. **Screenshot Import** — pick from Photos (`PhotosPicker`), paste a screenshot from the clipboard,
   or load the built-in demo board.
3. **Aim Assistant** — interactive board canvas with drag-to-rotate the aim (drag the glowing handle or
   empty board space), drag pieces, tap a coin to target it, tap a pocket to choose the destination,
   fine aim slider and nudge buttons, shot verdict, auto-aim issue notes, detection notes, edit-pieces
   and best-shot sheets.
4. **Board Calibration** — drag the four corners onto the playing surface, live overlay (mask, dashed
   grid, pocket previews), auto-detect of the outline, apply calibration (pieces are re-projected).
5. **Aiming Settings** — line color (presets + custom hex), line width, line opacity, guide length,
   arrow visibility, label visibility, trajectory/collision/rebound prediction toggles, rebound count,
   aim sensitivity, pocket capture radius and pocket centre inset.
6. **Live Assistance** — the two supported live routes (see below).
7. **App Settings** — about, honest capability/limitation notes, haptic preference, reset options.

## Features

- Screenshot import with auto-detection of the board outline (`VNDetectDocumentSegmentationRequest` /
  `VNDetectRectanglesRequest`), pieces (contours + colour classification; pockets are excluded),
  striker and coins.
- Manual correction: edit pieces (add/remove/relabel/reorder), move pieces by dragging on the board,
  calibrate the board by hand, re-detect.
- Aiming: straight aim line, direction arrow, ghost-ball ring, target-coin movement line, collision /
  deflection paths, cushion rebound paths (up to the configured rebound count), cut angle.
- Visual prediction guide and trajectory overlay: prediction trails, dashed rebound legs, corner
  brackets around a predicted pot, chain-collision paths and an on-frame auto-coach banner in the
  floating PiP guide.
- Alignment assist: dragging the aim magnetically locks the guide when it gets close to a feasible pot
  (snap window 1–12°, default 5°, with release hysteresis). A lock ring, line-of-centres rail and
  cut-angle arc show the aligned ghost-ball geometry.
- Interactive aim adjustment: drag the aim handle or board space to rotate, nudge buttons, sensitivity
  setting, snap-to-pot and best-shot recommendations (AutoCoach).
- Persisted settings (UserDefaults) with sanitisation on read.
- Haptic feedback (toggleable).
- A built-in synthetic demo board with a known layout.

## Architecture

The app is modular:

- **UI** – `App`, `DesignSystem`, `Features` (SwiftUI, dark theme, lime accent, rounded cards).
- **Image processing** – `Services/ImageUtilities`, `Services/BoardRectifier` (Core Image perspective
  correction), `Services/DemoBoardRenderer`.
- **Board detection** – `Services/VisionBoardDetector`, `Services/DetectionService`, `Services/DetectionModels`.
- **Coin detection** – `Services/VisionPieceDetector`, colour sampling via `RGBABitmap`.
- **Aiming calculations** – engine package (`AutoAimSolver`, `AutoCoach`, `AlignmentAssist`) and `Models/AimSession`.
- **Trajectory calculations** – engine `TrajectoryEngine` (ghost ball, first contact, deflection,
  rebounds, cut angle, verdicts).
- **Screen capture** – `Live/ScreenCaptureController` (iOS 27 ScreenCaptureKit content sharing) and
  `Live/CameraAssistController` (AVCaptureSession).
- **PiP** – `Live/PiPManager` (Picture in Picture with an `AVSampleBufferDisplayLayer` anchor).
- **Rendering** – one platform-neutral `GuidePlan` is produced by `AimGuideBuilder` and rendered by both
  the SwiftUI canvas (Assistant) and the Core Graphics PiP compositor (`CGPlanPainter`), so the
  interactive guide and the floating guide match exactly.

## Tests

The local Swift package `Packages/CarromEngine` contains the physics/aiming engine and its unit tests
(59 tests). Run them from `Packages/CarromEngine`:

```sh
cd Packages/CarromEngine
swift test
```

The Xcode project also contains the app test target
(`CarromAimGuideTests`, hosted by the app) with the same engine tests; run it with ⌘U.

## iOS limitations and the live-assistance verdict

The app is **on-device only**: screenshots are analysed with Vision on the device and are never
uploaded.

What the app deliberately does **not** do:

- It cannot draw a transparent overlay above Carrom Pool. iOS does not allow a third-party app to
  draw a touch-through overlay on top of another app.
- It does not inject touches, use private APIs, or read the game's memory.
- The PiP window is view-only; iOS gives apps no way to receive touches inside it.
- Predictions are estimates from a simplified equal-mass, frictionless model (single first contact per
  shot). Real play has spin, friction, board edges and striker strength.
- Automatic detection is a starting point; Board Calibration and Edit pieces exist for manual
  correction. Detection needs a clear screenshot (no pop-ups, reward overlays or emote bubbles).

### Live Assistance — verdict

- **iOS 27+ (Screen Assist):** the supported route is a *user-authorized full-display capture*. The app
  presents the system content-sharing picker (`SCContentSharingPicker`); after you choose the window or
  full screen, it captures frames with `SCStream`, analyses them with Vision, draws the guide overlay,
  and can float the annotated guide in a **Picture in Picture** window. The PiP window stays above the
  game and refreshes a few times per second with the best pot, aim line and cut angle. Capture stops
  when you tap Stop. Sharing the whole screen can make the PiP window appear inside the captured picture
  (a small mirror); sharing just the game window avoids that. This code path was written against Apple's
  iOS 27 documentation but could not be executed on a device in the authoring environment.
- **iOS 17–26 (Camera Assist):** the rear camera films a physical board or another screen; the annotated
  guide appears in the in-app monitor only.

In short: live assistance is genuinely implemented, but not as a transparent overlay. On iOS 27+ it is
the best possible thing the OS allows; on older iOS versions only the manual screenshot workflow exists.

## Disclaimer

Carrom Aim Guide is an independent project. Carrom Pool and Carrom are the property of their
respective owners (Miniclip). This app is not affiliated with, sponsored by or endorsed by Miniclip.
Play fair and follow the game publisher's fair-play rules.
