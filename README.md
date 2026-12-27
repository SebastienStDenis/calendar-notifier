# Calendar Notifier

A Mac menu bar app that sends macOS notifications when events on your Google Calendar are added, changed or canceled, or when a guest replies to your invite. The menu shows your next events, with a button to join the video call, and the menu bar shows the next one today and when the current one ends. It can also set your GitHub status to busy when you're out of office.

**[Download for Mac](https://github.com/SebastienStDenis/calendar-notifier/releases/latest/download/CalendarNotifier.dmg)**

## Install

You need macOS 26 or later.

1. Download the app and drag it to Applications.
2. Open it. macOS blocks it the first time, so go to System Settings > Privacy & Security and click "Open Anyway".
3. Click the calendar icon in the menu bar and choose "Add Google Account". Check all the boxes when Google asks.
4. Clicking a notification or an event in the menu opens it in Google Calendar. To use Notion Calendar instead, choose it under "Open Events In" in the app's settings. "Menu Bar" there sets what shows next to the icon.

To build it yourself instead of steps 1 and 2, delete any downloaded copy, install Apple's command line tools (`xcode-select --install`), clone this repo and run `make install`.

## Updates

The app checks for updates every hour. To check right away, choose "Check for Update" in its settings. Clicking the title of the menu also checks, and refreshes your calendars and GitHub status. When there is an update, click "Update" in the menu. Merges into `main` that change the app publish one.

## Tests

```
swift test
```

Pull requests are tested on GitHub's Macs, which can have a long queue. To test one on your own Mac instead, run:

```
./ci-local     # Show your open pull requests as they come, to choose from
./ci-local 48  # Test and build pull request 48
```

It needs Xcode 27 and [`gh`](https://cli.github.com) signed in as the repo's owner, and asks before downloading [GitHub Actions Runner](https://github.com/actions/runner). That goes in `~/Library/Caches/calendar-notifier-runner`, which you can delete at any time. It only takes your own pull requests, whose code then runs with your account's access to your Mac. Releases are always built on GitHub's Macs.

## Uninstall

Turn off "Open at Login" in the app's settings and quit the app. Then delete:

- Calendar Notifier in `/Applications` or `~/Applications`
- `~/Library/Application Support/Calendar Notifier`

## License

[MIT](LICENSE)
