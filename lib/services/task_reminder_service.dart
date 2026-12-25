import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/models.dart';
import 'notification_service.dart';

enum ReminderOffsetType { oneHour, thirtyMinutes, custom }

/// Canonical module keys used for collision-free IDs, badges, and tap routing.
class ReminderModule {
  static const String todo = 'todo';
  static const String studies = 'studies';
  static const String priorityMatrix = 'priority_matrix';
  static const String organizeMatrix = 'organize_matrix';
  static const String calendar = 'calendar';
  static const String custom = 'custom';

  static String displayName(String module) {
    switch (module) {
      case todo:
        return 'To-Do';
      case studies:
        return 'Studies';
      case priorityMatrix:
        return 'Priority Matrix';
      case organizeMatrix:
        return 'Organize Tasks';
      case calendar:
        return 'Calendar';
      default:
        return 'Reminder';
    }
  }
}

class ScheduledReminderRecord {
  final int notificationId;
  final String module;
  final String entityId;
  final String title;
  final String description;
  final DateTime deadline;
  final DateTime triggerAt;
  final String offsetLabel; // '1 hour before', '30 minutes before', 'Custom reminder'
  final String routeTarget; // 'todo', 'studies', 'priority_matrix', 'organize_matrix', 'calendar'
  final bool verifiedOnAndroid;
  final String scheduleMode; // 'exact', 'inexact_fallback', 'rejected'

  ScheduledReminderRecord({
    required this.notificationId,
    required this.module,
    required this.entityId,
    required this.title,
    this.description = '',
    required this.deadline,
    required this.triggerAt,
    required this.offsetLabel,
    required this.routeTarget,
    this.verifiedOnAndroid = false,
    this.scheduleMode = 'exact',
  });

  // Backward-compatible alias used by older code if referenced
  String get entityType => module;

  ScheduledReminderRecord copyWith({
    bool? verifiedOnAndroid,
    String? scheduleMode,
  }) =>
      ScheduledReminderRecord(
        notificationId: notificationId,
        module: module,
        entityId: entityId,
        title: title,
        description: description,
        deadline: deadline,
        triggerAt: triggerAt,
        offsetLabel: offsetLabel,
        routeTarget: routeTarget,
        verifiedOnAndroid: verifiedOnAndroid ?? this.verifiedOnAndroid,
        scheduleMode: scheduleMode ?? this.scheduleMode,
      );

  Map<String, dynamic> toJson() => {
        'notificationId': notificationId,
        'module': module,
        'entityType': module,
        'entityId': entityId,
        'title': title,
        'description': description,
        'deadline': deadline.toIso8601String(),
        'triggerAt': triggerAt.toIso8601String(),
        'offsetLabel': offsetLabel,
        'routeTarget': routeTarget,
        'verifiedOnAndroid': verifiedOnAndroid,
        'scheduleMode': scheduleMode,
      };

  factory ScheduledReminderRecord.fromJson(Map<String, dynamic> json) {
    final mod =
        (json['module'] ?? json['entityType'] ?? ReminderModule.todo).toString();
    return ScheduledReminderRecord(
      notificationId: (json['notificationId'] as num?)?.toInt() ?? 0,
      module: mod,
      entityId: json['entityId']?.toString() ?? '',
      title: json['title']?.toString() ?? 'Reminder',
      description: json['description']?.toString() ?? '',
      deadline: DateTime.tryParse(json['deadline']?.toString() ?? '')?.toLocal() ??
          DateTime.now(),
      triggerAt: DateTime.tryParse(json['triggerAt']?.toString() ?? '')?.toLocal() ??
          DateTime.now(),
      offsetLabel: json['offsetLabel']?.toString() ?? '1 hour before',
      routeTarget: json['routeTarget']?.toString() ?? mod,
      verifiedOnAndroid: json['verifiedOnAndroid'] == true,
      scheduleMode: json['scheduleMode']?.toString() ?? 'exact',
    );
  }
}

/// Centralized reminder scheduling engine shared by ALL WRINDHA OS modules:
/// To-Do, Studies, Priority Matrix, Organize Tasks, and Calendar.
///
/// Features:
/// - Module-isolated deterministic FNV-1a 32-bit IDs (4 slots per record).
/// - Serialized async mutex preventing race conditions between CRUD & sync.
/// - Local custom-reminder persistence (zero backend/schema changes).
/// - Deduplication when custom reminder matches an auto 1h/30m deadline alert.
/// - Real Android pending-queue verification (never silently claims success).
class TaskReminderService {
  TaskReminderService._internal();
  static final TaskReminderService _instance = TaskReminderService._internal();
  factory TaskReminderService() => _instance;

  static const String _storageKey = 'wrindha_scheduled_reminders_v2';
  static const String _legacyStorageKey = 'wrindha_scheduled_reminders_v1';
  static const String _customRemindersKey = 'wrindha_custom_reminders_v1';
  static const String _firedQueueKey = 'wrindha_fired_reminders_inbox_v1';

  final NotificationService _notificationService = NotificationService();

  // Async mutex serializing all mutating scheduling/cancellation/reconciliation calls
  Future<void> _mutexChain = Future<void>.value();

  Future<T> _runSerialized<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _mutexChain = _mutexChain.then((_) async {
      try {
        final result = await action();
        if (!completer.isCompleted) completer.complete(result);
      } catch (e, st) {
        if (!completer.isCompleted) completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  /// Deterministic FNV-1a 32-bit hash returning a stable non-negative bucket
  /// `< 500,000,000` so `bucket * 4 + slot` is strictly `< INT32_MAX`.
  static int _stableBucket(String input) {
    int hash = 0x811c9dc5;
    for (int i = 0; i < input.length; i++) {
      hash ^= input.codeUnitAt(i);
      hash = (hash * 0x01000193) & 0x7fffffff;
    }
    return hash % 500000000;
  }

  static int reminderIdForModule(
    String module,
    String entityId,
    ReminderOffsetType type,
  ) {
    final bucket = _stableBucket('${module}_$entityId') * 4;
    switch (type) {
      case ReminderOffsetType.oneHour:
        return bucket;
      case ReminderOffsetType.thirtyMinutes:
        return bucket + 1;
      case ReminderOffsetType.custom:
        return bucket + 2;
    }
  }

  /// Legacy helper retained for compatibility with existing callers/tests.
  static int reminderIdFor(String entityKey, ReminderOffsetType type) {
    final bucket = _stableBucket(entityKey) * 4;
    switch (type) {
      case ReminderOffsetType.oneHour:
        return bucket;
      case ReminderOffsetType.thirtyMinutes:
        return bucket + 1;
      case ReminderOffsetType.custom:
        return bucket + 2;
    }
  }

  /// Normalizes a module/entityType string to a canonical `ReminderModule` key.
  static String normalizeModule(String raw) {
    switch (raw.trim().toLowerCase()) {
      case 'task':
      case 'todo':
        return ReminderModule.todo;
      case 'study':
      case 'studies':
      case 'study_item':
        return ReminderModule.studies;
      case 'priority_matrix':
      case 'priority':
        return ReminderModule.priorityMatrix;
      case 'organize_matrix':
      case 'organize':
      case 'eisenhower':
        return ReminderModule.organizeMatrix;
      case 'event':
      case 'calendar':
        return ReminderModule.calendar;
      default:
        return ReminderModule.custom;
    }
  }

  /// Parses a task's local deadline from `dueDate` and `dueTime`.
  /// Returns `null` when the task explicitly has no deadline or is completed.
  static DateTime? resolveTaskDeadline(Task task) {
    if (task.isCompleted) return null;
    final label = task.dueDateLabel.trim().toLowerCase();
    if (label == 'no deadline' || label == 'completed' || label == 'active') {
      return null;
    }

    try {
      final date = task.dueDate.isUtc ? task.dueDate.toLocal() : task.dueDate;
      final timeStr = task.dueTime.trim();

      if (timeStr.isEmpty) {
        return null;
      }

      int hour = date.hour;
      int minute = date.minute;

      final match12 = RegExp(
        r'^(\d{1,2}):(\d{2})(?::\d{2})?\s*(AM|PM)$',
        caseSensitive: false,
      ).firstMatch(timeStr);

      final match24 = RegExp(
        r'^(\d{1,2}):(\d{2})(?::\d{2})?$',
      ).firstMatch(timeStr);

      if (match12 != null) {
        hour = int.parse(match12.group(1)!);
        minute = int.parse(match12.group(2)!);
        final period = match12.group(3)!.toUpperCase();
        if (period == 'PM' && hour < 12) hour += 12;
        if (period == 'AM' && hour == 12) hour = 0;
      } else if (match24 != null) {
        hour = int.parse(match24.group(1)!);
        minute = int.parse(match24.group(2)!);
      }

      if (hour < 0 || hour > 23 || minute < 0 || minute > 59) {
        return null;
      }

      return DateTime(date.year, date.month, date.day, hour, minute);
    } catch (e) {
      debugPrint('[TaskReminderService] Invalid task deadline for ${task.id}: $e');
      return null;
    }
  }

  /// Returns true if two reminder times are within 60 seconds (prevents duplicates).
  static bool isDuplicateTime(DateTime a, DateTime b) {
    return a.difference(b).abs().inSeconds < 60;
  }

  // ---------------------------------------------------------------------------
  // Local Custom Reminder Store (zero backend/schema changes)
  // ---------------------------------------------------------------------------
  String _customKey(String module, String entityId) => '${module}_$entityId';

  Future<Map<String, String>> _loadCustomReminderMap() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_customRemindersKey);
      if (raw == null || raw.isEmpty) return {};
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      return decoded.map((k, v) => MapEntry(k, v.toString()));
    } catch (_) {
      return {};
    }
  }

  Future<void> _saveCustomReminderMap(Map<String, String> map) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_customRemindersKey, jsonEncode(map));
    } catch (e) {
      debugPrint('[TaskReminderService] Failed saving custom reminders: $e');
    }
  }

  Future<DateTime?> getCustomReminder(String module, String entityId) async {
    final norm = normalizeModule(module);
    final map = await _loadCustomReminderMap();
    final raw = map[_customKey(norm, entityId)];
    if (raw == null || raw.isEmpty) return null;
    return DateTime.tryParse(raw)?.toLocal();
  }

  Future<void> setCustomReminder(
    String module,
    String entityId,
    DateTime? reminderAt,
  ) async {
    final norm = normalizeModule(module);
    final map = await _loadCustomReminderMap();
    final key = _customKey(norm, entityId);
    if (reminderAt == null) {
      map.remove(key);
    } else {
      final local = reminderAt.isUtc ? reminderAt.toLocal() : reminderAt;
      map[key] = local.toIso8601String();
    }
    await _saveCustomReminderMap(map);
  }

  // ---------------------------------------------------------------------------
  // Fired Reminders Inbox Queue (moves past-due scheduled alerts to in-app UI)
  // ---------------------------------------------------------------------------
  Future<void> _archiveFiredRecords(List<ScheduledReminderRecord> fired) async {
    if (fired.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_firedQueueKey);
      final List<dynamic> existing =
          raw != null && raw.isNotEmpty ? (jsonDecode(raw) as List<dynamic>) : [];
      final seenKeys = existing
          .whereType<Map>()
          .map((e) => '${e['notificationId']}_${e['triggerAt']}')
          .toSet();
      bool changed = false;
      for (final r in fired) {
        final key = '${r.notificationId}_${r.triggerAt.toIso8601String()}';
        if (seenKeys.add(key)) {
          existing.insert(0, r.toJson());
          changed = true;
        }
      }
      if (changed) {
        final trimmed = existing.length > 100 ? existing.sublist(0, 100) : existing;
        await prefs.setString(_firedQueueKey, jsonEncode(trimmed));
      }
    } catch (e) {
      debugPrint('[TaskReminderService] Failed archiving fired reminders: $e');
    }
  }

  /// Drains any scheduled reminders whose trigger time has passed so
  /// AppProvider displays them inside the in-app Notifications tab.
  Future<List<ScheduledReminderRecord>> consumeFiredReminders() async {
    try {
      // Trigger archival of any newly expired active records first
      await _loadStoredRecords();
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_firedQueueKey);
      if (raw == null || raw.isEmpty) return [];
      final List decoded = jsonDecode(raw);
      await prefs.remove(_firedQueueKey);
      return decoded
          .whereType<Map>()
          .map((e) =>
              ScheduledReminderRecord.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    } catch (e) {
      debugPrint('[TaskReminderService] Failed consuming fired reminders: $e');
      return [];
    }
  }

  // ---------------------------------------------------------------------------
  // Local Scheduled Reminder Metadata Store
  // ---------------------------------------------------------------------------
  Future<List<ScheduledReminderRecord>> _loadStoredRecords() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      // Remove obsolete v1 key silently if present
      if (prefs.containsKey(_legacyStorageKey)) {
        await prefs.remove(_legacyStorageKey);
      }
      final raw = prefs.getString(_storageKey);
      if (raw == null || raw.isEmpty) return [];
      final List decoded = jsonDecode(raw);
      final now = DateTime.now();
      final all = decoded
          .whereType<Map>()
          .map((item) =>
              ScheduledReminderRecord.fromJson(Map<String, dynamic>.from(item)))
          .toList();
      final active = <ScheduledReminderRecord>[];
      final fired = <ScheduledReminderRecord>[];
      for (final r in all) {
        if (r.triggerAt.isAfter(now)) {
          active.add(r);
        } else {
          fired.add(r);
        }
      }
      if (fired.isNotEmpty) {
        await _archiveFiredRecords(fired);
        active.sort((a, b) => a.triggerAt.compareTo(b.triggerAt));
        await prefs.setString(
          _storageKey,
          jsonEncode(active.map((r) => r.toJson()).toList()),
        );
      }
      active.sort((a, b) => a.triggerAt.compareTo(b.triggerAt));
      return active;
    } catch (e) {
      debugPrint('[TaskReminderService] Failed reading stored reminders: $e');
      return [];
    }
  }

  Future<void> _saveStoredRecords(List<ScheduledReminderRecord> records) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final now = DateTime.now();
      final active = records.where((r) => r.triggerAt.isAfter(now)).toList()
        ..sort((a, b) => a.triggerAt.compareTo(b.triggerAt));
      await prefs.setString(
        _storageKey,
        jsonEncode(active.map((r) => r.toJson()).toList()),
      );
    } catch (e) {
      debugPrint('[TaskReminderService] Failed saving stored reminders: $e');
    }
  }

  Future<List<ScheduledReminderRecord>> getScheduledReminders() =>
      getPendingReminders();

  /// Returns active scheduled reminders cross-referenced against Android's real
  /// pending notification queue so the UI never fakes verification.
  Future<List<ScheduledReminderRecord>> getPendingReminders() async {
    final stored = await _loadStoredRecords();
    final pending = await _notificationService.getPendingNotifications();
    final pendingIds = pending.map((p) => p.id).toSet();

    return stored
        .map(
          (r) => r.copyWith(
            verifiedOnAndroid: pendingIds.contains(r.notificationId),
          ),
        )
        .toList();
  }

  // ---------------------------------------------------------------------------
  // Core Unified Scheduling / Cancellation / Rescheduling API
  // ---------------------------------------------------------------------------

  /// Schedules a single reminder and persists its metadata.
  Future<ScheduleResult> scheduleReminder({
    required int notificationId,
    required String module,
    required String entityId,
    required String title,
    required String description,
    required DateTime triggerAt,
    DateTime? deadline,
    required String offsetLabel,
    String? routeTarget,
    Map<String, dynamic>? extraPayload,
  }) {
    return _runSerialized(() async {
      final normModule = normalizeModule(module);
      final target = routeTarget ?? normModule;
      final res = await _scheduleOneUnlocked(
        notificationId: notificationId,
        module: normModule,
        entityId: entityId,
        title: title,
        description: description,
        triggerAt: triggerAt,
        deadline: deadline ?? triggerAt,
        offsetLabel: offsetLabel,
        routeTarget: target,
        extraPayload: extraPayload,
      );
      return res;
    });
  }

  Future<ScheduleResult> rescheduleReminder({
    required int notificationId,
    required String module,
    required String entityId,
    required String title,
    required String description,
    required DateTime triggerAt,
    DateTime? deadline,
    required String offsetLabel,
    String? routeTarget,
    Map<String, dynamic>? extraPayload,
  }) {
    return _runSerialized(() async {
      await _notificationService.cancelIfPending(notificationId);
      final existing = await _loadStoredRecords();
      existing.removeWhere((r) => r.notificationId == notificationId);
      await _saveStoredRecords(existing);

      final normModule = normalizeModule(module);
      return await _scheduleOneUnlocked(
        notificationId: notificationId,
        module: normModule,
        entityId: entityId,
        title: title,
        description: description,
        triggerAt: triggerAt,
        deadline: deadline ?? triggerAt,
        offsetLabel: offsetLabel,
        routeTarget: routeTarget ?? normModule,
        extraPayload: extraPayload,
      );
    });
  }

  Future<void> cancelReminder(int notificationId) {
    return _runSerialized(() async {
      await _notificationService.cancelIfPending(notificationId);
      final existing = await _loadStoredRecords();
      final before = existing.length;
      existing.removeWhere((r) => r.notificationId == notificationId);
      if (existing.length != before) {
        await _saveStoredRecords(existing);
      }
    });
  }

  Future<ScheduleResult> _scheduleOneUnlocked({
    required int notificationId,
    required String module,
    required String entityId,
    required String title,
    required String description,
    required DateTime triggerAt,
    required DateTime deadline,
    required String offsetLabel,
    required String routeTarget,
    Map<String, dynamic>? extraPayload,
  }) async {
    final localTrigger = triggerAt.isUtc ? triggerAt.toLocal() : triggerAt;
    final localDeadline = deadline.isUtc ? deadline.toLocal() : deadline;

    final payload = jsonEncode({
      'type': '${module}_reminder',
      'module': module,
      'entityType': module,
      'entityId': entityId,
      'recordId': entityId,
      'routeTarget': routeTarget,
      'title': title,
      'offset': offsetLabel,
      'deadline': localDeadline.toIso8601String(),
      if (extraPayload != null) ...extraPayload,
    });

    final result = await _notificationService.scheduleNotification(
      id: notificationId,
      title: title,
      body: description,
      scheduledDateTime: localTrigger,
      payload: payload,
    );

    if (result.scheduled) {
      final existing = await _loadStoredRecords();
      existing.removeWhere((r) => r.notificationId == notificationId);
      existing.add(
        ScheduledReminderRecord(
          notificationId: notificationId,
          module: module,
          entityId: entityId,
          title: extraPayload?['displayTitle']?.toString() ?? title,
          description: description,
          deadline: localDeadline,
          triggerAt: localTrigger,
          offsetLabel: offsetLabel,
          routeTarget: routeTarget,
          verifiedOnAndroid: result.verifiedPending,
          scheduleMode: result.mode,
        ),
      );
      await _saveStoredRecords(existing);
    }

    return result;
  }

  Future<void> _cancelEntityUnlocked(
    String module,
    String entityId, {
    bool removeCustomReminder = false,
  }) async {
    final norm = normalizeModule(module);
    final pendingIds = await _notificationService.pendingNotificationIds();
    for (final offset in ReminderOffsetType.values) {
      final id = reminderIdForModule(norm, entityId, offset);
      // Only cancel still-pending future alarms; NEVER wipe an already-fired
      // notification out of the Android notification bar.
      await _notificationService.cancelIfPending(id, knownPendingIds: pendingIds);
    }
    final existing = await _loadStoredRecords();
    final before = existing.length;
    existing.removeWhere((r) => r.module == norm && r.entityId == entityId);
    if (existing.length != before) {
      await _saveStoredRecords(existing);
    }
    if (removeCustomReminder) {
      await setCustomReminder(norm, entityId, null);
    }
  }

  Future<void> cancelEntityReminders(
    String module,
    String entityId, {
    bool removeCustomReminder = true,
  }) {
    return _runSerialized(
      () => _cancelEntityUnlocked(
        module,
        entityId,
        removeCustomReminder: removeCustomReminder,
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // A. Tasks (To-Do, Priority Matrix, Organize Tasks)
  // ---------------------------------------------------------------------------
  Future<void> scheduleTaskReminders(
    Task task, {
    String entityType = ReminderModule.todo,
    DateTime? customReminderAt,
    bool updateCustomReminder = false,
  }) {
    return _runSerialized(
      () => _scheduleTaskUnlocked(
        task,
        module: normalizeModule(entityType),
        customReminderAt: customReminderAt,
        updateCustomReminder: updateCustomReminder,
      ),
    );
  }

  Future<void> _scheduleTaskUnlocked(
    Task task, {
    required String module,
    DateTime? customReminderAt,
    bool updateCustomReminder = false,
  }) async {
    if (updateCustomReminder) {
      await setCustomReminder(module, task.id, customReminderAt);
    }

    await _cancelEntityUnlocked(module, task.id, removeCustomReminder: false);

    if (task.isCompleted) return;

    final now = DateTime.now();
    final taskName =
        task.title.trim().isEmpty ? 'Untitled Task' : task.title.trim();
    final notifTitle = module == ReminderModule.priorityMatrix
        ? 'WRINDHA OS – Priority Task Reminder'
        : 'WRINDHA OS – Task Reminder';

    final deadline = resolveTaskDeadline(task);
    final effectiveCustom = updateCustomReminder
        ? customReminderAt
        : await getCustomReminder(module, task.id);

    // 1. Custom exact reminder (if set and still in future)
    DateTime? scheduledCustomAt;
    if (effectiveCustom != null) {
      final localCustom =
          effectiveCustom.isUtc ? effectiveCustom.toLocal() : effectiveCustom;
      if (localCustom.isAfter(now)) {
        final bodyCustom = deadline != null
            ? 'Reminder: "$taskName" (due soon). Stay on track!'
            : 'Reminder for your task "$taskName". Don\'t forget!';
        final res = await _scheduleOneUnlocked(
          notificationId:
              reminderIdForModule(module, task.id, ReminderOffsetType.custom),
          module: module,
          entityId: task.id,
          title: notifTitle,
          description: bodyCustom,
          triggerAt: localCustom,
          deadline: deadline ?? localCustom,
          offsetLabel: 'Custom reminder',
          routeTarget: module,
          extraPayload: {'displayTitle': taskName},
        );
        if (res.scheduled) scheduledCustomAt = localCustom;
      }
    }

    // 2. Smart deadline reminders (1 hour & 30 minutes before deadline)
    if (deadline == null || !deadline.isAfter(now)) return;

    final oneHourBefore = deadline.subtract(const Duration(hours: 1));
    if (oneHourBefore.isAfter(now) &&
        (scheduledCustomAt == null ||
            !isDuplicateTime(oneHourBefore, scheduledCustomAt))) {
      await _scheduleOneUnlocked(
        notificationId:
            reminderIdForModule(module, task.id, ReminderOffsetType.oneHour),
        module: module,
        entityId: task.id,
        title: notifTitle,
        description:
            'Your task "$taskName" is due in 1 hour. Complete it on time!',
        triggerAt: oneHourBefore,
        deadline: deadline,
        offsetLabel: '1 hour before',
        routeTarget: module,
        extraPayload: {'displayTitle': taskName},
      );
    }

    final thirtyMinBefore = deadline.subtract(const Duration(minutes: 30));
    if (thirtyMinBefore.isAfter(now) &&
        (scheduledCustomAt == null ||
            !isDuplicateTime(thirtyMinBefore, scheduledCustomAt))) {
      await _scheduleOneUnlocked(
        notificationId: reminderIdForModule(
          module,
          task.id,
          ReminderOffsetType.thirtyMinutes,
        ),
        module: module,
        entityId: task.id,
        title: notifTitle,
        description:
            'Your task "$taskName" is due in 30 minutes. Don\'t forget!',
        triggerAt: thirtyMinBefore,
        deadline: deadline,
        offsetLabel: '30 minutes before',
        routeTarget: module,
        extraPayload: {'displayTitle': taskName},
      );
    }
  }

  Future<void> cancelTaskReminders(
    String taskId, {
    String entityType = ReminderModule.todo,
    bool removeCustomReminder = true,
  }) {
    return _runSerialized(() async {
      // Cancel matching module plus legacy fallback to guarantee zero orphan alarms
      await _cancelEntityUnlocked(
        normalizeModule(entityType),
        taskId,
        removeCustomReminder: removeCustomReminder,
      );
      if (entityType == ReminderModule.todo) {
        final pendingIds = await _notificationService.pendingNotificationIds();
        await _notificationService.cancelIfPending(
          reminderIdFor('task_$taskId', ReminderOffsetType.oneHour),
          knownPendingIds: pendingIds,
        );
        await _notificationService.cancelIfPending(
          reminderIdFor('task_$taskId', ReminderOffsetType.thirtyMinutes),
          knownPendingIds: pendingIds,
        );
      }
    });
  }

  // ---------------------------------------------------------------------------
  // B. Studies Module (Assignments, Exams, Study Tasks)
  // ---------------------------------------------------------------------------
  String _studyNotificationTitle(String type) {
    switch (type.trim().toUpperCase()) {
      case 'EXAM':
        return 'WRINDHA OS – Exam Reminder';
      case 'ASSIGNMENT':
        return 'WRINDHA OS – Assignment Reminder';
      default:
        return 'WRINDHA OS – Study Reminder';
    }
  }

  Future<void> scheduleStudyReminders(
    StudyItem item, {
    DateTime? customReminderAt,
    bool updateCustomReminder = false,
  }) {
    return _runSerialized(
      () => _scheduleStudyUnlocked(
        item,
        customReminderAt: customReminderAt,
        updateCustomReminder: updateCustomReminder,
      ),
    );
  }

  Future<void> _scheduleStudyUnlocked(
    StudyItem item, {
    DateTime? customReminderAt,
    bool updateCustomReminder = false,
  }) async {
    const module = ReminderModule.studies;
    if (updateCustomReminder) {
      await setCustomReminder(module, item.id, customReminderAt);
    }

    await _cancelEntityUnlocked(module, item.id, removeCustomReminder: false);

    if (item.isCompleted) return;

    final now = DateTime.now();
    final deadline = item.dueDate.isUtc ? item.dueDate.toLocal() : item.dueDate;
    final titleText =
        item.title.trim().isEmpty ? 'Study Item' : item.title.trim();
    final subjectPrefix =
        item.subjectName.trim().isNotEmpty && item.subjectName != 'Subject'
            ? '${item.subjectName.trim()} • '
            : '';
    final displayTitle = '$subjectPrefix$titleText';
    final notifTitle = _studyNotificationTitle(item.type);
    final itemNoun = item.type.toUpperCase() == 'EXAM'
        ? 'exam'
        : (item.type.toUpperCase() == 'ASSIGNMENT'
            ? 'assignment'
            : 'study task');

    final effectiveCustom = updateCustomReminder
        ? customReminderAt
        : await getCustomReminder(module, item.id);

    DateTime? scheduledCustomAt;
    if (effectiveCustom != null) {
      final localCustom =
          effectiveCustom.isUtc ? effectiveCustom.toLocal() : effectiveCustom;
      if (localCustom.isAfter(now)) {
        final res = await _scheduleOneUnlocked(
          notificationId:
              reminderIdForModule(module, item.id, ReminderOffsetType.custom),
          module: module,
          entityId: item.id,
          title: notifTitle,
          description:
              'Reminder for your $itemNoun "$displayTitle". Stay prepared!',
          triggerAt: localCustom,
          deadline: deadline.isAfter(now) ? deadline : localCustom,
          offsetLabel: 'Custom reminder',
          routeTarget: ReminderModule.studies,
          extraPayload: {
            'displayTitle': displayTitle,
            'studyType': item.type,
            'subjectId': item.subjectId,
          },
        );
        if (res.scheduled) scheduledCustomAt = localCustom;
      }
    }

    if (!deadline.isAfter(now)) return;

    final oneHourBefore = deadline.subtract(const Duration(hours: 1));
    if (oneHourBefore.isAfter(now) &&
        (scheduledCustomAt == null ||
            !isDuplicateTime(oneHourBefore, scheduledCustomAt))) {
      await _scheduleOneUnlocked(
        notificationId:
            reminderIdForModule(module, item.id, ReminderOffsetType.oneHour),
        module: module,
        entityId: item.id,
        title: notifTitle,
        description:
            'Your $itemNoun "$displayTitle" is due in 1 hour. You got this!',
        triggerAt: oneHourBefore,
        deadline: deadline,
        offsetLabel: '1 hour before',
        routeTarget: ReminderModule.studies,
        extraPayload: {
          'displayTitle': displayTitle,
          'studyType': item.type,
          'subjectId': item.subjectId,
        },
      );
    }

    final thirtyMinBefore = deadline.subtract(const Duration(minutes: 30));
    if (thirtyMinBefore.isAfter(now) &&
        (scheduledCustomAt == null ||
            !isDuplicateTime(thirtyMinBefore, scheduledCustomAt))) {
      await _scheduleOneUnlocked(
        notificationId: reminderIdForModule(
          module,
          item.id,
          ReminderOffsetType.thirtyMinutes,
        ),
        module: module,
        entityId: item.id,
        title: notifTitle,
        description:
            'Your $itemNoun "$displayTitle" is due in 30 minutes. Don\'t miss it!',
        triggerAt: thirtyMinBefore,
        deadline: deadline,
        offsetLabel: '30 minutes before',
        routeTarget: ReminderModule.studies,
        extraPayload: {
          'displayTitle': displayTitle,
          'studyType': item.type,
          'subjectId': item.subjectId,
        },
      );
    }
  }

  Future<void> cancelStudyReminders(
    String studyItemId, {
    bool removeCustomReminder = true,
  }) {
    return cancelEntityReminders(
      ReminderModule.studies,
      studyItemId,
      removeCustomReminder: removeCustomReminder,
    );
  }

  // ---------------------------------------------------------------------------
  // C. Calendar Events
  // ---------------------------------------------------------------------------
  Future<void> scheduleEventReminders(
    CalendarEvent event, {
    DateTime? customReminderAt,
    bool updateCustomReminder = false,
  }) {
    return _runSerialized(
      () => _scheduleEventUnlocked(
        event,
        customReminderAt: customReminderAt,
        updateCustomReminder: updateCustomReminder,
      ),
    );
  }

  Future<void> _scheduleEventUnlocked(
    CalendarEvent event, {
    DateTime? customReminderAt,
    bool updateCustomReminder = false,
  }) async {
    const module = ReminderModule.calendar;
    if (updateCustomReminder) {
      await setCustomReminder(module, event.id, customReminderAt);
    }

    await _cancelEntityUnlocked(module, event.id, removeCustomReminder: false);

    if (event.isCompleted) return;

    final now = DateTime.now();
    final deadline =
        event.startTime.isUtc ? event.startTime.toLocal() : event.startTime;
    final title =
        event.title.trim().isEmpty ? 'Scheduled Event' : event.title.trim();
    const notifTitle = 'WRINDHA OS – Calendar Reminder';

    final effectiveCustom = updateCustomReminder
        ? customReminderAt
        : await getCustomReminder(module, event.id);

    DateTime? scheduledCustomAt;
    if (effectiveCustom != null) {
      final localCustom =
          effectiveCustom.isUtc ? effectiveCustom.toLocal() : effectiveCustom;
      if (localCustom.isAfter(now)) {
        final res = await _scheduleOneUnlocked(
          notificationId:
              reminderIdForModule(module, event.id, ReminderOffsetType.custom),
          module: module,
          entityId: event.id,
          title: notifTitle,
          description: 'Upcoming event: "$title". Get ready!',
          triggerAt: localCustom,
          deadline: deadline.isAfter(now) ? deadline : localCustom,
          offsetLabel: 'Custom reminder',
          routeTarget: ReminderModule.calendar,
          extraPayload: {
            'displayTitle': title,
            'eventDate': deadline.toIso8601String(),
          },
        );
        if (res.scheduled) scheduledCustomAt = localCustom;
      }
    }

    if (!deadline.isAfter(now)) return;

    final oneHourBefore = deadline.subtract(const Duration(hours: 1));
    if (oneHourBefore.isAfter(now) &&
        (scheduledCustomAt == null ||
            !isDuplicateTime(oneHourBefore, scheduledCustomAt))) {
      await _scheduleOneUnlocked(
        notificationId:
            reminderIdForModule(module, event.id, ReminderOffsetType.oneHour),
        module: module,
        entityId: event.id,
        title: notifTitle,
        description: '"$title" starts in 1 hour.',
        triggerAt: oneHourBefore,
        deadline: deadline,
        offsetLabel: '1 hour before',
        routeTarget: ReminderModule.calendar,
        extraPayload: {
          'displayTitle': title,
          'eventDate': deadline.toIso8601String(),
        },
      );
    }

    final thirtyMinBefore = deadline.subtract(const Duration(minutes: 30));
    if (thirtyMinBefore.isAfter(now) &&
        (scheduledCustomAt == null ||
            !isDuplicateTime(thirtyMinBefore, scheduledCustomAt))) {
      await _scheduleOneUnlocked(
        notificationId: reminderIdForModule(
          module,
          event.id,
          ReminderOffsetType.thirtyMinutes,
        ),
        module: module,
        entityId: event.id,
        title: notifTitle,
        description: '"$title" starts in 30 minutes. Don\'t forget!',
        triggerAt: thirtyMinBefore,
        deadline: deadline,
        offsetLabel: '30 minutes before',
        routeTarget: ReminderModule.calendar,
        extraPayload: {
          'displayTitle': title,
          'eventDate': deadline.toIso8601String(),
        },
      );
    }
  }

  Future<void> cancelEventReminders(
    String eventId, {
    bool removeCustomReminder = true,
  }) {
    return cancelEntityReminders(
      ReminderModule.calendar,
      eventId,
      removeCustomReminder: removeCustomReminder,
    );
  }

  // ---------------------------------------------------------------------------
  // Global Idempotent Reconciliation & Cleanup
  // ---------------------------------------------------------------------------
  Future<void> reconcileAllReminders({
    required List<Task> todoTasks,
    required List<Task> organizeTasks,
    required List<Task> priorityMatrixTasks,
    required List<StudyItem> studyItems,
    required List<CalendarEvent> calendarEvents,
  }) {
    return _runSerialized(() async {
      try {
        await _notificationService.initializeNotifications();
        await _notificationService.refreshLocalTimezone();

        final activeKeys = <String>{};

        for (final task in todoTasks) {
          activeKeys.add('${ReminderModule.todo}_${task.id}');
          await _scheduleTaskUnlocked(task, module: ReminderModule.todo);
        }
        for (final task in organizeTasks) {
          activeKeys.add('${ReminderModule.organizeMatrix}_${task.id}');
          await _scheduleTaskUnlocked(
            task,
            module: ReminderModule.organizeMatrix,
          );
        }
        for (final task in priorityMatrixTasks) {
          activeKeys.add('${ReminderModule.priorityMatrix}_${task.id}');
          await _scheduleTaskUnlocked(
            task,
            module: ReminderModule.priorityMatrix,
          );
        }
        for (final item in studyItems) {
          activeKeys.add('${ReminderModule.studies}_${item.id}');
          await _scheduleStudyUnlocked(item);
        }
        for (final event in calendarEvents) {
          activeKeys.add('${ReminderModule.calendar}_${event.id}');
          await _scheduleEventUnlocked(event);
        }

        // Cancel stale records for deleted entities no longer present locally
        final existing = await _loadStoredRecords();
        final stale = existing
            .where((r) => !activeKeys.contains('${r.module}_${r.entityId}'))
            .toList();
        if (stale.isNotEmpty) {
          final pendingIds = await _notificationService.pendingNotificationIds();
          for (final r in stale) {
            await _notificationService.cancelIfPending(
              r.notificationId,
              knownPendingIds: pendingIds,
            );
          }
          existing.removeWhere(
            (r) => !activeKeys.contains('${r.module}_${r.entityId}'),
          );
          await _saveStoredRecords(existing);
        }

        _notificationService.recordDiagnostic(
          'Reconciled all modules (todo=${todoTasks.length}, studies=${studyItems.length}, pm=${priorityMatrixTasks.length}, org=${organizeTasks.length}, cal=${calendarEvents.length}, staleRemoved=${stale.length})',
        );
      } catch (e) {
        _notificationService.recordDiagnostic('reconcileAllReminders FAILED: $e');
      }
    });
  }

  Future<void> clearAllReminders() {
    return _runSerialized(() async {
      try {
        final existing = await _loadStoredRecords();
        for (final r in existing) {
          await _notificationService.cancelNotification(r.notificationId);
        }
        await _saveStoredRecords([]);
        await _saveCustomReminderMap({});
      } catch (e) {
        debugPrint('[TaskReminderService] clearAllReminders failed: $e');
      }
    });
  }
}
