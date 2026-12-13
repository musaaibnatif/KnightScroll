# KnightScroll · Rebuilding Greywatch

A native landscape swordfighter for iPhone and iPad. March as far as you can and rebuild a kingdom that changes the next expedition. The road continues beyond every restored district. The original knight, skeletons, collision masks, four controls, gilt HUD and Broken Console Bold are carried forward.

## Run on a Mac

1. Open `ios/KnightScroll.xcodeproj` in Xcode 16 or newer. Let Xcode resolve the Google packages on first launch.
2. Select the shared **KnightScroll** scheme and an iPhone or iPad simulator running iOS 17 or later. Press **⌘R**.
3. For your own iPhone, choose a development team under **Signing & Capabilities**, select your connected device, and press Run. Use a bundle ID registered to your team if needed.

Personal bests, feats and kingdom progress stay on the device. Deleting the app or erasing a simulator can remove these saves. Debug uses Google’s test ads. Release ads require the publisher’s IDs, consent configuration, privacy policy and reporting channel. [AdMob and App Store setup](AD_SETUP.md)

## Meet the new enemies

Open **Kingdom → Bestiary** and choose a portrait to try a one-on-one drill. You can practice immediately on a fresh install. Drills leave the kingdom, personal records and rewards alone. The first normal march still begins with the skeleton duel. After that, the road can open with any of six encounters. The new enemies also appear further down the road.

| Enemy | Warning | Response |
| --- | --- | --- |
| Ash Hound | It crouches and locks its direction. | Jump as it springs. Turn and counter on landing. |
| Pyre Skull | It hovers overhead before diving. | Run underneath it and turn to hit it while it is low. |
| Ember Mage | A fireball forms over its hand. | Interrupt the cast, jump over the shot or face it and time a Strike. A reflected shot defeats the caster when it returns. |

The gold bar above a foe fills before the attack. A missed attack can expose a **Counter** opening. Slide from Jump to Strike on the way down, or slide from Strike to Jump to leap while swinging. A short tap just before the cooldown ends is accepted for six simulation ticks. **Settings** has separate sound and haptic switches. Your iPhone’s silent mode also mutes game audio.

## First two marches

**Play** starts immediately. Use Left and Right to move, tap Jump, and tap or hold Strike. Let an enemy swing past you, then strike during its recovery to counter. Strike on the way down to break a braced guard. Elites block their lane. Speed lets you pass them.

Walk past the cart at 25 m to rescue Mara and Ivo. Their two supplies are banked immediately, even if you fall. At the gate, choose **Kingdom → Town** and build a crossing. The other stays available. Select **March** from town or **March from gate** after a defeat to play with your new construction. **Retry** repeats the previous layout, even if you just built something. A rewarded revive continues the same attempt.

| At the post around 33 m | How to take the path | Exit reward |
| --- | --- | --- |
| Street | Walk right. Defeat both skeletons before the exit. | Damage doubles attack damage. |
| Mara’s bridge | Jump right onto the lower span. Jump again to climb, then jump over the gap. | Speed increases movement by 60%. |
| Ivo’s ferry | Jump left at the post. Face right to fight on the moving deck. Clear the rusher before docking. | Shield halves incoming damage. |

A missed landing leads back to the street. Crossing buffs last ten seconds of play. Only the first exit pays. The first crossing banks one supply early against the first fire. Subsequent fires pay one each. Three one-time jobs pay another supply each after construction begins. Cleave the pair in one swing, cross without falling, or clear the first deck. Lifetime earnings stop at 14 supplies, exactly the cost of all five projects.

## Watchfires and equipment

Every 480 m district has fires at 120, 300 and 480 m from its start. Enemies and timers stop for a choice. Recover up to 25 Vitality when hurt, take a technique, or continue. Carry up to two techniques. Falcon rebounds from a falling guard break, Iron Oath guards after a counter, and Reaper heals on a cleave. The second choice previews the paired effect. Beating the optional captain adds a choice. A new march resets the techniques.

The first fire equips Moonsteel. While wearing it, break three guards from above to earn a spark, then defeat a captain for an echo on finishing hits. **Kingdom → Armory** previews the knight, blade, mantle and landing effects. Every three fires across attempts earn one Forge Seal. Each opening grants a new cosmetic. The third and sixth openings let you choose. All eight are available by 24 fires. The Armory shows the remaining pool and odds. No purchases, ads or internet access are required for rewards. Reduce Motion shortens effects. **Settings → Knight effects** turns them off in play.

## After the crossings

- The Market sends a parcel from either restored crossing. Deliver it at the second fire for a ration in the next guarded chest.
- The Forge offers practice and lets you reserve one technique at the first fire. A drill leaves records and the kingdom unchanged.
- Complete three fires in a district in one march to restore it. The Outer Wall, Gatehouse and Crypt have different terrain and encounters. Return to restored areas for the courier, crowd and vault objectives. Choose a restored starting district in **Kingdom → Route**.
- After the Keep opens, choose High Road or River Guard. Clear the high sentry and rooftop captain, or defend both ferries, then light all three fires to earn a banner. The Keep tracks six district and charter combinations. You can always select Free March.

## Verification and implementation

Run `swift test --package-path ios` and `swift test --package-path ios -c release` from the repository root. With Pillow installed, `python3 ios/Tools/generate_actor_assets.py --check` verifies the original actor textures and collision masks. In Xcode use **Product → Test** for the iOS interaction tests. GitHub Actions builds an unsigned Release device target and packages the simulator app after checks pass.

- `Sources/KnightScrollCore` contains the deterministic 60 Hz simulation, route snapshots, streaming rooms, combat and kingdom save. The layout, combat, watchfire offers and cosmetic draws have independent randomness.
- `KnightScrollApp` uses SpriteKit, UIKit for simultaneous input and SwiftUI for menus and the HUD. Backgrounding pauses play. Reviving uses supported footing. A watchfire remains paused until a choice is made.
- `GameAssets` contains all 109 original actor frames plus the three new enemies, effects and seven sound effects. The cosmetic overlays are visual only. [Artwork, audio and licenses](GREYWATCH_ASSETS.md)
- The original flat route remains available to participants in the two original studies. Leave those studies in **Settings** to return to Greywatch. The two new [opt-in local studies](PLAYTEST.md) use the expanded road.
