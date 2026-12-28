import 'package:material_ui/material_ui.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'list_store.dart';

/// At most one ordinary notification a day for each list. Never an alarm: no alarm
/// sound, no full screen, no repeat until tomorrow.
class Reminders {
  static const _channel = 'daily_lists';

  final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;

  /// Prepares notifications and schedules both. [onOpen] runs when one is
  /// tapped, including the tap that started the app.
  Future<void> start(void Function(CheckList) onOpen) async {
    tzdata.initializeTimeZones();
    final zone = await FlutterTimezone.getLocalTimezone();
    tz.setLocalLocation(tz.getLocation(zone.identifier));

    void open(NotificationResponse? r) {
      for (final l in CheckList.builtIn) {
        if (l.id == r?.payload) onOpen(l);
      }
    }

    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      ),
      onDidReceiveNotificationResponse: open,
    );
    final launch = await _plugin.getNotificationAppLaunchDetails();
    if (launch?.didNotificationLaunchApp ?? false) {
      open(launch!.notificationResponse);
    }

    await _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.requestNotificationsPermission();

    // Also clears calendar alarms left by versions of Pulse before 1.0.
    await _plugin.cancelAll();
    _ready = true;
    for (final l in CheckList.builtIn) {
      await _schedule(l);
    }
  }

  static TimeOfDay _default(CheckList list) => switch (list) {
    CheckList.wake => const TimeOfDay(hour: 6, minute: 0),
    CheckList.am => const TimeOfDay(hour: 6, minute: 30),
    _ => const TimeOfDay(hour: 20, minute: 30),
  };

  /// The morning list starts off: finishing the wake-up list leads to it, and
  /// a second notification half an hour after the first is one to ignore.
  static bool _defaultOn(CheckList list) => list != CheckList.am;

  Future<TimeOfDay> time(CheckList list) async {
    final minutes = (await SharedPreferences.getInstance()).getInt(
      'time_${list.id}',
    );
    if (minutes == null) return _default(list);
    return TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60);
  }

  Future<bool> enabled(CheckList list) async =>
      (await SharedPreferences.getInstance()).getBool('on_${list.id}') ??
      _defaultOn(list);

  Future<void> set(CheckList list, {TimeOfDay? time, bool? enabled}) async {
    final p = await SharedPreferences.getInstance();
    if (time != null) {
      await p.setInt('time_${list.id}', time.hour * 60 + time.minute);
    }
    if (enabled != null) await p.setBool('on_${list.id}', enabled);
    if (_ready) await _schedule(list);
  }

  Future<void> _schedule(CheckList list) async {
    await _plugin.cancel(id: CheckList.builtIn.indexOf(list));
    if (!await enabled(list)) return;
    final t = await time(list);
    final now = tz.TZDateTime.now(tz.local);
    var when = tz.TZDateTime(
      tz.local,
      now.year,
      now.month,
      now.day,
      t.hour,
      t.minute,
    );
    if (!when.isAfter(now)) {
      when = tz.TZDateTime(
        tz.local,
        now.year,
        now.month,
        now.day + 1,
        t.hour,
        t.minute,
      );
    }
    await _plugin.zonedSchedule(
      id: CheckList.builtIn.indexOf(list),
      title: '${list.title} list',
      body: 'Tap to open it',
      scheduledDate: when,
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          _channel,
          'Daily lists',
          channelDescription: 'One notification for each list, once a day.',
          importance: Importance.high,
          priority: Priority.high,
          category: AndroidNotificationCategory.reminder,
        ),
      ),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      matchDateTimeComponents: DateTimeComponents.time,
      payload: list.id,
    );
  }
}
