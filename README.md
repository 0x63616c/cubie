# Cubie

Cubie is a native iPhone app that scans a 3×3 cube and animates the solution one move at a time. You can drag the cube to inspect it, replay a turn, or slow down the animation. Recognition and solving run on the device.

<p align="center">
  <img src="Screenshots/Home.png" height="320" alt="Cubie home on iPhone">
  <img src="Screenshots/Duo.png" height="320" alt="Cubie on an open iPhone Duo with the cube and controls side by side">
</p>

## Scan a cube

1. Tap **Scan cube**. Hold any face steady with all nine stickers visible.
2. When the green checkmark appears, turn the whole cube to show a new center. Keep the layers together. Any side can be on top. Cubie skips faces it has already saved.
3. After all six faces, compare the 3D preview with your cube. If more than one arrangement fits, hold the indicated colors in front and on top, then tap the matching grid.
4. Tap **Solve cube**. Start with yellow up and blue facing you. Play the solution or use the arrows to step through it. Tap a move to jump to the position just before that turn.

If the dots miss the stickers, **tap the center sticker** in the viewfinder or photo. Cubie will look for the grid around that point. In dim light, tap the lightning bolt to turn the camera light on or off. It switches off when you leave the camera. If a sticker is completely washed out, tilt the cube slightly to move the reflection.

You can also tap the shutter or import up to six pictures at once from Photos, one per face. If the app can’t read all nine stickers, try a clearer photo.

Tap a face to correct a sticker or retake it. If one sticker could explain a color mismatch, Cubie marks it and asks before changing it. Reflections and deep shadows can affect detection. Try diffuse light or use **Enter manually**.

Cubie assumes a standard color scheme with red on the right when yellow is up and blue is in front. Recent cubes stores up to 20 positions and their dates.

<p align="center">
  <img src="Screenshots/Detection.png" width="48%" alt="Automatic sticker detection on a tilted synthetic test image">
  <img src="Screenshots/Review.png" width="48%" alt="Checking the assembled cube in dark mode">
</p>

## Settings

Tap the gear on the home screen. Choose **System** to follow iOS, **Light**, or **Dark** for a pure black background. Turn off **Auto capture** to use the shutter for each face.

<p align="center">
  <img src="Screenshots/Settings.png" height="280" alt="Appearance and auto capture settings">
  <img src="Screenshots/Folded.png" height="280" alt="Cubie on a folded iPhone Duo in dark mode">
</p>

## Learn and practice

- **Moves** demonstrates clockwise, counterclockwise and half turns for every face.
- **Try a solve** opens a six-turn example, no camera needed.
- **Patterns** includes 10 two-look orientation cases and all 21 last-layer permutations. Look down at the yellow face. The lower strip of the diagram faces you. Compare the yellow side stickers to tell Fish from Reverse fish.

Drag to turn the 3D view and double-tap to reset it. On iPhone Duo, the cube and controls share the inner display side by side or sit on opposite sides of the fold in tabletop mode.

## Build

Open [Cubie.xcodeproj](Cubie.xcodeproj) in Xcode 27.3 and run the **Cubie** scheme. The deployment target is iOS 26.0. The project uses the iOS 27.1 reserved-region API for fold-aware layouts on supported devices.

For a physical iPhone, select your team under Signing & Capabilities and choose a unique bundle identifier if needed. On a simulator, import pictures into Photos or enter colors by hand. The app has no external runtime dependencies.

The Xcode project is checked in. If you change the project structure, update [project.yml](project.yml) and run `xcodegen generate` with [XcodeGen](https://github.com/yonaskolb/XcodeGen).

## Test

Run `./Tests/run.sh` on a Mac with Swift installed. The checks cover move inverses, impossible states, 200 seeded scrambles, 1,000 last-layer combinations, rotated cases and 200 cubes with independently rotated faces.

Scanner tests cover 54 synthetic faces, 288 combinations of angle and scale, 36 faint-seam images and 36 non-cube backgrounds. They check 220 glare frames on yellow and white stickers and 1,008 moving reflections across all six colors. Additional checks cover warm lighting, dark center logos, overlay jitter, interrupted captures, tap selection between two faces and a synthetic scan through playback.

For a device check, scan a known scramble in a different order each time. Hold a face in view for an extra second to check that it counts once. Compare the preview with the cube and play the returned moves. Test folding during review and playback to check that the current face and move are preserved.

## Implementation

- [StickerVision](Cubie/Core/StickerVision.swift) uses [Apple Vision](https://developer.apple.com/documentation/vision/vndetectrectanglesrequest) on the device to find individual stickers. [FaceFinder](Cubie/Core/FaceFinder.swift) fits a 3×3 grid to their centers and falls back to color regions and seams if the rectangles are inconclusive.
- [ColorReader](Cubie/Core/ColorReader.swift) compares the interior of a sticker with its rim to handle center logos and glare. Fully clipped samples carry no vote.
- [SteadyFace](Cubie/Core/SteadyFace.swift) aligns recent readings and waits for at least three agreeing votes per sticker. It smooths the displayed grid separately so a brief pause in detection adds no votes.
- [SeamFinder](Cubie/Core/SeamFinder.swift) looks for pairs of grid lines when same-colored stickers merge. It scores candidate grids against the local contrast of the seams and sticker interiors.
- [FaceScan](Cubie/Core/FaceScan.swift) groups faces by center color and checks candidate rotations against the legal edges, corners and permutations of a physical cube.
- [Cube](Cubie/Core/Cube.swift) represents each sticker by its location and outward normal. The solver and [renderer](Cubie/Views/CubeRenderer.swift) share that coordinate system.
- [TwoPhase](Cubie/Core/TwoPhase.swift) implements [Herbert Kociemba’s two-phase method](https://www.kociemba.org/math/twophase.htm). It builds its tables in memory and verifies the returned sequence by replay. Move counts are not guaranteed to be minimal.
- [Patterns](Cubie/Core/Patterns.swift) derives each example by applying its inverse algorithm to a solved cube. [J Perm’s last-layer guide](https://jperm.net/3x3/cfop/ll) explains the orientation and permutation stages.
- [Apple’s iPhone Duo guidance](https://developer.apple.com/design/human-interface-guidelines/designing-for-iphone-duo) informed the adaptive layouts.

## License

[MIT](LICENSE)
