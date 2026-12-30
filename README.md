# Cubie

Scan a 3×3 cube with your iPhone and follow each turn in 3D. Works offline.

<p align="center">
  <img src="Screenshots/Home.png" width="23%" alt="Cubie home screen on iPhone">
  <img src="Screenshots/Fish.png" width="71%" alt="Practicing the Fish pattern with animated turns on iPhone Duo">
</p>

## Solve a cube

1. Tap **Scan cube**. Show the six faces in any order, rotating the whole cube after each green check.
2. Check the preview and tap **Solve cube**.
3. Start with yellow on top and blue facing you. Press play or step through each move.

Open **Patterns** to practice 31 last-layer cases, including Fish and Reverse fish.

## Build

Open [Cubie.xcodeproj](Cubie.xcodeproj) in Xcode 27.3 and run **Cubie** on iOS 26 or later. For a physical iPhone, select your team under **Signing & Capabilities**.

Run `./Tests/run.sh` on macOS to test the scanner and solver.

[MIT license](LICENSE) · [Kociemba’s two-phase method](https://www.kociemba.org/math/twophase.htm) · [J Perm’s last-layer guide](https://jperm.net/3x3/cfop/ll)
