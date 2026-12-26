# Crystal Invasion

A phone game by Stephen Seachord: match crystals by color, break whole groups at once, and bring down the Mother
Crystal. www.exodusstar.com/crystalinvasion

## What is in here

- `app/src/main/assets/` is the whole game: `index.html` with its pictures (`art/`) and music (`music/`).
- `app/` around it is the Android app: the game below a banner ad, World scores on Google Play Games, Google's consent
  message, and the store's age range. It is Finger Walker's app shell with those parts added.
- `ios/` is the iPhone app around the same game: Game Center for World scores, Apple's tracking question and age range, and
  the same Google ads. `ios/project.yml` is its recipe (GitHub's Mac makes the Xcode project from it) and holds its ad IDs.
- `gradle.properties` holds the ad IDs and the score board IDs. Until the real ones are filled in, the app shows
  Google's test ads and World scores says "coming soon".

What the ads do must match the privacy policy at www.exodusstar.com/crystalinvasionprivacy: see `BannerAds.java`.

## Building

The iPhone app is built from the Actions tab: Build for iPhone, Run workflow (or by a push to the `ios-try` branch). Tick
"Send to TestFlight" to send it to Apple; that needs the repository secrets APPLE_TEAM_ID, ASC_KEY_ID, ASC_ISSUER_ID and
ASC_KEY. Keep `MARKETING_VERSION` in `ios/project.yml` the same as the game's version.

Every change to the `main` branch builds the Google Play bundle (`.aab`) on GitHub, tries the app on an Android
emulator, and puts the results on the `build-output` branch. The bundle is signed afterwards with the upload key, which
is never stored here.

To ship an update: replace the game's files, raise `versionCode` and `versionName` in `app/build.gradle`, then sign the
new bundle with the same upload key. The game shows its own version in About (`const VERSION` in `index.html`): keep it
the same as `versionName`. The build stops with an error when they differ.
