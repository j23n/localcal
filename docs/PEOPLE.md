# What People would share

Localcal works without the People app. With it, guests can show what the person wrote about them and who is due. Localcal can already read this, but **People doesn't write it yet**, so today the people come from Contacts.

## What People has to do

1. Join an App Group and a Keychain access group that Localcal is also in. Both apps have to belong to the same team.
2. Write `Shared/people-1.sealed` in the App Group whenever its people change, and delete it when the person turns sharing off. Off is where it starts.
3. Open `com.j23n.people://person?id=<ID>`. iOS has a hidden app of its own for `people:`, so that one never reaches People.
4. Stop counting Localcal's events as unknown once it can read them. This can wait.

The settings `LOCALCAL_PEOPLE_GROUP` and `LOCALCAL_PEOPLE_KEYCHAIN` in `App/Config/Shared.xcconfig` then name the two groups, and the app's entitlements list them.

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
