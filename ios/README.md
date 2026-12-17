# KnightScroll · Rebuilding Greywatch

Run through the moonlit kingdom, rescue its builders and change the road between attempts. The iPhone and iPad game uses SwiftUI, SpriteKit, the original pixel art, collision masks and Broken Console Bold.

## Run on a Mac

1. Open `ios/KnightScroll.xcodeproj` in Xcode 16 or newer. The game uses the local Swift package in this folder and needs no ad SDK or publisher account.
2. Select **KnightScroll** and an iPhone or iPad simulator running iOS 17 or later. Press **⌘R**.
3. For your own iPhone, select it as the destination and choose a team in **Signing & Capabilities**. Use a bundle ID registered to your team if needed.

The game saves the kingdom, outfits, control preference and records locally. Deleting the app or erasing a simulator may remove these saves.

## Checking a launch in Xcode

If you can open Settings, close it and play, the app has launched. Simulator can print messages about unavailable telephony services, launch measurements or cache files even after a successful run. A measurement timeout alone cannot diagnose a hang. KnightScroll reports problems reading a game file by name with the prefix `KnightScroll could not read GameAssets/`.

To check the app’s own timing, select **Product → Scheme → Edit Scheme → Run → Arguments**. Add `-profile-launch` under **Arguments Passed On Launch** in a Debug build. Filter the console for `KnightScroll clock`. The three lines measure app initialization, title appearance and the second display callback from the start of the Swift app. They exclude simulator boot and do not measure time to the first visible pixel. Remove the flag when finished.

If the title stays blank, stop the Xcode run and tap KnightScroll in the same simulator. If the delay occurs only under Xcode, compare a run with **Edit Scheme → Run → Info → Debug executable** unchecked. Turn it back on for normal debugging. If the delay occurs in both, capture a Launch trace in Instruments or pause the hung process in Xcode and inspect the main thread. Keep the save in place.

## First run

New players get **Auto-run**. Existing players can switch it on from the title’s **Settings** gear. Active playtest participants must leave their study to change modes. Settings during a pause let you adjust sound, haptics and effects without changing the current controls. On ProMotion screens, **120 FPS** is optional. The default is 60. Low Power Mode and serious thermal pressure restore the 60 FPS request. Controls, combat and rewards use the same 60 ticks per second in either mode.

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

## Things to chase

- **Stars** appear in arcs between fights. Start a jump just before the first star. If Speed is active, jump a little earlier. Three stars in one run give ten seconds of double damage and restore up to six health. A new charge refreshes the timer. Missed stars leave your partial charge intact.
- **The flame** under the distance counter marks the next watchfire. Its bar fills as you run. The first fire is at 120 m.
- **The crown** marks your best distance on the title and on the road. Beat it to earn a crown beside your new record on the results screen. Again starts a fresh opening and includes any projects just built in Town.

## Enemies

The windup bar warns of an attack. In Auto-run an arrow or sword over a foe lights the matching button when a jump or hit can help. Strike during recovery to counter. Jump over a braced guard for an assisted falling strike. Elites can block the lane until defeated or passed with Speed.

**Town → Practice** offers three creature drills. The Forge adds three technique drills and a captain. In Auto-run practice, the first prompt briefly slows the action. Pressing a button immediately restores normal speed. If you take a hit, the next prompt slows again. Drills leave your records, reserved techniques, supplies and cosmetics unchanged.

| Enemy | Warning | Response |
| --- | --- | --- |
| Ash Hound | Crouches before a leap | Jump as it springs. Hit when it lands nearby. |
| Pyre Skull | Hovers before diving | Run underneath, then hit while it lingers. |
| Ember Mage | Forms a fireball | Jump or time a Hit to reflect it. |

## Watchfires and Looks

Each 480 m district has fires at 120, 300 and 480 m. In Auto-run, the first fire honors an available Forge reservation. Otherwise the fire heals up to 25 if hurt, adds an offered technique in a free slot, grants an earned captain shield or continues, in that order. Two skills fit at once. No skill is silently replaced. Falcon rebounds from a descending guard break, Iron Oath guards after a counter, and Reaper heals on a cleave.

The first fire unlocks **Moonsteel** for a blue swing and equips it if your blade slot is empty. Break three guards from above with Moonsteel equipped for a spark, then defeat a captain for an echo. Every three fires and every 18 stars across runs each earn a **Forge Seal** while there are still pieces to collect. Both counters advance independently, so you can earn looks before you reach the first fire.

1. Open **Town → Looks**. Tap a colored arc to try on a whole set. Tap a piece to see it with your current outfit.
2. Choose **Surprise** to see up to three distinct, unowned suggestions selected uniformly from the remaining pieces. With N pieces left, each has probability min(3, N) / N of appearing. The selection stays until a claim, even across launches.
3. Pick a suggestion or go back and choose any unowned piece directly. **Pick** spends one earned seal and wears the item. Previews and switching owned pieces are free.
4. Match a blade, mantle and landing effect to add a burst when swinging. Tap **Wear set** to equip a completed set for free, or mix pieces freely. These effects are cosmetic.

There are six themes and 18 pieces including Moonsteel. The other 17 can all be earned by 51 cumulative fires. Old saves retain previous rewards and get credit for all fires already lit. Seals have no cash price, ads, timer, paid rerolls or duplicate drops. Reduce Motion shortens effects. **Settings → Knight effects** turns them off in play.

## More to explore

- The Market can send a parcel from a successful bridge or cleared ferry crossing. Deliver it to fire two for a ration in the next guarded chest.
- The Forge offers practice and technique reservations. Completing a district’s three fires in one march restores it. The Outer Wall, Gatehouse and Crypt have different terrain and encounters. Town’s **…** opens the detailed ledger and routes.
- In Auto-run, open **Town → Keep** to see all six banners. Choose one and press **Play**. A flag marks the crossing you need. **Free run** starts in the chosen district without a banner goal. Backing out leaves your previous choice intact.
- **High Road** takes the bridge. Defeat the sentry and rooftop captain. Hit keeps you in range after a jump or dodge, and releasing through recovery lets you move on. **River Guard** takes both ferries. Clear each deck before it docks. Reach the third fire at 480 m to win the banner. The rest of the march stays open for a distance record.
- The Keep tracks each banner’s best distance. Earned banners hang over their gates. To unlock a district for selection, light its three fires during one march.
- For the original four controls, switch **Auto-run** off at the title. Use Left and Right to move, Jump to leap and Strike to swing. Jump right onto the bridge or left at the post to board a ferry. Fires pause for choices. **Retry** repeats the previous road. **March from gate** includes new buildings. In the classic Armory each draw grants a random remaining item, with a direct pick on openings three and six.

## Verification and release

Run these commands from the repository root.

```sh
swift test --package-path ios
MEASURE_MARCH=1 swift test --package-path ios -c release
python3 ios/Tools/generate_actor_assets.py --check
python3 ios/Tools/check_game_assets.py
```

The asset checks use Pillow and fontTools. To verify a built package, pass `--simulator-zip path/to/KnightScroll-Simulator.zip` to the last command. Xcode’s **Product → Test** runs iOS interaction tests. GitHub Actions checks the controls, town, crossings and rewards on multiple screen sizes, builds an unsigned Release device target and packages the simulator app. See [Quality checks](QUALITY.md) for the remaining hardware and playtest checks. A simulator build cannot be installed on a physical iPhone.

Normal launches exclude ad offers, ad SDK startup and new study enrollment, even in manual mode. The regular app has no Google SDK dependency. The optional [ad test project](AdQA/README.md) uses a separate bundle ID and simulator-only scheme. The debug-only `-ui-test-classic` argument in the regular app still supports local UI fixtures. Existing enrollees can leave through Settings. See the [test documentation](PLAYTEST.md) and [asset credits](GREYWATCH_ASSETS.md). Review third-party dependencies, privacy disclosures, parental controls and the age rating before offering this build in Apple’s Kids Category.
