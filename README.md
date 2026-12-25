# Calendar Notifier

A Mac menu bar app that sends macOS notifications when events on your Google Calendar are added, changed or canceled, or when a guest replies to your invite. It can also set your GitHub status to busy when you're out of office.

## Install

You need:

- macOS 26 or later
- Notion Calendar
- Apple's command line tools (`xcode-select --install`)

Clone this repo and run:

```
make install
```

Then click the calendar icon in the menu bar and choose "Add Google Account". When Google asks what the app can access, check all the boxes.

## Updates

When there is an update, a red dot shows in the menu bar. Click the calendar icon and then "Update" to install it, or the X to skip it. You can still install a skipped update from the settings.

To update from your clone instead, run `git pull` and then `make install`.

To release an update, change `CFBundleShortVersionString` in `Info.plist` on `main`. GitHub then builds the app and publishes it as a release.

## Using your own Google Cloud project

The app is hard-coded to use an existing Google Cloud project. If you don't have access to the project, you need to create your own and update the code:

1. [Create a Google Cloud project](https://console.cloud.google.com/projectcreate).
2. Enable the [Calendar API](https://console.cloud.google.com/apis/library/calendar-json.googleapis.com) and the [People API](https://console.cloud.google.com/apis/library/people.googleapis.com) in it.
3. Set up [Google Auth Platform](https://console.cloud.google.com/auth/overview) and choose "Internal" as the audience. This needs a Google Workspace account.
4. [Create a client](https://console.cloud.google.com/auth/clients) with the type "iOS". For the bundle ID, use the `CFBundleIdentifier` value in `Info.plist`.
5. Google will show you a client ID and an iOS URL scheme. Put the client ID in `Sources/CalendarNotifier/Accounts.swift` and the URL scheme in `Info.plist`, replacing the old ones.
6. Push your changes to a public fork with GitHub Actions turned on, and put its name in `Sources/CalendarNotifier/Updates.swift`. Otherwise an update replaces your version with this one.
7. Run `make install` again.

## Tests

```
swift test
```

## Uninstall

Turn off "Open at Login" in the app's settings and quit the app. Then delete:

- `~/Applications/Calendar Notifier.app`
- `~/Library/Application Support/Calendar Notifier`

## License

[MIT](LICENSE)
