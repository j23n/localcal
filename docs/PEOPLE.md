# What People shares

Localcal works without the People app. With it, guests can show what the person wrote about them and who is due. The person turns that on in People's settings, under Localcal; until then the people come from Contacts.

## What People does

1. It joins an App Group and a Keychain access group that Localcal is also in. Both apps have to belong to the same team.
2. It writes `Shared/people-1.sealed` in the App Group whenever its people change, and deletes it when the person turns sharing off. Off is where it starts. The latest note about each person goes in only when the person also turns that on.
3. It opens `com.j23n.people://person?id=<ID>`. iOS has a hidden app of its own for `people:`, so that one never reaches People.
4. Still to come: stop counting Localcal's events as unknown once it can read them.

The settings `LOCALCAL_PEOPLE_GROUP` and `LOCALCAL_PEOPLE_KEYCHAIN` in `App/Config/Shared.xcconfig` name the two groups, and the app's entitlements list them.

## The file

JSON, sealed with AES-GCM. The 256-bit key is a generic password in the Keychain access group, with the service `localcal` and the account `key`. People makes it.

`PeopleSnapshot` in `CalendarShare` is the format: `version` (1), `madeAt`, and `people`. Each has:

| Field | |
| --- | --- |
| `id` | `person:…`, as in People |
| `name`, `nickname`, `emails` | To find them |
| `detail` | A few words that tell two people with one name apart |
| `birthday` | `month`, `day` and, if known, `year` |
| `circle`, `lastContact`, `dueSince` | For who it's time to see |
| `note` | The latest note, as plain text |

Localcal only reads it, keeps it in memory, and never writes to People. An event stores a guest's name, email and ID, so it stays readable without People.
