# Calendar Notifier

A Mac menu bar app that sends macOS notifications when events on your Google Calendar are added, changed or canceled, or when a guest replies to your invite. It can also set your GitHub status to busy when you're out of office.

**[Download for Mac](https://github.com/SebastienStDenis/calendar-notifier/releases/latest/download/CalendarNotifier.dmg)**

## Install

You need macOS 26 or later and Notion Calendar.

1. Download the app and drag it to Applications.
2. Open it. macOS blocks it the first time, so go to System Settings > Privacy & Security and click "Open Anyway".
3. Click the calendar icon in the menu bar and choose "Add Google Account". If Google says it hasn't verified the app, click "Advanced" and continue. Check all the boxes when Google asks.

To build it yourself instead of steps 1 and 2, delete any downloaded copy, install Apple's command line tools (`xcode-select --install`), clone this repo and run `make install`.

## Updates

When there is an update, click "Update" in the menu. Merges into `main` that change the app publish one.

## Using your own Google Cloud project

You only need this if you want your own version of the app, for example because your company blocks this one:

1. [Create a Google Cloud project](https://console.cloud.google.com/projectcreate).
2. Enable the [Calendar API](https://console.cloud.google.com/apis/library/calendar-json.googleapis.com) and the [People API](https://console.cloud.google.com/apis/library/people.googleapis.com) in it.
3. Set up [Google Auth Platform](https://console.cloud.google.com/auth/overview) and choose an audience. "Internal" only works for people in your Google Workspace. "External" works for up to 100 people without verification by Google, once you fill in the [Branding](https://console.cloud.google.com/auth/branding) page and [publish the app](https://console.cloud.google.com/auth/audience).
4. [Create a client](https://console.cloud.google.com/auth/clients) with the type "iOS". For the bundle ID, use the `CFBundleIdentifier` value in `Info.plist`.
5. Google will show you a client ID and an iOS URL scheme. Put the client ID in `Sources/CalendarNotifier/Accounts.swift` and the URL scheme in `Info.plist`, replacing the old ones.
6. Put your fork's name in `Sources/CalendarNotifier/Updates.swift`, or updates will replace your version with this one.
7. Run `make install`.

## Tests

```
swift test
```

## Uninstall

Turn off "Open at Login" in the app's settings and quit the app. Then delete:

- Calendar Notifier in `/Applications` or `~/Applications`
- `~/Library/Application Support/Calendar Notifier`

## License

[MIT](LICENSE)
