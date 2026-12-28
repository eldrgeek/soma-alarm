# Pulse (Android)

Three daily checklists (Wake up, Morning, Evening), the people to keep in touch
with, and any other lists you make.

**Checklists**

- Opens on the list for the time of day: Wake up until it is finished or it is
  10 AM, then Morning, then Evening from 3 PM.
- Tap a line to tick it. The time you ticked it shows beside it.
- Ticks clear at 4 AM, so an evening list finished after midnight still counts.
- An item that mentions "calendar", "alarm" or "I'm up" gets a button that opens
  the calendar, the clock's alarms, or a WhatsApp message to send.

**People**

- Each person has a frequency and, if it is more than a quick hello, a length of
  time to set aside. The page shows who is due today and who can wait.
- Tap a name when you have been in touch. The next date counts from then.
- The number on the People tab is how many are due.

**My lists**

- Make as many as you like. Each either starts fresh every day or keeps its
  ticks until you clear them.

**Everywhere**

- **+** adds. The pencil lets you change, reorder and remove.
- At most one ordinary notification a day for each checklist: Wake up at 6:00 AM
  and Evening at 8:30 PM. Morning's is off to start. They are never alarms.
  Settings has the times.

## Loading the lists

This repository and its CI builds are public, so **no list content ships in the
app. Keep it that way: do not add real items or names to the code or the tests.** Copy
text in this form, then tap **Paste my lists**:

```
AM
First morning item
Second morning item

PM
First evening item

PEOPLE
First person
Second person, weekly, 30 min
Third person, every 2 months, 1 hour

LIST: A list of your own
First item
```

`WAKE UP` starts the wake-up list. `DAILY LIST:` makes a list of your own that
starts fresh every day. A section that is left out is not changed. A
person with no frequency is a daily hello.

Settings has **Copy my lists** (a backup in the same form) and **Paste my
lists** (replaces them). Everything stays on the phone. The app goes online only to
ask GitHub, at most once a day, whether there is a newer version.

## Build

```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --release
```

CI does the same on every pull request and push to `main`, and uploads the APK
as `pulse-release-apk`.

Android installs an update only over a build signed with the same key. CI signs
with a permanent key when the repository has the secrets `PULSE_KEYSTORE_BASE64`
and `PULSE_KEYSTORE_PASSWORD` (key alias `pulse`). Without them each run uses a
new debug key, and an update means: copy the lists, uninstall, install, paste.

## Releasing an update

Raise `version` in `pubspec.yaml` (both parts) and merge to `main`. When the
signing secrets are set, CI publishes the APK as a GitHub release. Pulse then
shows **Update**, which downloads it in the browser and installs it over the old
version with the lists kept.

## Layout

```
lib/main.dart
lib/src/list_store.dart     lists, ticks, people, day rollover, import, export
lib/src/person.dart         one person: frequency, length, last contact
lib/src/list_page.dart      the checklists, their editor and the navigation
lib/src/people_view.dart    the People page
lib/src/own_lists_view.dart the My lists page
lib/src/settings_page.dart  reminder times, copy and paste
lib/src/reminders.dart      the daily notifications
lib/src/shortcuts.dart      calendar, alarms and "I'm up" buttons
lib/src/updates.dart        the check for a newer version
server/                     old alarm webhook for the VPS; the app no longer calls it
```

Versions before 1.0 were a calendar alarm, a chat with Dee and a project board.
They are in the git history.
