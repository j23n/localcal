@.apple-ci/claude/j23n.md
@.apple-ci/claude/apps.md
@.apple-ci/claude/synckit.md

# Days

A local-first calendar for iPhone, iPad and Mac. The README says what it does, [docs/DATA.md](docs/DATA.md) how events are stored, and [docs/PEOPLE.md](docs/PEOPLE.md) what the People app shares with it.

## What differs from the shared rules

- **There is no CI.** Nothing on GitHub builds this repository. Build, test and take pictures on the owner's Mac with the `make` commands below. In a session without a Mac, say what wasn't built.
- **Not used here:** FeedbackKit, the TestFlight workflow, and Claude's workflows on GitHub.
- This repository is still called `localcal`, the app's first name.
- The bundle ID, iCloud and what is shared are set in `App/Config/Shared.xcconfig`. Never read or change `Local.xcconfig` or `Signing.xcconfig`.

## Where things go

| Folder | What is in it | May use |
| --- | --- | --- |
| `Sources/CalendarCore` | Days, repeats, events, calendar files, typed text, phrases | Foundation |
| `Sources/CalendarShare` | The sealed files for the widgets, and those to and from People | CalendarCore, Swift Crypto |
| `Sources/CalendarLibrary` | The synced library | The two above, SyncKit, SyncKitUI, Automerge |
| `App/Days` | The screens, and what talks to the system | All |
| `App/Widgets` | Widgets, the control and the Live Activity | CalendarCore and CalendarShare |
| `App/Shared` | Colors, links and places that both need | CalendarCore and CalendarShare |

- The package builds and tests on Linux. Apple-only code goes inside `#if canImport(…)`.
- Only `CalendarLibrary` touches an Automerge document or SyncKit's engine.
- A decision goes into the package, where a test can check it. The app has no tests.
- The screens for sync are SyncKit's. A problem in one is fixed there, not worked around here.
- Dependencies are the ones in `Package.swift`. Each needs its license in `App/Days/Licenses` and a line in `Acknowledgment.all`.

## Rules

- **The app ID given to `CalendarLibrary` never changes** once anyone has synced, and neither do the names in docs/DATA.md or the bytes of `Genesis("notes-1")`. A change to what is stored has to open what earlier versions wrote.
- **SyncKit is pinned by commit,** the same one in all j23n apps. Never change SyncKit from here.
- Events are in SyncKit only. The app never copies them into Apple's calendar, and never copies another calendar's events into the library.
- Nothing goes to anyone unless the person sends it from their own mail app. The one exception is Apple Maps: it gets what is typed in the search for a place, the area to search in, and the spot of a map that shows.
- A name that fits several people is a question, never a guess. So are two times for one event.
- A file never changes what the person wrote themselves, except for the time of an event that came from a file.
- Nothing personal on the disk in the clear, in logs, in tests or in pictures. Made-up people only.

## Commands

```sh
make bootstrap    # once, on a Mac
make test         # Mac and Linux
make build        # the app for iPhone, iPad and Mac, unsigned
make pictures     # every screen, with made-up people. Look at them after changing a view
```

`Scripts/make-rule-fixtures.py` writes the repeats that the tests compare with python-dateutil.
