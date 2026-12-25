import 'dart:math';

String generateUuidV4() {
  final rnd = Random.secure();
  final bytes = List<int>.generate(16, (_) => rnd.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join('');
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20, 32)}';
}

bool parseBool(dynamic value) {
  if (value == null) return false;
  if (value is bool) return value;
  if (value is num) return value != 0;
  final s = value.toString().trim().toLowerCase();
  return s == 'true' || s == '1' || s == 't' || s == 'yes' || s == 'completed';
}

class Habit {
  final String id;
  String title;
  String category;
  String frequency; // 'DAILY', 'WEEKDAYS', 'WEEKENDS', 'CUSTOM', 'WEEKLY'
  List<int> selectedDays; // 1 = Mon, 2 = Tue, ..., 7 = Sun
  String startDate; // 'yyyy-MM-dd'
  String status; // 'active', 'paused', 'archived'
  String description;
  int colorHex;
  String iconName;
  bool isCompleted;
  int streakDay;
  int longestStreak;
  int totalCompletions;
  List<String> completionHistory; // List of 'yyyy-MM-dd' dates

  Habit({
    required this.id,
    required this.title,
    this.category = 'General',
    this.frequency = 'DAILY',
    List<int>? selectedDays,
    String? startDate,
    this.status = 'active',
    this.description = '',
    this.colorHex = 0xFF10B981,
    this.iconName = 'repeat',
    this.isCompleted = false,
    this.streakDay = 0,
    this.longestStreak = 0,
    this.totalCompletions = 0,
    List<String>? completionHistory,
  })  : selectedDays = selectedDays ?? [],
        startDate = startDate ?? DateTime.now().toIso8601String().split('T')[0],
        completionHistory = completionHistory ?? [];

  bool isScheduledForDate(DateTime date) {
    if (status == 'archived' || status == 'paused') return false;
    final dateStr = '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
    
    // If it was already completed on this date, it's definitively scheduled
    if (isCompletedOnDate(dateStr)) return true;

    final weekday = date.weekday; // 1 = Mon, 7 = Sun
    final freq = frequency.toUpperCase();
    if (freq == 'WEEKDAYS' && (weekday < 1 || weekday > 5)) return false;
    if (freq == 'WEEKENDS' && (weekday != 6 && weekday != 7)) return false;
    if (freq == 'CUSTOM' && !selectedDays.contains(weekday)) return false;
    if (freq == 'WEEKLY' && weekday != 1) return false;

    // Only block if startDate is in the future
    final todayStr = '${DateTime.now().year}-${DateTime.now().month.toString().padLeft(2, '0')}-${DateTime.now().day.toString().padLeft(2, '0')}';
    if (startDate.compareTo(todayStr) > 0 && dateStr.compareTo(startDate) < 0) {
      return false;
    }
    return true;
  }

  bool isCompletedOnDate(String dateStr) {
    final clean = dateStr.trim().split('T')[0].split(' ')[0];
    return completionHistory.any((h) => h.trim().split('T')[0].split(' ')[0] == clean);
  }

  void recalculateStreaks([DateTime? asOfDate]) {
    final today = asOfDate ?? DateTime.now();
    final todayStr = '${today.year}-${today.month.toString().padLeft(2, '0')}-${today.day.toString().padLeft(2, '0')}';
    final compSet = completionHistory.toSet();

    DateTime start = DateTime.tryParse(startDate) ?? today;
    if (completionHistory.isNotEmpty) {
      final sorted = List<String>.from(completionHistory)..sort();
      final earliest = DateTime.tryParse(sorted.first);
      if (earliest != null && earliest.isBefore(start)) {
        start = earliest;
      }
    }

    if (start.isAfter(today)) {
      streakDay = 0;
      longestStreak = 0;
      totalCompletions = compSet.length;
      isCompleted = compSet.contains(todayStr);
      return;
    }

    final scheduledDates = <String>[];
    DateTime cur = DateTime(start.year, start.month, start.day);
    final todayClean = DateTime(today.year, today.month, today.day);

    while (!cur.isAfter(todayClean)) {
      if (isScheduledForDate(cur)) {
        final dStr = '${cur.year}-${cur.month.toString().padLeft(2, '0')}-${cur.day.toString().padLeft(2, '0')}';
        scheduledDates.add(dStr);
      }
      cur = cur.add(const Duration(days: 1));
    }

    int maxStreak = 0;
    int running = 0;
    for (final dStr in scheduledDates) {
      if (compSet.contains(dStr)) {
        running++;
        if (running > maxStreak) maxStreak = running;
      } else {
        running = 0;
      }
    }

    int current = 0;
    if (scheduledDates.isNotEmpty) {
      int idx = scheduledDates.length - 1;
      final lastDate = scheduledDates[idx];

      if (lastDate == todayStr && compSet.contains(todayStr)) {
        while (idx >= 0 && compSet.contains(scheduledDates[idx])) {
          current++;
          idx--;
        }
      } else if (lastDate == todayStr && !compSet.contains(todayStr)) {
        idx--;
        while (idx >= 0 && compSet.contains(scheduledDates[idx])) {
          current++;
          idx--;
        }
      } else {
        while (idx >= 0 && compSet.contains(scheduledDates[idx])) {
          current++;
          idx--;
        }
      }
    }

    streakDay = current;
    longestStreak = maxStreak > current ? maxStreak : current;
    totalCompletions = compSet.length;
    isCompleted = compSet.contains(todayStr);
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'category': category,
        'frequency': frequency,
        'selectedDays': selectedDays,
        'startDate': startDate,
        'status': status,
        'description': description,
        'colorHex': colorHex,
        'iconName': iconName,
        'isCompleted': isCompleted,
        'streakDay': streakDay,
        'longestStreak': longestStreak,
        'totalCompletions': totalCompletions,
        'completionHistory': completionHistory,
      };

  factory Habit.fromJson(Map<String, dynamic> json) {
    final historyRaw = json['completionHistory'] ?? json['completion_history'] ?? json['history'];
    final history = (historyRaw as List<dynamic>?)
            ?.map((e) => e.toString().trim().split('T')[0].split(' ')[0])
            .where((s) => s.isNotEmpty)
            .toList() ??
        [];
    final daysRaw = json['selectedDays'] ?? json['selected_days'] ?? json['days'];
    final days = (daysRaw as List<dynamic>?)
            ?.map((e) => int.tryParse(e.toString()) ?? 1)
            .toList() ??
        [];

    final todayStr = '${DateTime.now().year}-${DateTime.now().month.toString().padLeft(2, '0')}-${DateTime.now().day.toString().padLeft(2, '0')}';
    final isDone = history.any((h) => h == todayStr) || (json['isCompleted'] == true) || (json['is_completed'] == true);

    return Habit(
      id: json['id']?.toString() ?? 'h_1',
      title: json['title'] ?? '',
      category: json['category'] ?? 'General',
      frequency: json['frequency'] ?? 'DAILY',
      selectedDays: days,
      startDate: json['startDate'] ?? json['start_date'],
      status: json['status'] ?? 'active',
      description: json['description'] ?? '',
      colorHex: json['colorHex'] != null
          ? (int.tryParse(json['colorHex'].toString()) ?? 0xFF10B981)
          : (json['color_hex'] != null ? (int.tryParse(json['color_hex'].toString()) ?? 0xFF10B981) : 0xFF10B981),
      iconName: json['iconName'] ?? json['icon_name'] ?? 'repeat',
      isCompleted: isDone,
      streakDay: json['currentStreak'] ?? json['streakDay'] ?? json['streak_day'] ?? json['streak'] ?? 0,
      longestStreak: json['longestStreak'] ?? json['longest_streak'] ?? 0,
      totalCompletions: json['totalCompletions'] ?? json['total_completions'] ?? history.length,
      completionHistory: history,
    );
  }
}

class HabitCompletion {
  final String id;
  final String habitId;
  final String userId;
  final String completionDate; // 'yyyy-MM-dd'
  final String status;
  final DateTime completedAt;

  HabitCompletion({
    required this.id,
    required this.habitId,
    required this.userId,
    required this.completionDate,
    this.status = 'completed',
    required this.completedAt,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'habitId': habitId,
        'userId': userId,
        'completionDate': completionDate,
        'status': status,
        'completedAt': completedAt.toIso8601String(),
      };

  factory HabitCompletion.fromJson(Map<String, dynamic> json) => HabitCompletion(
        id: json['id'] ?? 'hc_1',
        habitId: json['habitId'] ?? json['habit_id'] ?? '',
        userId: json['userId'] ?? json['user_id'] ?? '',
        completionDate: json['completionDate'] ?? json['completion_date'] ?? '',
        status: json['status'] ?? 'completed',
        completedAt: json['completedAt'] != null
            ? (DateTime.tryParse(json['completedAt'].toString()) ?? DateTime.now())
            : DateTime.now(),
      );
}

class Task {
  final String id;
  String title;
  String category; // 'Career Roadmap', 'Studies', 'Personal Growth'
  String tag; // 'STUDY', 'EXAM', 'WORK', 'PLANNING', 'PERSONAL'
  String dueDateLabel; // 'Today', 'Tomorrow', 'Completed', etc.
  DateTime dueDate;
  String dueTime;
  int priority; // 1 = High / Urgent, 2 = Medium / Schedule, 3 = Low / Delegate
  bool isCompleted;
  DateTime? completedDate;
  bool isPriorityMatrixOnly;

  Task({
    required this.id,
    required this.title,
    required this.category,
    this.tag = 'STUDY',
    required this.dueDateLabel,
    required this.dueDate,
    this.dueTime = '05:00 PM',
    this.priority = 1,
    this.isCompleted = false,
    this.completedDate,
    this.isPriorityMatrixOnly = false,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'category': category,
        'tag': tag,
        'dueDateLabel': dueDateLabel,
        'due_date_label': dueDateLabel,
        'dueDate': dueDate.toIso8601String(),
        'due_date': dueDate.toIso8601String(),
        'due_at': dueDate.toIso8601String(),
        'dueTime': dueTime,
        'due_time': dueTime,
        'priority': priority,
        'isCompleted': isCompleted,
        'is_completed': isCompleted,
        'completedDate': completedDate?.toIso8601String(),
        'completed_at': completedDate?.toIso8601String(),
        'isPriorityMatrixOnly': isPriorityMatrixOnly,
        'is_priority_matrix_only': isPriorityMatrixOnly,
      };

  factory Task.fromJson(Map<String, dynamic> json) => Task(
        id: json['id']?.toString() ?? generateUuidV4(),
        title: json['title'] ?? 'Untitled Task',
        category: json['category'] ?? 'Studies',
        tag: json['tag']?.toString() ?? 'STUDY',
        dueDateLabel: json['dueDateLabel'] ?? json['due_date_label'] ?? 'Today',
        dueDate: json['dueDate'] != null
            ? (DateTime.tryParse(json['dueDate'].toString())?.toLocal() ?? DateTime.now())
            : (json['due_date'] != null
                ? (DateTime.tryParse(json['due_date'].toString())?.toLocal() ?? DateTime.now())
                : (json['due_at'] != null
                    ? (DateTime.tryParse(json['due_at'].toString())?.toLocal() ?? DateTime.now())
                    : DateTime.now())),
        dueTime: json['dueTime'] ?? json['due_time'] ?? '05:00 PM',
        priority: json['priority'] != null ? (int.tryParse(json['priority'].toString()) ?? 1) : 1,
        isCompleted: parseBool(json['isCompleted'] ?? json['is_completed']),
        completedDate: json['completedDate'] != null
            ? DateTime.tryParse(json['completedDate'].toString())
            : (json['completed_at'] != null
                ? DateTime.tryParse(json['completed_at'].toString())
                : null),
        isPriorityMatrixOnly: parseBool(json['isPriorityMatrixOnly']) ||
            parseBool(json['is_priority_matrix_only']) ||
            json['category'] == 'Priority Matrix',
      );
}

class CalendarEvent {
  final String id;
  String title;
  String description;
  DateTime startTime;
  DateTime endTime;
  String location;
  String type; // 'Focus Session', 'Meeting', 'Task'
  String category;
  bool isCompleted;
  DateTime updatedAt;
  bool hasExplicitEventDate;

  CalendarEvent({
    required this.id,
    required this.title,
    this.description = '',
    required this.startTime,
    required this.endTime,
    this.location = 'Workspace A',
    this.type = 'Focus Session',
    String? category,
    this.isCompleted = false,
    DateTime? updatedAt,
    this.hasExplicitEventDate = true,
  })  : category = (category != null && category.isNotEmpty) ? category : type,
        updatedAt = updatedAt ?? DateTime.now();

  DateTime get date => startTime;
  String get time => '${startTime.hour.toString().padLeft(2, '0')}:${startTime.minute.toString().padLeft(2, '0')}';

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'description': description,
        'startTime': startTime.toIso8601String(),
        'start_time': startTime.toIso8601String(),
        'endTime': endTime.toIso8601String(),
        'end_time': endTime.toIso8601String(),
        'event_date': '${startTime.year.toString().padLeft(4, '0')}-${startTime.month.toString().padLeft(2, '0')}-${startTime.day.toString().padLeft(2, '0')}',
        'eventDate': '${startTime.year.toString().padLeft(4, '0')}-${startTime.month.toString().padLeft(2, '0')}-${startTime.day.toString().padLeft(2, '0')}',
        'date': '${startTime.year.toString().padLeft(4, '0')}-${startTime.month.toString().padLeft(2, '0')}-${startTime.day.toString().padLeft(2, '0')}',
        'year': startTime.year,
        'month': startTime.month,
        'day': startTime.day,
        'location': location,
        'type': type,
        'event_type': type,
        'category': isCompleted ? 'COMPLETED' : category,
        'event_category': isCompleted ? 'COMPLETED' : category,
        'isCompleted': isCompleted,
        'is_completed': isCompleted,
        'is_all_day': false,
        'status': isCompleted ? 'completed' : 'pending',
        'updated_at': updatedAt.toIso8601String(),
      };

  factory CalendarEvent.fromJson(Map<String, dynamic> json, {DateTime? fallbackDate}) {
    DateTime? authDate;
    bool explicitDateFound = false;

    // 1. Authoritative check on explicit event_date, eventDate, or date
    final dynamic rawDateVal = json['event_date'] ?? json['eventDate'] ?? json['date'] ?? json['target_date'] ?? json['start_date'];
    if (rawDateVal != null && rawDateVal.toString().trim().isNotEmpty) {
      final dStr = rawDateVal.toString().trim();
      final dateMatch = RegExp(r'^(\d{4})[-/](\d{1,2})[-/](\d{1,2})').firstMatch(dStr);
      if (dateMatch != null) {
        final y = int.tryParse(dateMatch.group(1)!);
        final m = int.tryParse(dateMatch.group(2)!);
        final d = int.tryParse(dateMatch.group(3)!);
        if (y != null && m != null && d != null) {
          authDate = DateTime(y, m, d);
          explicitDateFound = true;
        }
      }
      if (authDate == null) {
        final parsedD = DateTime.tryParse(dStr);
        if (parsedD != null) {
          authDate = DateTime(parsedD.year, parsedD.month, parsedD.day);
          explicitDateFound = true;
        }
      }
    }

    // 2. Check explicit integer date fields
    if (authDate == null) {
      final y = int.tryParse(json['year']?.toString() ?? '');
      final m = int.tryParse(json['month']?.toString() ?? '');
      final d = int.tryParse(json['day']?.toString() ?? '');
      if (y != null && m != null && d != null && y > 1900 && m >= 1 && m <= 12 && d >= 1 && d <= 31) {
        authDate = DateTime(y, m, d);
        explicitDateFound = true;
      }
    }

    // 3. Check if startTime or start_time is a full ISO datetime with date
    final dynamic rawStartVal = json['startTime'] ?? json['start_time'];
    DateTime? fullParsedStart;
    if (rawStartVal != null && rawStartVal.toString().trim().isNotEmpty) {
      final sStr = rawStartVal.toString().trim();
      final startMatch = RegExp(r'^(\d{4})[-/](\d{1,2})[-/](\d{1,2})').firstMatch(sStr);
      if (startMatch != null) {
        final y = int.tryParse(startMatch.group(1)!);
        final m = int.tryParse(startMatch.group(2)!);
        final d = int.tryParse(startMatch.group(3)!);
        if (y != null && m != null && d != null && authDate == null) {
          authDate = DateTime(y, m, d);
          explicitDateFound = true;
        }
      }
      final parsed = DateTime.tryParse(sStr);
      if (parsed != null && (sStr.contains('T') || sStr.contains(' '))) {
        final localStart = parsed.isUtc ? parsed.toLocal() : parsed;
        fullParsedStart = localStart;
        if (authDate == null) {
          authDate = DateTime(localStart.year, localStart.month, localStart.day);
          explicitDateFound = true;
        }
      }
    }

    // 4. Check if endTime or end_time contains a full ISO datetime
    final dynamic rawEndVal = json['endTime'] ?? json['end_time'];
    DateTime? fullParsedEnd;
    if (rawEndVal != null && rawEndVal.toString().trim().isNotEmpty) {
      final eStr = rawEndVal.toString().trim();
      final endMatch = RegExp(r'^(\d{4})[-/](\d{1,2})[-/](\d{1,2})').firstMatch(eStr);
      if (endMatch != null) {
        final y = int.tryParse(endMatch.group(1)!);
        final m = int.tryParse(endMatch.group(2)!);
        final d = int.tryParse(endMatch.group(3)!);
        if (y != null && m != null && d != null && authDate == null) {
          authDate = DateTime(y, m, d);
          explicitDateFound = true;
        }
      }
      final parsed = DateTime.tryParse(eStr);
      if (parsed != null && (eStr.contains('T') || eStr.contains(' '))) {
        final localEnd = parsed.isUtc ? parsed.toLocal() : parsed;
        fullParsedEnd = localEnd;
        if (authDate == null) {
          authDate = DateTime(localEnd.year, localEnd.month, localEnd.day);
          explicitDateFound = true;
        }
      }
    }

    // 5. If date is missing/malformed, preserve the existing event's date if provided
    if (authDate == null && fallbackDate != null) {
      authDate = DateTime(fallbackDate.year, fallbackDate.month, fallbackDate.day);
      explicitDateFound = true;
    }

    // Never silently convert a known event to today; only brand new records without any date use today
    final finalBaseDate = authDate ?? DateTime.now();

    // Parse start time component (hours, minutes, seconds)
    int startH = 9;
    int startM = 0;
    int startS = 0;
    if (fullParsedStart != null) {
      startH = fullParsedStart.hour;
      startM = fullParsedStart.minute;
      startS = fullParsedStart.second;
    } else if (rawStartVal != null && rawStartVal.toString().trim().isNotEmpty) {
      final sStr = rawStartVal.toString().trim();
      final timeMatch = RegExp(r'(\d{1,2}):(\d{2})(?::(\d{2}))?').firstMatch(sStr);
      if (timeMatch != null) {
        startH = int.tryParse(timeMatch.group(1)!) ?? 9;
        startM = int.tryParse(timeMatch.group(2)!) ?? 0;
        startS = (timeMatch.group(3) != null) ? (int.tryParse(timeMatch.group(3)!) ?? 0) : 0;
      }
    }

    // Parse end time component (hours, minutes, seconds)
    int endH = startH + 1;
    int endM = startM;
    int endS = startS;
    if (fullParsedEnd != null) {
      endH = fullParsedEnd.hour;
      endM = fullParsedEnd.minute;
      endS = fullParsedEnd.second;
    } else if (rawEndVal != null && rawEndVal.toString().trim().isNotEmpty) {
      final eStr = rawEndVal.toString().trim();
      final timeMatch = RegExp(r'(\d{1,2}):(\d{2})(?::(\d{2}))?').firstMatch(eStr);
      if (timeMatch != null) {
        endH = int.tryParse(timeMatch.group(1)!) ?? (startH + 1);
        endM = int.tryParse(timeMatch.group(2)!) ?? startM;
        endS = (timeMatch.group(3) != null) ? (int.tryParse(timeMatch.group(3)!) ?? 0) : 0;
      }
    }

    final start = DateTime(finalBaseDate.year, finalBaseDate.month, finalBaseDate.day, startH, startM, startS);
    DateTime end = DateTime(finalBaseDate.year, finalBaseDate.month, finalBaseDate.day, endH, endM, endS);
    if (!end.isAfter(start)) {
      end = start.add(const Duration(hours: 1));
    }

    final rawType = (json['type'] ?? json['event_type'] ?? json['type_name'] ?? '').toString().trim();
    final rawCat = (json['category'] ?? json['event_category'] ?? '').toString().trim();

    String resolvedType = 'Task';
    if (rawType.isNotEmpty && rawType.toLowerCase() != 'general') {
      resolvedType = rawType;
    } else if (rawCat.isNotEmpty && rawCat.toLowerCase() != 'general' && rawCat.toUpperCase() != 'COMPLETED') {
      resolvedType = rawCat;
    }

    if (resolvedType.toLowerCase() == 'meeting') resolvedType = 'Meeting';
    if (resolvedType.toLowerCase() == 'task') resolvedType = 'Task';
    if (resolvedType.toLowerCase() == 'focus session') resolvedType = 'Focus Session';

    final parsedCat = (rawCat.isNotEmpty && rawCat.toLowerCase() != 'general' && rawCat.toUpperCase() != 'COMPLETED')
        ? rawCat
        : resolvedType;

    final parsedUpdatedAt = DateTime.tryParse(json['updated_at']?.toString() ?? '') ??
        DateTime.tryParse(json['updatedAt']?.toString() ?? '') ??
        DateTime.now();

    // is_all_day is NOT treated as isCompleted
    final bool isDone = parseBool(json['isCompleted'] ?? json['is_completed']) ||
        (json['status']?.toString().toLowerCase() == 'completed') ||
        (rawCat.toUpperCase() == 'COMPLETED');

    return CalendarEvent(
      id: json['id']?.toString() ?? generateUuidV4(),
      title: json['title'] ?? 'Event',
      description: json['description'] ?? '',
      startTime: start,
      endTime: end,
      location: json['location'] ?? 'Workspace A',
      type: resolvedType,
      category: parsedCat,
      isCompleted: isDone,
      updatedAt: parsedUpdatedAt,
      hasExplicitEventDate: explicitDateFound,
    );
  }
}


class AppNotification {
  final String id;
  String title;
  String header; // 'Approaching', 'Achieved', 'Completed', 'Ready'
  String message;
  DateTime timestamp;
  String category; // 'RECENT', 'ACTIVITY'
  int colorHex; // Highlight border color

  AppNotification({
    required this.id,
    required this.title,
    required this.header,
    required this.message,
    required this.timestamp,
    this.category = 'RECENT',
    this.colorHex = 0xFF0D5CE5,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'header': header,
        'message': message,
        'timestamp': timestamp.toIso8601String(),
        'category': category,
        'colorHex': colorHex,
      };

  factory AppNotification.fromJson(Map<String, dynamic> json) =>
      AppNotification(
        id: json['id'] ?? 'notif_${DateTime.now().millisecondsSinceEpoch}',
        title: json['title'] ?? 'Notification',
        header: json['header'] ?? 'Update',
        message: json['message'] ?? '',
        timestamp: json['timestamp'] != null
            ? (DateTime.tryParse(json['timestamp'].toString()) ?? DateTime.now())
            : DateTime.now(),
        category: json['category'] ?? 'RECENT',
        colorHex: json['colorHex'] ?? 0xFF0D5CE5,
      );
}

class ExpenseTransaction {
  final String id;
  String title;
  String category;
  double amount;
  bool isIncome;
  DateTime date;
  String paymentMethod;

  ExpenseTransaction({
    required this.id,
    required this.title,
    required this.category,
    required this.amount,
    this.isIncome = false,
    required this.date,
    this.paymentMethod = 'UPI',
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'category': category,
        'amount': amount,
        'isIncome': isIncome,
        'date': date.toIso8601String(),
        'paymentMethod': paymentMethod,
      };

  factory ExpenseTransaction.fromJson(Map<String, dynamic> json) =>
      ExpenseTransaction(
        id: json['id']?.toString() ?? generateUuidV4(),
        title: json['title'] ?? json['description'] ?? 'Expense',
        category: json['category'] ?? 'General',
        amount: (json['amount'] is num)
            ? (json['amount'] as num).toDouble()
            : double.tryParse(json['amount']?.toString() ?? '0') ?? 0.0,
        isIncome: json['isIncome'] ??
            json['is_income'] ??
            (json['transaction_type'] == 'income'),
        date: json['date'] != null
            ? (DateTime.tryParse(json['date'].toString()) ?? DateTime.now())
            : (json['occurred_at'] != null
                ? (DateTime.tryParse(json['occurred_at'].toString()) ?? DateTime.now())
                : (json['expense_date'] != null
                    ? (DateTime.tryParse(json['expense_date'].toString()) ?? DateTime.now())
                    : DateTime.now())),
        paymentMethod: json['paymentMethod'] ?? json['payment_method'] ?? 'UPI',
      );
}

class ReferralActivity {
  final String id;
  final String name;
  final String status; // 'PENDING', 'QUALIFIED', 'USED'
  final String date;
  final int discountPercent;
  final bool isApplied;

  ReferralActivity({
    required this.id,
    required this.name,
    required this.status,
    required this.date,
    this.discountPercent = 10,
    this.isApplied = false,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'status': status,
        'date': date,
        'discountPercent': discountPercent,
        'isApplied': isApplied,
      };

  factory ReferralActivity.fromJson(Map<String, dynamic> json) =>
      ReferralActivity(
        id: json['id'] ?? 'ref_${DateTime.now().millisecondsSinceEpoch}',
        name: json['name'] ?? 'Friend',
        status: json['status'] ?? 'PENDING',
        date: json['date'] ?? 'Just now',
        discountPercent: json['discountPercent'] ?? 10,
        isApplied: json['isApplied'] ?? false,
      );
}

class JournalEntry {
  final String id;
  String title;
  String content;
  DateTime date;
  String mood; // 'Happy', 'Productive', 'Reflective', 'Calm', 'Stressed'
  List<String> tags;

  JournalEntry({
    required this.id,
    required this.title,
    required this.content,
    required this.date,
    this.mood = 'Reflective',
    List<String>? tags,
  }) : tags = tags ?? [];

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'content': content,
        'content_ciphertext': content,
        'date': date.toIso8601String(),
        'created_at': date.toIso8601String(),
        'entry_date': date.toIso8601String().split('T')[0],
        'mood': mood,
        'tags': tags,
      };

  factory JournalEntry.fromJson(Map<String, dynamic> json) {
    final rawDate = json['created_at'] ?? json['date'] ?? json['entry_date'];
    DateTime parsedDate = DateTime.now();
    if (rawDate != null) {
      final str = rawDate.toString();
      if (!str.contains('T') && RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(str)) {
        final alt = json['created_at'] ?? json['updated_at'];
        if (alt != null && alt.toString().contains('T')) {
          parsedDate = DateTime.tryParse(alt.toString())?.toLocal() ?? DateTime.now();
        } else {
          final d = DateTime.tryParse(str);
          if (d != null) {
            final now = DateTime.now();
            if (d.year == now.year && d.month == now.month && d.day == now.day) {
              parsedDate = DateTime(d.year, d.month, d.day, now.hour, now.minute, now.second);
            } else {
              parsedDate = DateTime(d.year, d.month, d.day, 12, 0);
            }
          }
        }
      } else {
        parsedDate = DateTime.tryParse(str)?.toLocal() ?? DateTime.now();
      }
    }
    final rawId = json['id']?.toString();
    final cleanId = (rawId != null && rawId.isNotEmpty && !rawId.startsWith('j_'))
        ? rawId
        : (rawId != null && rawId.isNotEmpty ? rawId : generateUuidV4());

    return JournalEntry(
      id: cleanId,
      title: json['title'] ?? 'Journal Entry',
      content: json['content'] ?? json['content_ciphertext'] ?? '',
      date: parsedDate,
      mood: json['mood'] ?? 'Reflective',
      tags: (json['tags'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? [],
    );
  }
}

class StudySubject {
  final String id;
  String name;
  String code;
  int colorHex;
  double progress; // 0.0 to 1.0
  List<String> topics;

  StudySubject({
    required this.id,
    required this.name,
    this.code = '',
    int? colorHex,
    int? colorValue,
    this.progress = 0.0,
    List<String>? topics,
  })  : colorHex = colorValue ?? colorHex ?? 0xFF0D5CE5,
        topics = topics ?? [];

  int get colorValue => colorHex;
  set colorValue(int val) => colorHex = val;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'code': code,
        'colorHex': colorHex,
        'progress': progress,
        'topics': topics,
      };

  static int _parseColor(dynamic c) {
    if (c == null) return 0xFF0D5CE5;
    if (c is int) return c;
    final s = c.toString().trim();
    if (s.startsWith('#')) {
      final hex = s.substring(1);
      if (hex.length == 6) return int.tryParse('FF$hex', radix: 16) ?? 0xFF0D5CE5;
      if (hex.length == 8) return int.tryParse(hex, radix: 16) ?? 0xFF0D5CE5;
    }
    return int.tryParse(s) ?? 0xFF0D5CE5;
  }

  factory StudySubject.fromJson(Map<String, dynamic> json) => StudySubject(
        id: json['id']?.toString() ?? generateUuidV4(),
        name: json['name'] ?? json['subject_name'] ?? 'Subject',
        code: json['code'] ?? '',
        colorHex: _parseColor(json['colorHex'] ?? json['color'] ?? json['color_hex']),
        progress: (json['progress'] is num)
            ? (json['progress'] as num).toDouble()
            : double.tryParse(json['progress']?.toString() ?? '0.0') ?? 0.0,
        topics: (json['topics'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? [],
      );
}

class StudyUnit {
  final String id;
  String subjectId;
  String title;
  String description;
  int unitNumber;
  bool isCompleted;
  double progress;

  StudyUnit({
    required this.id,
    required this.subjectId,
    required this.title,
    this.description = '',
    this.unitNumber = 1,
    this.isCompleted = false,
    this.progress = 0.0,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'subject_id': subjectId,
        'subjectId': subjectId,
        'title': title,
        'description': description,
        'unit_number': unitNumber,
        'unitNumber': unitNumber,
        'is_completed': isCompleted,
        'isCompleted': isCompleted,
        'progress': progress,
      };

  factory StudyUnit.fromJson(Map<String, dynamic> json) {
    final rawId = json['id']?.toString() ?? '';
    final cleanId = rawId.isNotEmpty ? rawId : generateUuidV4();
    final completed = parseBool(json['is_completed'] ?? json['isCompleted']) || (json['status'] == 'completed');
    final parsedProgress = (json['progress'] is num)
        ? (json['progress'] as num).toDouble()
        : (double.tryParse(json['progress']?.toString() ?? '') ?? (completed ? 1.0 : 0.0));
    final finalProgress = (completed && parsedProgress < 1.0) ? 1.0 : parsedProgress;
    return StudyUnit(
      id: cleanId,
      subjectId: json['subject_id'] ?? json['subjectId'] ?? '',
      title: json['title'] ?? 'Unit',
      description: json['description'] ?? json['desc'] ?? '',
      unitNumber: json['unit_number'] != null
          ? int.tryParse(json['unit_number'].toString()) ?? 1
          : (json['unitNumber'] != null ? int.tryParse(json['unitNumber'].toString()) ?? 1 : 1),
      isCompleted: completed || (finalProgress >= 1.0),
      progress: finalProgress,
    );
  }

  Map<String, dynamic> toMap() => toJson();
  factory StudyUnit.fromMap(Map<String, dynamic> map) => StudyUnit.fromJson(map);
}

class StudyTopic {
  final String id;
  String unitId;
  String subjectId;
  String title;
  String description;
  bool isCompleted;

  String get subtitle => description;
  set subtitle(String val) => description = val;

  StudyTopic({
    required this.id,
    required this.unitId,
    this.subjectId = '',
    required this.title,
    this.description = '',
    String? subtitle,
    this.isCompleted = false,
  }) {
    if (subtitle != null && subtitle.isNotEmpty && description.isEmpty) {
      description = subtitle;
    }
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'unit_id': unitId,
        'unitId': unitId,
        'subject_id': subjectId,
        'subjectId': subjectId,
        'title': title,
        'description': description,
        'is_completed': isCompleted,
        'isCompleted': isCompleted,
      };

  factory StudyTopic.fromJson(Map<String, dynamic> json) {
    final rawId = json['id']?.toString() ?? '';
    final cleanId = rawId.isNotEmpty ? rawId : generateUuidV4();
    return StudyTopic(
      id: cleanId,
      unitId: json['unit_id'] ?? json['unitId'] ?? '',
      subjectId: json['subject_id'] ?? json['subjectId'] ?? '',
      title: json['title'] ?? 'Topic',
      description: json['description'] ?? '',
      isCompleted: parseBool(json['is_completed'] ?? json['isCompleted']) || (json['status'] == 'completed'),
    );
  }

  Map<String, dynamic> toMap() => toJson();
  factory StudyTopic.fromMap(Map<String, dynamic> map) => StudyTopic.fromJson(map);
}

class StudyItem {
  final String id;
  String subjectId;
  String subjectName;
  String title;
  String type; // 'TASK', 'ASSIGNMENT', 'EXAM'
  DateTime dueDate;
  bool isCompleted;

  StudyItem({
    required this.id,
    required this.subjectId,
    required this.subjectName,
    required this.title,
    this.type = 'TASK',
    required this.dueDate,
    this.isCompleted = false,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'subjectId': subjectId,
        'subject_id': subjectId,
        'subjectName': subjectName,
        'title': title,
        'type': type,
        'dueDate': dueDate.toIso8601String(),
        'due_date': dueDate.toIso8601String(),
        'due_at': dueDate.toIso8601String(),
        'isCompleted': isCompleted,
        'is_completed': isCompleted,
      };

  factory StudyItem.fromJson(Map<String, dynamic> json) {
    final rawDue = json['dueDate'] ?? json['due_date'] ?? json['due_at'];
    DateTime parsedDue = DateTime.now().add(const Duration(days: 3));
    if (rawDue != null) {
      parsedDue = DateTime.tryParse(rawDue.toString())?.toLocal() ?? parsedDue;
    }
    final rawId = json['id']?.toString();
    final cleanId = (rawId != null && rawId.isNotEmpty && !rawId.startsWith('item_'))
        ? rawId
        : (rawId != null && rawId.isNotEmpty ? rawId : generateUuidV4());

    final isDone = parseBool(json['isCompleted'] ?? json['is_completed']) ||
        json['status'] == 'completed';

    return StudyItem(
      id: cleanId,
      subjectId: json['subjectId'] ?? json['subject_id'] ?? '',
      subjectName: json['subjectName'] ?? json['subject_name'] ?? 'Subject',
      title: json['title'] ?? 'Task',
      type: (json['type'] ?? 'TASK').toString().toUpperCase(),
      dueDate: parsedDue,
      isCompleted: isDone,
    );
  }
}

class CareerRoadmapNode {
  final String id;
  String section; // 'GOAL', 'SKILLS', 'LEARNING', 'PROJECTS', 'EXPERIENCE', 'OPPORTUNITY'
  String title;
  String description;
  String status; // 'PLANNED', 'IN_PROGRESS', 'COMPLETED'
  int order;
  DateTime updatedAt;

  CareerRoadmapNode({
    required this.id,
    required this.section,
    required this.title,
    this.description = '',
    this.status = 'PLANNED',
    this.order = 0,
    bool? isCompleted,
    DateTime? updatedAt,
  }) : updatedAt = updatedAt ?? DateTime.now() {
    if (isCompleted != null) {
      status = isCompleted ? 'COMPLETED' : 'PLANNED';
    }
  }

  bool get isCompleted => status == 'COMPLETED';
  set isCompleted(bool val) {
    status = val ? 'COMPLETED' : 'PLANNED';
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'section': section,
        'section_key': section,
        'title': title,
        'description': description,
        'status': status,
        'order': order,
        'sort_order': order,
        'is_completed': isCompleted,
        'isCompleted': isCompleted,
        'updated_at': updatedAt.toIso8601String(),
      };

  factory CareerRoadmapNode.fromJson(Map<String, dynamic> json) {
    final rawId = json['id']?.toString();
    final cleanId = (rawId != null && rawId.isNotEmpty && !rawId.startsWith('cr_'))
        ? rawId
        : (rawId != null && rawId.isNotEmpty ? rawId : generateUuidV4());
    final isDone = parseBool(json['isCompleted'] ?? json['is_completed']) ||
        json['status'] == 'COMPLETED';

    final parsedOrder = json['sort_order'] != null
        ? int.tryParse(json['sort_order'].toString()) ?? 0
        : (json['order'] != null ? int.tryParse(json['order'].toString()) ?? 0 : 0);

    final parsedSection = (json['section_key'] ?? json['section'] ?? 'SKILLS').toString().toUpperCase();

    final parsedUpdatedAt = DateTime.tryParse(json['updated_at']?.toString() ?? '') ??
        DateTime.tryParse(json['updatedAt']?.toString() ?? '') ??
        DateTime.now();

    return CareerRoadmapNode(
      id: cleanId,
      section: parsedSection,
      title: json['title'] ?? 'Career Item',
      description: json['description'] ?? json['aligned_purpose'] ?? '',
      status: isDone ? 'COMPLETED' : (json['status'] ?? 'PLANNED'),
      order: parsedOrder,
      isCompleted: isDone,
      updatedAt: parsedUpdatedAt,
    );
  }
}

class Goal {
  final String id;
  final String userId;
  String title;
  String description;
  String tier; // 'short', 'medium', 'long'
  bool isCompleted;
  DateTime? targetDate;
  double progress;
  DateTime createdAt;

  Goal({
    required this.id,
    this.userId = '',
    required this.title,
    this.description = '',
    this.tier = 'short',
    this.isCompleted = false,
    this.targetDate,
    this.progress = 0.0,
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now();

  Map<String, dynamic> toJson() => {
        'id': id,
        'user_id': userId,
        'title': title,
        'description': description,
        'tier': tier.toLowerCase(),
        'is_completed': isCompleted,
        'isCompleted': isCompleted,
        'target_date': targetDate?.toIso8601String(),
        'progress': progress,
        'created_at': createdAt.toIso8601String(),
      };

  factory Goal.fromJson(Map<String, dynamic> json) {
    final rawTier = (json['tier'] ?? json['timeframe'] ?? '').toString().toLowerCase();
    final rawSection = (json['section'] ?? '').toString().toUpperCase();
    String normalizedTier = 'short';
    if (rawTier.contains('roadmap') ||
        rawTier.contains('career') ||
        rawSection.isNotEmpty ||
        json['order'] != null) {
      normalizedTier = 'roadmap';
    } else if (rawTier.contains('med')) {
      normalizedTier = 'medium';
    } else if (rawTier.contains('long')) {
      normalizedTier = 'long';
    }

    return Goal(
      id: json['id'] ?? 'g_${DateTime.now().millisecondsSinceEpoch}',
      userId: json['user_id'] ?? json['userId'] ?? '',
      title: json['title'] ?? 'Goal',
      description: json['description'] ?? json['aligned_purpose'] ?? '',
      tier: normalizedTier,
      isCompleted: parseBool(json['is_completed'] ?? json['isCompleted'] ?? json['is_achieved']) || (json['status'] == 'COMPLETED'),
      targetDate: json['target_date'] != null
          ? DateTime.tryParse(json['target_date'].toString())
          : (json['targetDate'] != null ? DateTime.tryParse(json['targetDate'].toString()) : null),
      progress: (json['progress'] is num)
          ? (json['progress'] as num).toDouble()
          : (json['progress_percentage'] is num ? (json['progress_percentage'] as num).toDouble() / 100 : 0.0),
      createdAt: json['created_at'] != null
          ? (DateTime.tryParse(json['created_at'].toString()) ?? DateTime.now())
          : DateTime.now(),
    );
  }
}

class Milestone {
  final String id;
  final String userId;
  final String goalId;
  String title;
  String description;
  bool isCompleted;
  DateTime? targetDate;

  Milestone({
    required this.id,
    this.userId = '',
    required this.goalId,
    required this.title,
    this.description = '',
    this.isCompleted = false,
    this.targetDate,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'user_id': userId,
        'goal_id': goalId,
        'goalId': goalId,
        'title': title,
        'description': description,
        'is_completed': isCompleted,
        'isCompleted': isCompleted,
        'target_date': targetDate?.toIso8601String(),
      };

  factory Milestone.fromJson(Map<String, dynamic> json) => Milestone(
        id: json['id'] ?? 'ms_${DateTime.now().millisecondsSinceEpoch}',
        userId: json['user_id'] ?? json['userId'] ?? '',
        goalId: json['goal_id'] ?? json['goalId'] ?? '',
        title: json['title'] ?? json['milestone_title'] ?? 'Milestone',
        description: json['description'] ?? '',
        isCompleted: parseBool(json['is_completed'] ?? json['isCompleted']),
        targetDate: json['target_date'] != null
            ? DateTime.tryParse(json['target_date'].toString())
            : (json['targetDate'] != null ? DateTime.tryParse(json['targetDate'].toString()) : null),
      );
}

class UserProfile {
  String id;
  String username;
  String email;
  String name;
  String contact;
  bool isEmailVerified;
  int focusScore;
  int activeStreak;
  bool isPremium;
  String subscriptionPlan;
  String? token;
  String referralCode;
  String? referredByCode;
  int successfulReferrals;
  int pendingReferrals;
  int activeDiscountPercent;

  UserProfile({
    this.id = 'u_1',
    this.username = 'alex_j',
    this.email = '',
    required this.name,
    this.contact = '',
    this.isEmailVerified = true,
    required this.focusScore,
    required this.activeStreak,
    this.isPremium = false,
    this.subscriptionPlan = 'FREE',
    this.token,
    this.referralCode = 'WRINDHA7K92',
    this.referredByCode,
    this.successfulReferrals = 0,
    this.pendingReferrals = 0,
    this.activeDiscountPercent = 0,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'userId': id,
        'user_id': id,
        'username': username,
        'email': email,
        'name': name,
        'contact': contact,
        'isEmailVerified': isEmailVerified,
        'focusScore': focusScore,
        'activeStreak': activeStreak,
        'isPremium': isPremium,
        'subscriptionPlan': subscriptionPlan,
        'token': token,
        'referralCode': referralCode,
        'referredByCode': referredByCode,
        'successfulReferrals': successfulReferrals,
        'pendingReferrals': pendingReferrals,
        'activeDiscountPercent': activeDiscountPercent,
      };

  factory UserProfile.fromJson(Map<String, dynamic> json) {
    final isPro = json['isPremium'] == true ||
        json['is_premium'] == true ||
        (json['subscriptionPlan'] ?? json['subscription_plan'] ?? '').toString().toUpperCase() == 'PRO' ||
        (json['subscriptionPlan'] ?? json['subscription_plan'] ?? '').toString().toUpperCase() == 'PREMIUM';

    final rawUsername = (json['username'] ?? '').toString().trim();
    final rawName = (json['name'] ?? json['display_name'] ?? json['displayName'] ?? json['full_name'] ?? '').toString().trim();
    final email = (json['email'] ?? json['contact'] ?? '').toString().trim();

    String resolvedUsername = rawUsername;
    if (resolvedUsername.isEmpty ||
        resolvedUsername.toLowerCase() == 'user' ||
        resolvedUsername.toLowerCase() == 'student user') {
      if (rawName.isNotEmpty && rawName != 'Student User' && rawName != 'Alex Johnson') {
        resolvedUsername = rawName.toLowerCase().replaceAll(' ', '_');
      } else if (email.contains('@')) {
        resolvedUsername = email.split('@')[0].replaceAll(RegExp(r'[^a-zA-Z0-9_]'), '_');
      } else {
        resolvedUsername = 'user';
      }
    }

    String resolvedName = rawName;
    if (resolvedName.isEmpty || resolvedName == 'Student User' || resolvedName == 'Alex Johnson') {
      if (resolvedUsername.isNotEmpty && resolvedUsername.toLowerCase() != 'user') {
        resolvedName = resolvedUsername;
      } else if (email.contains('@')) {
        resolvedName = email.split('@')[0];
      } else {
        resolvedName = 'User';
      }
    }

    final resolvedId = (json['id'] ?? json['userId'] ?? json['user_id'] ?? json['sub'])?.toString() ?? 'u_1';

    return UserProfile(
      id: resolvedId,
      username: resolvedUsername,
      email: email,
      name: resolvedName,
      contact: json['contact'] ?? email,
      isEmailVerified: json['isEmailVerified'] ?? json['is_email_verified'] ?? true,
      focusScore: json['focusScore'] ?? json['focus_score'] ?? 0,
      activeStreak: json['activeStreak'] ?? json['active_streak'] ?? 0,
      isPremium: isPro,
      subscriptionPlan: isPro ? 'PRO' : 'FREE',
      token: json['token'],
      referralCode: json['referralCode'] ?? json['referral_code'] ?? 'WRINDHA7K92',
      referredByCode: json['referredByCode'] ?? json['referred_by_code'],
      successfulReferrals: json['successfulReferrals'] ?? json['successful_referrals'] ?? 0,
      pendingReferrals: json['pendingReferrals'] ?? json['pending_referrals'] ?? 0,
      activeDiscountPercent: json['activeDiscountPercent'] ?? json['active_discount_percent'] ?? 0,
    );
  }
}

class UserSubscription {
  final String id;
  final String userId;
  final String plan; // 'free', 'pro'
  final String status; // 'active', 'expired', 'cancelled', 'trial'
  final DateTime startedAt;
  final DateTime? expiresAt;
  final String paymentProvider;
  final String? transactionId;
  final DateTime createdAt;
  final DateTime updatedAt;

  UserSubscription({
    required this.id,
    required this.userId,
    this.plan = 'free',
    this.status = 'active',
    DateTime? startedAt,
    this.expiresAt,
    this.paymentProvider = 'NONE',
    this.transactionId,
    DateTime? createdAt,
    DateTime? updatedAt,
  })  : startedAt = startedAt ?? DateTime.now(),
        createdAt = createdAt ?? DateTime.now(),
        updatedAt = updatedAt ?? DateTime.now();

  bool get isActive => status.toLowerCase() == 'active' || status.toLowerCase() == 'trial';
  bool get isPro => (plan.toLowerCase() == 'pro' || plan.toLowerCase() == 'pro_monthly' || plan.toLowerCase() == 'premium') && isActive;
  bool get isFree => !isPro;

  factory UserSubscription.defaultFree(String userId) => UserSubscription(
        id: 'sub_free_$userId',
        userId: userId,
        plan: 'free',
        status: 'active',
        startedAt: DateTime.now(),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'user_id': userId,
        'plan': plan,
        'status': status,
        'started_at': startedAt.toIso8601String(),
        'expires_at': expiresAt?.toIso8601String(),
        'payment_provider': paymentProvider,
        'transaction_id': transactionId,
        'created_at': createdAt.toIso8601String(),
        'updated_at': updatedAt.toIso8601String(),
      };

  factory UserSubscription.fromJson(Map<String, dynamic> json) {
    String rawPlan = (json['plan'] ?? json['plan_tier'] ?? 'free').toString().toLowerCase();
    final bool hasProFlag = json['isPro'] == true ||
        json['isPremium'] == true ||
        json['is_premium'] == true ||
        (json['subscription_plan'] ?? json['subscriptionPlan'] ?? '').toString().toUpperCase() == 'PRO' ||
        (json['subscription_plan'] ?? json['subscriptionPlan'] ?? '').toString().toUpperCase() == 'PREMIUM';
    if (hasProFlag) {
      rawPlan = 'pro';
    }
    return UserSubscription(
        id: json['id'] ?? json['subscription_id'] ?? 'sub_${DateTime.now().millisecondsSinceEpoch}',
        userId: json['user_id'] ?? json['userId'] ?? '',
        plan: rawPlan,
        status: (json['status'] ?? 'active').toString().toLowerCase(),
        startedAt: json['started_at'] != null ? (DateTime.tryParse(json['started_at'].toString()) ?? DateTime.now()) : DateTime.now(),
        expiresAt: json['expires_at'] != null ? DateTime.tryParse(json['expires_at'].toString()) : null,
        paymentProvider: json['payment_provider'] ?? 'NONE',
        transactionId: json['transaction_id'],
        createdAt: json['created_at'] != null ? (DateTime.tryParse(json['created_at'].toString()) ?? DateTime.now()) : DateTime.now(),
        updatedAt: json['updated_at'] != null ? (DateTime.tryParse(json['updated_at'].toString()) ?? DateTime.now()) : DateTime.now(),
      );
  }
}
