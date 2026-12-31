# Days

A local-first calendar for iPhone, iPad and Mac that knows who you're seeing. Events stay on your devices and sync between them end-to-end encrypted.

> **Unfinished.** Don't keep your only calendar in it yet.

- **Day** shows what is on, in the colors of your calendars, with birthdays and a line for the time it is now. A week above it leads to the days around it.
- **Month** shows who is on which day. The Mac and a wide iPad show it beside the day.
- **New events** are a line of text: "Dinner with Hanna Thursday 7pm". Everything the app understood is below it and can be changed: start and end, repeats, guests, place, alerts.
- **Places** come from Apple Maps while you type, and the event shows a map. You can also keep any text as the place.
- **People** come from your contacts, if you allow it. If you type a name that fits several people, the app asks which one you mean. With the [People](https://github.com/j23n/people) app it can also show someone's photo, what you wrote about them and who is due, once you turn that on in People's settings, and People can know about your events, once you turn that on here ([docs/PEOPLE.md](docs/PEOPLE.md)). Without either, guests are names.
- **Other calendars** on the device, such as one from work, show beside your own events. They stay where they are, and nothing is copied out of them or into them. You can add your own notes to their events, which only Days keeps.
- **Invitations** are emails with a calendar file. The app writes them and you send them from your mail app. Open the file in an answer to see who is coming, and the file in an invitation to answer it.
- **Files** (`.ics`) can be imported, and all of your events exported. The app shows what a file would change before it does.
- **Widgets** show today and what comes next, also on the lock screen. A control in Control Center starts a new event. The iPhone can count down to the next event on the lock screen, if you turn that on.
- **Siri and Shortcuts** can add an event, say what is next, and when you see someone.

Alerts are planned on each device, up to 60 ahead. The app plans them again whenever it opens or syncs.

What two devices changed while they were apart is merged. If both moved the same event, the app asks which time is right. [docs/DATA.md](docs/DATA.md) says how events are stored.

## Build it

You need Xcode 26 or later and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`). In a clone of this repository, the first time and after every pull:

```sh
git pull
xcodegen
open Days.xcodeproj
```

Then build in Xcode. Without a team, the app has no iCloud and its widgets stay empty. Sync then goes through a folder or Nextcloud.

## Try it with made-up people

In Xcode, under Product › Scheme › Edit Scheme › Arguments, tick `-demo`, and run the app on My Mac or a simulator. Nothing is read, kept or sent.

`make help` lists the commands for tests, builds and pictures of every screen.

## License

[MPL 2.0](LICENSE). The licenses of the packages in the app are under Settings › Acknowledgments.
