/// Someone to keep in touch with: how often, and for how long.
class Person {
  const Person({
    required this.id,
    required this.name,
    this.everyDays = 1,
    this.minutes,
    this.last,
    this.before,
  });

  final int id;
  final String name;

  /// Days between contacts. 1 is a daily hello.
  final int everyDays;

  /// Time to set aside, or null for a quick hello.
  final int? minutes;

  /// When Mike last got in touch, and the time before that so a mistaken tick
  /// can be undone.
  final DateTime? last;
  final DateTime? before;

  Person withContact(DateTime? last, DateTime? before) => Person(
    id: id,
    name: name,
    everyDays: everyDays,
    minutes: minutes,
    last: last,
    before: before,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'every': everyDays,
    if (minutes != null) 'minutes': minutes,
    if (last != null) 'last': last!.toIso8601String(),
    if (before != null) 'before': before!.toIso8601String(),
  };

  factory Person.fromJson(Map<String, dynamic> j) => Person(
    id: j['id'] as int,
    name: j['name'] as String,
    everyDays: j['every'] as int,
    minutes: j['minutes'] as int?,
    last: _date(j['last']),
    before: _date(j['before']),
  );

  static DateTime? _date(Object? v) =>
      v == null ? null : DateTime.parse(v as String);

  static const _words = {
    'daily': 1,
    'every day': 1,
    'every other day': 2,
    'twice a week': 3,
    'weekly': 7,
    'every week': 7,
    'every other week': 14,
    'monthly': 30,
    'every month': 30,
    'quarterly': 90,
    'yearly': 365,
    'every year': 365,
  };
  static const _units = {'day': 1, 'week': 7, 'month': 30};

  /// Reads a line such as "Pat, every 2 weeks, 30 min". A bare name is a daily
  /// hello. A part that is not a frequency, a length or a "last" date stays in
  /// the name, so nothing typed is lost.
  static Person parse(int id, String line) {
    final parts = line.split(',').map((p) => p.trim()).toList();
    final name = <String>[parts.first];
    var every = 1;
    int? minutes;
    DateTime? last;
    for (final part in parts.skip(1)) {
      if (part.isEmpty) continue;
      final text = part.toLowerCase();
      final n = RegExp(r'^every (\d{1,3}) (day|week|month)s?$')
          .firstMatch(text);
      final m = RegExp(r'^(\d{1,3}) ?(m|min|mins|minutes?|h|hours?)$')
          .firstMatch(text);
      final d = RegExp(r'^last (\d{4}-\d{2}-\d{2})$').firstMatch(text);
      if (_words[text] case final days?) {
        every = days;
      } else if (n != null && int.parse(n[1]!) > 0) {
        every = int.parse(n[1]!) * _units[n[2]]!;
      } else if (m != null && int.parse(m[1]!) > 0) {
        minutes = int.parse(m[1]!) * (m[2]!.startsWith('h') ? 60 : 1);
      } else if (d != null) {
        // Noon, so the 4 AM day change cannot move it to the day before.
        last = DateTime.parse('${d[1]} 12:00');
      } else {
        name.add(part);
      }
    }
    return Person(
      id: id,
      name: name.join(', '),
      everyDays: every,
      minutes: minutes,
      last: last,
    );
  }

  static String describeDays(int days) => switch (days) {
    1 => 'every day',
    7 => 'every week',
    30 => 'every month',
    _ when days % 30 == 0 => 'every ${days ~/ 30} months',
    _ when days % 7 == 0 => 'every ${days ~/ 7} weeks',
    _ => 'every $days days',
  };
}
