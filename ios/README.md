# KnightScroll for iOS

KnightScroll is a landscape, player-paced endless swordfighter. Move with your left thumb and use Jump and Attack with your right. You can fight on the lower road or jump over guards from the battlements. Watch the raised sword and exclamation point for an incoming attack. Distance records your furthest progress, and fighting adds points. The results screen lets you retry the same route or start a new one. Personal bests are stored on the device.

## Run the app

1. On a Mac with Xcode 16 or later, open `ios/KnightScroll.xcodeproj` and select the shared **KnightScroll** scheme.
2. Choose an iPhone or iPad simulator running iOS 17 or later and press Run.
3. For a physical device, select a development team in **Signing & Capabilities**. If your team needs a unique bundle identifier, set it there. Choose the device and press Run.

`swift test --package-path ios` runs the Swift game, clock, terrain, and playtest tests. Product → Test in Xcode also runs the iOS smoke tests. The GitHub Actions workflow runs both on a Mac runner.

## Code layout

- `Sources/KnightScrollCore` owns the fixed 60 Hz simulation, seeded terrain, combat, and local playtest aggregate data.
- `KnightScrollApp` owns the SpriteKit renderer, SwiftUI menus and HUD, multitouch input, and app lifecycle. The knight and skeleton sprites come from the original `img/Player` and `img/Skeleton` frames. The iOS PNGs in `GameAssets` use a uniform transparent canvas and a feet anchor at `(0.50, 10/96)` in SpriteKit coordinates.
- `Tests/KnightScrollCoreTests` tests deterministic combat, generated terrain, rate-independent timing, and playtest enrollment, replay, and return semantics.

The opening is hand-authored. Subsequent sections choose among road, battlement, and gap layouts, with a boss every fifth section. The seed controls terrain choices and combat rolls. Retrying repeats the route and the combat random sequence. Identical gameplay outcomes require identical inputs. The camera and art are independent of hitboxes. The repaired desktop reference jumps 73 units high over 29 ticks at 60 Hz. Its sword hitbox is 157 units wide and centered 90 units forward. All four knight attack frames play at a nominal 100 ms per frame. The iOS jump reaches about 124 units to clear the battlements. Its sword uses a 70-point forward reach, with explicit windup and recovery. Encounters start as the knight advances.

The optional local playtest compares opening attack windups and can export a participant summary through Settings. See [the playtest guide](PLAYTEST.md) for enrollment, outcome definitions, references, and how to interpret the results.
