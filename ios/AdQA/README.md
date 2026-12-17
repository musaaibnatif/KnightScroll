# Google sample ad test

For gameplay open `ios/KnightScroll.xcodeproj`. It has no remote package dependencies. Both Debug and Release omit the ad and consent SDKs. Offline reward and cancellation tests use local fixtures.

Only this simulator project links Google Mobile Ads and User Messaging Platform. It shares the game sources and artwork, has a separate bundle identifier (`com.knightscroll.game.adqa`) and uses Google’s test units. It cannot overwrite a player save. Its scheme passes `-ui-test-classic` when run.

1. Open `ios/AdQA/KnightScrollAdQA.xcodeproj` on a Mac.
2. Allow the pinned packages to resolve. Choose the **KnightScrollAdQA** scheme and an iPhone simulator.
3. Press **⌘U** to run the sample presentation test. Consent or unavailable test inventory can cause a skip. In Simulator the SDK may log messages about unavailable cellular services.

When changing shared game sources, keep the game and sample project file references in sync. Each target uses its own `Info.plist` and `RewardedAds.swift`. Never add the demo SDKs or the demo property list to the game target.
