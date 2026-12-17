# KnightScroll release checks

The app uses SpriteKit for the road, SwiftUI for Town and a UIKit view for simultaneous thumb input. Test the same checkout that will be distributed. The [README](README.md) has build and verification commands.

## Automated coverage

| Area | What to look for | Where to check |
| --- | --- | --- |
| Startup | First launch and relaunch accept taps on Settings and return to the title without test flags. The regular Debug and Release binaries must contain no Google ad SDK or legacy telephony and orientation references. | `AppLaunchTests` and `python3 ios/Tools/check_launch_bundle.py path/to/KnightScroll.app` |
| Art and sound | All 109 original actor frames and seven strips match the source and masks. Check every PNG, catalog icon, font registration and seven sound cues. Compare the packaged resources byte for byte. | `generate_actor_assets.py --check`, `check_game_assets.py --simulator-zip` |
| Appearance | Active color stays on the original blade sweep. Preview and gameplay share the pivot, direction, layer order and timing. Held frames cannot repeat landing marks. | `SweepMaskTests`, `KnightAppearanceTests`, `KnightEffectEventsTests`, the alignment capture in `testSimpleSealChoices` |
| Home and results | The knight's boots meet the platform and the pose stays centered. The floor reaches both sides and the bottom on the title, restored home and results screens. The return screen keeps original earnings after shopping. | Stage pixel checks in `testSimpleFirstRun`, `testSimpleSealChoices` and `testSimpleResultsAndBuilding`, plus `MarchReceiptTests` |
| Controls | The cart still teaches Jump while Hit is held. A watchfire keeps a held swing. A real interruption cancels the contact. Paths accept their sign and the visible landmark. | `RunnerTests`, `CrossingLayoutTests`, `CrossingTests`, held-input and crossing UI tests |
| Gameplay | A tap during an indicated window can break the guard, evade a rush or return the projectile. Practice is separate from rewards and reservations. | `RunnerTests`, `CreatureCombatTests`, `BattleTests`, Forge and Bestiary UI tests |
| Practice | Run all seven Auto-run drills using only the lit buttons, with 150, 350 and 600 ms delays at 30, 60 and 120 display updates per second. Check a tap ends the slowdown immediately and damage lets the next cue slow again. | `RunnerTests.testAllSevenDrillsCanBeWonByFollowingTheHighlightedButtons`, `testSimplePracticeKeepsOneTipOnScreen` |
| Star trails | One jump through each arc works with and without Speed. A partial charge survives fires. A revive or reversal cannot collect a star twice. Both the HUD and Looks reflect the result. | `StarTrailTests`, `StarWalletTests`, `testJumpTrailAwardsAndTownProgress` |
| Progress | Legacy saves, duplicate events, completed collections, damaged records, primary and backup recovery, stable seal choices and spending after a run. | `KingdomRecoveryTests`, `CollectionTests`, `GreywatchTests`, `StarWalletTests` |
| Keep | Unlock the six goals through normal play. Selecting a banner marks its crossing, clearing both goals pays at fire three and skipping the route cannot grant a banner. | `EndlessRegressionTests`, `CrossingTests`, `testSimpleCrossing` |
| Endless play | Compare identical inputs at 20, 30, 60 and 120 display updates per second. Check 20 restarts and 108,000 simulation ticks with bounded scene data. | `PresentationTests`, `EndlessRegressionTests` |

## Reproduce progression from a clean save

`swift test --package-path ios --filter testNewSaveCanEarnEveryBannerAndLookThroughPlay` starts with an empty user defaults suite. The runner holds Hit, responds to jump cues after nine ticks, jumps for stars and follows the marked routes. Damage and the original sprite collision masks are active. Every reward comes from gameplay events. The test builds affordable projects, redeems earned seals, then saves and reloads after each march. It checks all five projects, three restored districts, six banners and distance records, and all 18 pieces. Eight seeded attempts provide a reproducible path through the game. They do not estimate typical completion time.

For wider coverage, run `CHECK_PRACTICE_MATRIX=1 swift test --package-path ios -c release --filter testAllSevenDrills`. This checks 5,040 drills across 24 seeds and ten response delays from 0 to 600 ms. Inputs are scheduled by display time, and the test includes hit pauses. This measures prompt timing in a simulation. Human playtesting still matters.

## Reproduce the endurance run

From the project root, run the following in a clean, optimized build.

```sh
MEASURE_MARCH=1 swift test --package-path ios -c release --filter EndlessRegressionTests
```

The 30-minute scenario uses seed 41, restored buildings, rotating paths, held attacks and jumps for stars and guards. It grants invulnerability so a single defeat cannot cut short the streaming test. The shorter replay tests retain ordinary damage. The endurance run covered 10,960 m, 68 watchfires and 265 stars. The highest simultaneous counts were five enemies, three chests and pickups combined, six stars and eleven tracked kills in one district.

One Swift 6.0.3 Linux Release run measured 1.68 µs median, 2.41 µs at the 95th percentile and 3.44 µs at the 99th percentile per simulated step including input selection. This measures CPU rules only. The test excludes rendering, audio, saving and real touch latency.

## Sign-off on physical devices

Use an older supported iPhone, a ProMotion iPhone and an iPad. Record the device, OS, build, thermal state and settings for each pass.

1. Open the scheme's Profile action in Xcode. Add `-profile-road` to its launch arguments and run a Release build with Instruments. Inspect Points of Interest alongside Game Performance, Time Profiler and Allocations. The signposts include art load, march start, road update, button presses and attack or jump onset.
2. Start at 60 FPS. Repeat with 120 FPS selected on ProMotion. Check frame pacing against 16.67 ms and 8.33 ms respectively at normal temperature. Record frame-time percentiles, hitches and resident memory. Repeat after 20 restarts and at least 30 minutes of play. Inspect the heaviest parts of the road, the first use of a cosmetic, ferry transitions and quick Town returns.
3. Compare actor placement on both landscape sides. Check the camera at the start and while retreating. Inspect the sail, bridge, fireball and the knight's feet during camera changes. Verify no stale highlights or missing inputs after a pause, screen lock or Control Center interruption.
4. Confirm 120 FPS is hidden on a 60 Hz screen. Toggle Low Power Mode and confirm that the request returns to 60. iOS retains control of the actual refresh rate. Check that covered menus, paused scenes and route selections stop rendering the road.
5. Play with Reduce Motion, larger type, VoiceOver and the silent switch. Verify the two-thumb layout, route labels, sounds and haptics independently. Ask a new player to rescue the crew, choose a route, catch stars, find their first reward and restart without coaching. Record where they hesitate.

The current simulator job boots an iPhone and installs the game before starting the clock. `Tools/check_simulator_launch.swift` runs it twice via `simctl`, outside XCTest and the debugger. The app logs monotonic elapsed time from Swift initialization to title appearance and two display callbacks with `-profile-launch`. The first matching screenshot confirms the title, Play key and floor. Its time includes simulator capture overhead. The two PNGs are in the Launch artifact. An independent UI test records wall time through XCTest and accessibility queries, then opens Settings and returns. Use a physical device and Instruments for time to first frame and main thread hangs.

Keep the ad and research fixtures confined to QA. The normal game launches without them. App Store distribution also needs signing, privacy and asset-license review on the final build.
