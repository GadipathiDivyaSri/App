import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

class ScheduleResult {
  final bool scheduled;
  final bool verifiedPending;
  final String mode; // 'exact', 'inexact_fallback', 'past', 'rejected', 'web'
  final String? error;

  const ScheduleResult({
    required this.scheduled,
    required this.verifiedPending,
    required this.mode,
    this.error,
  });

  bool get isOk => scheduled && verifiedPending;
}

/// Low-level cross-platform notification driver wrapping
/// `flutter_local_notifications`, Android notification channels,
/// timezone management, exact-alarm fallback, permission requests,
/// and diagnostic verification against Android's pending alarm queue.
class NotificationService {
  NotificationService._internal();
  static final NotificationService _instance = NotificationService._internal();
  factory NotificationService() => _instance;

  static const String taskRemindersChannelId = 'wrindha_task_reminders';
  static const String taskRemindersChannelName = 'WRINDHA Task Reminders';
  static const String taskRemindersChannelDescription =
      'Smart deadline reminders (1 hour & 30 minutes before), custom reminders, study alerts, and WRINDHA OS push notifications.';

  static const MethodChannel _platformChannel =
      MethodChannel('com.wrindha.app/notifications');

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  Future<void>? _initFuture;
  bool _isInitialized = false;
  bool get isInitialized => _isInitialized;

  String _activeTimezoneName = 'UTC';
  String get activeTimezoneName => _activeTimezoneName;

  bool _tzDatabaseLoaded = false;
  String? _pendingLaunchPayload;
  void Function(String? payload)? _onTapCallback;

  final List<String> _diagnosticLogs = [];
  List<String> get diagnosticLogs => List.unmodifiable(_diagnosticLogs);

  void recordDiagnostic(String message) {
    final ts = DateTime.now().toIso8601String().substring(11, 19);
    final line = '[$ts] $message';
    debugPrint('[NotificationService] $line');
    _diagnosticLogs.insert(0, line);
    if (_diagnosticLogs.length > 60) {
      _diagnosticLogs.removeRange(60, _diagnosticLogs.length);
    }
  }

  String? consumePendingLaunchPayload() {
    final payload = _pendingLaunchPayload;
    _pendingLaunchPayload = null;
    return payload;
  }

  /// Idempotent initialization safe to call concurrently from multiple paths.
  Future<void> initializeNotifications({
    void Function(String? payload)? onNotificationTap,
  }) {
    if (onNotificationTap != null) {
      _onTapCallback = onNotificationTap;
    }
    if (_isInitialized) return Future.value();
    _initFuture ??= _doInitialize();
    return _initFuture!;
  }

  Future<void> _doInitialize() async {
    if (kIsWeb) {
      _isInitialized = true;
      return;
    }

    try {
      await _configureLocalTimezone();

      const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
      const iosInit = DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      );
      const initSettings = InitializationSettings(
        android: androidInit,
        iOS: iosInit,
      );

      final initialized = await _plugin.initialize(
        initSettings,
        onDidReceiveNotificationResponse: (NotificationResponse response) {
          recordDiagnostic('Notification tapped: ${response.payload}');
          _onTapCallback?.call(response.payload);
        },
      );

      // Capture notification tap that launched the app from a terminated state
      final launchDetails = await _plugin.getNotificationAppLaunchDetails();
      if (launchDetails?.didNotificationLaunchApp == true) {
        _pendingLaunchPayload = launchDetails?.notificationResponse?.payload;
        recordDiagnostic('Launched from notification tap: $_pendingLaunchPayload');
      }

      // Explicitly create the dedicated Android notification channel
      final androidPlugin = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      if (androidPlugin != null) {
        const channel = AndroidNotificationChannel(
          taskRemindersChannelId,
          taskRemindersChannelName,
          description: taskRemindersChannelDescription,
          importance: Importance.max,
          playSound: true,
          enableVibration: true,
          enableLights: true,
          showBadge: true,
        );
        await androidPlugin.createNotificationChannel(channel);
      }

      _isInitialized = initialized ?? true;
      recordDiagnostic(
        'Initialized (ok=$_isInitialized, tz=$_activeTimezoneName)',
      );
    } catch (e, stack) {
      _initFuture = null; // allow retry on failure
      recordDiagnostic('Initialization FAILED: $e');
      debugPrint('$stack');
    }
  }

  Future<void> _configureLocalTimezone() async {
    if (!_tzDatabaseLoaded) {
      try {
        tz_data.initializeTimeZones();
        _tzDatabaseLoaded = true;
      } catch (e) {
        recordDiagnostic('tz_data.initializeTimeZones FAILED: $e');
        return;
      }
    }
    await refreshLocalTimezone();
  }

  /// Re-reads the device IANA timezone so timezone changes are respected.
  Future<void> refreshLocalTimezone() async {
    if (kIsWeb) return;
    if (!_tzDatabaseLoaded) {
      try {
        tz_data.initializeTimeZones();
        _tzDatabaseLoaded = true;
      } catch (_) {
        return;
      }
    }

    try {
      final tzName =
          await _platformChannel.invokeMethod<String>('getLocalTimezone');
      if (tzName != null && tzName.trim().isNotEmpty) {
        final clean = tzName.trim();
        try {
          tz.setLocalLocation(tz.getLocation(clean));
          _activeTimezoneName = clean;
          return;
        } catch (e) {
          recordDiagnostic('Unknown tz "$clean", falling back by offset ($e)');
        }
      }

      // Fallback: match by current UTC offset
      final nowOffset = DateTime.now().timeZoneOffset;
      for (final entry in tz.timeZoneDatabase.locations.entries) {
        final locNow = tz.TZDateTime.now(entry.value);
        if (locNow.timeZoneOffset == nowOffset) {
          tz.setLocalLocation(entry.value);
          _activeTimezoneName = entry.key;
          recordDiagnostic('Fallback tz set to ${entry.key} (offset=$nowOffset)');
          return;
        }
      }
      tz.setLocalLocation(tz.UTC);
      _activeTimezoneName = 'UTC';
      recordDiagnostic('WARNING: Timezone defaulted to UTC');
    } catch (e) {
      recordDiagnostic('refreshLocalTimezone error: $e');
    }
  }

  Future<bool> requestNotificationPermission() async {
    if (kIsWeb) return false;
    try {
      await initializeNotifications();
      final androidPlugin = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      if (androidPlugin != null) {
        final granted = await androidPlugin.requestNotificationsPermission();
        final resolved = granted ?? false;
        recordDiagnostic('POST_NOTIFICATIONS permission: $resolved');
        return resolved;
      }

      final iosPlugin = _plugin.resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin>();
      if (iosPlugin != null) {
        final granted = await iosPlugin.requestPermissions(
          alert: true,
          badge: true,
          sound: true,
        );
        return granted ?? false;
      }
      return true;
    } catch (e) {
      recordDiagnostic('requestNotificationPermission FAILED: $e');
      return false;
    }
  }

  Future<bool> areNotificationsEnabled() async {
    if (kIsWeb) return false;
    try {
      await initializeNotifications();
      final androidPlugin = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      if (androidPlugin != null) {
        return await androidPlugin.areNotificationsEnabled() ?? true;
      }
      return true;
    } catch (e) {
      recordDiagnostic('areNotificationsEnabled error: $e');
      return false;
    }
  }

  Future<bool> canScheduleExactAlarms() async {
    if (kIsWeb) return false;
    try {
      await initializeNotifications();
      final androidPlugin = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      if (androidPlugin != null) {
        return await androidPlugin.canScheduleExactNotifications() ?? false;
      }
      return true;
    } catch (e) {
      recordDiagnostic('canScheduleExactAlarms error: $e');
      return false;
    }
  }

  Future<bool> requestExactAlarmPermissionIfNeeded() async {
    if (kIsWeb) return false;
    try {
      await initializeNotifications();
      final androidPlugin = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      if (androidPlugin == null) return true;
      final alreadyAllowed =
          await androidPlugin.canScheduleExactNotifications() ?? false;
      if (alreadyAllowed) return true;
      final granted = await androidPlugin.requestExactAlarmsPermission();
      recordDiagnostic('SCHEDULE_EXACT_ALARM request result: $granted');
      return granted ?? false;
    } catch (e) {
      recordDiagnostic('requestExactAlarmPermission error: $e');
      return false;
    }
  }

  Future<bool> openSystemNotificationSettings() async {
    if (kIsWeb) return false;
    try {
      final result =
          await _platformChannel.invokeMethod<bool>('openNotificationSettings');
      return result ?? false;
    } catch (e) {
      recordDiagnostic('openNotificationSettings error: $e');
      return false;
    }
  }

  NotificationDetails _buildNotificationDetails({String? bigText}) {
    final androidDetails = AndroidNotificationDetails(
      taskRemindersChannelId,
      taskRemindersChannelName,
      channelDescription: taskRemindersChannelDescription,
      importance: Importance.max,
      priority: Priority.high,
      playSound: true,
      enableVibration: true,
      enableLights: true,
      visibility: NotificationVisibility.public,
      icon: '@mipmap/ic_launcher',
      category: AndroidNotificationCategory.reminder,
      styleInformation: bigText != null && bigText.isNotEmpty
          ? BigTextStyleInformation(bigText)
          : null,
    );
    const iosDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
    );
    return NotificationDetails(android: androidDetails, iOS: iosDetails);
  }

  Future<void> showInstantNotification({
    required int id,
    required String title,
    required String body,
    String? payload,
  }) async {
    if (kIsWeb) return;
    try {
      await initializeNotifications();
      await _plugin.show(
        id,
        title,
        body,
        _buildNotificationDetails(bigText: body),
        payload: payload,
      );
      recordDiagnostic('Shown instant notification #$id: "$title"');
    } catch (e) {
      recordDiagnostic('showInstantNotification(#$id) FAILED: $e');
    }
  }

  /// Schedules a timezone-aware local notification and verifies that Android
  /// actually added the ID to its pending alarm queue.
  Future<ScheduleResult> scheduleNotification({
    required int id,
    required String title,
    required String body,
    required DateTime scheduledDateTime,
    String? payload,
  }) async {
    if (kIsWeb) {
      return const ScheduleResult(
        scheduled: false,
        verifiedPending: false,
        mode: 'web',
      );
    }

    try {
      await initializeNotifications();
      await refreshLocalTimezone();

      final localDt = scheduledDateTime.isUtc
          ? scheduledDateTime.toLocal()
          : scheduledDateTime;
      final now = DateTime.now();
      if (!localDt.isAfter(now)) {
        return const ScheduleResult(
          scheduled: false,
          verifiedPending: false,
          mode: 'past',
        );
      }

      // Build TZDateTime explicitly from wall-clock local fields to prevent UTC drift
      final tzScheduled = tz.TZDateTime(
        tz.local,
        localDt.year,
        localDt.month,
        localDt.day,
        localDt.hour,
        localDt.minute,
        localDt.second,
      );

      final details = _buildNotificationDetails(bigText: body);
      final exactAllowed = await canScheduleExactAlarms();
      final preferredMode = exactAllowed
          ? AndroidScheduleMode.exactAllowWhileIdle
          : AndroidScheduleMode.inexactAllowWhileIdle;
      String actualMode =
          exactAllowed ? 'exact' : 'inexact_fallback';

      try {
        await _plugin.zonedSchedule(
          id,
          title,
          body,
          tzScheduled,
          details,
          androidScheduleMode: preferredMode,
          uiLocalNotificationDateInterpretation:
              UILocalNotificationDateInterpretation.absoluteTime,
          payload: payload,
        );
      } catch (e) {
        if (preferredMode == AndroidScheduleMode.exactAllowWhileIdle) {
          recordDiagnostic('Exact alarm rejected for #$id ($e), retrying inexact');
          actualMode = 'inexact_fallback';
          await _plugin.zonedSchedule(
            id,
            title,
            body,
            tzScheduled,
            details,
            androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
            uiLocalNotificationDateInterpretation:
                UILocalNotificationDateInterpretation.absoluteTime,
            payload: payload,
          );
        } else {
          rethrow;
        }
      }

      // Verify Android actually holds this pending notification ID
      final pending = await _plugin.pendingNotificationRequests();
      final verified = pending.any((p) => p.id == id);

      if (!verified) {
        recordDiagnostic(
          'WARNING: #$id NOT found in Android pending list after schedule (mode=$actualMode, at=$tzScheduled)',
        );
      } else {
        recordDiagnostic(
          'VERIFIED #$id scheduled at $tzScheduled (mode=$actualMode, totalPending=${pending.length})',
        );
      }

      return ScheduleResult(
        scheduled: true,
        verifiedPending: verified,
        mode: actualMode,
      );
    } catch (e) {
      recordDiagnostic('scheduleNotification(#$id) REJECTED: $e');
      return ScheduleResult(
        scheduled: false,
        verifiedPending: false,
        mode: 'rejected',
        error: e.toString(),
      );
    }
  }

  Future<void> cancelNotification(int id) async {
    if (kIsWeb) return;
    try {
      await initializeNotifications();
      await _plugin.cancel(id);
    } catch (e) {
      recordDiagnostic('cancelNotification($id) FAILED: $e');
    }
  }

  /// Cancels ONLY if `id` is still a pending future alarm in Android's queue.
  /// Leaves already-fired notifications untouched so they stay visible in the
  /// Android notification bar until the user taps or dismisses them.
  Future<void> cancelIfPending(int id, {Set<int>? knownPendingIds}) async {
    if (kIsWeb) return;
    try {
      await initializeNotifications();
      final pendingIds = knownPendingIds ?? await pendingNotificationIds();
      if (pendingIds.contains(id)) {
        await _plugin.cancel(id);
      }
    } catch (e) {
      recordDiagnostic('cancelIfPending($id) FAILED: $e');
    }
  }

  Future<Set<int>> pendingNotificationIds() async {
    final list = await getPendingNotifications();
    return list.map((p) => p.id).toSet();
  }

  Future<void> cancelAllNotifications() async {
    if (kIsWeb) return;
    try {
      await initializeNotifications();
      await _plugin.cancelAll();
      recordDiagnostic('Cancelled ALL pending notifications');
    } catch (e) {
      recordDiagnostic('cancelAllNotifications FAILED: $e');
    }
  }

  Future<List<PendingNotificationRequest>> getPendingNotifications() async {
    if (kIsWeb) return [];
    try {
      await initializeNotifications();
      return await _plugin.pendingNotificationRequests();
    } catch (e) {
      recordDiagnostic('getPendingNotifications FAILED: $e');
      return [];
    }
  }
}
