import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'person.dart';

/// A checklist. Three are built in. The rest are Mike's own.
@immutable
class CheckList {
  const CheckList({required this.id, required this.title, this.daily = false});

  static const wake = CheckList(id: 'wake', title: 'Wake up', daily: true);
  static const am = CheckList(id: 'am', title: 'Morning', daily: true);
  static const pm = CheckList(id: 'pm', title: 'Evening', daily: true);
  static const builtIn = [wake, am, pm];

  final String id;
  final String title;

  /// Whether ticks clear each day. If not, they stay until cleared by hand.
  final bool daily;

  bool get isBuiltIn => builtIn.contains(this);

  Map<String, dynamic> toJson() => {'id': id, 'title': title, 'daily': daily};

  factory CheckList.fromJson(Map<String, dynamic> j) => CheckList(
    id: j['id'] as String,
    title: j['title'] as String,
    daily: j['daily'] as bool,
  );

  @override
  bool operator ==(Object other) => other is CheckList && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

/// What pasted text held. Only the sections that were there and not empty.
class PastedLists {
  /// Built-in lists by the list itself.
  final Map<CheckList, List<String>> lists = {};

  /// Mike's own lists by title.
  final Map<String, ({bool daily, List<String> items})> own = {};
  final List<String> people = [];

  bool get isEmpty => lists.isEmpty && own.isEmpty && people.isEmpty;
  int get count => [
    people,
    ...lists.values,
    ...own.values.map((l) => l.items),
  ].fold(0, (n, items) => n + items.length);
}

class CheckItem {
  const CheckItem({required this.id, required this.label});

  final int id;
  final String label;

  Map<String, dynamic> toJson() => {'id': id, 'label': label};

  factory CheckItem.fromJson(Map<String, dynamic> j) =>
      CheckItem(id: j['id'] as int, label: j['label'] as String);
}

/// Holds the lists, today's ticks and the people, and saves every change on the phone.
///
/// No list content ships with the app: this repository is public and the lists
/// are personal. They arrive by [importText].
class ListStore extends ChangeNotifier {
  ListStore._(this._prefs, this._now);

  static const _kLists = 'lists_v1';
  static const _kTicks = 'ticks_v1';
  static const _kPeople = 'people_v1';
  static const _kOwn = 'own_lists_v1';
  static const _peopleHeading = 'PEOPLE';
  static final _headings = {
    CheckList.wake: 'WAKE UP',
    CheckList.am: 'AM',
    CheckList.pm: 'PM',
  };

  /// A new day starts at 4 AM, so an evening list finished after midnight still
  /// belongs to the evening it started in.
  static const dayStartHour = 4;

  /// From this hour the app opens on the evening list.
  static const eveningHour = 15;

  /// Until this hour an unfinished wake-up list comes before the morning list.
  static const wakeEndHour = 10;

  final SharedPreferences _prefs;
  final DateTime Function() _now;

  final Map<CheckList, List<CheckItem>> _lists = {
    for (final l in CheckList.builtIn) l: <CheckItem>[],
  };
  List<CheckList> _own = [];
  List<Person> _people = [];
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
    final own = _prefs.getString(_kOwn);
    if (own != null) {
      _own = [
        for (final l in jsonDecode(own) as List<dynamic>)
          CheckList.fromJson(l as Map<String, dynamic>),
      ];
    }
    final lists = _prefs.getString(_kLists);
    if (lists != null) {
      final j = jsonDecode(lists) as Map<String, dynamic>;
      for (final l in [...CheckList.builtIn, ..._own]) {
        _lists[l] = [
          for (final i in (j[l.id] as List<dynamic>? ?? const []))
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
      // An id is used again once its item is gone, so drop ticks left behind.
      final ids = {for (final i in _lists.values.expand((l) => l)) i.id};
      _ticks.removeWhere((id, _) => !ids.contains(id));
    }
    final people = _prefs.getString(_kPeople);
    if (people != null) {
      _people = [
        for (final p in jsonDecode(people) as List<dynamic>)
          Person.fromJson(p as Map<String, dynamic>),
      ];
      for (final p in _people) {
        if (p.id >= _nextId) _nextId = p.id + 1;
      }
    }
    _rollIfNewDay();
  }

  /// The day [t] belongs to, in UTC so that counting days between two of them
  /// is not thrown off by daylight saving.
  static DateTime _day(DateTime t) =>
      DateTime.utc(t.year, t.month, t.day - (t.hour < dayStartHour ? 1 : 0));

  static String _date(DateTime day) => day.toIso8601String().substring(0, 10);

  bool _rollIfNewDay() {
    final today = _date(_day(_now()));
    if (_tickDay == today) return false;
    _tickDay = today;
    for (final MapEntry(key: list, value: items) in _lists.entries) {
      if (list.daily) items.forEach(_untick);
    }
    return true;
  }

  void _untick(CheckItem item) => _ticks.remove(item.id);

  /// Clears yesterday's ticks if the day has changed.
  void refreshDay() {
    if (_rollIfNewDay()) notifyListeners();
  }

  CheckList get listForNow {
    final h = _now().hour;
    if (h >= eveningHour || h < dayStartHour) return CheckList.pm;
    final wakeLeft = doneCount(CheckList.wake) < _lists[CheckList.wake]!.length;
    return h < wakeEndHour && wakeLeft ? CheckList.wake : CheckList.am;
  }

  bool get isEmpty =>
      _own.isEmpty && _people.isEmpty && _lists.values.every((l) => l.isEmpty);

  List<CheckList> get ownLists => List.unmodifiable(_own);

  Future<CheckList> addList(String title, {bool daily = false}) async {
    final list = _newList(title, daily: daily);
    notifyListeners();
    await _saveLists();
    return list;
  }

  CheckList _newList(String title, {required bool daily}) {
    // The time keeps a new list from taking the id of a deleted one.
    final id = 'own-${_now().microsecondsSinceEpoch}-${_own.length}';
    final list = CheckList(id: id, title: title.trim(), daily: daily);
    _own.add(list);
    _lists[list] = [];
    return list;
  }

  /// Renames one of Mike's own lists or changes whether it starts fresh daily.
  Future<CheckList> changeList(
    CheckList list, {
    required String title,
    required bool daily,
  }) async {
    final at = _own.indexOf(list);
    if (at < 0 || title.trim().isEmpty) return list;
    final changed = CheckList(id: list.id, title: title.trim(), daily: daily);
    _own[at] = changed;
    // Take the entry out first: a map keeps the old key when the new is equal.
    _lists[changed] = _lists.remove(list)!;
    notifyListeners();
    await _saveLists();
    return changed;
  }

  Future<void> deleteList(CheckList list) async {
    if (!_own.remove(list)) return;
    _lists.remove(list)?.forEach(_untick);
    notifyListeners();
    await _saveLists();
    await _saveTicks();
  }

  Future<void> clearTicks(CheckList list) async {
    _lists[list]?.forEach(_untick);
    notifyListeners();
    await _saveTicks();
  }

  List<CheckItem> items(CheckList list) =>
      List.unmodifiable(_lists[list] ?? const <CheckItem>[]);

  DateTime? tickedAt(CheckItem item) => _ticks[item.id];

  int doneCount(CheckList list) =>
      items(list).where((i) => _ticks.containsKey(i.id)).length;

  Future<void> toggle(CheckItem item) async {
    _rollIfNewDay();
    if (_ticks.remove(item.id) == null) _ticks[item.id] = _now();
    notifyListeners();
    await _saveTicks();
  }

  Future<void> add(CheckList list, String label) async {
    final text = label.trim();
    if (text.isEmpty) return;
    _lists[list]!.add(CheckItem(id: _nextId++, label: text));
    notifyListeners();
    await _saveLists();
  }

  Future<void> rename(CheckList list, CheckItem item, String label) async {
    final text = label.trim();
    final at = _lists[list]!.indexWhere((i) => i.id == item.id);
    if (text.isEmpty || at < 0) return;
    _lists[list]![at] = CheckItem(id: item.id, label: text);
    notifyListeners();
    await _saveLists();
  }

  /// Removes [item] and returns where it was, for undo.
  Future<int> remove(CheckList list, CheckItem item) async {
    final at = _lists[list]!.indexWhere((i) => i.id == item.id);
    if (at < 0) return at;
    _lists[list]!.removeAt(at);
    notifyListeners();
    await _saveLists();
    return at;
  }

  Future<void> insert(CheckList list, int at, CheckItem item) async {
    final items = _lists[list];
    if (items == null) return;
    items.insert(at.clamp(0, items.length), item);
    notifyListeners();
    await _saveLists();
  }

  /// Moves an item. [to] is its index after it has been taken out of [from].
  Future<void> move(CheckList list, int from, int to) async {
    final items = _lists[list]!;
    items.insert(to, items.removeAt(from));
    notifyListeners();
    await _saveLists();
  }

  List<Person> get people => List.unmodifiable(_people);

  /// Days since the last contact, or null if there has been none.
  int? daysSince(Person p) =>
      p.last == null ? null : _day(_now()).difference(_day(p.last!)).inDays;

  bool contactedToday(Person p) => daysSince(p) == 0;

  /// Days until it is time to be in touch. Zero or less is due. Someone
  /// contacted today is counted as they stood before that, so ticking a name
  /// does not make it jump to another part of the page.
  int dueIn(Person p) {
    final from = contactedToday(p) ? p.before : p.last;
    if (from == null) return 0;
    return p.everyDays - _day(_now()).difference(_day(from)).inDays;
  }

  /// People who are due and not yet contacted today.
  int get dueCount =>
      _people.where((p) => dueIn(p) <= 0 && !contactedToday(p)).length;

  Future<void> toggleContact(Person person) => _changePerson(
    person.id,
    (p) => contactedToday(p)
        ? p.withContact(p.before, null)
        : p.withContact(_now(), p.last),
  );

  /// Adds [person], or replaces the one with the same id. Give a new person
  /// the id [newId] returns.
  Future<void> savePerson(Person person) async {
    final at = _people.indexWhere((p) => p.id == person.id);
    at < 0 ? _people.add(person) : _people[at] = person;
    notifyListeners();
    await _savePeople();
  }

  int newId() => _nextId++;

  Future<void> removePerson(Person person) async {
    _people.removeWhere((p) => p.id == person.id);
    notifyListeners();
    await _savePeople();
  }

  Future<void> _changePerson(int id, Person Function(Person) change) async {
    final at = _people.indexWhere((p) => p.id == id);
    if (at < 0) return;
    _people[at] = change(_people[at]);
    notifyListeners();
    await _savePeople();
  }

  /// Reads text in which a line with a list's heading (WAKE UP, AM, PM or
  /// PEOPLE) starts that list and its items follow, one per line. One of Mike's
  /// own starts with "LIST: Its title", or "DAILY LIST: Its title".
  static PastedLists parse(String text) {
    final found = PastedLists();
    final sections = <String, List<String>>{
      for (final l in CheckList.builtIn)
        _headings[l]!.replaceAll(' ', ''): found.lists[l] = [],
      _peopleHeading: found.people,
    };
    final ownHeading = RegExp(
      r'^[#*\s]*(daily )?list:\s*(.+?)[*\s]*$',
      caseSensitive: false,
    );
    List<String>? current;
    for (final raw in const LineSplitter().convert(text)) {
      final line = raw.trim().replaceFirst(RegExp(r'^[-*•]\s+'), '');
      if (line.isEmpty || line.startsWith('```')) continue;
      final titled = ownHeading.firstMatch(line);
      if (titled != null) {
        final list = (daily: titled[1] != null, items: <String>[]);
        found.own[titled[2]!] = list;
        current = list.items;
        continue;
      }
      final heading = line
          .replaceAll(RegExp(r'[#:*\s]'), '')
          .toUpperCase()
          .replaceFirst(RegExp(r'LIST$'), '');
      final section = sections[heading];
      if (section != null) {
        current = section;
      } else {
        current?.add(line);
      }
    }
    found.lists.removeWhere((_, items) => items.isEmpty);
    return found;
  }

  /// Replaces each list that [text] contains and leaves the others alone. An
  /// item whose label is unchanged keeps its tick, and a person whose name is
  /// unchanged keeps their last contact. Returns the number of lines read, or
  /// 0 if nothing was found and nothing changed.
  Future<int> importText(String text) async {
    final pasted = parse(text);
    if (pasted.isEmpty) return 0;
    final incoming = {...pasted.lists};
    for (final MapEntry(key: title, :value) in pasted.own.entries) {
      final at = _own.indexWhere(
        (l) => l.title.toLowerCase() == title.toLowerCase(),
      );
      final list = at < 0 ? _newList(title, daily: value.daily) : _own[at];
      incoming[list] = value.items;
    }
    for (final MapEntry(key: list, value: labels) in incoming.entries) {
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
    }
    if (pasted.people.isNotEmpty) {
      final old = {for (final p in _people) p.name: p};
      _people = [
        for (final line in pasted.people)
          () {
            final p = Person.parse(_nextId++, line);
            final was = old[p.name];
            return p.last == null && was != null
                ? p.withContact(was.last, was.before)
                : p;
          }(),
      ];
    }
    notifyListeners();
    await _saveLists();
    await _savePeople();
    return pasted.count;
  }

  String exportText() => [
    for (final l in CheckList.builtIn)
      if (_lists[l]!.isNotEmpty)
        [_headings[l]!, for (final i in _lists[l]!) i.label].join('\n'),
    if (_people.isNotEmpty)
      [
        _peopleHeading,
        for (final p in _people)
          [
            p.name,
            Person.describeDays(p.everyDays),
            if (p.minutes != null) '${p.minutes} min',
            if (p.last != null) 'last ${_date(_day(p.last!))}',
          ].join(', '),
      ].join('\n'),
    for (final l in _own)
      [
        '${l.daily ? 'DAILY LIST' : 'LIST'}: ${l.title}',
        for (final i in _lists[l]!) i.label,
      ].join('\n'),
  ].join('\n\n');

  Future<void> _savePeople() => _prefs.setString(
    _kPeople,
    jsonEncode([for (final p in _people) p.toJson()]),
  );

  Future<void> _saveLists() async {
    await _prefs.setString(
      _kOwn,
      jsonEncode([for (final l in _own) l.toJson()]),
    );
    await _prefs.setString(
      _kLists,
      jsonEncode({
        for (final e in _lists.entries)
          e.key.id: [for (final i in e.value) i.toJson()],
      }),
    );
  }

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
