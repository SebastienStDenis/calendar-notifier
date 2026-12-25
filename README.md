# Calendar Notifier

A Mac menu bar app. It shows a notification when an event on your Google calendars is added, changed or canceled. Click the notification to open the event in Notion Calendar.

It can also set your GitHub status to busy while you are out of office.

It checks Google once a minute and can only read your calendars, not change them. It can also look up coworkers' names in your company's Google directory. It runs only on your Mac.

## Set up

You need macOS 26 or later, Notion Calendar, and Apple's command line tools (`xcode-select --install`).

The app only signs in to Google accounts from one company. For any other, first [create your own client ID](#work-on-the-code).

### 1. Install the app

```
scripts/install.sh
```

This builds the app, puts it in `~/Applications` and opens it.

### 2. Sign in

1. Allow notifications when your Mac asks.
2. Click the calendar icon in the menu bar and choose "Add Google Account".
3. On the Google page, tick all the boxes. If your browser asks, let it open Calendar Notifier.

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

A red dot on the menu bar icon means you need to do something. Click the icon, then "Enable System Notifications" or the red refresh icon next to an account to sign in again.

### GitHub status

The app can set your GitHub status to busy, with a 🚪 and no text. It replaces the emoji and text you had. Everyone on GitHub can see it.

1. Click "Add GitHub Account". If you already have a Google account in the app, click the settings button, then "Manage Accounts" to find it.
2. Click "Copy & Open GitHub", paste the code on GitHub and allow access. The app connects a few seconds later. It only changes your status, but GitHub has no smaller permission than your whole profile.

Only out of office events on the main calendar of each account count. Other events, such as an all-day "Vacation", don't. Your Mac must be awake when the event starts. Going out of office replaces a GitHub status that is not busy. If you are already busy, the app leaves your status alone.

Busy set by the app ends with the event, even if your Mac is asleep.

To set busy yourself, click the settings button, then "Set GitHub Busy". It shows only while you are not busy. During an out of office event it ends with the event. Otherwise it stays until you clear it.

While you are busy on GitHub, a door shows next to the menu bar icon and "Busy" at the top of the panel, even if you set it outside the app. Click the ✕ to clear your status. During an out of office event, the app then leaves it clear for the rest of that event, and the panel shows a button to set it again.

Untick "Sync Busy Status From Calendar" under your GitHub account to stop the app from changing your status by itself. You still see when you are busy, and can set or clear it yourself. During an out of office event, the panel shows a button to set it.

To stop using GitHub, choose "Manage Accounts" and click the minus button next to your GitHub account. If the app already set you to busy, that still ends when the event was due to end. To also cancel the access on GitHub, remove Calendar Notifier from your [authorized apps](https://github.com/settings/applications).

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

Your account and settings are kept. If you update from a version that used a Google client file, sign in to each Google account again. You can then delete `google-client.json` from `~/Library/Application Support/Calendar Notifier`.

Your Google and GitHub sign-ins are saved in `~/Library/Application Support/Calendar Notifier/Tokens`. Only your Mac user can open that folder, but other apps you run can read it too. Early versions used the Keychain. When you update from one of those, your Mac asks for your password once for each account. Enter it and choose "Always Allow" so the app can move the sign-in and delete the old copy.

## Work on the code

| Folder | What is in it |
| --- | --- |
| `Sources/NotifierCore` | Reading from Google, finding changes, notification text, Notion Calendar links, GitHub status |
| `Sources/CalendarNotifier` | Panel, sign-in, notifications, saved data |
| `Tests` | Tests for `NotifierCore` |
| `scripts` | Installer and app icon |
| `assets` | Calendar icon from [Lucide](https://lucide.dev), used under its [ISC license](assets/lucide-license.txt), and GitHub icon from [Octicons](https://primer.style/octicons), used under its [MIT license](assets/octicons-license.txt) |

If you change the app icon, also change `CFBundleIdentifier` in `Info.plist`. macOS keeps showing the old icon in notifications for an ID it already knows. After that, your Mac asks to allow notifications again, and "Open at Login" and the notification choices go back to their defaults.

The Google client ID only works for one company. To use the app elsewhere, create your own:

1. [Create a Google Cloud project](https://console.cloud.google.com/projectcreate).
2. Turn on the [Google Calendar API](https://console.cloud.google.com/apis/library/calendar-json.googleapis.com) and the [People API](https://console.cloud.google.com/apis/library/people.googleapis.com) for it.
3. Set up [Google Auth Platform](https://console.cloud.google.com/auth/overview) and choose "Internal" as the audience. If you choose "External" and leave it in testing, Google signs you out every 7 days.
4. [Create a client](https://console.cloud.google.com/auth/clients) of type "iOS" with the bundle ID from `Info.plist`.
5. Put the client ID in `Accounts.swift`, and its "iOS URL scheme" in `Info.plist`. Neither is a secret.

Run the tests with `swift test`. They use made-up events and don't contact Google or GitHub.

## Fix problems

- **No notifications:** click the calendar icon. The time each account was last checked is under its calendars. If you only see the email, click it. Then check that notifications are on for Calendar Notifier in System Settings.
- **An email shows instead of a name:** Google often leaves names out of events, so the app looks them up in your company's directory. Check that the People API is on, then choose "Manage Accounts" and "Add Google Account", and sign in with the same account again. If it still shows emails, your Google admin may need to turn on [directory sharing](https://support.google.com/a/answer/6343701). People outside your company can still show as an email.
- **Google blocks the sign-in:** your company may need to approve the app. Send your Google admin the client ID from `Accounts.swift`. The app needs read-only access to calendars and the company directory.

## Remove

1. Click the settings button, then "Manage Accounts", and remove each account. Turn off "Open at Login", then quit the app.
2. Delete `~/Applications/Calendar Notifier.app` and `~/Library/Application Support/Calendar Notifier`.

## License

[MIT](LICENSE)
