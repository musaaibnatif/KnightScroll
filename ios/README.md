# KnightScroll · Rebuilding Greywatch

Run through the moonlit kingdom, rescue its builders and change the road between attempts. The iPhone and iPad game uses SwiftUI, SpriteKit, the original pixel art, collision masks and Broken Console Bold.

## Run on a Mac

1. Open `ios/KnightScroll.xcodeproj` in Xcode 16 or newer. Let Xcode resolve the packages on first launch.
2. Select **KnightScroll** and an iPhone or iPad simulator running iOS 17 or later. Press **⌘R**.
3. For your own iPhone, select it as the destination and choose a team in **Signing & Capabilities**. Use a bundle ID registered to your team if needed.

The game saves the kingdom, outfits, control preference and records locally. Deleting the app or erasing a simulator may remove these saves.

## First run

New players get **Auto-run**. Existing players can switch it on from the title’s **Settings** gear. Active playtest participants must leave their study to change modes. Settings during a pause let you adjust sound, haptics and effects without changing the current controls.

- **Play** goes straight to the road. Tap **Hit** to swing and **Jump** to leap. The knight faces nearby threats. Hold Hit for repeated swings if you want.
- The first skeleton and low cart are safe places to try the controls. Wait three seconds to see a demonstration. A demonstration spends nothing and never plays the encounter for you.
- Rescue Mara and Ivo at **25 m**. Their two supplies are safe immediately. At the end of the run, choose **Town** or **Again**. You can also pause and go **Home**.
- In Town, pick **Bridge** or **Ferry** and tap **Build**. Play from town or tap Again after returning. Each new march picks a different opening and uses the current buildings.

At a fork near 33 m the game waits for a tap. Where there is only one path, the knight keeps running.

| Path | What to do | Reward |
| --- | --- | --- |
| Street | Defeat the pair before leaving. | Double damage |
| Bridge | Follow the assisted jumps. A missed landing returns you to the street. | Speed on a successful crossing |
| Ferry | Clear the moving deck before it docks. | Shield and eligible cargo |

Crossing effects last ten seconds of play. Supplies are capped at the cost of all five projects. The first crossing can pay the first fire’s supply early.

## Enemies

The windup bar warns of an attack. Strike during recovery to counter. Jump over a braced guard for an assisted falling strike. Elites can block the lane until defeated or passed with Speed. **Town → Practice** offers repeatable drills without changing records or giving rewards.

| Enemy | Warning | Response |
| --- | --- | --- |
| Ash Hound | Crouches before a leap | Jump as it springs. Hit when it lands nearby. |
| Pyre Skull | Hovers before diving | Run underneath, then hit while it lingers. |
| Ember Mage | Forms a fireball | Jump or time a Hit to reflect it. |

## Watchfires and Looks

Each 480 m district has fires at 120, 300 and 480 m. In Auto-run, the first fire honors an available Forge reservation. Otherwise the fire heals up to 25 if hurt, adds an offered technique in a free slot, grants an earned captain shield or continues, in that order. Two skills fit at once. No skill is silently replaced. Falcon rebounds from a descending guard break, Iron Oath guards after a counter, and Reaper heals on a cleave.

The first fire automatically equips **Moonsteel** for a blue swing. Break three guards from above with Moonsteel equipped for a spark, then defeat a captain for an echo. Every three fires across runs earn a **Forge Seal** while there are still pieces to collect.

1. Open **Town → Looks**. Tap a colored arc to try on a whole set. Tap a piece to see it with your current outfit.
2. Choose **Surprise** to see up to three distinct, unowned suggestions selected uniformly from the remaining pieces. With N pieces left, each has probability min(3, N) / N of appearing. The selection stays until a claim, even across launches.
3. Pick a suggestion or go back and choose any unowned piece directly. **Pick** spends one earned seal and wears the item. Previews and switching owned pieces are free.
4. Match a blade, mantle and landing effect to add a burst when swinging. Tap **Wear set** to equip a completed set for free, or mix pieces freely. These effects are cosmetic.

There are six themes and 18 pieces including Moonsteel. The other 17 can all be earned by 51 cumulative fires. Old saves retain previous rewards and get credit for all fires already lit. Seals have no cash price, ads, timer, paid rerolls or duplicate drops. Reduce Motion shortens effects. **Settings → Knight effects** turns them off in play.

## More to explore

- The Market can send a parcel from a successful bridge or cleared ferry crossing. Deliver it to fire two for a ration in the next guarded chest.
- The Forge offers practice and technique reservations. Completing a district’s three fires in one march restores it. The Outer Wall, Gatehouse and Crypt have different terrain and encounters. Town’s **…** opens the detailed ledger and routes.
- The Keep unlocks High Road and River Guard. Escort the convoy and defeat the rooftop captain, or defend two ferries, then light all three fires for a banner. The Keep tracks six district and charter combinations.
- For the original four controls, switch **Auto-run** off at the title. Use Left and Right to move, Jump to leap and Strike to swing. Jump right onto the bridge or left at the post to board a ferry. Fires pause for choices. **Retry** repeats the previous road. **March from gate** includes new buildings. In the classic Armory each draw grants a random remaining item, with a direct pick on openings three and six.

## Verification and release

Run these commands from the repository root.

```sh
swift test --package-path ios
swift test --package-path ios -c release
python3 ios/Tools/generate_actor_assets.py --check
```

The asset check uses Pillow. Xcode’s **Product → Test** runs iOS interaction tests. GitHub Actions checks the controls, town, crossings and rewards on more than one screen size, builds an unsigned Release device target and packages the simulator app. Before release, test with real players on devices, including with sound off, Reduce Motion and VoiceOver. A simulator build cannot be installed on a physical iPhone.

Normal launches exclude ad offers, ad SDK startup and new study enrollment, even in manual mode. The legacy SDK packages remain linked for QA. The debug-only `-ui-test-classic` launch argument enables the legacy test harness. Existing enrollees can leave through Settings. See the [test documentation](PLAYTEST.md) and [asset credits](GREYWATCH_ASSETS.md). Review third-party dependencies, privacy disclosures, parental controls and the age rating before offering this build in Apple’s Kids Category.
