import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The two lists. [title] is what the screen shows, [heading] is the line that
/// starts the list in pasted text.
enum DayList {
  am('Morning', 'AM'),
  pm('Evening', 'PM');

  const DayList(this.title, this.heading);
  final String title;
  final String heading;
}

class CheckItem {
  const CheckItem({required this.id, required this.label});

  final int id;
  final String label;

  Map<String, dynamic> toJson() => {'id': id, 'label': label};

  factory CheckItem.fromJson(Map<String, dynamic> j) =>
      CheckItem(id: j['id'] as int, label: j['label'] as String);
}

/// Holds both lists and today's ticks, and saves every change on the phone.
///
/// No list content ships with the app: this repository is public and the lists
/// are personal. They arrive by [importText].
class ListStore extends ChangeNotifier {
  ListStore._(this._prefs, this._now);

  static const _kLists = 'lists_v1';
  static const _kTicks = 'ticks_v1';

  /// A new day starts at 4 AM, so an evening list finished after midnight still
  /// belongs to the evening it started in.
  static const dayStartHour = 4;

  /// From this hour the app opens on the evening list.
  static const eveningHour = 15;

  final SharedPreferences _prefs;
  final DateTime Function() _now;

  final Map<DayList, List<CheckItem>> _lists = {
    for (final l in DayList.values) l: <CheckItem>[],
  };
  Map<int, DateTime> _ticks = {};
  String _tickDay = '';
  int _nextId = 1;

  static Future<ListStore> load({
    DateTime Function() now = DateTime.now,
  }) async {
    final store = ListStore._(await SharedPreferences.getInstance(), now);
    store._read();
    return store;
  }

  void _read() {
    final lists = _prefs.getString(_kLists);
    if (lists != null) {
      final j = jsonDecode(lists) as Map<String, dynamic>;
      for (final l in DayList.values) {
        _lists[l] = [
          for (final i in (j[l.name] as List<dynamic>? ?? const []))
            CheckItem.fromJson(i as Map<String, dynamic>),
        ];
      }
      for (final item in _lists.values.expand((l) => l)) {
        if (item.id >= _nextId) _nextId = item.id + 1;
      }
    }
    final ticks = _prefs.getString(_kTicks);
    if (ticks != null) {
      final j = jsonDecode(ticks) as Map<String, dynamic>;
      _tickDay = j['day'] as String;
      _ticks = {
        for (final e in (j['at'] as Map<String, dynamic>).entries)
          int.parse(e.key): DateTime.parse(e.value as String),
      };
    }
    _rollIfNewDay();
  }

  String _dayKey(DateTime t) {
    final d = DateTime(
      t.year,
      t.month,
      t.day - (t.hour < dayStartHour ? 1 : 0),
    );
    return '${d.year}-${d.month}-${d.day}';
  }

  bool _rollIfNewDay() {
    final today = _dayKey(_now());
    if (_tickDay == today) return false;
    _tickDay = today;
    _ticks = {};
    return true;
  }

  /// Clears yesterday's ticks if the day has changed.
  void refreshDay() {
    if (_rollIfNewDay()) notifyListeners();
  }

  DayList get listForNow {
    final h = _now().hour;
    return h >= eveningHour || h < dayStartHour ? DayList.pm : DayList.am;
  }

  bool get isEmpty => _lists.values.every((l) => l.isEmpty);

  List<CheckItem> items(DayList list) => List.unmodifiable(_lists[list]!);

  DateTime? tickedAt(CheckItem item) => _ticks[item.id];

  int doneCount(DayList list) =>
      _lists[list]!.where((i) => _ticks.containsKey(i.id)).length;

  Future<void> toggle(CheckItem item) async {
    _rollIfNewDay();
    if (_ticks.remove(item.id) == null) _ticks[item.id] = _now();
    notifyListeners();
    await _saveTicks();
  }

  Future<void> add(DayList list, String label) async {
    final text = label.trim();
    if (text.isEmpty) return;
    _lists[list]!.add(CheckItem(id: _nextId++, label: text));
    notifyListeners();
    await _saveLists();
  }

  Future<void> rename(DayList list, CheckItem item, String label) async {
    final text = label.trim();
    final at = _lists[list]!.indexWhere((i) => i.id == item.id);
    if (text.isEmpty || at < 0) return;
    _lists[list]![at] = CheckItem(id: item.id, label: text);
    notifyListeners();
    await _saveLists();
  }

  /// Removes [item] and returns where it was, for undo.
  Future<int> remove(DayList list, CheckItem item) async {
    final at = _lists[list]!.indexWhere((i) => i.id == item.id);
    if (at < 0) return at;
    _lists[list]!.removeAt(at);
    notifyListeners();
    await _saveLists();
    return at;
  }

  Future<void> insert(DayList list, int at, CheckItem item) async {
    _lists[list]!.insert(at.clamp(0, _lists[list]!.length), item);
    notifyListeners();
    await _saveLists();
  }

  /// Moves an item. [to] is its index after it has been taken out of [from].
  Future<void> move(DayList list, int from, int to) async {
    final items = _lists[list]!;
    items.insert(to, items.removeAt(from));
    notifyListeners();
    await _saveLists();
  }

  /// Reads text with an "AM" line, the morning items one per line, a "PM" line
  /// and the evening items. Returns only the lists whose heading it found.
  static Map<DayList, List<String>> parse(String text) {
    final found = <DayList, List<String>>{};
    DayList? current;
    for (final raw in const LineSplitter().convert(text)) {
      final line = raw.trim().replaceFirst(RegExp(r'^[-*•]\s+'), '');
      if (line.isEmpty || line.startsWith('```')) continue;
      final heading = line.replaceAll(RegExp(r'[#:*\s]'), '').toUpperCase();
      final match = DayList.values.where(
        (l) => heading == l.heading || heading == '${l.heading}LIST',
      );
      if (match.isNotEmpty) {
        current = match.first;
        found[current] = [];
      } else if (current != null) {
        found[current]!.add(line);
      }
    }
    found.removeWhere((_, items) => items.isEmpty);
    return found;
  }

  /// Replaces each list that [text] contains and leaves the other alone. An
  /// item whose label is unchanged keeps its tick. Returns the item count, or
  /// 0 if nothing was found and nothing changed.
  Future<int> importText(String text) async {
    final parsed = parse(text);
    var count = 0;
    for (final MapEntry(key: list, value: labels) in parsed.entries) {
      final old = [..._lists[list]!];
      _lists[list] = [
        for (final label in labels)
          () {
            final at = old.indexWhere((i) => i.label == label);
            return at >= 0
                ? old.removeAt(at)
                : CheckItem(id: _nextId++, label: label);
          }(),
      ];
      count += labels.length;
    }
    if (count == 0) return 0;
    notifyListeners();
    await _saveLists();
    return count;
  }

  String exportText() => [
    for (final l in DayList.values)
      [l.heading, for (final i in _lists[l]!) i.label].join('\n'),
  ].join('\n\n');

  Future<void> _saveLists() => _prefs.setString(
    _kLists,
    jsonEncode({
      for (final e in _lists.entries)
        e.key.name: [for (final i in e.value) i.toJson()],
    }),
  );

  Future<void> _saveTicks() => _prefs.setString(
    _kTicks,
    jsonEncode({
      'day': _tickDay,
      'at': {
        for (final e in _ticks.entries) '${e.key}': e.value.toIso8601String(),
      },
    }),
  );
}
