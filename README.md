# mmogo

[![Latest release](https://img.shields.io/github/v/release/Joshynsky/mmogo)](https://github.com/Joshynsky/mmogo/releases/latest)
[![Downloads](https://img.shields.io/github/downloads/Joshynsky/mmogo/total)](https://github.com/Joshynsky/mmogo/releases)
[![Licence: MIT](https://img.shields.io/badge/licence-MIT-blue)](LICENSE)

> **Status: shelved.** mmogo is no longer being developed. Reading M-Pesa messages automatically needs Android's SMS permission, which is blocked for apps installed from a file and restricted on Google Play. The last version is 0.2.3. The code and APKs stay public.

An Android app for seeing where your money goes (the name is short for "My Money Goes"). Add what you spend by pasting an M-Pesa message or by typing it in, cash included. From a pasted message mmogo reads the amount, who you paid, the code, the date and the transaction cost, then fills in an entry for you to check. The auto-read version can also pick up new M-Pesa messages as they arrive, so you only tap Parse to save them. It sorts, totals and charts what you've entered. Your entries stay on your phone: no account, no server, no tracking. The only thing mmogo uses the internet for is checking for updates (see [Privacy](#privacy)).

<p>
  <img src="docs/img/home.webp" alt="Home screen: this month's spending split by Send Money, Paybill, Buy Goods and Cash" width="30%">
  <img src="docs/img/step3.webp" alt="The Add form filled in from a pasted M-Pesa message" width="30%">
  <img src="docs/img/step4.webp" alt="Adding a cash payment and choosing a category" width="30%">
</p>

**[Download for Android](https://joshynsky.github.io/mmogo/)** from the website, or get `mmogo.apk` (standard) or `mmogo-autoread.apk` (auto-read) from the [latest release](https://github.com/Joshynsky/mmogo/releases/latest). Not sure which? See [Two versions](#two-versions). It isn't on the Play Store, so see [Install](#install-android) for the few prompts Android shows.

mmogo is independent. Not made or approved by Safaricom. It is an early release built by one person, so expect some rough edges.

## Why it exists

I could never say where my money went. I'd have enough at the start of the month, and then somewhere in the middle I'd be in Fuliza with no clear idea how I got there. A friend had the same problem, so I started building something to answer that one question.

I didn't research the space properly first. When I did, I found that M-Pesa trackers already exist, with plenty of users, and some do more than mmogo does today (Mpesa: Ledger and Monee, for example). They are also on the Play Store and mmogo isn't, so it starts behind. What mmogo offers is a different set of trade-offs: in the standard version you paste the message yourself, so it needs no SMS permission, and its only permission is internet, used only to check for updates (you can switch that off); the optional auto-read version does ask for SMS permission, which is why it is a separate download; it keeps no balance and no account; and the code is open. If that suits you, try it. If another app suits you better, that's a fair choice too.

## How it was built

I decided what mmogo does and what it doesn't, and I tested each release on a real phone. Most of the code was written with Claude Code, an AI coding assistant, working from my instructions; the commit history shows it as co-author. I approved every screen and every piece of wording, set the privacy rules (your data stays on your phone, and nothing about your entries is sent anywhere), and checked every fix by hand before it shipped. It has thousands of automated tests, and each fix was proven by breaking it on purpose and watching a test fail. The app itself contains no AI, and it has not had an outside security audit.

## Two versions

- **Standard** (`mmogo.apk`): you paste each M-Pesa message yourself. It asks Android for one permission, internet, used only to check for updates.
- **Auto-read** (`mmogo-autoread.apk`): everything in the standard version, plus it notices a new M-Pesa message when it arrives and lets you parse it with one tap on a notification. It asks for SMS and notification permission, and for your consent, when you switch reading on, and it is off until you do. If you do not want to give SMS permission, use the standard version.

## What you can do

- **Add an entry three ways:** paste an M-Pesa message (Send Money, Paybill, Buy Goods, withdrawals, airtime and Pochi are read for you), type it yourself, or log a cash payment. You always check an entry before it is saved.
- **Sort your spending:** give every entry a category such as Groceries, Rent or Transport, and make your own. Tick "Always use" and the next payment to the same person or paybill is filled in for you.
- **See where it went:** Home shows this month (or today, this week and more) with a bar for each type of payment and the transaction costs. Analytics breaks it down by day, week, month, year or any range, with a chart you can tap and swipe. A week runs from the day you choose in Settings (Monday unless you change it). A withdrawal is money out but not money you spent, so it adds nothing to what you spent; its transaction cost is still tracked.
- **See who you pay most:** Paid to ranks the people, paybills and shops you pay, with search, filter and sort. The same phone number written 0712 345 678 or +254 712 345 678 counts as one person.
- **Fix mistakes:** swipe a row to edit or delete it, with Undo. Deleted entries wait in Recently deleted so you can restore them.
- **Back up and restore:** save your data to a file you keep, restore it on this or a new phone (merge or replace), or let mmogo back up to a folder you pick after every few entries. Backup files are not encrypted, so keep them private.
- **Notifications:** the bell opens Notifications, where updates and notices appear and anything new shows on the bell. In the auto-read version your M-Pesa messages wait there too.
- **To do page (auto-read version):** Notifications has one To do page with five lists: To parse, Could not read, To categorize, Recorded by you and Recorded automatically. Waiting messages say what they are, a message mmogo cannot read shows its code, amount and time so you can paste it yourself, and airtime it records for you stays in a 24-hour list with Undo.
- **Hear about new versions:** mmogo can check for updates when you open the app, at most once a week, and tell you on the Updates page. You can switch the check off there.
- **Make it yours:** three colour palettes (light and dark follow your phone), a short guided tip on each page, a name for the Home greeting, and **Export CSV** through the share sheet.

## Privacy

The standard version asks only for internet, used only to check for updates (switchable off). The auto-read version also asks for SMS and notification permission, only if you switch reading on.

- Your data is stored in a local SQLite database on the device. There are no accounts and no server.
- The standard version reads **only the message you paste**. It picks out the amount, receiver, code, date and transaction cost. It has no access to your SMS inbox or any other message.
- It **never saves your M-Pesa balance**. The balance in the message is ignored: it isn't picked out, stored or shown. In the standard version the message text isn't kept, only the fields above. In the auto-read version, a message that is waiting to be parsed is held on your phone as it arrived (balance included) until you parse it or it expires; once parsed, only the fields above are kept.
- The standard version requests **one permission: `INTERNET`**, used only to check for updates, when you open the app and at most once a week after a successful check. GitHub sees your IP address and that the request comes from the mmogo app. No entries, names or messages are sent. The update check carries no identifier.
- The **auto-read version** also asks for SMS and notification permission, and for your consent, but only when you switch reading on in Settings; it is off until then. It keeps only messages from a sender named MPESA. A sender name can be copied by someone else, so a forged message can look genuine; check what mmogo reads before you save it. It holds them on your phone until you parse them or they expire. They expire after 24 hours, but the check happens when a new message arrives or you open mmogo, so a message can stay a little longer if neither happens. In the auto-read version, an alert can show details or stay generic. You choose in Settings, under What alerts show: Generic only says a message is ready; Show details also shows the kind of message, the amount and the person's name (or the category). Details are never shown as the message arrives while the phone is locked, but Android may show them on the lock screen later unless you hide sensitive content. Your messages are not sent anywhere. For 24 hours mmogo remembers which airtime entries it recorded for you, so you can see and undo them. This list stays on your phone, is not in backups, and Delete data removes it.
- You can switch the update check off on the Updates page (Profile > Settings > About > Updates). When it is off, mmogo makes no request, except when you tap Check for updates now.
- Android's own backup is switched **off**, so Android does not copy your data to Google Drive, and there is no automatic restore on a new phone. Android's phone-to-phone transfer will not carry mmogo's data either. Uninstalling the app erases your data, so make a backup.
- **Backup and restore** (Profile > Settings > Backup and restore): a backup is a JSON file that you make yourself. It is **not encrypted** and holds your transactions, including names and phone numbers, so keep it somewhere private. Restore can merge the file into what is on the phone or replace it. Optionally, mmogo can save a backup to a folder you pick after every few saved entries. If that folder syncs to a cloud service, your backup files go there too. mmogo itself never uploads a backup anywhere. A backup made with 0.2.0 cannot be restored by 0.1.3 or older. Backups from 0.1.2 still restore.
- **Export CSV** is still there for taking your entries to a spreadsheet.

## Install (Android)

Get `mmogo.apk` (standard) or `mmogo-autoread.apk` (auto-read) from the [website](https://joshynsky.github.io/mmogo/) or the latest [GitHub Release](https://github.com/Joshynsky/mmogo/releases/latest). mmogo isn't on the Play Store, so Android and Chrome ask you to confirm a few things. They are all expected:

1. **Chrome says "File might be harmful".** Tap **Download anyway**. Chrome says this about every APK.
2. **Open the file from your file manager** (Files, then Downloads). Android asks to allow installs from unknown apps: allow it for the file manager, not for Chrome.
3. **Play Protect may say "App blocked to protect your device".** It hasn't seen this developer before. Tap **More details**, then **Install anyway**.

If the download freezes at 100%, cancel it and type `github.com/Joshynsky/mmogo/releases/latest/download/mmogo.apk` (or `mmogo-autoread.apk`) into Chrome's address bar. This happened on a phone that had the GitHub app installed: the app took over the link and the download never finished.

To check your download, compare its SHA-256 with the value published next to the release (there is one for each file; use `mmogo-autoread.apk` in the commands for the auto-read version):

```
sha256sum mmogo.apk        # Linux / macOS / Git Bash
certutil -hashfile mmogo.apk SHA256     # Windows
```

## Feedback

Found a bug, or want something added? [Open an issue](https://github.com/Joshynsky/mmogo/issues/new). If a message didn't parse, paste it in with the receiver's name and phone number blanked out.

## Status

An early release, under the [MIT License](LICENSE). See the [releases page](https://github.com/Joshynsky/mmogo/releases) for the current version and what changed.

Being considered for a later version (not decided): a smaller edit screen, a tidier Paid to list, a withdrawals view and a Fuliza view. Reading M-Pesa messages automatically, without pasting, is available as the auto-read version and keeps improving.

---

# For developers

Built with Flutter. Android only for now (Android id `io.github.joshynsky.mmogo`).

## Run it from source

You need the [Flutter SDK](https://docs.flutter.dev/get-started/install) (Dart `^3.10.7`).

```
flutter pub get
flutter run --flavor standard                  # a connected Android device
flutter build apk --debug --flavor standard    # a debug APK
flutter run -d windows                         # desktop check; no --flavor (flavors are Android-only here)
flutter analyze
flutter test -j 1          # run the tests one file at a time
flutter test --dart-define=MMOGO_AUTOREAD=true -j 1   # the auto-read build's tests (one test, which asserts the flag is off, is expected to fail)
```

The app has two Android flavors: `standard` (the standard version, INTERNET only) and `autoread` (the auto-read version, which also declares SMS and notification permissions and is built with `--dart-define=MMOGO_AUTOREAD=true`). `standard` is the `default-flavor` in `pubspec.yaml`, but pass `--flavor` anyway on every Android `flutter run` and `flutter build`. A debug build installs as a separate app, **"mmogo next"** (`io.github.joshynsky.mmogo.next`), so it never replaces or shares data with a released mmogo on the same phone. Release builds keep `io.github.joshynsky.mmogo`.

A debug build fills an empty database with sample entries so you can explore the screens without real messages. Release builds never do this.

## Releasing

Release builds are signed with a private key that lives **outside** this repository.

1. Create a keystore once (`keytool -genkeypair ... -alias mmogo`) and keep the file and its passwords somewhere safe, with a backup in a second place. If the key is lost, installed apps can never be updated.
2. Create `android/key.properties` (gitignored) with `storePassword`, `keyPassword`, `keyAlias` and `storeFile` (the path to the keystore).
3. Bump `version:` in `pubspec.yaml` and `AppInfo.version` in `lib/app_info.dart` together (a test fails if they drift).
4. Build with the script, which sets the flavor (and, for autoread, the dart-define) together and refuses to run without `android/key.properties`:
   ```
   powershell -File tool\build_apk.ps1 standard -StagingDir <folder>     # flutter build apk --release --flavor standard
   powershell -File tool\build_apk.ps1 autoread -StagingDir <folder>     # ... --flavor autoread --dart-define=MMOGO_AUTOREAD=true
   ```
   The output is `build\app\outputs\flutter-apk\app-<flavor>-release.apk`. With `-StagingDir` it is copied as `mmogo.apk` (standard) or `mmogo-autoread.apk` (autoread); without it the copy command is only printed. Nothing is published. Then check it: `powershell -File tool\check_apk_manifest.ps1 <apk> standard` (or `autoread`; permissions, no SMS/notification entries, no autoread code; prints applicationId, version and the signing-certificate SHA-256). Publish the SHA-256 of each APK next to it.
5. Publish a GitHub Release with `mmogo.apk` and `mmogo-autoread.apk` attached (those exact names). The website's download buttons use `releases/latest/download/<name>`, so they follow the newest release on their own. The version, sizes, SHA-256 values and news date in `docs/index.html` and `docs/news.html` are written by hand and must be updated to match.

Without `android/key.properties` a release build is left unsigned; it never falls back to the debug key.

## Project layout

```
lib/
  data/        SQLite access: schema, DAOs (transactions, classifications, counterparties, analytics, export) and prefs
  domain/      pure Dart logic: SMS parsing, period maths, counterparty keys, formatting, Paid to grouping
  ui/
    screens/   one folder per busy screen (add/, analytics/, paid_to/, home/) plus the smaller screens
    shell/     the tab bar and page scaffolds
    theme/     palettes (light and dark) and the palette switch
    widgets/   shared widgets (cards, chips, bottom sheet, the guided-tour overlay, pickers)
test/          mirrors lib/
assets/        onboarding walkthrough images and the app icon
docs/          the landing page and News page, served by GitHub Pages (index.html, news.html, style.css and img/)
brand/         icon sources and the script that builds them
```

Each large screen is a small "shell" that owns the state and data loading, with its sections in separate files. Files start with a `§AREA.PIECE` marker in their doc comment so you can search for a section by name.

## Tests

The suite covers the SMS parser, the period and grouping logic, every DAO against an in-memory SQLite database, and the screens as widget tests (light and dark). `flutter analyze` is kept clean.
