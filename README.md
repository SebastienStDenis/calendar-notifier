# Calendar Notifier

A Mac menu bar app that notifies you of Google Calendar changes and can set your GitHub status to busy while you are out of office.

## Install

Needs macOS 26, Notion Calendar and `xcode-select --install`.

```
scripts/install.sh
```

Run it again to update.

## Other companies

The built-in Google client ID only works for one company. For another, create an "iOS" [OAuth client](https://console.cloud.google.com/auth/clients) with an "Internal" audience, the [Calendar](https://console.cloud.google.com/apis/library/calendar-json.googleapis.com) and [People](https://console.cloud.google.com/apis/library/people.googleapis.com) APIs on and the bundle ID from `Info.plist`. Put its client ID in `Accounts.swift` and its URL scheme in `Info.plist`.

## License

[MIT](LICENSE)
