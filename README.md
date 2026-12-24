# Calendar Notifier

A Mac menu bar app. It shows a notification when an event on your Google calendars is added, changed or cancelled. Click the notification to open the event in Notion Calendar.

It checks Google once a minute and can only read your calendars, not change them. It runs only on your Mac.

## Set up

You need macOS 14 or later, Notion Calendar, and Apple's command line tools (`xcode-select --install`).

### 1. Create a Google client file

You only do this once.

1. [Create a Google Cloud project](https://console.cloud.google.com/projectcreate).
2. Turn on the [Google Calendar API](https://console.cloud.google.com/apis/library/calendar-json.googleapis.com) for it.
3. Set up [Google Auth Platform](https://console.cloud.google.com/auth/overview) and choose "Internal" as the audience. If you choose "External" and leave it in testing, Google signs you out every 7 days.
4. [Create a client](https://console.cloud.google.com/auth/clients) of type "Desktop app" and download its JSON file.

Don't add this file to git.

### 2. Install the app

```
scripts/install.sh ~/Downloads/client_secret_XXXX.json
```

This runs the tests, builds the app, puts it in `~/Applications` and opens it. It also copies the client file to `~/Library/Application Support/Calendar Notifier`.

### 3. Sign in

1. Allow notifications when your Mac asks.
2. Click the calendar icon in the menu bar and choose "Add Google account".
3. On the Google page, tick all the calendar boxes.

The first check only saves your current events. You get notifications for changes after that.

## Settings

All settings are in the menu.

- **Calendars:** open your account's menu and tick the ones you want. Only your main calendar is on at first.
- **Notify me about:** tick the types of change you want.
- **New, changed or cancelled events I organize:** off at first, so you don't get notifications for your own edits. Guest replies to your events don't need this, only "Guest replies".
- **Open at login:** starts the app when you log in.
- **Send a test notification:** shows your next event that does not repeat. Click it to check that Notion Calendar opens.

## Update

Change the code or pull the latest version, then run:

```
scripts/install.sh
```

Your account and settings are kept. If your Mac asks for Keychain access after an update, enter your Mac password and choose "Always Allow".

## Work on the code

| Folder | What is in it |
| --- | --- |
| `Sources/NotifierCore` | Reading from Google, finding changes, notification text, Notion Calendar links |
| `Sources/CalendarNotifier` | Menu, sign-in, notifications, saved data |
| `Tests` | Tests for `NotifierCore` |
| `scripts` | Installer and app icon |
| `assets` | Calendar icon from [Lucide](https://lucide.dev), used under its [ISC license](https://lucide.dev/license) |

Run the tests with `swift test`. They use made-up events and don't contact Google.

## Fix problems

- **No notifications:** open your account in the menu to see when it was last checked. Then check that notifications are on for Calendar Notifier in System Settings.
- **"Signed out":** choose "Sign in again" in your account's menu.
- **Google blocks the sign-in:** your company may need to approve the app. Send your Google admin the client ID, not the client file.

## Remove

1. Choose "Remove account" for each account, turn off "Open at login", then quit the app.
2. Delete `~/Applications/Calendar Notifier.app` and `~/Library/Application Support/Calendar Notifier`.
