# Calendar Notifier

A Mac menu bar app that sends macOS notifications when events on your Google Calendar are added, changed or canceled, or when a guest replies to your invite. The menu shows your next events, with a button to join the video call, and the menu bar shows the next one today and when the current one ends. It can also set your GitHub status to busy when you're out of office.

<a href="https://github.com/SebastienStDenis/calendar-notifier/releases/latest/download/CalendarNotifier.dmg"><img src="docs/download.svg" alt="Download for Mac" height="44"></a>

Needs macOS 26 or later.

> [!IMPORTANT]
> **macOS blocks the app the first time you open it.** To allow it:
>
> 1. Click "Done" on the warning.
> 2. Open System Settings > Privacy & Security.
> 3. Scroll down to "Security" and click "Open Anyway" next to Calendar Notifier.

## Install from the command line (optional)

To build the app yourself instead of downloading it, delete any downloaded copy and run:

```
xcode-select --install  # Apple's command line tools, if you don't have them
git clone https://github.com/SebastienStDenis/calendar-notifier.git
cd calendar-notifier
make install
```

## Updates

The app checks for updates every hour. To check right away, choose "Check for Update" in its settings. Clicking the title of the menu also checks, and refreshes your calendars and GitHub status. When there is an update, click "Update" in the menu. Merges into `main` that change the app publish one.

## Tests

```
swift test
```

Pull requests are tested on GitHub's Macs, which can have a long queue. To test one on your own Mac instead, run:

```
./ci-local     # Pick from your open pull requests
./ci-local 48  # Run pull request 48
```

It needs Xcode 27 and [`gh`](https://cli.github.com) signed in as the repo's owner, and asks before downloading [GitHub Actions Runner](https://github.com/actions/runner). That goes in `~/Library/Caches/calendar-notifier-runner`, which you can delete at any time. It only takes your own pull requests, whose code then runs with your account's access to your Mac. Releases are always built on GitHub's Macs.

## Uninstall

Turn off "Open at Login" in the app's settings and quit the app. Then delete:

- Calendar Notifier in `/Applications` or `~/Applications`
- `~/Library/Application Support/Calendar Notifier`

## License

[MIT](LICENSE)
