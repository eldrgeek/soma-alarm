import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sidekick/src/list_store.dart';
import 'package:sidekick/src/person.dart';
import 'package:sidekick/src/shortcuts.dart';

const _text = 'AM\nWater plants\nFeed cat\n\nPM\nLock door\nFeed cat\n';

void main() {
  late DateTime now;
  Future<ListStore> load() => ListStore.load(now: () => now);

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    now = DateTime(2026, 1, 10, 7);
  });

  List<String> labels(ListStore s, CheckList l) => [
    for (final i in s.items(l)) i.label,
  ];

  group('parse', () {
    test('splits on headings and keeps order', () {
      expect(ListStore.parse(_text).lists, {
        CheckList.am: ['Water plants', 'Feed cat'],
        CheckList.pm: ['Lock door', 'Feed cat'],
      });
    });

    test('accepts bullets, "Am list" headings, CRLF and code fences', () {
      expect(
        ListStore.parse(
          '```\r\nAm list:\r\n- One\r\n* Two\r\n## PM\r\n• Three\r\n```',
        ).lists,
        {
          CheckList.am: ['One', 'Two'],
          CheckList.pm: ['Three'],
        },
      );
    });

    test('finds nothing in unrelated text or empty headings', () {
      expect(ListStore.parse('hello\nthere').isEmpty, isTrue);
      expect(ListStore.parse('AM\nPM\nPEOPLE').isEmpty, isTrue);
    });
  });

  test('lists and ticks survive a restart', () async {
    final s = await load();
    expect(s.isEmpty, isTrue);
    expect(await s.importText(_text), 4);
    await s.toggle(s.items(CheckList.am).first);

    final again = await load();
    expect(labels(again, CheckList.pm), ['Lock door', 'Feed cat']);
    expect(again.tickedAt(again.items(CheckList.am).first), now);
    expect(again.doneCount(CheckList.am), 1);
  });

  test('the same label in both lists ticks separately', () async {
    final s = await load();
    await s.importText(_text);
    await s.toggle(s.items(CheckList.am)[1]);
    expect(s.doneCount(CheckList.am), 1);
    expect(s.doneCount(CheckList.pm), 0);
  });

  test('ticks last past midnight and clear at 4 AM', () async {
    now = DateTime(2026, 1, 31, 23, 30);
    final s = await load();
    await s.importText(_text);
    await s.toggle(s.items(CheckList.pm).first);

    now = DateTime(2026, 2, 1, 3, 59);
    s.refreshDay();
    expect(s.doneCount(CheckList.pm), 1);
    expect(s.listForNow, CheckList.pm);

    now = DateTime(2026, 2, 1, 4);
    s.refreshDay();
    expect(s.doneCount(CheckList.pm), 0);
    expect(s.listForNow, CheckList.am);
  });

  test('ticking on a new day drops yesterday\'s ticks', () async {
    final s = await load();
    await s.importText(_text);
    await s.toggle(s.items(CheckList.am).first);
    now = DateTime(2026, 1, 11, 7);
    await s.toggle(s.items(CheckList.am)[1]);
    expect(s.doneCount(CheckList.am), 1);
    expect(s.tickedAt(s.items(CheckList.am).first), isNull);
  });

  test('import leaves a missing list alone and keeps ticks', () async {
    final s = await load();
    await s.importText(_text);
    await s.toggle(s.items(CheckList.am)[1]);
    await s.importText('AM\nFeed cat\nStretch');
    expect(labels(s, CheckList.am), ['Feed cat', 'Stretch']);
    expect(labels(s, CheckList.pm), ['Lock door', 'Feed cat']);
    expect(s.doneCount(CheckList.am), 1);
    expect(await s.importText('nothing here'), 0);
    expect(labels(s, CheckList.am), ['Feed cat', 'Stretch']);
  });

  test('export reads back the same', () async {
    final s = await load();
    await s.importText(_text);
    expect(ListStore.parse(s.exportText()).lists, ListStore.parse(_text).lists);
  });

  test('edits: add, rename, move, remove, undo', () async {
    final s = await load();
    await s.importText(_text);
    await s.add(CheckList.am, ' Stretch ');
    await s.add(CheckList.am, '  ');
    await s.rename(CheckList.am, s.items(CheckList.am).first, 'Water herbs');
    await s.move(CheckList.am, 2, 0);
    expect(labels(s, CheckList.am), ['Stretch', 'Water herbs', 'Feed cat']);
    final item = s.items(CheckList.am)[1];
    final at = await s.remove(CheckList.am, item);
    expect(labels(s, CheckList.am), ['Stretch', 'Feed cat']);
    await s.insert(CheckList.am, at, item);
    expect(labels(await load(), CheckList.am), [
      'Stretch',
      'Water herbs',
      'Feed cat',
    ]);
  });

  group('people', () {
    const text =
        'PEOPLE\nAnn\nBob, every 2 weeks, 30 min\nCy, the baker, monthly, 1 hour';

    test('lines give a frequency and a length', () {
      Person p(String line) => Person.parse(1, line);
      expect(
        (p('Ann').name, p('Ann').everyDays, p('Ann').minutes),
        ('Ann', 1, null),
      );
      final bob = p('Bob, Every 2 Weeks, 30 min');
      expect((bob.name, bob.everyDays, bob.minutes), ('Bob', 14, 30));
      final cy = p('Cy, the baker, monthly, 1 hour');
      expect((cy.name, cy.everyDays, cy.minutes), ('Cy, the baker', 30, 60));
      expect(p('Di, every 0 days').everyDays, 1);
    });

    test('become due again after their interval', () async {
      now = DateTime(2026, 3, 1, 20);
      final s = await load();
      await s.importText(text);
      expect(s.dueCount, 3);
      final [ann, bob, _] = s.people;
      await s.toggleContact(ann);
      await s.toggleContact(bob);
      expect(s.dueCount, 1);
      expect(s.contactedToday(s.people[1]), isTrue);

      // 13 days on, across the March clock change.
      now = DateTime(2026, 3, 14, 9);
      expect(s.dueIn(s.people[0]), lessThanOrEqualTo(0));
      expect(s.dueIn(s.people[1]), 1);
      expect(s.daysSince(s.people[1]), 13);
      now = DateTime(2026, 3, 15, 5);
      expect(s.dueIn(s.people[1]), 0);
    });

    test('a mistaken tick can be taken back', () async {
      final s = await load();
      await s.importText(text);
      await s.toggleContact(s.people[1]);
      now = now.add(const Duration(days: 14));
      final was = s.people[1].last;
      await s.toggleContact(s.people[1]);
      expect(s.dueIn(s.people[1]), 0);
      await s.toggleContact(s.people[1]);
      expect(s.people[1].last, was);
      expect(s.contactedToday(s.people[1]), isFalse);
    });

    test('survive a restart, and a copy pasted into a new install', () async {
      final s = await load();
      await s.importText(text);
      await s.toggleContact(s.people[1]);
      expect((await load()).people[1].last, now);

      final copy = s.exportText();
      SharedPreferences.setMockInitialValues({});
      now = now.add(const Duration(days: 3));
      final fresh = await load();
      expect(await fresh.importText(copy), 3);
      expect(
        [for (final p in fresh.people) p.name],
        ['Ann', 'Bob', 'Cy, the baker'],
      );
      expect(fresh.daysSince(fresh.people[1]), 3);
      expect(fresh.people[2].minutes, 60);
    });

    test('pasting again keeps the last contact', () async {
      final s = await load();
      await s.importText('$text\n\nAM\nStretch');
      await s.toggleContact(s.people[1]);
      await s.importText('PEOPLE\nBob, weekly');
      expect(s.people.single.everyDays, 7);
      expect(s.contactedToday(s.people.single), isTrue);
      expect(labels(s, CheckList.am), ['Stretch']);
    });
  });

  test('own lists keep ticks overnight unless they are daily', () async {
    final s = await load();
    await s.importText(
      'AM\nStretch\nLIST: Trip to Rome\nPassport\nDaily list: Exercise\nPlank',
    );
    final [trip, exercise] = s.ownLists;
    expect((trip.title, trip.daily), ('Trip to Rome', false));
    expect((exercise.title, exercise.daily), ('Exercise', true));
    for (final l in [CheckList.am, trip, exercise]) {
      await s.toggle(s.items(l).single);
    }
    now = now.add(const Duration(days: 1));
    final next = await load();
    expect(next.doneCount(CheckList.am), 0);
    expect(next.doneCount(trip), 1);
    expect(next.doneCount(exercise), 0);
    expect(labels(next, trip), ['Passport']);
  });

  test('own lists come back from a copy, and match by title', () async {
    final s = await load();
    final trip = await s.addList('Trip');
    await s.add(trip, 'Passport');
    final copy = s.exportText();
    expect(await s.importText(copy.replaceFirst('Trip', 'TRIP')), 1);
    expect(s.ownLists, [trip]);

    SharedPreferences.setMockInitialValues({});
    final fresh = await load();
    await fresh.importText(copy);
    expect(labels(fresh, fresh.ownLists.single), ['Passport']);
  });

  test('a new item never takes over a deleted one\'s tick', () async {
    final s = await load();
    final trip = await s.addList('Trip');
    await s.add(trip, 'Passport');
    await s.toggle(s.items(trip).single);
    await s.remove(trip, s.items(trip).single);
    final again = await load();
    await again.add(trip, 'Tickets');
    expect(again.doneCount(trip), 0);
  });

  test('the wake-up list comes first until it is finished', () async {
    final s = await load();
    await s.importText('Wake up list\nOpen curtains\n$_text');
    expect(s.listForNow, CheckList.wake);
    await s.toggle(s.items(CheckList.wake).single);
    expect(s.listForNow, CheckList.am);
    now = DateTime(2026, 1, 11, 11);
    s.refreshDay();
    expect(s.listForNow, CheckList.am);
  });

  test('shortcuts follow the words in the label', () {
    expect(Shortcut.forLabel('Look at calendar, set alarms'), [
      Shortcut.calendar,
      Shortcut.alarms,
    ]);
    expect(Shortcut.forLabel('Say I’m up'), [Shortcut.imUp]);
    expect(Shortcut.forLabel('Feed cat'), isEmpty);
  });
}
