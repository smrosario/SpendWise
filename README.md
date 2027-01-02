# SpendWise

A private spending tracker and bill reminder for iPhone. Built with SwiftUI and SwiftData, with no third-party code.

- **Budget:** monthly income, and how much of it each spend category has used.
- **Apple Pay taps (optional):** log in-person Wallet taps into Unclassified with a Shortcuts automation — no bank login.
- **Spending:** income and spending by week, month, quarter or year, with a category breakdown.
- **Recurring:** upcoming bills on a calendar, with reminders before and on the due date.
- **Settings:** dark mode, categories, reminders, Face ID lock, statement import and backups.

## Privacy

SpendWise has no account, server, analytics or bank connection, and contains no networking code. You enter transactions yourself, or log Apple Pay taps with an on-device Shortcuts automation.

- Data is stored in the app on your iPhone. If you use iCloud or computer backups, it is included in those like any other app's data.
- **Settings > Require Face ID** locks the app.
- **Settings > Show amounts** controls whether reminders show amounts on the lock screen.
- Exported backups are plain, unencrypted JSON. Don't commit one to this repository.

## Run it on your iPhone

You need a Mac with Xcode 16 or later that supports your iPhone's iOS version, and an iPhone on iOS 18 or later.

1. Open `SpendWise.xcodeproj` in Xcode.
2. In **Xcode > Settings > Accounts**, add your Apple Account. A free one works.
3. Select the SpendWise target, open **Signing & Capabilities**, and choose your team. If Xcode says the bundle identifier is taken, change it to something unique.
4. Connect your iPhone, trust the Mac, and turn on **Settings > Privacy & Security > Developer Mode** on the phone.
5. Choose your iPhone as the run destination and press Run.
6. If iOS blocks the app, trust your certificate in **Settings > General > VPN & Device Management**.

With a free account, the app stops opening after 7 days. Run it from Xcode again to renew it. Your data stays as long as you don't delete the app or change its bundle identifier. A paid Apple Developer membership extends this to a year.

## Development

Press Command-U in Xcode to run the tests. To see the app with invented data, add `-demoData` to the scheme's launch arguments. Demo data is kept in memory and never touches your real data.
