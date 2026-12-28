import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sidekick/src/app.dart';
import 'package:sidekick/src/list_store.dart';
import 'package:sidekick/src/updates.dart';

class _FakeUpdates extends Updates {
  _FakeUpdates(this.version);
  final String? version;
  int downloads = 0;

  @override
  Future<String?> available() async => version ?? (throw Exception('offline'));

  @override
  Future<bool> download() async {
    downloads++;
    return true;
  }
}

void main() {
  late String clipboard;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    clipboard = 'AM\nWater plants\nCheck calendar\nPM\nLock door';
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.getData') return {'text': clipboard};
          if (call.method == 'Clipboard.setData') {
            clipboard = (call.arguments as Map)['text'] as String;
          }
          return null;
        });
  });

  Future<ListStore> open(WidgetTester tester, {int hour = 7}) async {
    final store = await ListStore.load(
      now: () => DateTime(2026, 1, 10, hour, 5),
    );
    await tester.pumpWidget(PulseApp(store: store));
    return store;
  }

  testWidgets('first run: paste, then tick and untick', (tester) async {
    await open(tester);
    await tester.tap(find.text('Paste my lists'));
    await tester.pumpAndSettle();

    expect(find.text('0 of 2 done'), findsOneWidget);
    await tester.tap(find.text('Water plants'));
    await tester.pumpAndSettle();
    expect(find.text('1 of 2 done'), findsOneWidget);
    expect(find.textContaining('7:05'), findsOneWidget);

    await tester.tap(find.text('Check calendar'));
    await tester.pumpAndSettle();
    expect(find.text('All done.'), findsOneWidget);

    await tester.tap(find.text('Water plants'));
    await tester.pumpAndSettle();
    expect(find.text('1 of 2 done'), findsOneWidget);
  });

  testWidgets('a clipboard with no lists says so', (tester) async {
    clipboard = 'something else';
    await open(tester);
    await tester.tap(find.text('Paste my lists'));
    await tester.pumpAndSettle();
    expect(find.textContaining('No lists found'), findsOneWidget);
    expect(find.text('Paste my lists'), findsOneWidget);
  });

  testWidgets('opens on the evening list in the evening', (tester) async {
    final store = await open(tester, hour: 20);
    await store.importText(clipboard);
    await tester.pumpAndSettle();
    expect(find.text('Lock door'), findsOneWidget);
    expect(find.text('Water plants'), findsNothing);
    await tester.tap(find.text('Morning'));
    await tester.pumpAndSettle();
    expect(find.text('Water plants'), findsOneWidget);
  });

  testWidgets('a shortcut button does not tick its item', (tester) async {
    final opened = <String>[];
    const channel = MethodChannel('org.esr.sidekick/open');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      opened.add(call.method);
      return false;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final store = await open(tester);
    await store.importText(clipboard);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Open calendar'));
    await tester.pumpAndSettle();
    expect(opened, ['calendar']);
    expect(store.doneCount(CheckList.am), 0);
    expect(find.text('Could not open that app.'), findsOneWidget);
  });

  testWidgets('editing: remove with undo, add, rename, reorder', (
    tester,
  ) async {
    final store = await open(tester);
    await store.importText(clipboard);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Edit list'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Remove').first);
    await tester.pumpAndSettle();
    expect(find.text('Water plants'), findsNothing);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(store.items(CheckList.am).first.label, 'Water plants');

    await tester.tap(find.byTooltip('Add item'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Stretch');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(store.items(CheckList.am).last.label, 'Stretch');

    await tester.tap(find.text('Stretch'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Long stretch');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    // Drag the first item down past the second.
    final gesture = await tester.startGesture(
      tester.getCenter(find.byIcon(Icons.drag_handle).first),
    );
    await tester.pump(const Duration(milliseconds: 100));
    for (var i = 0; i < 9; i++) {
      await gesture.moveBy(const Offset(0, 9));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await gesture.up();
    await tester.pumpAndSettle();
    expect(
      [for (final i in store.items(CheckList.am)) i.label],
      ['Check calendar', 'Water plants', 'Long stretch'],
    );
  });

  testWidgets('settings: copy out, and paste asks before replacing', (
    tester,
  ) async {
    final store = await open(tester);
    await store.importText(clipboard);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Copy my lists'));
    await tester.pumpAndSettle();
    expect(clipboard, 'AM\nWater plants\nCheck calendar\n\nPM\nLock door');

    clipboard = 'PM\nLights off\nLock door';
    await tester.tap(find.text('Paste my lists'));
    await tester.pumpAndSettle();
    expect(find.textContaining('1 items now, 2 in'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(store.items(CheckList.pm), hasLength(1));

    await tester.tap(find.text('Paste my lists'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Replace'));
    await tester.pumpAndSettle();
    expect(store.items(CheckList.pm), hasLength(2));
    expect(store.items(CheckList.am), hasLength(2));
  });

  testWidgets('a finished wake-up list leads on to Morning', (tester) async {
    final store = await open(tester);
    await store.importText('WAKE UP\nOpen curtains\nAM\nStretch');
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.alarm));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open curtains'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Go to Morning'));
    await tester.pumpAndSettle();
    expect(find.text('Stretch'), findsOneWidget);
  });

  testWidgets('people: tick, add, change and remove', (tester) async {
    final store = await open(tester);
    await store.importText('PEOPLE\nAnn\nBob, weekly, 30 min');
    await tester.pumpAndSettle();
    await tester.tap(find.text('People'));
    await tester.pumpAndSettle();
    expect(find.text('Say hello today'), findsOneWidget);
    expect(find.text('Time to catch up'), findsOneWidget);
    expect(find.text('Every week · 30 min'), findsOneWidget);

    await tester.tap(find.text('Bob'));
    await tester.pumpAndSettle();
    expect(store.dueCount, 1);

    await tester.tap(find.byTooltip('Edit list'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Add person'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Cy');
    await tester.tap(find.text('every day'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('every month').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(store.people.last.name, 'Cy');
    expect(store.people.last.everyDays, 30);

    await tester.tap(find.text('Bob'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Bobby');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    final bobby = store.people.firstWhere((p) => p.name == 'Bobby');
    expect((bobby.everyDays, bobby.minutes), (7, 30));
    expect(store.contactedToday(bobby), isTrue);

    await tester.tap(find.byTooltip('Remove').first);
    await tester.pumpAndSettle();
    expect(store.people, hasLength(2));
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(store.people, hasLength(3));
  });

  testWidgets('own lists: make, fill, clear, change and delete', (
    tester,
  ) async {
    final store = await open(tester);
    await tester.tap(find.text('My lists'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('New list'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Groceries');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Add item'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Apples');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apples'));
    await tester.pumpAndSettle();
    expect(find.text('All done.'), findsOneWidget);

    Future<void> menu(String item) async {
      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(item));
      await tester.pumpAndSettle();
    }

    await menu('Clear ticks');
    expect(find.text('0 of 1 done'), findsOneWidget);
    await menu('Change list');
    await tester.enterText(find.byType(TextField), 'Food');
    await tester.tap(find.byType(Switch));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(store.ownLists.single.title, 'Food');
    expect(store.ownLists.single.daily, isTrue);
    expect(find.text('Apples'), findsOneWidget);

    // The phone's back gesture goes to My lists, not out of the app.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Food'));
    await tester.pumpAndSettle();
    await menu('Delete list');
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(store.ownLists, isEmpty);
    expect(find.textContaining('Tap + to make a list'), findsOneWidget);
  });

  testWidgets('offers an update only when there is one', (tester) async {
    final store = await ListStore.load();
    final offline = _FakeUpdates(null);
    await tester.pumpWidget(PulseApp(store: store, updates: offline));
    await tester.pumpAndSettle();
    expect(find.text('Update'), findsNothing);

    await tester.pumpWidget(const SizedBox());
    final updates = _FakeUpdates('9.0.0');
    await tester.pumpWidget(PulseApp(store: store, updates: updates));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Update'));
    expect(updates.downloads, 1);
  });

  test('versions compare by number, not by text', () {
    expect(Updates.isNewer('1.10.0', '1.9.2'), isTrue);
    expect(Updates.isNewer('1.2.0', '1.2.0'), isFalse);
    expect(Updates.isNewer('1.1.9', '1.2.0'), isFalse);
    expect(Updates.isNewer('2.0', '1.9.9'), isTrue);
  });

  testWidgets('fits a narrow phone with very large text', (tester) async {
    tester.view.physicalSize = const Size(360, 700);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final store = await open(tester);
    await store.importText(
      'AM\nCheck the calendar and set some alarms\nPEOPLE\nBartholomew, weekly, 30 min',
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.byIcon(Icons.people_outline));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
