# Calendar Notifier

A Mac menu bar app. It shows a notification when an event on your Google calendars is added, changed or canceled. Click the notification to open the event in Notion Calendar.

It can also set your GitHub status to busy while you are out of office.

It checks Google once a minute and can only read your calendars, not change them. It can also look up coworkers' names in your company's Google directory. It runs only on your Mac.

## Set up

You need macOS 26 or later, Notion Calendar, and Apple's command line tools (`xcode-select --install`).

### 1. Create a Google client file

You only do this once.

1. [Create a Google Cloud project](https://console.cloud.google.com/projectcreate).
2. Turn on the [Google Calendar API](https://console.cloud.google.com/apis/library/calendar-json.googleapis.com) and the [People API](https://console.cloud.google.com/apis/library/people.googleapis.com) for it.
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
2. Click the calendar icon in the menu bar and choose "Add Google Account".
3. On the Google page, tick all the boxes.

The first check only saves your current events. You get notifications for changes after that.

## Settings

Click the calendar icon in the menu bar.

- **Invitations:** someone invites you or adds an event.
- **Updates:** the time, location, title, repeat schedule, video call or description changed. Changes to the guest list are not shown.
- **Cancellations:** an event was canceled.
- **Replies:** a guest answered an invitation you sent. Each reply gets its own notification.

Below that, tick the calendars you want. Only your main calendar is on at first. Click an account to hide or show its calendars.

The settings button at the top is where you manage accounts, send a test notification and turn on "Open at Login". The test shows your next event that has a set time and does not repeat. Click it to check that Notion Calendar opens.

To add or remove accounts, choose "Manage Accounts". Click the checkmark when you are done.

You don't get notifications for events you declined.

A red dot on the menu bar icon means you need to do something. Click the icon, then "Enable System Notifications" or the red refresh icon next to an account to sign in again, or "Connect to GitHub".

### GitHub status

The app can set your GitHub status to "🚪 Away" and busy during your out of office events. Everyone on GitHub can see it.

1. Click the settings button, then "Sync Away Status to GitHub".
2. Click "Connect to GitHub" at the top of the panel, then "Create Token". GitHub opens with the `user` permission ticked. The app only uses it for your status, but the token can change your whole profile.
3. Create the token, paste it in the app and click "Connect".

Only out of office events on the main calendar of each account count. Other events, such as an all-day "Vacation", don't. Your Mac must be awake when the event starts. GitHub clears the status when it ends, even if your Mac is asleep.

Your GitHub status shows at the top of the panel, with a "Busy" label when busy is on. While you are busy, a door shows next to the menu bar icon.

A dotted outline means you set the status outside the app. The app never changes or clears it by itself.

Click the ✕ to clear your status. During an out of office event, the app then leaves it clear for the rest of that event.

While syncing is on, you can also set it yourself: click the settings button, then "Set Away on GitHub". It replaces your current status. During an out of office event it ends with the event, otherwise it stays until you clear it.

Turning off "Sync Away Status to GitHub" clears a status set by the app. Your token stays on your Mac for the next time you turn it on.

### Events you organize

You don't get notifications for your own changes. Google doesn't say who made a change, so the app goes by who can edit the event:

- **Only you can edit:** you only hear about replies.
- **Guests can edit too:** you hear about replies and changes, including your own. You don't hear about it when you create or cancel the event.

If someone else has edit access to your calendar, their changes to your events look like yours and are not shown. If you edit an event someone else organizes, you do get a notification.

## Update

Change the code or pull the latest version, then run:

```
scripts/install.sh
```

Your account and settings are kept.

Your Google sign-in and GitHub token are saved in `~/Library/Application Support/Calendar Notifier/Tokens`. Only your Mac user can open that folder, but other apps you run can read it too. Early versions used the Keychain. When you update from one of those, your Mac asks for your password once for each account. Enter it and choose "Always Allow" so the app can move the sign-in and delete the old copy.

## Work on the code

| Folder | What is in it |
| --- | --- |
| `Sources/NotifierCore` | Reading from Google, finding changes, notification text, Notion Calendar links, GitHub status |
| `Sources/CalendarNotifier` | Panel, sign-in, notifications, saved data |
| `Tests` | Tests for `NotifierCore` |
| `scripts` | Installer and app icon |
| `assets` | Calendar icon from [Lucide](https://lucide.dev), used under its [ISC license](assets/lucide-license.txt), and GitHub icon from [Octicons](https://primer.style/octicons), used under its [MIT license](assets/octicons-license.txt) |

If you change the app icon, also change `CFBundleIdentifier` in `Info.plist`. macOS keeps showing the old icon in notifications for an ID it already knows. After that, your Mac asks to allow notifications again, and "Open at Login" and the notification choices go back to their defaults.

Run the tests with `swift test`. They use made-up events and don't contact Google or GitHub.

## Fix problems

- **No notifications:** click the calendar icon. The time each account was last checked is under its calendars. If you only see the email, click it. Then check that notifications are on for Calendar Notifier in System Settings.
- **An email shows instead of a name:** Google often leaves names out of events, so the app looks them up in your company's directory. Check that the People API is on, then choose "Manage Accounts" and "Add Google Account", and sign in with the same account again. If it still shows emails, your Google admin may need to turn on [directory sharing](https://support.google.com/a/answer/6343701). People outside your company can still show as an email.
- **Google blocks the sign-in:** your company may need to approve the app. Send your Google admin the client ID, not the client file. The app needs read-only access to calendars and the company directory.

## Remove

1. Click the settings button, then "Manage Accounts", and remove each account. Turn off "Sync Away Status to GitHub" and "Open at Login", then quit the app.
2. Delete `~/Applications/Calendar Notifier.app` and `~/Library/Application Support/Calendar Notifier`.

## License

[MIT](LICENSE)
