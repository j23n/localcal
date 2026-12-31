# How events are stored

Each event is one SyncKit entity: an Automerge map from names to texts. An unknown name is kept and ignored, so a later version can add some. A name's meaning never changes.

An empty text means that the person cleared it. A missing name means that nobody said anything, so what the file or the series has counts.

## Entities

| ID | What it is |
| --- | --- |
| `event:<random UUID>` | An event the person made |
| `event:k/<hash of the UID>` | An event from a file, so that two devices that import it get the same one |
| `calendar:first`, `calendar:<UUID>` | A calendar: `name`, `color`, `order`. The first is always there |
| `mark:k/<hash>` | The person's `notes` about an event of another calendar. `event` is what that calendar calls it |
| `setting:app` | Name, email and what new events start with |
| `gone:<name>` | An event from a file that was deleted, so that importing it again asks first |

## Fields of an event

| Name | Value |
| --- | --- |
| `calendar`, `title`, `place`, `link` | Texts |
| `spot` | Where `place` is on the map: latitude, comma, longitude, space, and the place it is for. It only counts while that is still the `place`, because another device can change the place alone |
| `notes` | An Automerge text, which merges word by word. It starts with the change `notes-1`, which is the same bytes everywhere |
| `when` | Start, length and time zone in one value, because half a change of each would be a time nobody chose |
| `repeats` | An iCalendar `RRULE` |
| `extra.<day>`, `skip.<day>` | Days that the rule doesn't have, or that are left out |
| `change.<day>.<field>` | What is different on one day. The day is when the rule has it |
| `guest.<id>.name`, `.email`, `.person`, `.answer`, `.asked` | A guest. `person` is their ID in People or Contacts, or `-` when the person said that it's nobody they know. `asked` is the `sequence` that they were last sent |
| `alert.<minutes>` | An alert that many minutes before the start |
| `uid`, `sequence`, `organizer.name`, `organizer.email`, `answer`, `status`, `fileNotes` | As in iCalendar |
| `source` | The event as it was in the file, whole |
| `joined` | The event that this one was joined into. It stays, hidden, so that joining can be undone |
| `distinct.<event>` | The person said that these two aren't the same |
| `cutFrom` | The series this one was cut from, for "this and all later ones" |

`source` is read again each time, and the other fields lie on top of it. When a newer file comes, its time, repeats and days win, and the person's other edits stay.

## When two devices disagree

- Different fields: both count.
- Notes: merged.
- `when`: Automerge keeps both, and the app asks. Until then every device shows the same one of them.
- Other fields: every device picks the same one.
- Deleted on one and changed on another: it comes back, and SyncKit's sync page says so and offers to delete it again.
- The same event typed on two devices: the app asks whether it's one.

## What leaves the library

The widgets read `glance-1.sealed` in the App Group, with the titles, places and times of two weeks. It's encrypted with a key in the Keychain that only the app and its widgets can read.

People reads `events-1.sealed`, if the person shares their events with it ([PEOPLE.md](PEOPLE.md)). It has titles, places, times and guests, and no notes.

While the person searches for a place, what they type goes to Apple Maps, with the area of an earlier event so that places near it come first. A map of a place loads from there too. Nothing else about the event goes along, and a place without a `spot` is never looked up.

Spotlight's index has the title, place and time of what is coming, on the device only. Notifications and Live Activities hold the same. An exported file and an invitation are readable by whoever has them. An invitation leaves out the person's notes.
