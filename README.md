# Calendar Notifier

A Mac menu bar app that tells you when something changes on your Google Calendar. It can also set your GitHub status to busy when you're out of office.

## Install

You need:

- macOS 26 or later
- Notion Calendar
- Apple's command line tools (`xcode-select --install`)

Download this code, then run this in its folder:

```
scripts/install.sh
```

Click the calendar icon in the menu bar and choose "Add Google Account". On the Google page, tick all the boxes.

To update, run `git pull`, then run the script again.

## Good to know

- If guests are allowed to edit an event you created, you'll be notified about your own edits too. Google doesn't say who made a change.
- Your GitHub status changes for "Out of office" events on your main calendar. Other events, like an all-day "Vacation", don't count.

## If Google won't let you sign in

The app signs in using a Google Cloud project that belongs to one company. If your Google account is somewhere else, you need to make your own project and point the app to it:

1. [Create a Google Cloud project](https://console.cloud.google.com/projectcreate).
2. In that project, turn on the [Calendar API](https://console.cloud.google.com/apis/library/calendar-json.googleapis.com) and the [People API](https://console.cloud.google.com/apis/library/people.googleapis.com).
3. Open [Google Auth Platform](https://console.cloud.google.com/auth/overview) and set it up. When it asks who the audience is, choose "Internal". This needs a work or school account (Google Workspace).
4. [Create a client](https://console.cloud.google.com/auth/clients) and choose "iOS" as the type. When it asks for a bundle ID, copy the `CFBundleIdentifier` value from the `Info.plist` file.
5. Google now shows a client ID and an "iOS URL scheme". Replace the old client ID in `Sources/CalendarNotifier/Accounts.swift` and the old URL scheme in `Info.plist` with these.
6. Run `scripts/install.sh` again.

## Tests

```
swift test
```

## Uninstall

In the app's settings, turn off "Open at Login". Quit the app, then delete:

- `~/Applications/Calendar Notifier.app`
- `~/Library/Application Support/Calendar Notifier`

## License

[MIT](LICENSE)
