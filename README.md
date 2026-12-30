# Beanie Baby

A shared log of a newborn's feeds and diapers, for iPhone and iPad. Two taps per entry, no timers and no account: it uses the
iCloud already on each device.

- `Beanie/Log.swift`: what an entry is, and counting them by day
- `Beanie/Store.swift`: Core Data synced by `NSPersistentCloudKitContainer`. The log lives in the private iCloud database
  of whoever started it, and in the shared one of everyone they invite. SwiftData can't share between people.
- `Beanie/NoteReader.swift`: reads a log kept by hand in Apple Notes, for Settings → Import from Notes
- `Beanie/Export.swift`: the whole log as a CSV file, for Settings → Export all data. Only whoever started the log has it
- `Beanie/Question.swift`: questions for the pediatrician. A question and its answer are entries too, of kinds that older
  builds skip, so they sync like the rest and the iCloud schema stays as it is
- `Beanie/Weight.swift`: weighings, kept among the entries in the same way
- `Beanie/Dictation.swift`, `Beanie/Recognizer.swift`: the microphone, and speech into text on the device
- `Beanie/Views/`: the screens
- `BeanieWidgets/`: the widget and controls. Their buttons run in the app (`Beanie/Quick.swift`), which alone touches the
  log and leaves the latest entries in the app group for them to show.

`project.yml` generates the Xcode project: run `xcodegen generate` after changing it. The target is called `Beanie`.
Launch with `-sample` for a week of made-up entries, or `-sample -empty` for a first launch; neither touches iCloud.

## One person, several devices

Devices signed in to the same Apple Account are the same person: the log is in that account's iCloud, and their name, unit and
appearance are kept beside it (`NSUbiquitousKeyValueStore`, see `Store.followAccount`). No invite is needed, or possible.

## Invites

Each invite is a one-time link: the first person to open it joins, and nobody else can use it. The app has to be installed
first. Sharing needs two iPhones with different Apple Accounts; the simulator can't show it. Both must run the same kind of
build, because Xcode builds use iCloud's Development environment and TestFlight builds use Production.

## Releasing

To TestFlight, as Bureau does:

```sh
scripts/release-ios.sh check     # is the API key there, and does Apple accept it
scripts/release-ios.sh upload    # sign, archive, check and upload the commit checked out
```

The build number is the commit count, so each upload needs a new commit. TestFlight builds stop opening after 90 days.

One-time setup, in order:

1. **The key.** Put `ASC_KEY_ID` and `ASC_ISSUER_ID` in `~/.appstoreconnect/appstore.env`, which Bureau and Bench
   share, and the key's `.p8` in `~/.appstoreconnect/private_keys/`.
2. **The IDs.** The App ID needs iCloud (CloudKit, with the container), Push Notifications, App Groups and iCloud
   Extended Share Access, which one-time invite links depend on. The widgets have their own ID, with App Groups.
3. **The iCloud schema.** Run the `CloudSchema` scheme's test on a device signed in to iCloud. A Mac with Apple silicon will do,
   as "My Mac (Designed for iPad)", once it's registered as a development device. It writes the record types, sharing's
   included, to Development. Then in the [CloudKit Console](https://icloud.developer.apple.com), choose the container and
   Deploy Schema Changes. **Do this again after any change to the data model, before releasing**: Production makes nothing by
   itself, and syncing would fail.
4. **The app's record.** App Store Connect → Apps → + → New App, bundle ID `com.merimerimeri.BeanieBaby`. The name has to be
   unique in the App Store. Apple's API can't do this step.
5. **Testers.** An external TestFlight group with a public link lets family install without being added to the team. Its
   first build waits for Apple's beta review.
