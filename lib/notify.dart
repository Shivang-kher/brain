import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'content.dart';
import 'data.dart';

/// Daily "morning brief" notification.
///
/// Notifications are pre-scheduled for the next [_days] days with that
/// day's content, and re-scheduled every time the app opens or refreshes,
/// so they keep coming even if the app isn't opened for a while.
class Notify {
  Notify._();
  static final i = Notify._();

  static const _days = 21;
  final _plugin = FlutterLocalNotificationsPlugin();
  late SharedPreferences _p;
  bool _ready = false;

  /// True when Android lets us fire at the exact minute ("Alarms & reminders").
  bool exact = false;

  AndroidFlutterLocalNotificationsPlugin? get _android =>
      _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();

  Future<void> requestExact() async {
    await _android?.requestExactAlarmsPermission();
    await reschedule();
  }

  bool get enabled => _p.getBool('notifOn') ?? true;
  TimeOfDay get time =>
      TimeOfDay(hour: _p.getInt('notifH') ?? 8, minute: _p.getInt('notifM') ?? 0);

  Future<void> init() async {
    _p = await SharedPreferences.getInstance();
    try {
      tzdata.initializeTimeZones();
      final local = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(local.identifier));
    } catch (_) {
      tz.setLocalLocation(tz.getLocation('Asia/Kolkata'));
    }
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('ic_stat_brain'),
      ),
    );
    _ready = true;
  }

  /// Asks for notification permission once (Android 13+).
  Future<void> askOnce() async {
    if (_p.getBool('notifAsked') == true || !enabled) return;
    await _p.setBool('notifAsked', true);
    await _plugin
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
        ?.requestNotificationsPermission();
  }

  Future<void> setEnabled(bool on) async {
    await _p.setBool('notifOn', on);
    if (on) {
      await _plugin
          .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
          ?.requestNotificationsPermission();
    }
    await reschedule();
  }

  Future<void> setTime(TimeOfDay t) async {
    await _p.setInt('notifH', t.hour);
    await _p.setInt('notifM', t.minute);
    await reschedule();
  }

  static const _details = NotificationDetails(
    android: AndroidNotificationDetails(
      'daily_brief',
      'Daily brief',
      channelDescription: 'Your morning word, fact and headlines',
      importance: Importance.defaultImportance,
      priority: Priority.defaultPriority,
      styleInformation: BigTextStyleInformation(''),
      color: Color(0xFF141414),
    ),
  );

  Future<void> reschedule() async {
    if (!_ready) return;
    try {
      await _plugin.cancelAllPendingNotifications();
      if (!enabled) return;
      exact = await _android?.canScheduleExactNotifications() ?? false;
      final now = tz.TZDateTime.now(tz.local);
      final t = time;
      final store = Store.i;
      final todayIdx = dayIndex();
      for (var d = 0; d < _days; d++) {
        var at = tz.TZDateTime(tz.local, now.year, now.month, now.day + d, t.hour, t.minute);
        if (!at.isAfter(now)) continue;
        final fact = psychFacts[(todayIdx + d) % psychFacts.length];
        final lines = <String>[];
        // Today's content is known (word + top headline); future days get the
        // bundled fact, and the app fills in the rest when opened.
        if (d == 0) {
          final w = store.wordOfDay;
          lines.add('Word: ${w.word} — ${_short(w.meaning, 90)}');
          final top = store.items['top'];
          if (top != null && top.isNotEmpty) lines.add('Top: ${_short(top.first.title, 100)}');
        }
        lines.add('${fact.title}: ${_short(fact.body, 120)}');
        if (d > 0) lines.add('Open for today\'s word and headlines.');
        final body = lines.join('\n');
        await _plugin.zonedSchedule(
          id: 1000 + d,
          scheduledDate: at,
          title: '${_greet(t.hour)} · your Brain brief',
          body: body,
          notificationDetails: NotificationDetails(
            android: AndroidNotificationDetails(
              _details.android!.channelId,
              _details.android!.channelName,
              channelDescription: _details.android!.channelDescription,
              styleInformation: BigTextStyleInformation(body),
              color: const Color(0xFF141414),
            ),
          ),
          androidScheduleMode: exact
              ? AndroidScheduleMode.exactAllowWhileIdle
              : AndroidScheduleMode.inexactAllowWhileIdle,
        );
      }
    } catch (e) {
      debugPrint('notify reschedule failed: $e');
    }
  }

  String _short(String s, int n) {
    if (s.length <= n) return s;
    final cut = s.substring(0, n);
    final sp = cut.lastIndexOf(' ');
    return '${sp > n * .6 ? cut.substring(0, sp) : cut}…';
  }

  String _greet(int h) => h < 12 ? 'Good morning' : h < 17 ? 'Good afternoon' : 'Good evening';
}
