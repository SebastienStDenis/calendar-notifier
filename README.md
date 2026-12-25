# Calendar Notifier

A Mac menu bar app that tells you when something changes on your Google Calendar. It can also set your GitHub status to busy when you're out of office.

It only reads your calendar. It never changes it.

## Install

You need:

- macOS 26 or later
- Notion Calendar
- Apple's command line tools (`xcode-select --install`)

Then run:

```
scripts/install.sh
```

Click the calendar icon in the menu bar and choose "Add Google Account". On the Google page, tick all the boxes.

To update, run `git pull`, then run the script again.

## Good to know

- You usually won't be notified about your own changes. Google doesn't say who made a change, so the app has to guess. If guests can edit your event, you'll see your own edits too. If only you can edit it, you'll only see replies.
- For the GitHub status, the app only looks at out of office events on your main calendar.

## If you fork this

The app has a Google client ID written into the code, so you'll need your own:

1. [Create a Google Cloud project](https://console.cloud.google.com/projectcreate).
2. Turn on the [Calendar API](https://console.cloud.google.com/apis/library/calendar-json.googleapis.com) and the [People API](https://console.cloud.google.com/apis/library/people.googleapis.com).
3. Open [Google Auth Platform](https://console.cloud.google.com/auth/overview) and set the audience to "Internal". This needs Google Workspace.
4. [Create a client](https://console.cloud.google.com/auth/clients). Pick "iOS" and use the bundle ID from `Info.plist`.
5. Put the new client ID in `Accounts.swift` and its "iOS URL scheme" in `Info.plist`.

## Tests

```
swift test
```

## Uninstall

Turn off "Open at Login" and quit the app. Then delete:

- `~/Applications/Calendar Notifier.app`
- `~/Library/Application Support/Calendar Notifier`

## License

[MIT](LICENSE)
