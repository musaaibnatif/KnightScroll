# KnightScroll · Endless March

A landscape swordfighter for iPhone and iPad. You set the pace on a continuous road. Move left or right, jump, and tap or hold Strike. The first skeleton raises its weapon before swinging. Step away, jump, or time your own attack. One swing can hit multiple skeletons. Ordinary skeletons let you pass. Elites block the road, and Speed lets you slip through them.

March measures your furthest advance in metres. Valor comes from kills, and Vitality is your remaining health. Defeat leads directly to a same-road retry or a new seed. Personal bests and completed skill feats are saved on the device.

## Run in Xcode

1. Open `ios/KnightScroll.xcodeproj` on a Mac with Xcode 16 or newer.
2. Choose the shared **KnightScroll** scheme and an iPhone or iPad simulator running iOS 17 or later. Press Run.
3. To install on your own device, select your Apple development team under **Signing & Capabilities**, select your connected device, and press Run. Use a bundle ID registered to your team if needed.

Use Product → Test in Xcode for the iOS interaction tests. Run `swift test --package-path ios` from the repository root to test the simulation on macOS or Linux. GitHub Actions also builds the Release device target and packages the simulator app.

Debug uses Google's rewarded test ads. To enable live ads in a Release archive, configure the publisher's IDs, consent messages and reporting channel. [AdMob and App Store setup](AD_SETUP.md)

## How the endless road works

Each 1,500-point section extends the same ground line. The introduction teaches a duel, a cleave opportunity, an elite, a guarded chest, and a recovery pickup. Later cycles mix those encounters with patrols. Difficulty rises every 200 m up to tier five. A seed reproduces the road, and repeating the same inputs also reproduces the combat rolls.

Speed increases movement by 60%, Damage doubles attack damage, and Shield halves incoming damage. Each lasts ten seconds of active play. Chests give healing or a power-up. Defeating an elite opens access to its guarded chest. Players can track a skill feat across runs and retry from the results screen. The optional local playtest measures voluntary replay and return. [Study design and evidence](PLAYTEST.md)

## Implementation

- `Sources/KnightScrollCore` contains the deterministic 60 Hz simulation, combat, streamed encounters and local playtest recorder.
- `KnightScrollApp` uses SpriteKit to draw the world, UIKit for simultaneous touch controls and SwiftUI for the HUD and menus. Backgrounding pauses the game. Resume resets the simulation clock so a time gap cannot consume a buff or advance a fight.
- `KnightScrollApp/GameAssets` contains all 109 original knight and skeleton animation frames. Rendering and hit detection use the same frame index, opaque pixels, facing, scale and foot anchor. The textures for chests and the three pickups come from the completed game's procedural drawings.
- Run `python3 ios/Tools/generate_actor_assets.py --check` with Pillow installed to verify the actor textures and collision masks against the original files in `img`.
