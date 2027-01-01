# What Days and People share

Days works without the People app. With it, guests can show what the person wrote about them and who is due, and People can know whom the person sees and when. Each app has a switch for what it shares: People's is in its settings under Days, and Days' is in its settings under People. Until People shares, the people come from Contacts.

## What People does

1. It is in an App Group and a Keychain access group that Days is also in. Both apps have to belong to the same team.
2. It writes `Shared/people-1.sealed` in the App Group whenever its people change, and deletes it when the person turns sharing off. Off is where it starts. Notes have a switch of their own.
3. It opens `com.j23n.people://person?id=<ID>`. iOS has a hidden app of its own for `people:`.

`DAYS_PEOPLE_GROUP` and `DAYS_PEOPLE_KEYCHAIN` in `App/Config/Shared.xcconfig` name the two groups, and the app's entitlements list them. On the Mac, each app's provisioning profile has to have the App Group too, or macOS doesn't let the app read the files there. `REGISTER_APP_GROUPS` in `project.yml` has Xcode ask for that.

## The people: `people-1.sealed`

JSON, sealed with AES-GCM. The 256-bit key is a generic password in the Keychain access group, with the service `days` and the account `key`. People makes it.

`PeopleSnapshot` in `CalendarShare` is the format: `version` (1), `madeAt`, and `people`. Each has:

| Field | |
| --- | --- |
| `id` | `person:…`, as in People |
| `name`, `nickname`, `emails` | To find them. People has no nicknames and leaves that one out |
| `detail` | Such as a company or a group, to tell two people with one name apart |
| `birthday` | `month`, `day` and, if known, `year` |
| `circle`, `lastContact`, `dueSince` | For who it's time to see, as of the last time People was open |
| `note` | The latest note, as plain text, if the person shares notes |
| `photo` | The name of the file with their photo. Left out for someone without one |

Days only reads it and keeps it in memory. An event stores a guest's name, email and ID, so it stays readable without People. A guest who is linked to someone shows under the name that People has now. The stored name stays as it was.

A guest who was picked from Contacts before People shared has an ID that People doesn't know. Days then finds them by email, or by their whole name if only one person in People has it. If a name fits several people, Days asks.

Days reads the file when it comes to the front and when its settings open. If the file is there but can't be read, the settings say why, and the people come from Contacts until it can.

### Photos

A photo is in `Shared/photos/<name>`, where the name is 32 lowercase hex digits and `.sealed`. Days ignores a `photo` that doesn't look like that. It's a square JPEG in sRGB of at most 128 by 128 pixels, without a place or a date. It's sealed with the same key as `people-1.sealed`, with its own name in the seal.

Another photo has another name, and the file under a name never changes. People writes new photos first, then `people-1.sealed`, and then deletes those that nobody has any more. Photos have no switch of their own. When the person turns sharing off, they are deleted too.

Days reads a photo when it has to show it and keeps it in memory. Until then, or when it can't be read, it shows the initials.

## The events: `events-1.sealed`

Days writes it next to the other file, in `Shared` in the same App Group, a second after an event changes and when the app comes to the front. It only writes when something in it changed. It's sealed in the same way, with its own name in the seal and a key of its own: the same access group and the account `key`, but the service `people`. Days makes that key.

The person turns this on in Days' settings, under People. Off is where it starts, and turning it off deletes the file. Each device has a switch and a file of its own, with what that device has.

`EventsSnapshot` in `CalendarShare` is the format: `version` (1), `madeAt`, `from`, `to` and `events`. It has every event that touches the days from `from` to `to`, about four years back and 60 days ahead. One that isn't there was deleted, called off or turned down, or this device doesn't have it yet. A missing file says nothing about any event but that they aren't shared now.

Moments are in UTC, such as `2026-12-22T09:00:00Z`. Days are texts, such as `2026-12-22`, as the device's time zone has them. A field without a value is left out. A series has one entry for each of its days:

| Field | |
| --- | --- |
| `event` | `event:…`. It's the same on all devices, for all days of a series, and after the event moved |
| `day` | Only for a series: the day the rule has it on, also after that one time moved. With `event` it names one time. Moving a whole series to other days changes it |
| `uid` | The event's `UID` in a calendar file. The same event can also be in Apple's calendar, under this name |
| `title`, `place` | Texts. There is always a title |
| `start`, `end` | Moments |
| `firstDay`, `lastDay` | The days it's on. For one with `isAllDay`, these count and not the moments |
| `isAllDay` | |
| `repeats` | `daily`, `weekday` (weekly on one day), `weekly` (on several), `monthly`, `yearly` or `other`. Left out for one that doesn't repeat |
| `guests` | Everyone but the person themselves, or an empty list. Each has a `name`, and if known `email`, `person` and `answer` (`yes`, `no` or `maybe`). `person` is a `person:…` of People, which may be gone there by now, or `-` when the person said that it's nobody they know |

A guest without a `person` may be someone People knows by their `email`. A name alone can be anyone, so it's a question and never a guess.

The person's own notes, links and alerts aren't in the file, and neither are events of other calendars, which People reads itself.

`days://event?id=<event>` opens an event in Days, and `days://event?id=<event>/<day>` one day of a series.
