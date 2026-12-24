import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

/// The daily practice reminder. Screens talk to this rather than to the
/// notification plugin, so tests can swap in a fake.
abstract class ReminderService {
  /// Asks the system for permission to show notifications (a dialog on
  /// Android 13+ and on iOS). True when notifications are allowed.
  Future<bool> requestPermission();

  /// Shows the reminder every day at [hour]:[minute], device time,
  /// replacing any earlier schedule.
  Future<void> scheduleDaily({required int hour, required int minute});

  /// Stops the daily reminder.
  Future<void> cancel();

  /// Shows a sample of the reminder right away.
  Future<void> showTest();
}

/// The next time the clock reads [hour]:[minute] after [now], in [now]'s
/// time zone: later today, or tomorrow if that moment has passed.
tz.TZDateTime nextReminderInstance(tz.TZDateTime now, {required int hour, required int minute}) {
  final today = tz.TZDateTime(now.location, now.year, now.month, now.day, hour, minute);
  if (today.isAfter(now)) return today;
  return tz.TZDateTime(now.location, now.year, now.month, now.day + 1, hour, minute);
}

/// [ReminderService] on flutter_local_notifications. Nothing is set up until
/// the first call, so the app starts without touching the plugin.
class LocalNotificationReminderService implements ReminderService {
  LocalNotificationReminderService();

  static const String channelId = 'practice_reminders';
  static const String channelName = 'Practice reminders';
  static const int _reminderId = 1001;
  static const int _testId = 1002;

  static const NotificationDetails _details = NotificationDetails(
    android: AndroidNotificationDetails(
      channelId,
      channelName,
      channelDescription: 'A daily reminder to practise',
      icon: 'ic_notification',
    ),
    iOS: DarwinNotificationDetails(),
    macOS: DarwinNotificationDetails(),
  );

  final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  Future<void>? _ready;

  /// The device's time zone, or null when it could not be worked out.
  tz.Location? _zone;

  Future<void> _ensureReady() {
    return _ready ??= _init().onError<Object>((error, stack) {
      // Let the next call try again rather than fail forever.
      _ready = null;
      Error.throwWithStackTrace(error, stack);
    });
  }

  Future<void> _init() async {
    tzdata.initializeTimeZones();
    try {
      final zone = await FlutterTimezone.getLocalTimezone();
      _zone = tz.getLocation(zone.identifier);
    } catch (e) {
      // An identifier the database doesn't know, or no answer at all.
      // scheduleDaily falls back to the device clock.
      debugPrint('Melodia: could not read the time zone: $e');
    }
    // Permission is asked for when the user turns reminders on, not here.
    const darwin = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('ic_notification'),
        iOS: darwin,
        macOS: darwin,
      ),
    );
  }

  @override
  Future<bool> requestPermission() async {
    await _ensureReady();
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        final android = _plugin
            .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
        return await android?.requestNotificationsPermission() ?? false;
      case TargetPlatform.iOS:
        final ios = _plugin
            .resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>();
        return await ios?.requestPermissions(alert: true, badge: true, sound: true) ?? false;
      case TargetPlatform.macOS:
        final macos = _plugin
            .resolvePlatformSpecificImplementation<MacOSFlutterLocalNotificationsPlugin>();
        return await macos?.requestPermissions(alert: true, badge: true, sound: true) ?? false;
      case TargetPlatform.fuchsia || TargetPlatform.linux || TargetPlatform.windows:
        return false;
    }
  }

  @override
  Future<void> scheduleDaily({required int hour, required int minute}) async {
    await _ensureReady();
    await _plugin.zonedSchedule(
      id: _reminderId,
      title: 'Time to practise',
      body: 'A few minutes at the keys keeps your streak going.',
      scheduledDate: _next(hour, minute),
      notificationDetails: _details,
      // Inexact, so no exact-alarm permission is needed: the reminder may
      // arrive a few minutes late.
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      matchDateTimeComponents: DateTimeComponents.time,
    );
  }

  tz.TZDateTime _next(int hour, int minute) {
    final zone = _zone;
    if (zone != null) {
      return nextReminderInstance(tz.TZDateTime.now(zone), hour: hour, minute: minute);
    }
    // Zone unknown: pin the right moment by the device clock. It is off by
    // an hour after the clocks change, until the reminder is next saved.
    final now = DateTime.now();
    var next = DateTime(now.year, now.month, now.day, hour, minute);
    if (!next.isAfter(now)) next = DateTime(now.year, now.month, now.day + 1, hour, minute);
    return tz.TZDateTime.from(next, tz.UTC);
  }

  @override
  Future<void> cancel() async {
    await _ensureReady();
    await _plugin.cancel(id: _reminderId);
  }

  @override
  Future<void> showTest() async {
    await _ensureReady();
    await _plugin.show(
      id: _testId,
      title: 'Melodia',
      body: 'This is what your practice reminder looks like.',
      notificationDetails: _details,
    );
  }
}

final reminderServiceProvider = Provider<ReminderService>(
  (ref) => LocalNotificationReminderService(),
);
