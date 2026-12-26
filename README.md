# Pulse (Android)

A morning checklist and an evening checklist. That is the whole app.

- Opens on the list for the time of day: morning until 3 PM, evening after.
- Tap a line to tick it. The time you ticked it shows beside it.
- Ticks clear at 4 AM, so an evening list finished after midnight still counts.
- One ordinary notification a day for each list (6:00 AM and 8:30 PM to start).
  It is never an alarm. Change the time or turn it off in Settings.
- The pencil lets you add, rename, reorder and remove items.
- An item that mentions "calendar", "alarm" or "I'm up" gets a button that opens
  the calendar, the clock's alarms, or a WhatsApp message to send.

## Loading the lists

This repository and its CI builds are public, so **no list content ships in the
app. Keep it that way: do not add real items to the code or the tests.** Copy
text in this form, then tap **Paste my lists**:

```
AM
First morning item
Second morning item

PM
First evening item
```

Settings has **Copy my lists** (a backup in the same form) and **Paste my
lists** (replaces them). Everything stays on the phone. The app has no internet
permission.

## Build

```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --release
```

CI does the same on every pull request and push to `main`, and uploads the APK
as `pulse-release-apk`. Release builds are signed with the building machine's
debug key, and each CI run has a different one. Android will not install a build
over one signed with another key, so copy the lists, uninstall, install, paste.

## Layout

```
lib/main.dart
lib/src/list_store.dart     lists, ticks, day rollover, import and export
lib/src/list_page.dart      the checklist and the editor
lib/src/settings_page.dart  reminder times, copy and paste
lib/src/reminders.dart      the two daily notifications
lib/src/shortcuts.dart      calendar, alarms and "I'm up" buttons
server/                     old alarm webhook for the VPS; the app no longer calls it
```

Versions before 1.0 were a calendar alarm, a chat with Dee and a project board.
They are in the git history.
