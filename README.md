# Cubie

Cubie is a native iPhone app that turns six photos of a 3×3 cube into a step-by-step 3D solve. You can drag the cube to inspect it, replay a turn, or slow down the animation. Recognition and solving run on the device.

<p align="center">
  <img src="Screenshots/Home.png" height="320" alt="Cubie home on iPhone">
  <img src="Screenshots/Duo.png" height="320" alt="Cubie on an open iPhone Duo with the cube and controls side by side">
</p>

## Scan a cube

1. Tap **Scan cube**. Show the requested center with the indicated color above it. Keep the whole face visible.
2. Hold steady for automatic capture. You can also use the shutter or import an image from Photos. If the grid misses, drag its four handles to the centers of the corner stickers.
3. Check the colors. To make a correction, choose a swatch and tap the sticker. Use the rotate button if the face is sideways.
4. Tap **Next face** and rotate the whole cube without twisting a layer. After the sixth face, tap **Solve cube**.
5. Start with yellow up and blue facing you. Play the solution or use the arrows to step through it. Tap a move to jump to the position just before that turn.

Cubie assumes a standard color scheme with red on the right when yellow is up and blue is in front. Reflections, deep shadows, and obscured seams can affect detection. Try diffuse light or use **Enter manually**. Recent cubes stores up to 20 positions and their dates.

<p align="center">
  <img src="Screenshots/Adjustment.png" width="48%" alt="Adjusting the sample points on a tilted synthetic test image">
  <img src="Screenshots/Fish.png" width="48%" alt="Playing the seven moves of Sune">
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

Run `./Tests/run.sh` on a Mac with Swift installed. The checks cover move inverses, impossible states, 200 seeded scrambles, 1,000 last-layer combinations, rotated cases, image sampling, 54 synthetic face images, and the steady-capture threshold.

For a device check, photograph a known scramble and compare each review grid with the face you just scanned. Play the returned moves on the cube. Test folding during review and playback to check that the current face and move are preserved.

## Implementation

- [FaceFinder](Cubie/Core/FaceFinder.swift) groups sticker pixels and fits a 3×3 grid at the observed position, tilt and scale. It checks for agreement across live frames before accepting a face.
- [Cube](Cubie/Core/Cube.swift) represents each sticker by its location and outward normal. The solver and [renderer](Cubie/Views/CubeRenderer.swift) share that coordinate system.
- [TwoPhase](Cubie/Core/TwoPhase.swift) implements [Herbert Kociemba’s two-phase method](https://www.kociemba.org/math/twophase.htm). It builds its tables in memory and verifies the returned sequence by replay. Move counts are not guaranteed to be minimal.
- [Patterns](Cubie/Core/Patterns.swift) derives each example by applying its inverse algorithm to a solved cube. [J Perm’s last-layer guide](https://jperm.net/3x3/cfop/ll) explains the orientation and permutation stages.
- [Apple’s iPhone Duo guidance](https://developer.apple.com/design/human-interface-guidelines/designing-for-iphone-duo) informed the adaptive layouts.

## License

[MIT](LICENSE)
