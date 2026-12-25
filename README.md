# Calendar Notifier

A Mac menu bar app that notifies you of Google Calendar changes and can set your GitHub status to busy while you are out of office.

## Install

Needs macOS 26, Notion Calendar and `xcode-select --install`.

```
scripts/install.sh
```

Run it again to update.

## Forks

The Google client ID is hard-coded to one Google Cloud project, so forks need their own. In a new project, turn on the [Calendar](https://console.cloud.google.com/apis/library/calendar-json.googleapis.com) and [People](https://console.cloud.google.com/apis/library/people.googleapis.com) APIs, set the audience to "Internal" (Google Workspace only) and create an "iOS" [OAuth client](https://console.cloud.google.com/auth/clients) with the bundle ID from `Info.plist`. Then change the client ID in `Accounts.swift` and the URL scheme in `Info.plist`.

## License

[MIT](LICENSE)
