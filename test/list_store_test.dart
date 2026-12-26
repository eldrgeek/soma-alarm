import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sidekick/src/list_store.dart';
import 'package:sidekick/src/shortcuts.dart';

const _text = 'AM\nWater plants\nFeed cat\n\nPM\nLock door\nFeed cat\n';

void main() {
  late DateTime now;
  Future<ListStore> load() => ListStore.load(now: () => now);

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    now = DateTime(2026, 1, 10, 7);
  });

  List<String> labels(ListStore s, DayList l) => [
    for (final i in s.items(l)) i.label,
  ];

  group('parse', () {
    test('splits on headings and keeps order', () {
      expect(ListStore.parse(_text), {
        DayList.am: ['Water plants', 'Feed cat'],
        DayList.pm: ['Lock door', 'Feed cat'],
      });
    });

    test('accepts bullets, "Am list" headings, CRLF and code fences', () {
      expect(
        ListStore.parse(
          '```\r\nAm list:\r\n- One\r\n* Two\r\n## PM\r\n• Three\r\n```',
        ),
        {
          DayList.am: ['One', 'Two'],
          DayList.pm: ['Three'],
        },
      );
    });

    test('finds nothing in unrelated text or empty headings', () {
      expect(ListStore.parse('hello\nthere'), isEmpty);
      expect(ListStore.parse('AM\nPM'), isEmpty);
    });
  });

  test('lists and ticks survive a restart', () async {
    final s = await load();
    expect(s.isEmpty, isTrue);
    expect(await s.importText(_text), 4);
    await s.toggle(s.items(DayList.am).first);

    final again = await load();
    expect(labels(again, DayList.pm), ['Lock door', 'Feed cat']);
    expect(again.tickedAt(again.items(DayList.am).first), now);
    expect(again.doneCount(DayList.am), 1);
  });

  test('the same label in both lists ticks separately', () async {
    final s = await load();
    await s.importText(_text);
    await s.toggle(s.items(DayList.am)[1]);
    expect(s.doneCount(DayList.am), 1);
    expect(s.doneCount(DayList.pm), 0);
  });

  test('ticks last past midnight and clear at 4 AM', () async {
    now = DateTime(2026, 1, 31, 23, 30);
    final s = await load();
    await s.importText(_text);
    await s.toggle(s.items(DayList.pm).first);

    now = DateTime(2026, 2, 1, 3, 59);
    s.refreshDay();
    expect(s.doneCount(DayList.pm), 1);
    expect(s.listForNow, DayList.pm);

    now = DateTime(2026, 2, 1, 4);
    s.refreshDay();
    expect(s.doneCount(DayList.pm), 0);
    expect(s.listForNow, DayList.am);
  });

  test('ticking on a new day drops yesterday\'s ticks', () async {
    final s = await load();
    await s.importText(_text);
    await s.toggle(s.items(DayList.am).first);
    now = DateTime(2026, 1, 11, 7);
    await s.toggle(s.items(DayList.am)[1]);
    expect(s.doneCount(DayList.am), 1);
    expect(s.tickedAt(s.items(DayList.am).first), isNull);
  });

  test('import leaves a missing list alone and keeps ticks', () async {
    final s = await load();
    await s.importText(_text);
    await s.toggle(s.items(DayList.am)[1]);
    await s.importText('AM\nFeed cat\nStretch');
    expect(labels(s, DayList.am), ['Feed cat', 'Stretch']);
    expect(labels(s, DayList.pm), ['Lock door', 'Feed cat']);
    expect(s.doneCount(DayList.am), 1);
    expect(await s.importText('nothing here'), 0);
    expect(labels(s, DayList.am), ['Feed cat', 'Stretch']);
  });

  test('export reads back the same', () async {
    final s = await load();
    await s.importText(_text);
    expect(ListStore.parse(s.exportText()), ListStore.parse(_text));
  });

  test('edits: add, rename, move, remove, undo', () async {
    final s = await load();
    await s.importText(_text);
    await s.add(DayList.am, ' Stretch ');
    await s.add(DayList.am, '  ');
    await s.rename(DayList.am, s.items(DayList.am).first, 'Water herbs');
    await s.move(DayList.am, 2, 0);
    expect(labels(s, DayList.am), ['Stretch', 'Water herbs', 'Feed cat']);
    final item = s.items(DayList.am)[1];
    final at = await s.remove(DayList.am, item);
    expect(labels(s, DayList.am), ['Stretch', 'Feed cat']);
    await s.insert(DayList.am, at, item);
    expect(labels(await load(), DayList.am), [
      'Stretch',
      'Water herbs',
      'Feed cat',
    ]);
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
