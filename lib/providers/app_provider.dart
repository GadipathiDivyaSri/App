import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../config/subscription_config.dart';
import '../models/models.dart';
import '../services/api_service.dart';
import '../services/auth_api_service.dart';
import '../services/billing_service.dart';
import '../services/feature_access_service.dart';
import '../services/fcm_service.dart';
import '../services/task_reminder_service.dart';
import '../services/billing_service.dart';

class AppProvider extends ChangeNotifier {
  ThemeMode _themeMode = ThemeMode.light;
  ThemeMode get themeMode => _themeMode;
  bool get isDarkMode => _themeMode == ThemeMode.dark;

  AppProvider() {
    loadThemePreference();
    _initData();
    _initBilling();
  }

  Future<void> _initBilling() async {
    await BillingService().initialize(
      onProStatusChanged: (isPro, {String? purchaseToken, String? orderId}) {
        if (isPro) {
          // Grant Pro status globally across all screens and models
          updateSubscriptionPlan(
            SubscriptionPlanType.pro,
            purchaseToken: purchaseToken,
            orderId: orderId,
            syncWithBackend: false, // BillingService already verifies with backend
          );
        }
      },
    );
  }

  void toggleTheme([bool? isDark]) {
    if (isDark != null) {
      _themeMode = isDark ? ThemeMode.dark : ThemeMode.light;
    } else {
      _themeMode = _themeMode == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark;
    }
    _saveThemePreference();
    notifyListeners();
  }

  void setThemeMode(ThemeMode mode) {
    _themeMode = mode;
    _saveThemePreference();
    notifyListeners();
  }

  Future<void> _saveThemePreference() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('is_dark_mode', _themeMode == ThemeMode.dark);
    } catch (_) {}
  }

  Future<void> loadThemePreference() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final isDark = prefs.getBool('is_dark_mode');
      if (isDark != null) {
        _themeMode = isDark ? ThemeMode.dark : ThemeMode.light;
        notifyListeners();
      }
    } catch (_) {}
  }

  bool _isLoggedIn = false;
  bool get isLoggedIn => _isLoggedIn;

  bool _isInitialized = false;
  bool get isInitialized => _isInitialized;

  Set<String> _deletedItemIds = {};
  Set<String> get deletedItemIds => _deletedItemIds;

  bool _isValidEntityId(String id) {
    final clean = id.trim();
    if (clean.isEmpty) return false;
    final isUuid = (clean.contains('-') && clean.length >= 32) || RegExp(r'^[0-9a-fA-F]{32}$').hasMatch(clean);
    final isPrefixed = clean.startsWith('task_') ||
        clean.startsWith('habit_') ||
        clean.startsWith('sub_') ||
        clean.startsWith('unit_') ||
        clean.startsWith('topic_') ||
        clean.startsWith('item_') ||
        clean.startsWith('evt_') ||
        clean.startsWith('exp_') ||
        clean.startsWith('jnl_') ||
        clean.startsWith('goal_') ||
        clean.startsWith('career_') ||
        clean.startsWith('notif_');
    return isUuid || isPrefixed;
  }

  Future<void> _saveDeletedItemIds() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final validIds = _deletedItemIds.where((id) => _isValidEntityId(id)).toList();
      if (_user.id.isNotEmpty && _user.id != 'u_1') await prefs.setStringList('saved_deleted_ids_${_user.id}', validIds);
      if (_user.email.isNotEmpty) await prefs.setStringList('saved_deleted_ids_${_user.email.trim().toLowerCase()}', validIds);
    } catch (e) {
      debugPrint('Error saving deleted item IDs: $e');
    }
  }

  UserProfile _user = UserProfile(
    id: 'u_1',
    name: 'User',
    username: 'user',
    contact: '',
    focusScore: 0,
    activeStreak: 0,
    isPremium: false,
    subscriptionPlan: 'FREE',
  );
  UserProfile get user => _user;

  UserSubscription _subscription = UserSubscription.defaultFree('u_1');
  UserSubscription get subscription => _subscription;

  // ---------------------------------------------------------------------------
  // CENTRALIZED SUBSCRIPTION & FEATURE ACCESS SYSTEM
  // ---------------------------------------------------------------------------
  SubscriptionPlanType get currentPlan =>
      _subscription.isPro || _user.isPremium || _user.subscriptionPlan.toUpperCase() == 'PRO'
          ? SubscriptionPlanType.pro
          : SubscriptionPlanType.free;

  bool get isProUser => FeatureAccessService.isProUser(currentPlan);

  bool hasAccess(AppFeature feature) =>
      FeatureAccessService.hasAccess(feature, plan: currentPlan);

  bool hasFeatureAccess(AppFeature feature) =>
      FeatureAccessService.hasAccess(feature, plan: currentPlan);

  FeatureAccessResult checkFeatureAccess(AppFeature feature) =>
      FeatureAccessService.checkAccess(feature, plan: currentPlan);

  int getHabitLimit() => FeatureAccessService.getHabitLimit(currentPlan);

  int getSubjectLimit() => FeatureAccessService.getSubjectLimit(currentPlan);

  void setSubscription(UserSubscription sub) {
    _subscription = sub;
    _user.subscriptionPlan = sub.plan.toUpperCase();
    _user.isPremium = sub.isPro;
    _saveSubscriptionState();
    notifyListeners();
  }

  void updateSubscriptionPlan(
    SubscriptionPlanType plan, {
    String? purchaseToken,
    String? orderId,
    bool syncWithBackend = true,
  }) {
    _user.subscriptionPlan = plan.nameCode;
    _user.isPremium = plan.isPro;
    _subscription = UserSubscription(
      id: 'sub_${plan.nameCode.toLowerCase()}_${_user.id}',
      userId: _user.id,
      plan: plan.nameCode.toLowerCase(),
      status: 'active',
      startedAt: DateTime.now(),
      paymentProvider: 'GOOGLE_PLAY',
    );
    _saveSession();
    _saveSubscriptionState();
    notifyListeners();
    if (syncWithBackend && purchaseToken != null && purchaseToken.isNotEmpty) {
      ApiService.upgradeSubscription(
        provider: 'GOOGLE_PLAY',
        purchaseToken: purchaseToken,
        orderId: orderId,
        productId: 'wrindha_pro_monthly',
      );
    }
  }

  Future<void> _saveSubscriptionState() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('saved_user_subscription_${_user.id}', jsonEncode(_subscription.toJson()));
      await prefs.setBool('saved_is_premium_${_user.id}', _user.isPremium);
      await prefs.setString('saved_sub_plan_${_user.id}', _user.subscriptionPlan);
    } catch (_) {}
  }

  /// Remote subscription state is the single source of truth.
  /// - Remote Pro  -> adopt Pro locally.
  /// - Remote Free -> downgrade locally (never re-push Pro from a stale cache).
  /// - Remote unreachable -> keep the cached state temporarily, but do not
  ///   push anything to the server (prevents self-upgrade exploits).
  Future<void> syncSubscription() async {
    try {
      final remoteSub = await ApiService.fetchUserSubscription();
      if (remoteSub != null) {
        if (remoteSub.isPro) {
          _user.isPremium = true;
          _user.subscriptionPlan = 'PRO';
          _subscription = UserSubscription(
            id: remoteSub.id.isNotEmpty ? remoteSub.id : 'sub_pro_${_user.id}',
            userId: _user.id,
            plan: 'pro',
            status: remoteSub.status,
            startedAt: remoteSub.startedAt,
            expiresAt: remoteSub.expiresAt,
            paymentProvider: remoteSub.paymentProvider,
          );
        } else {
          // Server explicitly says Free -> honor it.
          setSubscription(remoteSub);
        }
        await _saveSession();
        await _saveSubscriptionState();
      }
      // remoteSub == null (backend unreachable / unauthenticated): keep cached
      // state for offline UX but do NOT upgrade anything.
      notifyListeners();
    } catch (_) {}
  }

  void setUser(UserProfile user, {UserSubscription? subscription}) {
    _user = user;
    final isPro = user.isPremium || user.subscriptionPlan.toUpperCase() == 'PRO';
    if (subscription != null) {
      _subscription = subscription;
    } else {
      _subscription = UserSubscription(
        id: 'sub_${user.id}',
        userId: user.id,
        plan: isPro ? 'pro' : 'free',
        status: 'active',
        startedAt: DateTime.now(),
      );
    }
    if (isPro) {
      _user.isPremium = true;
      _user.subscriptionPlan = 'PRO';
      _saveSubscriptionState();
    }
    _isLoggedIn = true;
    _saveSession();
    _loadUserIsolatedData();
    syncSubscription();
    syncAllDataFromCloud();
    notifyListeners();
  }

  Future<void> logout() async {
    ApiService.logAuth('User logout initiated', {'userId': _user.id});
    _isLoggedIn = false;
    _user = UserProfile(
      id: 'u_guest',
      name: 'Guest User',
      contact: '',
      focusScore: 0,
      activeStreak: 0,
      isPremium: false,
      subscriptionPlan: 'FREE',
    );
    _subscription = UserSubscription.defaultFree('u_guest');
    _deletedItemIds = {};
    _habits = [];
    _todoTasks = [];
    _organizeTasks = [];
    _priorityMatrixTasks = [];
    _calendarEvents = [];
    _notifications = [];
    _expenses = [];
    _subjects = [];
    _studyItems = [];
    _studyUnits = [];
    _studyTopics = [];
    _journalEntries = [];
    _careerNodes = [];
    await TaskReminderService().clearAllReminders();
    await ApiService.clearSession();
    await AuthApiService.clearSession();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('saved_session_user');
      await prefs.remove('saved_session_token');
      await prefs.remove('wrindha_auth_token');
      await prefs.remove('wrindha_auth_user');
      await prefs.remove('wrindha_secure_jwt_token');
      await prefs.remove('wrindha_secure_user_profile');
    } catch (_) {}
    notifyListeners();
  }
  // ---------------------------------------------------------------------------
  // 1. Habits (Personal Growth & Habit Tracker)
  // ---------------------------------------------------------------------------
  List<Habit> _habits = [];
  List<Habit> get habits => _habits;

  DateTime _selectedHabitDate = DateTime.now();
  DateTime get selectedHabitDate => _selectedHabitDate;

  String get selectedHabitDateStr =>
      '${_selectedHabitDate.year}-${_selectedHabitDate.month.toString().padLeft(2, '0')}-${_selectedHabitDate.day.toString().padLeft(2, '0')}';

  void setSelectedHabitDate(DateTime date) {
    _selectedHabitDate = date;
    notifyListeners();
  }

  // Habits scheduled for the currently selected date
  List<Habit> get scheduledHabitsForSelectedDate =>
      _habits.where((h) => h.status != 'archived' && h.isScheduledForDate(_selectedHabitDate)).toList();

  int get completedHabitsCountForSelectedDate {
    final dateStr = selectedHabitDateStr;
    return _habits.where((h) => h.status != 'archived' && h.isScheduledForDate(_selectedHabitDate) && h.isCompletedOnDate(dateStr)).length;
  }

  double get habitProgressForSelectedDate {
    final scheduled = scheduledHabitsForSelectedDate;
    if (scheduled.isEmpty) return 0.0;
    return completedHabitsCountForSelectedDate / scheduled.length;
  }

  // Centralized Plan Limits (Max 2 for Free, Unlimited for Pro)
  bool get canAddHabit =>
      FeatureAccessService.canCreateHabit(currentHabitCount: _habits.where((h) => h.status == 'active').length, plan: currentPlan);

  int get maxHabits => FeatureAccessService.getHabitLimit(currentPlan);

  int get remainingHabitSlots =>
      FeatureAccessService.getRemainingHabitSlots(currentCount: _habits.where((h) => h.status == 'active').length, plan: currentPlan);

  void addHabit(Habit habit) {
    _deletedItemIds.remove(habit.id);
    _deletedItemIds.remove(ApiService.ensureUuid(habit.id));
    _saveDeletedItemIds();
    _habits.add(habit);
    _saveHabits();
    _recalculateMetrics();
    notifyListeners();
    ApiService.createHabitOnBackend(habit);
  }

  void editHabit(
    String id, {
    required String title,
    required String category,
    required String frequency,
    required List<int> selectedDays,
    String description = '',
    int colorHex = 0xFF10B981,
    String iconName = 'repeat',
  }) {
    final idx = _habits.indexWhere((h) => h.id == id);
    if (idx != -1) {
      _habits[idx].title = title;
      _habits[idx].category = category;
      _habits[idx].frequency = frequency;
      _habits[idx].selectedDays = selectedDays;
      _habits[idx].description = description;
      _habits[idx].colorHex = colorHex;
      _habits[idx].iconName = iconName;
      _saveHabits();
      notifyListeners();
      ApiService.updateHabitOnBackend(_habits[idx]);
    }
  }

  void pauseHabit(String id) {
    final idx = _habits.indexWhere((h) => h.id == id);
    if (idx != -1) {
      _habits[idx].status = 'paused';
      _saveHabits();
      notifyListeners();
      ApiService.updateHabitStatusOnBackend(id, 'paused');
    }
  }

  void resumeHabit(String id) {
    final idx = _habits.indexWhere((h) => h.id == id);
    if (idx != -1) {
      _habits[idx].status = 'active';
      _habits[idx].recalculateStreaks(DateTime.now());
      _saveHabits();
      notifyListeners();
      ApiService.updateHabitStatusOnBackend(id, 'active');
    }
  }

  void toggleHabit(String id, {DateTime? targetDate}) {
    final date = targetDate ?? _selectedHabitDate;
    final dateStr = '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

    final idx = _habits.indexWhere((h) => h.id == id);
    if (idx != -1) {
      final habit = _habits[idx];
      final isCurrentlyCompleted = habit.isCompletedOnDate(dateStr);

      if (isCurrentlyCompleted) {
        habit.completionHistory.removeWhere((d) => d.trim().split('T')[0].split(' ')[0] == dateStr);
      } else {
        habit.completionHistory.removeWhere((d) => d.trim().split('T')[0].split(' ')[0] == dateStr);
        habit.completionHistory.add(dateStr);
      }

      habit.recalculateStreaks(DateTime.now());
      _saveHabits();
      _recalculateMetrics();
      notifyListeners();

      ApiService.toggleHabitCompletionOnBackend(
        id,
        date: dateStr,
        isCompleted: !isCurrentlyCompleted,
      );
    }
  }

  Future<void> deleteHabit(String id) async {
    final idx = _habits.indexWhere((h) => h.id == id);
    String? title;
    if (idx != -1) {
      title = _habits[idx].title;
    }
    _deletedItemIds.add(id);
    _saveDeletedItemIds();
    _habits.removeWhere((h) => h.id == id);
    _saveHabits();
    _recalculateMetrics();
    notifyListeners();
    await ApiService.deleteHabitOnBackend(id, habitTitle: title);
  }

  // ---------------------------------------------------------------------------
  // 2. Studies & Academic Organizer
  // ---------------------------------------------------------------------------
  List<StudySubject> _subjects = [];
  List<StudySubject> get subjects => _subjects;

  // Centralized Plan Limits for Subjects
  bool get canAddSubject =>
      FeatureAccessService.canCreateSubject(currentSubjectCount: _subjects.length, plan: currentPlan);

  int get maxSubjects => FeatureAccessService.getSubjectLimit(currentPlan);

  int get remainingSubjectSlots =>
      FeatureAccessService.getRemainingSubjectSlots(currentCount: _subjects.length, plan: currentPlan);

  void addSubject(StudySubject subject) {
    _subjects.add(subject);
    _saveSubjects();
    notifyListeners();
    ApiService.createSubjectOnBackend(subject);
  }

  void editSubject(String id, String name, String code, int colorHex) {
    final idx = _subjects.indexWhere((s) => s.id == id);
    if (idx != -1) {
      _subjects[idx].name = name;
      _subjects[idx].code = code;
      _subjects[idx].colorHex = colorHex;
      _saveSubjects();
      notifyListeners();
      ApiService.updateSubjectOnBackend(_subjects[idx]);
    }
  }

  Future<void> deleteSubject(String id) async {
    _deletedItemIds.add(id);
    for (var i in _studyItems.where((item) => item.subjectId == id)) {
      _deletedItemIds.add(i.id);
      TaskReminderService().cancelStudyReminders(i.id);
    }
    final childUnits = _studyUnits.where((u) => u.subjectId == id || u.subjectId.toLowerCase() == id.toLowerCase()).toList();
    for (var u in childUnits) {
      _deletedItemIds.add(u.id);
      for (var t in _studyTopics.where((t) => t.unitId == u.id)) {
        _deletedItemIds.add(t.id);
      }
    }
    _saveDeletedItemIds();
    _subjects.removeWhere((s) => s.id == id);
    _studyItems.removeWhere((item) => item.subjectId == id);
    _studyUnits.removeWhere((u) => u.subjectId == id || u.subjectId.toLowerCase() == id.toLowerCase());
    _saveSubjects();
    _saveStudyItems();
    _saveStudyUnits();
    _saveStudyTopics();
    notifyListeners();
    await ApiService.deleteSubjectOnBackend(id);
  }

  List<StudyItem> _studyItems = [];
  List<StudyItem> get studyItems => _studyItems;

  void addStudyItem(StudyItem item, {DateTime? customReminderAt}) {
    _studyItems.add(item);
    _updateSubjectProgress(item.subjectId);
    _saveStudyItems();
    TaskReminderService().scheduleStudyReminders(
      item,
      customReminderAt: customReminderAt,
      updateCustomReminder: customReminderAt != null,
    );
    notifyListeners();
    ApiService.createStudyItemOnBackend(item);
  }

  void editStudyItem(
    String id, {
    required String title,
    required String type,
    required String subjectId,
    required String subjectName,
    required DateTime dueDate,
    DateTime? customReminderAt,
    bool updateCustomReminder = false,
  }) {
    final idx = _studyItems.indexWhere((item) => item.id == id);
    if (idx != -1) {
      final oldSubjectId = _studyItems[idx].subjectId;
      _studyItems[idx].title = title;
      _studyItems[idx].type = type;
      _studyItems[idx].subjectId = subjectId;
      _studyItems[idx].subjectName = subjectName;
      _studyItems[idx].dueDate = dueDate;
      if (oldSubjectId != subjectId) {
        _updateSubjectProgress(oldSubjectId);
      }
      _updateSubjectProgress(subjectId);
      _saveStudyItems();
      TaskReminderService().scheduleStudyReminders(
        _studyItems[idx],
        customReminderAt: customReminderAt,
        updateCustomReminder: updateCustomReminder,
      );
      notifyListeners();
      ApiService.updateStudyItemOnBackend(_studyItems[idx]);
    }
  }

  void toggleStudyItem(String id) {
    final idx = _studyItems.indexWhere((item) => item.id == id);
    if (idx != -1) {
      _studyItems[idx].isCompleted = !_studyItems[idx].isCompleted;
      _updateSubjectProgress(_studyItems[idx].subjectId);
      _saveStudyItems();
      if (_studyItems[idx].isCompleted) {
        TaskReminderService().cancelStudyReminders(id, removeCustomReminder: false);
      } else {
        TaskReminderService().scheduleStudyReminders(_studyItems[idx]);
      }
      notifyListeners();
      ApiService.updateStudyItemOnBackend(_studyItems[idx]);
    }
  }

  Future<void> deleteStudyItem(String id) async {
    final idx = _studyItems.indexWhere((item) => item.id == id);
    _deletedItemIds.add(id);
    _saveDeletedItemIds();
    TaskReminderService().cancelStudyReminders(id);
    if (idx != -1) {
      final subId = _studyItems[idx].subjectId;
      _studyItems.removeAt(idx);
      _updateSubjectProgress(subId);
      _saveStudyItems();
      notifyListeners();
    }
    await ApiService.deleteStudyItemOnBackend(id);
  }

  void _updateSubjectProgress(String subjectIdOrName) {
    final cleanId = subjectIdOrName.trim().toLowerCase();
    final subIdx = _subjects.indexWhere((s) =>
        s.id.trim().toLowerCase() == cleanId ||
        s.name.trim().toLowerCase() == cleanId);
    if (subIdx != -1) {
      final sId = _subjects[subIdx].id.trim().toLowerCase();
      final sName = _subjects[subIdx].name.trim().toLowerCase();
      final units = _studyUnits.where((u) {
        final uSubId = u.subjectId.trim().toLowerCase();
        return uSubId == sId || uSubId == sName;
      }).toList();

      if (units.isNotEmpty) {
        final allTopics = _studyTopics.where((t) {
          return units.any((u) => _isTopicForUnit(t, u.id, u.title));
        }).toList();

        if (allTopics.isNotEmpty) {
          final completedTopics = allTopics.where((t) => t.isCompleted).length;
          _subjects[subIdx].progress = completedTopics / allTopics.length;
        } else {
          final totalProg = units.fold<double>(0.0, (sum, u) => sum + u.progress);
          _subjects[subIdx].progress = totalProg / units.length;
        }
      } else {
        final items = _studyItems.where((i) {
          final iSubId = i.subjectId.trim().toLowerCase();
          return iSubId == sId || iSubId == sName;
        }).toList();
        if (items.isEmpty) {
          _subjects[subIdx].progress = 0.0;
        } else {
          final completed = items.where((i) => i.isCompleted).length;
          _subjects[subIdx].progress = completed / items.length;
        }
      }
      _saveSubjects();
    }
  }

  // UNITS & TOPICS
  List<StudyUnit> _studyUnits = [];
  List<StudyUnit> get studyUnits => _studyUnits;

  List<StudyUnit> getUnitsForSubject(String subjectIdOrName) {
    final clean = subjectIdOrName.trim().toLowerCase();
    final matchingIds = _subjects
        .where((s) => s.id.trim().toLowerCase() == clean || s.name.trim().toLowerCase() == clean)
        .map((s) => s.id.toLowerCase())
        .toSet();
    final matchingNames = _subjects
        .where((s) => s.id.trim().toLowerCase() == clean || s.name.trim().toLowerCase() == clean)
        .map((s) => s.name.toLowerCase())
        .toSet();

    return _studyUnits.where((u) {
      final uSub = u.subjectId.trim().toLowerCase();
      if (uSub == clean || matchingIds.contains(uSub) || matchingNames.contains(uSub)) return true;
      if (clean.isNotEmpty && ApiService.ensureUuid(uSub).toLowerCase() == ApiService.ensureUuid(clean).toLowerCase()) return true;
      return matchingIds.any((mid) => ApiService.ensureUuid(mid).toLowerCase() == ApiService.ensureUuid(uSub).toLowerCase());
    }).toList();
  }

  List<StudyTopic> _studyTopics = [];
  List<StudyTopic> get studyTopics => _studyTopics;

  bool _isTopicForUnit(StudyTopic topic, String unitId, String unitTitle) {
    final tUnit = topic.unitId.trim().toLowerCase();
    final uId = unitId.trim().toLowerCase();
    final uTitle = unitTitle.trim().toLowerCase();
    if (tUnit.isEmpty) return false;
    if (tUnit == uId || tUnit == uTitle) return true;
    if (uId.isNotEmpty && ApiService.ensureUuid(uId).toLowerCase() == ApiService.ensureUuid(tUnit).toLowerCase()) return true;
    if (uTitle.isNotEmpty && ApiService.ensureUuid(uTitle).toLowerCase() == ApiService.ensureUuid(tUnit).toLowerCase()) return true;

    // Direct parent unit lookup in _studyUnits list
    final parentUnit = _studyUnits.where((u) =>
      u.id.trim().toLowerCase() == tUnit ||
      u.title.trim().toLowerCase() == tUnit ||
      (u.id.isNotEmpty && ApiService.ensureUuid(u.id).toLowerCase() == ApiService.ensureUuid(tUnit).toLowerCase()) ||
      (u.title.isNotEmpty && ApiService.ensureUuid(u.title).toLowerCase() == ApiService.ensureUuid(tUnit).toLowerCase())
    ).firstOrNull;

    if (parentUnit != null) {
      if (parentUnit.id.trim().toLowerCase() == uId || parentUnit.title.trim().toLowerCase() == uTitle) return true;
      if (uId.isNotEmpty && ApiService.ensureUuid(uId).toLowerCase() == ApiService.ensureUuid(parentUnit.id).toLowerCase()) return true;
      if (uTitle.isNotEmpty && ApiService.ensureUuid(uTitle).toLowerCase() == ApiService.ensureUuid(parentUnit.title).toLowerCase()) return true;
    }

    // Normalized alphanumeric match (ignores punctuation/spacing differences like "Unit 1: Intro" vs "Unit 1 - Intro")
    final normT = tUnit.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '');
    final normU = uTitle.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '');
    if (normT.isNotEmpty && normT == normU) return true;

    // Fallback: If topic has subjectId and the subject has only 1 unit
    if (topic.subjectId.isNotEmpty) {
      final cleanSub = topic.subjectId.trim().toLowerCase();
      final unitsInSub = _studyUnits.where((u) =>
        u.subjectId.trim().toLowerCase() == cleanSub ||
        (u.subjectId.isNotEmpty && ApiService.ensureUuid(u.subjectId).toLowerCase() == ApiService.ensureUuid(cleanSub).toLowerCase())
      ).toList();
      if (unitsInSub.length == 1) {
        final singleUnit = unitsInSub.first;
        if (singleUnit.id.trim().toLowerCase() == uId || singleUnit.title.trim().toLowerCase() == uTitle) return true;
      }
    }

    return false;
  }

  List<StudyTopic> getTopicsForUnit(String unitIdOrTitle) {
    final clean = unitIdOrTitle.trim().toLowerCase();
    if (clean.isEmpty) return [];

    final unitMatch = _studyUnits.where((u) =>
      u.id.trim().toLowerCase() == clean ||
      u.title.trim().toLowerCase() == clean ||
      (u.id.isNotEmpty && ApiService.ensureUuid(u.id).toLowerCase() == ApiService.ensureUuid(clean).toLowerCase()) ||
      (u.title.isNotEmpty && ApiService.ensureUuid(u.title).toLowerCase() == ApiService.ensureUuid(clean).toLowerCase())
    ).firstOrNull;

    final targetId = unitMatch != null ? unitMatch.id : unitIdOrTitle;
    final targetTitle = unitMatch != null ? unitMatch.title : unitIdOrTitle;

    return _studyTopics.where((t) => _isTopicForUnit(t, targetId, targetTitle)).toList();
  }

  double getUnitProgress(StudyUnit unit) {
    final topics = getTopicsForUnit(unit.id.isNotEmpty ? unit.id : unit.title);
    if (topics.isNotEmpty) {
      final completed = topics.where((t) => t.isCompleted).length;
      final calc = completed / topics.length;
      // Auto-heal unit model in memory if it diverged
      if ((unit.progress - calc).abs() > 0.001 || unit.isCompleted != (calc >= 1.0)) {
        unit.progress = calc;
        unit.isCompleted = calc >= 1.0;
        _saveStudyUnits();
      }
      return calc;
    }
    return unit.isCompleted ? 1.0 : unit.progress;
  }

  void addStudyUnit(StudyUnit unit) {
    _deletedItemIds.remove(unit.id);
    _deletedItemIds.remove(unit.title.trim().toLowerCase());
    _saveDeletedItemIds();
    _studyUnits.add(unit);
    _updateSubjectProgress(unit.subjectId);
    _saveStudyUnits();
    notifyListeners();
    ApiService.createStudyUnitOnBackend(unit);
  }

  void updateStudyUnit(String unitId, String title, String description) {
    final idx = _studyUnits.indexWhere((u) => u.id == unitId);
    if (idx != -1) {
      _studyUnits[idx].title = title;
      _studyUnits[idx].description = description;
      _saveStudyUnits();
      notifyListeners();
      ApiService.createStudyUnitOnBackend(_studyUnits[idx]);
    }
  }

  void markUnit100Percent(String unitId) {
    final idx = _studyUnits.indexWhere((u) => u.id == unitId);
    if (idx != -1) {
      _studyUnits[idx].progress = 1.0;
      _studyUnits[idx].isCompleted = true;
      for (var t in _studyTopics.where((t) => _isTopicForUnit(t, _studyUnits[idx].id, _studyUnits[idx].title))) {
        t.isCompleted = true;
        ApiService.toggleStudyTopicOnBackend(t.id);
      }
      _updateSubjectProgress(_studyUnits[idx].subjectId);
      _saveStudyUnits();
      _saveStudyTopics();
      notifyListeners();
      ApiService.createStudyUnitOnBackend(_studyUnits[idx]);
    }
  }

  Future<void> deleteStudyUnit(String unitId) async {
    final idx = _studyUnits.indexWhere((u) => u.id == unitId);
    String? title;
    if (idx != -1) {
      title = _studyUnits[idx].title;
    }
    _deletedItemIds.add(unitId);
    for (var t in _studyTopics.where((t) => t.unitId == unitId)) {
      _deletedItemIds.add(t.id);
    }
    _saveDeletedItemIds();
    String? subjectId;
    if (idx != -1) {
      subjectId = _studyUnits[idx].subjectId;
    }
    _studyUnits.removeWhere((u) => u.id == unitId);
    _studyTopics.removeWhere((t) => t.unitId == unitId);
    if (subjectId != null && subjectId.isNotEmpty) {
      _updateSubjectProgress(subjectId);
    }
    _saveStudyUnits();
    _saveStudyTopics();
    notifyListeners();
    await ApiService.deleteStudyUnitOnBackend(unitId, unitTitle: title);
  }

  void addStudyTopic(StudyTopic topic) {
    _deletedItemIds.remove(topic.id);
    _deletedItemIds.remove(ApiService.ensureUuid(topic.id));
    _saveDeletedItemIds();
    _studyTopics.add(topic);
    _updateUnitProgress(topic.unitId);
    _saveStudyTopics();
    notifyListeners();
    ApiService.createStudyTopicOnBackend(topic);
  }

  void updateStudyTopic(String topicId, String title) {
    final idx = _studyTopics.indexWhere((t) => t.id == topicId || ApiService.ensureUuid(t.id) == ApiService.ensureUuid(topicId));
    if (idx != -1) {
      _studyTopics[idx].title = title;
      _saveStudyTopics();
      notifyListeners();
      ApiService.createStudyTopicOnBackend(_studyTopics[idx]);
    }
  }

  void toggleStudyTopic(String topicId) {
    final idx = _studyTopics.indexWhere((t) => t.id == topicId || ApiService.ensureUuid(t.id) == ApiService.ensureUuid(topicId));
    if (idx != -1) {
      _studyTopics[idx].isCompleted = !_studyTopics[idx].isCompleted;
      _updateUnitProgress(_studyTopics[idx].unitId);
      _saveStudyTopics();
      notifyListeners();
      ApiService.toggleStudyTopicOnBackend(topicId);
    }
  }

  Future<void> deleteStudyTopic(String topicId) async {
    final idx = _studyTopics.indexWhere((t) => t.id == topicId || ApiService.ensureUuid(t.id) == ApiService.ensureUuid(topicId));
    if (idx != -1) {
      final unitId = _studyTopics[idx].unitId;
      _deletedItemIds.add(_studyTopics[idx].id);
      _deletedItemIds.add(ApiService.ensureUuid(_studyTopics[idx].id));
      _saveDeletedItemIds();
      _studyTopics.removeAt(idx);
      _updateUnitProgress(unitId);
      _saveStudyTopics();
      notifyListeners();
    }
    await ApiService.deleteStudyTopicOnBackend(topicId);
  }

  void _updateUnitProgress(String unitIdOrTitle) {
    final clean = unitIdOrTitle.trim().toLowerCase();
    if (clean.isEmpty) return;

    final unitIdx = _studyUnits.indexWhere((u) =>
      u.id.trim().toLowerCase() == clean ||
      u.title.trim().toLowerCase() == clean ||
      (u.id.isNotEmpty && ApiService.ensureUuid(u.id).toLowerCase() == ApiService.ensureUuid(clean).toLowerCase()) ||
      (u.title.isNotEmpty && ApiService.ensureUuid(u.title).toLowerCase() == ApiService.ensureUuid(clean).toLowerCase())
    );

    if (unitIdx != -1) {
      final u = _studyUnits[unitIdx];
      final topics = _studyTopics.where((t) => _isTopicForUnit(t, u.id, u.title)).toList();
      if (topics.isEmpty) {
        _studyUnits[unitIdx].progress = _studyUnits[unitIdx].isCompleted ? 1.0 : _studyUnits[unitIdx].progress;
      } else {
        final completed = topics.where((t) => t.isCompleted).length;
        _studyUnits[unitIdx].progress = completed / topics.length;
        _studyUnits[unitIdx].isCompleted = completed == topics.length;
      }
      _saveStudyUnits();
      _updateSubjectProgress(_studyUnits[unitIdx].subjectId);
      notifyListeners();
      ApiService.createStudyUnitOnBackend(_studyUnits[unitIdx]);
    }
  }

  // ---------------------------------------------------------------------------
  // 3. Journal / Notes (Diary Experience)
  // ---------------------------------------------------------------------------
  List<JournalEntry> _journalEntries = [];
  List<JournalEntry> get journalEntries => _journalEntries;

  void addJournalEntry(JournalEntry entry) {
    _deletedItemIds.remove(entry.id);
    _deletedItemIds.remove(ApiService.ensureUuid(entry.id));
    _saveDeletedItemIds();
    _journalEntries.insert(0, entry);
    _saveJournalEntries();
    notifyListeners();
    ApiService.createJournalEntryOnBackend(entry);
  }

  void updateJournalEntry(JournalEntry entry) {
    final idx = _journalEntries.indexWhere((j) => j.id == entry.id);
    if (idx != -1) {
      _journalEntries[idx] = entry;
      _saveJournalEntries();
      notifyListeners();
      ApiService.updateJournalEntryOnBackend(entry);
    }
  }

  Future<void> deleteJournalEntry(String id) async {
    final idx = _journalEntries.indexWhere((j) => j.id == id);
    String? title;
    if (idx != -1) {
      title = _journalEntries[idx].title;
    }
    _deletedItemIds.add(id);
    _saveDeletedItemIds();
    _journalEntries.removeWhere((j) => j.id == id);
    _saveJournalEntries();
    notifyListeners();
    await ApiService.deleteJournalEntryOnBackend(id, entryTitle: title);
  }

  // ---------------------------------------------------------------------------
  // 4. Career Roadmap (Floating & Flexible)
  // ---------------------------------------------------------------------------
  List<CareerRoadmapNode> _careerNodes = [];
  List<CareerRoadmapNode> get careerNodes => _careerNodes;
  List<CareerRoadmapNode> get careerRoadmap => _careerNodes;

  void addCareerNode(CareerRoadmapNode node) {
    _deletedItemIds.remove(node.id);
    _deletedItemIds.remove(ApiService.ensureUuid(node.id));
    _saveDeletedItemIds();
    _careerNodes.add(node);
    _saveCareerNodes();
    notifyListeners();
    ApiService.createCareerNodeOnBackend(node);
  }

  void toggleCareerNode(String id) {
    final idx = _careerNodes.indexWhere((n) => n.id == id);
    if (idx != -1) {
      _careerNodes[idx].isCompleted = !_careerNodes[idx].isCompleted;
      _careerNodes[idx].updatedAt = DateTime.now();
      _saveCareerNodes();
      notifyListeners();
      ApiService.updateCareerNodeOnBackend(_careerNodes[idx]);
    }
  }

  void updateCareerNode(CareerRoadmapNode node) {
    final idx = _careerNodes.indexWhere((n) => n.id == node.id);
    if (idx != -1) {
      node.updatedAt = DateTime.now();
      _careerNodes[idx] = node;
      _saveCareerNodes();
      notifyListeners();
      ApiService.updateCareerNodeOnBackend(node);
    }
  }

  void clearPredefinedNodes() {
    const predefinedTitles = {
      'Entry Level Goal',
      'Core Technical Skills',
      'Portfolio Projects',
      'System Architecture',
      'Engineering Leadership',
      'Senior Offer Target',
    };
    final initialCount = _careerNodes.length;
    _careerNodes.removeWhere((n) => predefinedTitles.contains(n.title));
    if (_careerNodes.length != initialCount) {
      _saveCareerNodes();
      notifyListeners();
    }
  }

  Future<void> deleteCareerNode(String id) async {
    final idx = _careerNodes.indexWhere((n) => n.id == id);
    String? title;
    if (idx != -1) {
      title = _careerNodes[idx].title;
    }
    _deletedItemIds.add(id);
    _saveDeletedItemIds();
    _careerNodes.removeWhere((n) => n.id == id);
    _saveCareerNodes();
    notifyListeners();
    await ApiService.deleteCareerNodeOnBackend(id, nodeTitle: title);
  }

  // ---------------------------------------------------------------------------
  // 5. Tasks (To-Do, Organize Matrix, Priority Matrix - 100% Isolated)
  // ---------------------------------------------------------------------------
  List<Task> _todoTasks = [];
  List<Task> get todoTasks => _todoTasks;
  List<Task> get tasks => _todoTasks; // Compatibility getter returns To-Do tasks
  List<Task> get _tasks => _todoTasks;
  set _tasks(List<Task> val) => _todoTasks = val;

  void rescheduleOverdueTasksToTomorrow() {
    final overdue = _todoTasks.where((t) => !t.isCompleted && t.dueDateLabel != 'Today').toList();
    for (final t in overdue) {
      t.dueDateLabel = 'Tomorrow';
      t.dueDate = DateTime.now().add(const Duration(days: 1));
      TaskReminderService().scheduleTaskReminders(t, entityType: ReminderModule.todo);
      ApiService.createTaskOnBackend(t);
    }
    _saveTasks();
    notifyListeners();
  }

  List<Task> _organizeTasks = [];
  List<Task> get organizeTasks => _organizeTasks;

  List<Task> _priorityMatrixTasks = [];
  List<Task> get priorityMatrixTasks => _priorityMatrixTasks;

  List<CalendarEvent> _calendarEvents = [];
  List<CalendarEvent> get calendarEvents => _calendarEvents;

  List<AppNotification> _notifications = [];
  List<AppNotification> get notifications => _notifications;

  List<ExpenseTransaction> _expenses = [];
  List<ExpenseTransaction> get expenses => _expenses;

  List<ReferralActivity> _referralActivities = [];
  List<ReferralActivity> get referralActivities => _referralActivities;

  DateTime _selectedDate = DateTime.now();
  DateTime get selectedDate => _selectedDate;

  String _notificationFilter = 'RECENT';
  String get notificationFilter => _notificationFilter;

  double _monthlyBudget = 10000.0;
  double get monthlyBudget => _monthlyBudget;

  // Financial Summary Getters
  double get totalExpenses => _expenses
      .where((e) => !e.isIncome)
      .fold(0.0, (sum, item) => sum + item.amount);

  double get totalIncome => _expenses
      .where((e) => e.isIncome)
      .fold(0.0, (sum, item) => sum + item.amount);

  double get availableBalance => _monthlyBudget + totalIncome - totalExpenses;

  // Date Restriction Validation (allows previous dates, today, and future dates)
  bool isDateAllowedForCreation(DateTime date) {
    return true;
  }

  Future<void> setAuthenticatedSession({
    required Map<String, dynamic> userMap,
    required String token,
  }) async {
    _isLoggedIn = true;
    _user = UserProfile.fromJson(userMap);
    _user.token = token;
    final isPro = _user.isPremium || _user.subscriptionPlan.toUpperCase() == 'PRO';

    _subscription = UserSubscription(
      id: 'sub_${_user.id}',
      userId: _user.id,
      plan: isPro ? 'pro' : 'free',
      status: 'active',
      startedAt: DateTime.now(),
    );
    await _saveSession();
    await _loadUserIsolatedData();
    syncSubscription();
    syncAllDataFromCloud();
    notifyListeners();
  }

  void login(
    String name,
    String contact, {
    String? id,
    String? token,
    String? refCode,
    String? username,
    String? email,
    bool isPremium = false,
    String subscriptionPlan = 'FREE',
    String? referralCode,
  }) {
    _isLoggedIn = true;
    final isPro = isPremium || subscriptionPlan.toUpperCase() == 'PRO' || subscriptionPlan.toUpperCase() == 'PREMIUM';
    final resolvedUsername = username ?? (name.isNotEmpty && name != 'Student User' ? name.toLowerCase().replaceAll(' ', '_') : (contact.contains('@') ? contact.split('@')[0] : 'user'));
    final resolvedName = (name.isNotEmpty && name != 'Student User' && name != 'Alex Johnson')
        ? name
        : (resolvedUsername.isNotEmpty && resolvedUsername != 'user' ? resolvedUsername : (contact.contains('@') ? contact.split('@')[0] : 'User'));

    _user = UserProfile(
      id: id ?? 'u_1',
      username: resolvedUsername,
      email: email ?? contact,
      name: resolvedName,
      contact: contact,
      focusScore: 0,
      activeStreak: 0,
      isPremium: isPro,
      subscriptionPlan: isPro ? 'PRO' : 'FREE',
      token: token,
      referralCode: referralCode ?? 'WRINDHA',
      referredByCode: refCode,
    );
    _subscription = UserSubscription(
      id: 'sub_${_user.id}',
      userId: _user.id,
      plan: isPro ? 'pro' : 'free',
      status: 'active',
      startedAt: DateTime.now(),
    );
    if (refCode != null && refCode.trim().isNotEmpty) {
      applyReferralCode(refCode.trim());
    }
    _saveSession();
    _loadUserIsolatedData();
    syncSubscription();
    syncAllDataFromCloud();
    notifyListeners();
  }

  void loginWithUser(UserProfile user, [String? token]) {
    _isLoggedIn = true;
    _user = user;
    if (token != null) _user.token = token;
    _saveSession();
    _loadUserIsolatedData();
    syncSubscription();
    syncAllDataFromCloud();
    notifyListeners();
  }

  void editCalendarEvent(
    String id,
    String title,
    String description,
    String location,
    String type, [
    DateTime? startTime,
    DateTime? endTime,
    DateTime? customReminderAt,
    bool updateCustomReminder = false,
  ]) {
    final index = _calendarEvents.indexWhere((e) => e.id == id);
    if (index != -1) {
      final existing = _calendarEvents[index];
      _calendarEvents[index] = CalendarEvent(
        id: id,
        title: title,
        description: description,
        location: location,
        type: type,
        startTime: startTime ?? existing.startTime,
        endTime: endTime ?? existing.endTime,
        isCompleted: existing.isCompleted,
        updatedAt: DateTime.now(),
      );
      _saveEvents();
      TaskReminderService().scheduleEventReminders(
        _calendarEvents[index],
        customReminderAt: customReminderAt,
        updateCustomReminder: updateCustomReminder,
      );
      notifyListeners();
      ApiService.updateCalendarEventOnBackend(_calendarEvents[index]);
    }
  }

  void signup(String name, String contact, {String? id, String? token, String? refCode, String? username, String? email}) {
    _isLoggedIn = true;
    final resolvedUsername = username ?? (name.isNotEmpty && name != 'Student User' ? name.toLowerCase().replaceAll(' ', '_') : (contact.contains('@') ? contact.split('@')[0] : 'user'));
    final resolvedName = (name.isNotEmpty && name != 'Student User' && name != 'Alex Johnson')
        ? name
        : (resolvedUsername.isNotEmpty && resolvedUsername != 'user' ? resolvedUsername : (contact.contains('@') ? contact.split('@')[0] : 'User'));

    _user = UserProfile(
      id: id ?? 'u_1',
      username: resolvedUsername,
      email: email ?? contact,
      name: resolvedName,
      contact: contact,
      focusScore: 0,
      activeStreak: 0,
      isPremium: false,
      token: token,
      referralCode: 'WRINDHA${DateTime.now().millisecondsSinceEpoch % 10000}',
      referredByCode: refCode,
    );
    if (refCode != null && refCode.trim().isNotEmpty) {
      applyReferralCode(refCode.trim());
    }
    _saveSession();
    notifyListeners();
  }

  Future<void> _saveSession() async {
    final prefs = await SharedPreferences.getInstance();
    final userJson = jsonEncode(_user.toJson());
    await prefs.setString('saved_session_user', userJson);
    await prefs.setString('wrindha_auth_user', userJson);
    await prefs.setString('wrindha_secure_user_profile', userJson);
    if (_user.token != null && _user.token!.isNotEmpty) {
      await prefs.setString('saved_session_token', _user.token!);
      await prefs.setString('wrindha_auth_token', _user.token!);
      await prefs.setString('wrindha_secure_jwt_token', _user.token!);
      await AuthApiService.saveSessionToken(_user.token!);
    }
    await AuthApiService.saveCachedUser(_user.toJson());
  }

  Future<Map<String, dynamic>> deleteAccount() async {
    // 1. Send authenticated delete request to backend
    final result = await ApiService.deleteAccount(
      userId: _user.id,
      contact: _user.contact,
      token: _user.token,
    );

    // 2. Clear local storage persistence for user data and all session tokens
    await ApiService.clearSession();
    await AuthApiService.clearSession();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('saved_tasks');
    await prefs.remove('saved_events');
    await prefs.remove('saved_notifications');
    await prefs.remove('saved_monthly_budget');
    await prefs.remove('saved_expenses');
    await prefs.remove('saved_referrals');

    // 3. Reset in-memory state
    _tasks = [];
    _calendarEvents = [];
    _notifications = [];
    _expenses = [];
    _monthlyBudget = 10000.0;
    _user = UserProfile(
      id: 'u_1',
      name: 'User',
      username: 'user',
      contact: '',
      focusScore: 0,
      activeStreak: 0,
      isPremium: false,
    );
    _isLoggedIn = false;

    await TaskReminderService().clearAllReminders();
    notifyListeners();
    return result;
  }

  void setNotificationFilter(String filter) {
    _notificationFilter = filter;
    notifyListeners();
  }

  void setSelectedDate(DateTime date) {
    _selectedDate = date;
    notifyListeners();
  }

  Future<void> editMonthlyBudget(double amount) async {
    _monthlyBudget = amount;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble('saved_monthly_budget', amount);
    notifyListeners();
  }

  // Expense Operations
  void addExpense(
    String title,
    String category,
    double amount, {
    bool isIncome = false,
    String paymentMethod = 'UPI',
  }) {
    if (amount <= 0) return;
    final newExp = ExpenseTransaction(
      id: generateUuidV4(),
      title: title.trim().isEmpty ? category : title.trim(),
      category: category,
      amount: amount,
      isIncome: isIncome,
      date: DateTime.now(),
      paymentMethod: paymentMethod,
    );
    _expenses.insert(0, newExp);
    _saveExpenses();
    notifyListeners();
    ApiService.createExpenseOnBackend(newExp);
  }

  void editExpense({
    required String id,
    required String title,
    required String category,
    required double amount,
    bool isIncome = false,
    String paymentMethod = 'UPI',
    DateTime? date,
  }) {
    if (amount <= 0) return;
    final index = _expenses.indexWhere((e) => e.id == id);
    if (index != -1) {
      _expenses[index] = ExpenseTransaction(
        id: id,
        title: title.trim().isEmpty ? category : title.trim(),
        category: category,
        amount: amount,
        isIncome: isIncome,
        date: date ?? _expenses[index].date,
        paymentMethod: paymentMethod,
      );
      _saveExpenses();
      notifyListeners();
      ApiService.updateExpenseOnBackend(_expenses[index]);
    }
  }

  void deleteExpense(String id) {
    _deletedItemIds.add(id);
    _expenses.removeWhere((e) => e.id == id);
    _saveDeletedItemIds();
    _saveExpenses();
    notifyListeners();
    ApiService.deleteExpenseOnBackend(id);
  }

  void applyReferralCode(String code) {
    _user.referredByCode = code;
    notifyListeners();
  }

  Future<void> checkoutSubscription(String plan, double basePrice) async {
    // Direct checkout is not a payment method in the Play Store app.
    // Subscription changes must go through Google Play billing verification.
    debugPrint('[AppProvider] checkoutSubscription ignored: use Google Play billing flow');
  }

  /// Grant Pro access locally after verification
  Future<void> activateProFromVerifiedPurchase({required bool verified}) async {
    if (!verified) return;
    _user.isPremium = true;
    _user.subscriptionPlan = 'PRO';
    _subscription = UserSubscription(
      id: 'sub_pro_${_user.id}',
      userId: _user.id,
      plan: 'pro',
      status: 'active',
      startedAt: DateTime.now(),
      paymentProvider: 'GOOGLE_PLAY',
    );
    await _saveSession();
    await _saveSubscriptionState();
    notifyListeners();
    await syncSubscription();
  }

  Future<void> upgradeToPremium({
    String provider = 'GOOGLE_PLAY',
    String? purchaseToken,
    String? orderId,
    bool verified = false,
  }) async {
    _user.isPremium = true;
    _user.subscriptionPlan = 'PRO';
    _subscription = UserSubscription(
      id: 'sub_pro_${_user.id}',
      userId: _user.id,
      plan: 'pro',
      status: 'active',
      startedAt: DateTime.now(),
      paymentProvider: 'GOOGLE_PLAY',
    );
    await _saveSession();
    await _saveSubscriptionState();
    notifyListeners();
    if (purchaseToken != null && purchaseToken.isNotEmpty) {
      await ApiService.upgradeSubscription(
        provider: provider,
        purchaseToken: purchaseToken,
        orderId: orderId,
      );
    }
    await syncSubscription();
  }

  // Initial Data Setup & Persistence
  Future<void> _initData() async {
    try {
      final prefs = await SharedPreferences.getInstance();

      _monthlyBudget = prefs.getDouble('saved_monthly_budget') ?? 10000.0;

      // 1. Instantly load offline/local user-isolated data so the UI renders immediately without wipe
      await _loadUserIsolatedData();

      // 2. Restore authenticated session from secure storage or local cached storage
      String? storedToken = await AuthApiService.getSessionToken();
      storedToken ??= await ApiService.getSessionToken();
      storedToken ??= prefs.getString('saved_session_token') ??
          prefs.getString('wrindha_auth_token') ??
          prefs.getString('wrindha_secure_jwt_token');

      Map<String, dynamic>? cachedUser = await AuthApiService.getCachedUser();
      cachedUser ??= await ApiService.getSessionUser();
      if (cachedUser == null) {
        final sessionUserJson = prefs.getString('saved_session_user') ??
            prefs.getString('wrindha_auth_user') ??
            prefs.getString('wrindha_secure_user_profile');
        if (sessionUserJson != null && sessionUserJson.isNotEmpty) {
          try {
            cachedUser = jsonDecode(sessionUserJson);
          } catch (_) {}
        }
      }

      if (cachedUser != null &&
          cachedUser['id'] != 'guest_user' &&
          cachedUser['userId'] != 'guest_user') {
        ApiService.logAuth('Restoring authenticated session during startup', {
          'userId': cachedUser['id'] ?? cachedUser['userId'],
        });
        _isLoggedIn = true;
        _user = UserProfile.fromJson(cachedUser);
        if (storedToken != null && storedToken.isNotEmpty && storedToken != 'guest_token') {
          _user.token = storedToken;
        }
        final isPro = _user.isPremium || _user.subscriptionPlan.toUpperCase() == 'PRO';
        _subscription = UserSubscription(
          id: 'sub_${_user.id}',
          userId: _user.id,
          plan: isPro ? 'pro' : 'free',
          status: 'active',
          startedAt: DateTime.now(),
        );
        await _saveSession();
        await _loadUserIsolatedData();
        syncSubscription();
        syncAllDataFromCloud();
      } else if (storedToken != null &&
          storedToken.isNotEmpty &&
          storedToken != 'guest_token') {
        _isLoggedIn = true;
        _user.token = storedToken;
        await _loadUserIsolatedData();
        syncSubscription();
        syncAllDataFromCloud();
      }

      // Load Theme
      final isDark = prefs.getBool('isDarkTheme') ?? prefs.getBool('is_dark_mode') ?? false;
      _themeMode = isDark ? ThemeMode.dark : ThemeMode.light;

      _recalculateMetrics();

      // Auto-restore active purchases if user is logged in on Free plan
      final isCurrentPro = _user.isPremium || _user.subscriptionPlan.toUpperCase() == 'PRO';
      if (_isLoggedIn && !isCurrentPro) {
        BillingService().restorePurchases();
      }

      _isInitialized = true;
      notifyListeners();

      // Reconcile local deadline reminders & drain background FCM alerts safely
      reconcileAllReminders();
      drainQueuedBackgroundNotifications();

      // Pre-fetch Google Play Billing products silently in background on app boot
      BillingService().queryProducts();
    } catch (e) {
      debugPrint('Error loading saved state: $e');
      _isInitialized = true;
      notifyListeners();
      BillingService().queryProducts();
    }
  }

  String? _getPrefWithFallback(SharedPreferences prefs, String keyPrefix) {
    final uid = _user.id;
    final email = _user.email.trim().toLowerCase();
    final username = _user.username.trim().toLowerCase();

    final candidates = [
      if (uid.isNotEmpty && uid != 'u_1') prefs.getString('${keyPrefix}_$uid'),
      if (email.isNotEmpty) prefs.getString('${keyPrefix}_$email'),
      if (username.isNotEmpty) prefs.getString('${keyPrefix}_$username'),
      prefs.getString('${keyPrefix}_u_1'),
      prefs.getString(keyPrefix),
      if (uid == 'u_1') prefs.getString('${keyPrefix}_$uid'),
    ];

    for (final c in candidates) {
      if (c != null && c.trim().isNotEmpty && c.trim() != '[]' && c.trim() != '{}') {
        return c;
      }
    }
    for (final c in candidates) {
      if (c != null) return c;
    }
    return null;
  }

  Future<void> _savePrefWithFallback(String keyPrefix, String encodedData) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (_user.id.isNotEmpty) await prefs.setString('${keyPrefix}_${_user.id}', encodedData);
      if (_user.email.isNotEmpty) await prefs.setString('${keyPrefix}_${_user.email.trim().toLowerCase()}', encodedData);
      if (_user.username.isNotEmpty) await prefs.setString('${keyPrefix}_${_user.username.trim().toLowerCase()}', encodedData);
      await prefs.setString(keyPrefix, encodedData);
    } catch (e) {
      debugPrint('Error saving $keyPrefix: $e');
    }
  }

  Future<void> _loadUserIsolatedData() async {
    final prefs = await SharedPreferences.getInstance();
    final uid = _user.id;
    final email = _user.email.trim().toLowerCase();
    final username = _user.username.trim().toLowerCase();

    // 0. Subscription State Restoration (Multi-key fallback)
    final savedIsPremium = prefs.getBool('saved_is_premium_$uid') ??
        (email.isNotEmpty ? prefs.getBool('saved_is_premium_$email') : null) ??
        prefs.getBool('saved_is_premium_u_1') ??
        prefs.getBool('saved_is_premium');
    final savedSubPlan = prefs.getString('saved_sub_plan_$uid') ??
        (email.isNotEmpty ? prefs.getString('saved_sub_plan_$email') : null) ??
        prefs.getString('saved_sub_plan_u_1') ??
        prefs.getString('saved_sub_plan');
    final savedSubJson = _getPrefWithFallback(prefs, 'saved_user_subscription');

    if (savedIsPremium == true || (savedSubPlan != null && savedSubPlan.toUpperCase() == 'PRO')) {
      _user.isPremium = true;
      _user.subscriptionPlan = 'PRO';
      if (savedSubJson != null) {
        try {
          _subscription = UserSubscription.fromJson(jsonDecode(savedSubJson));
        } catch (_) {
          _subscription = UserSubscription(
            id: 'sub_pro_$uid',
            userId: uid,
            plan: 'pro',
            status: 'active',
            startedAt: DateTime.now(),
          );
        }
      } else {
        _subscription = UserSubscription(
          id: 'sub_pro_$uid',
          userId: uid,
          plan: 'pro',
          status: 'active',
          startedAt: DateTime.now(),
        );
      }
    }

    // 0B. Deleted Item IDs (Strict User-Isolated)
    final deletedList = (uid.isNotEmpty && uid != 'u_1') ? prefs.getStringList('saved_deleted_ids_$uid') :
        (email.isNotEmpty ? prefs.getStringList('saved_deleted_ids_$email') : null);
    if (deletedList != null) {
      _deletedItemIds = deletedList
          .where((id) => _isValidEntityId(id))
          .toSet();
    } else {
      _deletedItemIds = {};
    }

    // 1. Habits
    final habitsJson = _getPrefWithFallback(prefs, 'saved_habits');
    if (habitsJson != null && habitsJson.isNotEmpty) {
      try {
        final List decoded = jsonDecode(habitsJson);
        final parsed = decoded.map((item) => Habit.fromJson(item)).toList();
        if (parsed.isNotEmpty || _habits.isEmpty) {
          _habits = parsed;
        }
      } catch (_) {}
    }

    // 2. To-Do Tasks
    final todoJson = _getPrefWithFallback(prefs, 'saved_todo_tasks') ?? _getPrefWithFallback(prefs, 'saved_tasks');
    if (todoJson != null && todoJson.isNotEmpty) {
      try {
        final List decoded = jsonDecode(todoJson);
        final parsed = decoded.map((item) => Task.fromJson(item)).where((t) => !t.isPriorityMatrixOnly).toList();
        if (parsed.isNotEmpty || _todoTasks.isEmpty) {
          _todoTasks = parsed;
        }
      } catch (_) {}
    }

    // 2B. Organize Your Tasks / Eisenhower Matrix
    final organizeJson = _getPrefWithFallback(prefs, 'saved_organize_tasks');
    if (organizeJson != null && organizeJson.isNotEmpty) {
      try {
        final List decoded = jsonDecode(organizeJson);
        final parsed = decoded.map((item) => Task.fromJson(item)).toList();
        if (parsed.isNotEmpty || _organizeTasks.isEmpty) {
          _organizeTasks = parsed;
        }
      } catch (_) {}
    }

    // 3. Calendar Events
    final eventsJson = _getPrefWithFallback(prefs, 'saved_events');
    if (eventsJson != null && eventsJson.isNotEmpty) {
      try {
        final List decoded = jsonDecode(eventsJson);
        final parsed = decoded.map((item) => CalendarEvent.fromJson(item)).toList();
        if (parsed.isNotEmpty || _calendarEvents.isEmpty) {
          _calendarEvents = parsed;
        }
      } catch (_) {}
    }

    // 4. Expenses
    final expensesJson = _getPrefWithFallback(prefs, 'saved_expenses');
    if (expensesJson != null && expensesJson.isNotEmpty) {
      try {
        final List decoded = jsonDecode(expensesJson);
        final parsed = decoded.map((item) => ExpenseTransaction.fromJson(item)).toList();
        if (parsed.isNotEmpty || _expenses.isEmpty) {
          _expenses = parsed;
        }
      } catch (_) {}
    }

    // 5. Subjects & Studies
    final subjectsJson = _getPrefWithFallback(prefs, 'saved_subjects');
    if (subjectsJson != null && subjectsJson.isNotEmpty) {
      try {
        final List decoded = jsonDecode(subjectsJson);
        final parsed = decoded.map((item) => StudySubject.fromJson(item)).toList();
        if (parsed.isNotEmpty || _subjects.isEmpty) {
          _subjects = parsed;
        }
      } catch (_) {}
    }

    final studyItemsJson = _getPrefWithFallback(prefs, 'saved_study_items');
    if (studyItemsJson != null && studyItemsJson.isNotEmpty) {
      try {
        final List decoded = jsonDecode(studyItemsJson);
        final parsed = decoded.map((item) => StudyItem.fromJson(item)).toList();
        if (parsed.isNotEmpty || _studyItems.isEmpty) {
          _studyItems = parsed;
        }
      } catch (_) {}
    }

    final studyUnitsJson = _getPrefWithFallback(prefs, 'saved_study_units');
    if (studyUnitsJson != null && studyUnitsJson.isNotEmpty) {
      try {
        final List decoded = jsonDecode(studyUnitsJson);
        final parsed = decoded.map((item) => StudyUnit.fromJson(item)).toList();
        if (parsed.isNotEmpty || _studyUnits.isEmpty) {
          _studyUnits = parsed;
        }
      } catch (_) {}
    }

    final studyTopicsJson = _getPrefWithFallback(prefs, 'saved_study_topics');
    if (studyTopicsJson != null && studyTopicsJson.isNotEmpty) {
      try {
        final List decoded = jsonDecode(studyTopicsJson);
        final parsed = decoded.map((item) => StudyTopic.fromJson(item)).toList();
        if (parsed.isNotEmpty || _studyTopics.isEmpty) {
          _studyTopics = parsed;
        }
      } catch (_) {}
    }

    // 6. Journal / Notes
    final journalJson = _getPrefWithFallback(prefs, 'saved_journal');
    if (journalJson != null && journalJson.isNotEmpty) {
      try {
        final List decoded = jsonDecode(journalJson);
        final parsed = decoded.map((item) => JournalEntry.fromJson(item)).toList();
        if (parsed.isNotEmpty || _journalEntries.isEmpty) {
          _journalEntries = parsed;
        }
      } catch (_) {}
    }

    // 8. Career Roadmap
    final careerJson = _getPrefWithFallback(prefs, 'saved_career');
    if (careerJson != null && careerJson.isNotEmpty) {
      try {
        final List decoded = jsonDecode(careerJson);
        final parsed = decoded.map((item) => CareerRoadmapNode.fromJson(item)).toList();
        if (parsed.isNotEmpty || _careerNodes.isEmpty) {
          _careerNodes = parsed;
        }
      } catch (_) {}
    }

    // 8B. Priority Matrix Tasks
    final pmTasksJson = _getPrefWithFallback(prefs, 'saved_priority_matrix_tasks');
    if (pmTasksJson != null && pmTasksJson.isNotEmpty) {
      try {
        final List decoded = jsonDecode(pmTasksJson);
        final parsed = decoded.map((item) => Task.fromJson(item)).toList();
        if (parsed.isNotEmpty || _priorityMatrixTasks.isEmpty) {
          _priorityMatrixTasks = parsed;
        }
      } catch (_) {}
    }

    // 9. Notifications
    final notifsJson = _getPrefWithFallback(prefs, 'saved_notifications');
    if (notifsJson != null && notifsJson.isNotEmpty) {
      try {
        final List decoded = jsonDecode(notifsJson);
        final parsed = decoded.map((item) => AppNotification.fromJson(item)).toList();
        if (parsed.isNotEmpty || _notifications.isEmpty) {
          _notifications = parsed;
        }
      } catch (_) {}
    }

    // Filter out strictly by unique IDs (UUIDs)
    if (_deletedItemIds.isNotEmpty) {
      _habits.removeWhere((h) => _deletedItemIds.contains(h.id));
      _tasks.removeWhere((t) => _deletedItemIds.contains(t.id));
      _priorityMatrixTasks.removeWhere((t) => _deletedItemIds.contains(t.id));
      _organizeTasks.removeWhere((t) => _deletedItemIds.contains(t.id));
      _calendarEvents.removeWhere((e) => _deletedItemIds.contains(e.id));
      _expenses.removeWhere((e) => _deletedItemIds.contains(e.id));
      _subjects.removeWhere((s) => _deletedItemIds.contains(s.id));
      _studyItems.removeWhere((i) => _deletedItemIds.contains(i.id));
      _studyUnits.removeWhere((u) => _deletedItemIds.contains(u.id));
      _studyTopics.removeWhere((t) => _deletedItemIds.contains(t.id));
      _journalEntries.removeWhere((j) => _deletedItemIds.contains(j.id));
      _careerNodes.removeWhere((n) => _deletedItemIds.contains(n.id));
    }

    // Deduplicate Career Nodes
    final Map<String, CareerRoadmapNode> careerMap = {};
    for (var n in _careerNodes) {
      if (!careerMap.containsKey(n.id)) {
        careerMap[n.id] = n;
      }
    }
    _careerNodes = careerMap.values.toList();

    recalculateAllSubjectProgress();
    _recalculateMetrics();
    notifyListeners();
    syncAllDataFromCloud();
  }

  // ---------------------------------------------------------------------------
  // 1. To-Do List Operations (User Entered Only)
  // ---------------------------------------------------------------------------
  void addTodoTask(String title, String category, String dueDateLabel, {int priority = 1, DateTime? dueDate, String? dueTime, String? id, DateTime? customReminderAt}) {
    final newTask = Task(
      id: id ?? generateUuidV4(),
      title: title,
      category: category,
      dueDateLabel: dueDateLabel,
      dueDate: dueDate ?? DateTime.now(),
      dueTime: dueTime ?? '05:00 PM',
      priority: priority,
    );
    _deletedItemIds.remove(newTask.id);
    _saveDeletedItemIds();
    _todoTasks.add(newTask);
    _saveTodoTasks();
    TaskReminderService().scheduleTaskReminders(
      newTask,
      entityType: ReminderModule.todo,
      customReminderAt: customReminderAt,
      updateCustomReminder: customReminderAt != null,
    );
    _recalculateMetrics();
    notifyListeners();
    ApiService.createTaskOnBackend(newTask);
  }

  void addTask(String title, String category, String dueDateLabel, {int priority = 1, DateTime? dueDate, String? dueTime, String? id, DateTime? customReminderAt}) {
    addTodoTask(title, category, dueDateLabel, priority: priority, dueDate: dueDate, dueTime: dueTime, id: id, customReminderAt: customReminderAt);
  }

  void editTodoTask(String taskId, String newTitle, int priority, String category, {DateTime? dueDate, String? dueTime, String? dueDateLabel, DateTime? customReminderAt, bool updateCustomReminder = false}) {
    final index = _todoTasks.indexWhere((t) => t.id == taskId);
    if (index != -1) {
      _todoTasks[index].title = newTitle;
      _todoTasks[index].priority = priority;
      _todoTasks[index].category = category;
      if (dueDate != null) _todoTasks[index].dueDate = dueDate;
      if (dueTime != null) _todoTasks[index].dueTime = dueTime;
      if (dueDateLabel != null) _todoTasks[index].dueDateLabel = dueDateLabel;
      _saveTodoTasks();
      TaskReminderService().scheduleTaskReminders(
        _todoTasks[index],
        entityType: ReminderModule.todo,
        customReminderAt: customReminderAt,
        updateCustomReminder: updateCustomReminder,
      );
      notifyListeners();
      ApiService.updateTaskOnBackend(_todoTasks[index]);
    }
  }

  void editTask(String taskId, String newTitle, int priority, String category, {DateTime? dueDate, String? dueTime, String? dueDateLabel, DateTime? customReminderAt, bool updateCustomReminder = false}) {
    editTodoTask(taskId, newTitle, priority, category, dueDate: dueDate, dueTime: dueTime, dueDateLabel: dueDateLabel, customReminderAt: customReminderAt, updateCustomReminder: updateCustomReminder);
  }

  void toggleTodoTaskCompletion(String taskId) {
    final index = _todoTasks.indexWhere((t) => t.id == taskId);
    if (index != -1) {
      _todoTasks[index].isCompleted = !_todoTasks[index].isCompleted;
      if (_todoTasks[index].isCompleted) {
        _todoTasks[index].completedDate = DateTime.now();
        _todoTasks[index].dueDateLabel = 'Completed';
      } else {
        _todoTasks[index].completedDate = null;
        _todoTasks[index].dueDateLabel = 'Today';
      }
      _saveTodoTasks();
      if (_todoTasks[index].isCompleted) {
        TaskReminderService().cancelTaskReminders(taskId, entityType: ReminderModule.todo, removeCustomReminder: false);
      } else {
        TaskReminderService().scheduleTaskReminders(_todoTasks[index], entityType: ReminderModule.todo);
      }
      _recalculateMetrics();
      notifyListeners();
      ApiService.updateTaskOnBackend(_todoTasks[index]);
    }
  }

  void toggleTaskCompletion(String taskId) {
    toggleTodoTaskCompletion(taskId);
  }

  Future<void> deleteTodoTask(String taskId) async {
    final idx = _todoTasks.indexWhere((t) => t.id == taskId);
    String? title;
    if (idx != -1) {
      title = _todoTasks[idx].title;
    }
    _deletedItemIds.add(taskId);
    _saveDeletedItemIds();
    _todoTasks.removeWhere((t) => t.id == taskId);
    TaskReminderService().cancelTaskReminders(taskId, entityType: ReminderModule.todo);
    _saveTodoTasks();
    _recalculateMetrics();
    notifyListeners();
    await ApiService.deleteTaskOnBackend(taskId, taskTitle: title);
  }

  Future<void> deleteTask(String taskId) async {
    await deleteTodoTask(taskId);
  }

  Future<void> _saveTodoTasks() async {
    try {
      final jsonList = _todoTasks.map((t) => t.toJson()).toList();
      final encoded = jsonEncode(jsonList);
      await _savePrefWithFallback('saved_todo_tasks', encoded);
      await _savePrefWithFallback('saved_tasks', encoded);
    } catch (e) {
      debugPrint('Error saving todo tasks: $e');
    }
  }

  Future<void> _saveTasks() async {
    await _saveTodoTasks();
  }

  // ---------------------------------------------------------------------------
  // 2. Organize Your Tasks / Eisenhower Matrix Operations (100% Isolated)
  // ---------------------------------------------------------------------------
  void addOrganizeTask(String title, String category, String dueDateLabel, {int priority = 1, DateTime? dueDate, String? dueTime, String? id}) {
    final newTask = Task(
      id: id ?? generateUuidV4(),
      title: title,
      category: 'Eisenhower Matrix',
      dueDateLabel: dueDateLabel,
      dueDate: dueDate ?? DateTime.now(),
      dueTime: dueTime ?? '05:00 PM',
      priority: priority,
    );
    _deletedItemIds.remove(newTask.id);
    _saveDeletedItemIds();
    _organizeTasks.add(newTask);
    _saveOrganizeTasks();
    TaskReminderService().scheduleTaskReminders(newTask, entityType: 'organize_matrix');
    notifyListeners();
    ApiService.createTaskOnBackend(newTask);
  }

  void toggleOrganizeTaskCompletion(String taskId) {
    final index = _organizeTasks.indexWhere((t) => t.id == taskId);
    if (index != -1) {
      _organizeTasks[index].isCompleted = !_organizeTasks[index].isCompleted;
      if (_organizeTasks[index].isCompleted) {
        _organizeTasks[index].completedDate = DateTime.now();
        _organizeTasks[index].dueDateLabel = 'Completed';
      } else {
        _organizeTasks[index].completedDate = null;
        _organizeTasks[index].dueDateLabel = 'Today';
      }
      _saveOrganizeTasks();
      if (_organizeTasks[index].isCompleted) {
        TaskReminderService().cancelTaskReminders(taskId, entityType: ReminderModule.organizeMatrix, removeCustomReminder: false);
      } else {
        TaskReminderService().scheduleTaskReminders(_organizeTasks[index], entityType: ReminderModule.organizeMatrix);
      }
      notifyListeners();
      ApiService.updateTaskOnBackend(_organizeTasks[index]);
    }
  }

  Future<void> deleteOrganizeTask(String taskId) async {
    final idx = _organizeTasks.indexWhere((t) => t.id == taskId);
    String? title;
    if (idx != -1) {
      title = _organizeTasks[idx].title;
    }
    _deletedItemIds.add(taskId);
    _saveDeletedItemIds();
    _organizeTasks.removeWhere((t) => t.id == taskId);
    TaskReminderService().cancelTaskReminders(taskId, entityType: ReminderModule.organizeMatrix);
    _saveOrganizeTasks();
    notifyListeners();
    await ApiService.deleteTaskOnBackend(taskId, taskTitle: title);
  }

  Future<void> _saveOrganizeTasks() async {
    try {
      final jsonList = _organizeTasks.map((t) => t.toJson()).toList();
      final encoded = jsonEncode(jsonList);
      await _savePrefWithFallback('saved_organize_tasks', encoded);
    } catch (e) {
      debugPrint('Error saving organize tasks: $e');
    }
  }

  // ---------------------------------------------------------------------------
  // 3. Priority Matrix Operations (100% Isolated)
  // ---------------------------------------------------------------------------
  void addPriorityMatrixTask(
    String title,
    String tag, {
    int priority = 1,
    DateTime? dueDate,
    String? dueTime,
    String? id,
  }) {
    final newTask = Task(
      id: id ?? generateUuidV4(),
      title: title,
      category: 'Priority Matrix',
      tag: tag,
      dueDateLabel: 'Today',
      dueDate: dueDate ?? DateTime.now(),
      dueTime: dueTime ?? '05:00 PM',
      priority: priority,
      isPriorityMatrixOnly: true,
    );
    _deletedItemIds.remove(newTask.id);
    _saveDeletedItemIds();
    _priorityMatrixTasks.add(newTask);
    _savePriorityMatrixTasks();
    TaskReminderService().scheduleTaskReminders(newTask, entityType: 'priority_matrix');
    notifyListeners();
    ApiService.createTaskOnBackend(newTask);
  }

  void editPriorityMatrixTask(
    String taskId,
    String newTitle,
    int priority,
    String tag, {
    DateTime? dueDate,
    String? dueTime,
  }) {
    final index = _priorityMatrixTasks.indexWhere((t) => t.id == taskId);
    if (index != -1) {
      _priorityMatrixTasks[index].title = newTitle;
      _priorityMatrixTasks[index].priority = priority;
      _priorityMatrixTasks[index].tag = tag;
      if (dueDate != null) _priorityMatrixTasks[index].dueDate = dueDate;
      if (dueTime != null) _priorityMatrixTasks[index].dueTime = dueTime;
      _savePriorityMatrixTasks();
      TaskReminderService().scheduleTaskReminders(_priorityMatrixTasks[index], entityType: 'priority_matrix');
      notifyListeners();
      ApiService.updateTaskOnBackend(_priorityMatrixTasks[index]);
    }
  }

  void togglePriorityMatrixTaskCompletion(String taskId) {
    final index = _priorityMatrixTasks.indexWhere((t) => t.id == taskId);
    if (index != -1) {
      _priorityMatrixTasks[index].isCompleted = !_priorityMatrixTasks[index].isCompleted;
      if (_priorityMatrixTasks[index].isCompleted) {
        _priorityMatrixTasks[index].completedDate = DateTime.now();
        _priorityMatrixTasks[index].dueDateLabel = 'Completed';
      } else {
        _priorityMatrixTasks[index].completedDate = null;
        _priorityMatrixTasks[index].dueDateLabel = 'Today';
      }
      _savePriorityMatrixTasks();
      if (_priorityMatrixTasks[index].isCompleted) {
        TaskReminderService().cancelTaskReminders(taskId, entityType: ReminderModule.priorityMatrix, removeCustomReminder: false);
      } else {
        TaskReminderService().scheduleTaskReminders(_priorityMatrixTasks[index], entityType: ReminderModule.priorityMatrix);
      }
      notifyListeners();
      ApiService.updateTaskOnBackend(_priorityMatrixTasks[index]);
    }
  }

  Future<void> deletePriorityMatrixTask(String taskId) async {
    final idx = _priorityMatrixTasks.indexWhere((t) => t.id == taskId);
    String? title;
    if (idx != -1) {
      title = _priorityMatrixTasks[idx].title;
    }
    _deletedItemIds.add(taskId);
    _saveDeletedItemIds();
    _priorityMatrixTasks.removeWhere((t) => t.id == taskId);
    TaskReminderService().cancelTaskReminders(taskId, entityType: ReminderModule.priorityMatrix);
    _savePriorityMatrixTasks();
    notifyListeners();
    await ApiService.deleteTaskOnBackend(taskId, taskTitle: title);
  }

  Future<void> clearPriorityMatrixHistory() async {
    final completed = _priorityMatrixTasks.where((t) => t.isCompleted).toList();
    for (var t in completed) {
      _deletedItemIds.add(t.id);
      TaskReminderService().cancelTaskReminders(t.id, entityType: ReminderModule.priorityMatrix);
    }
    _saveDeletedItemIds();
    _priorityMatrixTasks.removeWhere((t) => t.isCompleted);
    _savePriorityMatrixTasks();
    notifyListeners();
    await Future.wait(completed.map((t) => ApiService.deleteTaskOnBackend(t.id, taskTitle: t.title)));
  }

  Future<void> clearAllTodoTasks() async {
    final tasksToDelete = List<Task>.from(_todoTasks);
    for (var t in tasksToDelete) {
      _deletedItemIds.add(t.id);
      TaskReminderService().cancelTaskReminders(t.id);
    }
    _saveDeletedItemIds();
    _todoTasks.clear();
    _saveTodoTasks();
    _recalculateMetrics();
    notifyListeners();
    await ApiService.deleteAllTasksOnBackend();
  }

  Future<void> clearAllOrganizeTasks() async {
    final tasksToDelete = List<Task>.from(_organizeTasks);
    for (var t in tasksToDelete) {
      _deletedItemIds.add(t.id);
      TaskReminderService().cancelTaskReminders(t.id, entityType: ReminderModule.organizeMatrix);
    }
    _saveDeletedItemIds();
    _organizeTasks.clear();
    _saveOrganizeTasks();
    notifyListeners();
    await ApiService.deleteAllTasksOnBackend();
  }

  Future<void> clearAllPriorityMatrixTasks() async {
    final tasksToDelete = List<Task>.from(_priorityMatrixTasks);
    for (var t in tasksToDelete) {
      _deletedItemIds.add(t.id);
      TaskReminderService().cancelTaskReminders(t.id, entityType: ReminderModule.priorityMatrix);
    }
    _saveDeletedItemIds();
    _priorityMatrixTasks.clear();
    _savePriorityMatrixTasks();
    notifyListeners();
    await ApiService.deleteAllTasksOnBackend();
  }

  Future<void> clearAllTasks() async {
    await clearAllTodoTasks();
    await clearAllOrganizeTasks();
    await clearAllPriorityMatrixTasks();
  }

  Future<void> _savePriorityMatrixTasks() async {
    try {
      final jsonList = _priorityMatrixTasks.map((t) => t.toJson()).toList();
      final encoded = jsonEncode(jsonList);
      await _savePrefWithFallback('saved_priority_matrix_tasks', encoded);
    } catch (e) {
      debugPrint('Error saving priority matrix tasks: $e');
    }
  }

  // Calendar Event Operations
  void addCalendarEvent(
    String title,
    String description,
    DateTime date,
    TimeOfDay startTime,
    TimeOfDay endTime,
    String location,
    String type, {
    DateTime? customReminderAt,
  }) {
    final startDT = DateTime(
      date.year,
      date.month,
      date.day,
      startTime.hour,
      startTime.minute,
    );
    final endDT = DateTime(
      date.year,
      date.month,
      date.day,
      endTime.hour,
      endTime.minute,
    );

    final newEvent = CalendarEvent(
      id: generateUuidV4(),
      title: title,
      description: description,
      startTime: startDT,
      endTime: endDT,
      location: location.isEmpty ? 'Workspace' : location,
      type: type,
      isCompleted: false,
      updatedAt: DateTime.now(),
    );

    _deletedItemIds.remove(newEvent.id);
    _saveDeletedItemIds();
    _calendarEvents.add(newEvent);
    _saveEvents();
    TaskReminderService().scheduleEventReminders(
      newEvent,
      customReminderAt: customReminderAt,
      updateCustomReminder: customReminderAt != null,
    );
    notifyListeners();
    ApiService.createCalendarEventOnBackend(newEvent);
  }

  void toggleEventCompletion(String eventId) {
    final index = _calendarEvents.indexWhere((e) => e.id == eventId);
    if (index != -1) {
      _calendarEvents[index].isCompleted = !_calendarEvents[index].isCompleted;
      _calendarEvents[index].updatedAt = DateTime.now();
      _saveEvents();
      if (_calendarEvents[index].isCompleted) {
        TaskReminderService().cancelEventReminders(eventId, removeCustomReminder: false);
      } else {
        TaskReminderService().scheduleEventReminders(_calendarEvents[index]);
      }
      _recalculateMetrics();
      notifyListeners();
      ApiService.updateCalendarEventOnBackend(_calendarEvents[index]);
    }
  }

  Future<void> deleteCalendarEvent(String eventId) async {
    final idx = _calendarEvents.indexWhere((e) => e.id == eventId);
    String? title;
    if (idx != -1) {
      title = _calendarEvents[idx].title;
    }
    _deletedItemIds.add(eventId);
    _saveDeletedItemIds();
    _calendarEvents.removeWhere((e) => e.id == eventId);
    TaskReminderService().cancelEventReminders(eventId);
    _saveEvents();
    notifyListeners();
    await ApiService.deleteCalendarEventOnBackend(eventId, eventTitle: title);
  }

  // Notification Operations
  void addNotification({
    required String title,
    required String header,
    required String message,
    required int colorHex,
    String category = 'RECENT',
  }) {
    final newNotif = AppNotification(
      id: 'notif_${DateTime.now().millisecondsSinceEpoch}',
      title: title,
      header: header,
      message: message,
      timestamp: DateTime.now(),
      category: category,
      colorHex: colorHex,
    );
    _notifications.insert(0, newNotif);
    _saveNotifications();
    notifyListeners();
  }

  void clearAllNotifications() {
    _notifications.clear();
    _saveNotifications();
    notifyListeners();
  }

  int _moduleColorHex(String module) {
    switch (module) {
      case ReminderModule.studies:
        return 0xFFDCA432;
      case ReminderModule.priorityMatrix:
        return 0xFFD25B67;
      case ReminderModule.calendar:
        return 0xFF9369BE;
      case ReminderModule.organizeMatrix:
        return 0xFF10B981;
      default:
        return 0xFF0D5CE5;
    }
  }

  void ingestRemoteNotification({
    String? id,
    required String title,
    required String body,
    String header = 'Alert',
    String category = 'FCM',
    int colorHex = 0xFF0D5CE5,
    DateTime? timestamp,
  }) {
    final cleanId = (id != null && id.isNotEmpty)
        ? id
        : 'fcm_${DateTime.now().millisecondsSinceEpoch}_${_notifications.length}';
    if (_notifications.any((n) => n.id == cleanId)) return;
    _notifications.insert(
      0,
      AppNotification(
        id: cleanId,
        title: title,
        header: header,
        message: body,
        timestamp: timestamp ?? DateTime.now(),
        category: category,
        colorHex: colorHex,
      ),
    );
    _saveNotifications();
    notifyListeners();
  }

  Future<void> drainQueuedBackgroundNotifications() async {
    bool changed = false;

    // 1. Drain background/terminated FCM push messages
    final queued = await FCMService().consumeQueuedBackgroundMessages();
    for (final item in queued.reversed) {
      final id = item['id']?.toString() ??
          'fcm_${DateTime.now().millisecondsSinceEpoch}_${_notifications.length}';
      if (_notifications.any((n) => n.id == id)) continue;
      _notifications.insert(
        0,
        AppNotification(
          id: id,
          title: item['title']?.toString() ?? 'WRINDHA OS',
          header: 'Alert',
          message: item['body']?.toString() ?? '',
          timestamp: DateTime.tryParse(item['timestamp']?.toString() ?? '') ??
              DateTime.now(),
          category: 'FCM',
          colorHex: 0xFF0D5CE5,
        ),
      );
      changed = true;
    }

    // 2. Drain fired local scheduled reminders into in-app Notifications tab
    final firedReminders = await TaskReminderService().consumeFiredReminders();
    for (final r in firedReminders) {
      final id = 'fired_${r.notificationId}_${r.triggerAt.millisecondsSinceEpoch}';
      if (_notifications.any((n) => n.id == id)) continue;
      _notifications.insert(
        0,
        AppNotification(
          id: id,
          title: r.title,
          header: 'Reminder',
          message: r.description.isNotEmpty
              ? r.description
              : '${ReminderModule.displayName(r.module)} reminder (${r.offsetLabel}).',
          timestamp: r.triggerAt,
          category: 'REMINDER',
          colorHex: _moduleColorHex(r.module),
        ),
      );
      changed = true;
    }

    if (changed) {
      _notifications.sort((a, b) => b.timestamp.compareTo(a.timestamp));
      await _saveNotifications();
      notifyListeners();
    }
  }

  Future<void> reconcileAllReminders() async {
    await TaskReminderService().reconcileAllReminders(
      todoTasks: _todoTasks,
      organizeTasks: _organizeTasks,
      priorityMatrixTasks: _priorityMatrixTasks,
      studyItems: _studyItems,
      calendarEvents: _calendarEvents,
    );
  }

  void updateUserName(String newName) {
    _user.name = newName;
    _saveSession();
    notifyListeners();
    if (_isLoggedIn) {
      ApiService.updateUserProfileOnBackend({
        'name': newName,
        'display_name': newName,
        'full_name': newName,
      });
    }
  }

  void _recalculateMetrics() {
    // 1. Calculate Active Streak STRICTLY from Habits (independent of Tasks)
    if (_habits.isEmpty) {
      _user.activeStreak = 0;
    } else {
      _user.activeStreak = _habits.fold<int>(
        0,
        (maxStreak, h) => h.streakDay > maxStreak ? h.streakDay : maxStreak,
      );
    }

    // 2. Calculate Focus Score based on Task completion & Habit consistency
    final taskTotal = _tasks.length;
    final taskCompleted = _tasks.where((t) => t.isCompleted).length;
    final taskRatio = taskTotal > 0 ? (taskCompleted / taskTotal) : 0.0;

    final habitTotal = _habits.length;
    final habitCompleted = _habits.where((h) => h.isCompleted).length;
    final habitRatio = habitTotal > 0 ? (habitCompleted / habitTotal) : 0.0;

    if (taskTotal == 0 && habitTotal == 0) {
      _user.focusScore = 0;
    } else if (habitTotal == 0) {
      _user.focusScore = (taskRatio * 100).round();
    } else if (taskTotal == 0) {
      _user.focusScore = (habitRatio * 100).round();
    } else {
      _user.focusScore = ((taskRatio * 0.6 + habitRatio * 0.4) * 100).round();
    }

    if (_isLoggedIn) {
      ApiService.updateUserProfileOnBackend({
        'focus_score': _user.focusScore,
        'active_streak': _user.activeStreak,
      });
    }
  }

  void recordFocusSession(int minutes) {
    if (minutes <= 0) return;
    _user.focusScore = (_user.focusScore + (minutes * 2)).clamp(0, 100);
    _recalculateMetrics();
    recalculateAllSubjectProgress();
    addNotification(
      title: 'Focus Session Completed',
      header: 'Completed',
      message: 'Logged $minutes minutes of deep focus! Great job staying productive.',
      colorHex: 0xFF10B981,
    );
    notifyListeners();
  }

  // Persistence helpers
  Future<void> _saveTheme() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('isDarkTheme', _themeMode == ThemeMode.dark);
    } catch (e) {
      debugPrint('Error saving theme: $e');
    }
  }
  Future<void> _saveHabits() async {
    try {
      final jsonList = _habits.map((h) => h.toJson()).toList();
      await _savePrefWithFallback('saved_habits', jsonEncode(jsonList));
    } catch (e) {
      debugPrint('Error saving habits: $e');
    }
  }

  Future<void> _saveEvents() async {
    try {
      final jsonList = _calendarEvents.map((e) => e.toJson()).toList();
      await _savePrefWithFallback('saved_events', jsonEncode(jsonList));
    } catch (e) {
      debugPrint('Error saving events: $e');
    }
  }

  Future<void> _saveNotifications() async {
    try {
      final jsonList = _notifications.map((n) => n.toJson()).toList();
      await _savePrefWithFallback('saved_notifications', jsonEncode(jsonList));
    } catch (e) {
      debugPrint('Error saving notifications: $e');
    }
  }

  Future<void> _saveExpenses() async {
    try {
      final jsonList = _expenses.map((e) => e.toJson()).toList();
      await _savePrefWithFallback('saved_expenses', jsonEncode(jsonList));
    } catch (e) {
      debugPrint('Error saving expenses: $e');
    }
  }

  Future<void> _saveSubjects() async {
    try {
      final jsonList = _subjects.map((s) => s.toJson()).toList();
      await _savePrefWithFallback('saved_subjects', jsonEncode(jsonList));
    } catch (e) {
      debugPrint('Error saving subjects: $e');
    }
  }

  Future<void> _saveStudyItems() async {
    try {
      final jsonList = _studyItems.map((i) => i.toJson()).toList();
      await _savePrefWithFallback('saved_study_items', jsonEncode(jsonList));
    } catch (e) {
      debugPrint('Error saving study items: $e');
    }
  }

  Future<void> _saveStudyUnits() async {
    try {
      final jsonList = _studyUnits.map((u) => u.toJson()).toList();
      await _savePrefWithFallback('saved_study_units', jsonEncode(jsonList));
    } catch (e) {
      debugPrint('Error saving study units: $e');
    }
  }

  Future<void> _saveStudyTopics() async {
    try {
      final jsonList = _studyTopics.map((t) => t.toJson()).toList();
      await _savePrefWithFallback('saved_study_topics', jsonEncode(jsonList));
    } catch (e) {
      debugPrint('Error saving study topics: $e');
    }
  }

  Future<void> _saveJournalEntries() async {
    try {
      final jsonList = _journalEntries.map((j) => j.toJson()).toList();
      await _savePrefWithFallback('saved_journal', jsonEncode(jsonList));
    } catch (e) {
      debugPrint('Error saving journal entries: $e');
    }
  }

  Future<void> _saveCareerNodes() async {
    try {
      final jsonList = _careerNodes.map((n) => n.toJson()).toList();
      await _savePrefWithFallback('saved_career', jsonEncode(jsonList));
    } catch (e) {
      debugPrint('Error saving career nodes: $e');
    }
  }


  // ---------------------------------------------------------------------------
  // CLOUD PERSISTENCE & SYNCHRONIZATION SYSTEM
  // ---------------------------------------------------------------------------
  bool _isSyncing = false;
  bool get isSyncing => _isSyncing;

  Future<void> flushDeletedItemsToCloud() async {
    if (_deletedItemIds.isEmpty) return;
    try {
      final List<Future> flushFutures = [];
      final Set<String> flushedIds = {};

      for (final delId in _deletedItemIds) {
        if (delId.contains('-') && delId.length >= 32) {
          flushFutures.add(ApiService.deleteTaskOnBackend(delId));
          flushFutures.add(ApiService.deleteCalendarEventOnBackend(delId));
          flushFutures.add(ApiService.deleteStudyUnitOnBackend(delId));
          flushFutures.add(ApiService.deleteStudyTopicOnBackend(delId));
          flushFutures.add(ApiService.deleteCareerNodeOnBackend(delId));
          flushFutures.add(ApiService.deleteHabitOnBackend(delId));
          flushFutures.add(ApiService.deleteExpenseOnBackend(delId));
          flushFutures.add(ApiService.deleteJournalEntryOnBackend(delId));
          flushedIds.add(delId);
        }
      }

      if (flushFutures.isNotEmpty) {
        await Future.wait(flushFutures).catchError((_) => []);
        _deletedItemIds.removeAll(flushedIds);
        await _saveDeletedItemIds();
      }
    } catch (e) {
      debugPrint('[AppProvider] Error flushing deleted items to cloud: $e');
    }
  }

  Future<void> syncAllDataFromCloud() async {
    if (!_isLoggedIn) return;
    final uid = await ApiService.getEffectiveUserUuid();
    if (uid == null || uid.isEmpty) {
      return;
    }
    _isSyncing = true;
    try {
      await flushDeletedItemsToCloud();
      await Future.wait([
        syncTasksFromCloud(),
        syncHabitsFromCloud(),
        syncExpensesFromCloud(),
        syncSubjectsFromCloud(),
        syncStudyUnitsFromCloud(),
        syncStudyTopicsFromCloud(),
        syncStudyItemsFromCloud(),
        syncCalendarEventsFromCloud(),
        syncCareerRoadmapFromCloud(),
        syncJournalEntriesFromCloud(),
        syncUserProfileFromCloud(),
      ]);
    } catch (e) {
      debugPrint('[AppProvider] Error during syncAllDataFromCloud: $e');
    } finally {
      _isSyncing = false;
      notifyListeners();
    }
  }

  /// Initialize Google Play Billing and restore past purchases.
  /// Pro is granted ONLY after the backend verifies a purchase token.
  Future<void> _initializeBilling() async {
    try {
      final billingService = BillingService();
      await billingService.initialize(
        onProStatusChanged: (isPro, {String? purchaseToken, String? orderId}) {
          if (isPro && !_user.isPremium) {
            // Called by BillingService only after backend verification succeeded.
            activateProFromVerifiedPurchase(verified: true);
          }
        },
      );

      // Ask Google Play to re-deliver past purchases; each restored purchase
      // is verified with the backend before Pro is granted.
      await billingService.restorePurchases();
    } catch (e) {
      debugPrint('[AppProvider] Billing initialization error: $e');
    }
  }

  void recalculateAllUnitProgress() {
    bool changed = false;
    for (final u in _studyUnits) {
      final topics = _studyTopics.where((t) => _isTopicForUnit(t, u.id, u.title)).toList();
      if (topics.isNotEmpty) {
        final completed = topics.where((t) => t.isCompleted).length;
        final calc = completed / topics.length;
        final isComp = calc >= 1.0;
        if ((u.progress - calc).abs() > 0.001 || u.isCompleted != isComp) {
          u.progress = calc;
          u.isCompleted = isComp;
          changed = true;
          ApiService.createStudyUnitOnBackend(u);
        }
      } else if (u.isCompleted && u.progress < 1.0) {
        u.progress = 1.0;
        changed = true;
        ApiService.createStudyUnitOnBackend(u);
      }
    }
    if (changed) {
      _saveStudyUnits();
      notifyListeners();
    }
  }

  void recalculateAllSubjectProgress() {
    recalculateAllUnitProgress();
    for (final s in _subjects) {
      _updateSubjectProgress(s.id);
    }
  }

  Future<void> syncTasksFromCloud() async {
    try {
      final List<Future> flushDeletes = [];
      final Set<String> flushedIds = {};
      for (final delId in _deletedItemIds) {
        if (delId.contains('-') && delId.length >= 32) {
          flushDeletes.add(ApiService.deleteTaskOnBackend(delId));
          flushedIds.add(delId);
        }
      }
      if (flushDeletes.isNotEmpty) {
        await Future.wait(flushDeletes);
        _deletedItemIds.removeAll(flushedIds);
        await _saveDeletedItemIds();
      }

      // 2. Fetch authoritative remote tasks from Supabase
      final remoteTasks = await ApiService.fetchTasks();
      if (remoteTasks == null) return;

      final validRemote = remoteTasks.where((t) => !_deletedItemIds.contains(t.id)).toList();

      // 3. Sync Priority Matrix Tasks (Supabase Authoritative + Local Preservation)
      final remotePmTasks = validRemote.where((t) =>
        t.isPriorityMatrixOnly || t.category == 'Priority Matrix'
      ).toList();

      final List<Task> pendingPmTasks = [];
      for (var lt in _priorityMatrixTasks) {
        if (!_deletedItemIds.contains(lt.id)) {
          final existsRemote = remotePmTasks.any((rt) => rt.id == lt.id);
          if (!existsRemote) {
            pendingPmTasks.add(lt);
            ApiService.createTaskOnBackend(lt);
          }
        }
      }

      final Map<String, Task> pmMap = {
        for (var t in remotePmTasks) t.id: t,
        for (var t in pendingPmTasks) t.id: t,
      };
      _priorityMatrixTasks = pmMap.values.toList();
      _savePriorityMatrixTasks();

      // 4. Sync Eisenhower / Organize Matrix Tasks (Supabase Authoritative + Local Preservation)
      final remoteOrgTasks = validRemote.where((t) =>
        t.category == 'Eisenhower Matrix'
      ).toList();

      final List<Task> pendingOrgTasks = [];
      for (var lt in _organizeTasks) {
        if (!_deletedItemIds.contains(lt.id)) {
          final existsRemote = remoteOrgTasks.any((rt) => rt.id == lt.id);
          if (!existsRemote) {
            pendingOrgTasks.add(lt);
            ApiService.createTaskOnBackend(lt);
          }
        }
      }

      final Map<String, Task> orgMap = {
        for (var t in remoteOrgTasks) t.id: t,
        for (var t in pendingOrgTasks) t.id: t,
      };
      _organizeTasks = orgMap.values.toList();
      _saveOrganizeTasks();

      // 5. Sync Regular To-Do Tasks (Supabase Authoritative + Local Preservation)
      final remoteTodoTasks = validRemote.where((t) =>
        !t.isPriorityMatrixOnly && t.category != 'Priority Matrix' && t.category != 'Eisenhower Matrix'
      ).toList();

      final List<Task> pendingTodoTasks = [];
      for (var lt in _todoTasks) {
        if (!_deletedItemIds.contains(lt.id)) {
          final existsRemote = remoteTodoTasks.any((rt) => rt.id == lt.id);
          if (!existsRemote) {
            pendingTodoTasks.add(lt);
            ApiService.createTaskOnBackend(lt);
          }
        }
      }

      final Map<String, Task> todoMap = {
        for (var t in remoteTodoTasks) t.id: t,
        for (var t in pendingTodoTasks) t.id: t,
      };
      _todoTasks = todoMap.values.toList();
      _saveTodoTasks();
      reconcileAllReminders();
      _recalculateMetrics();
      notifyListeners();
      debugPrint('[AppProvider] Tasks successfully synchronized with Supabase source of truth');
    } catch (e) {
      debugPrint('[AppProvider] syncTasksFromCloud error: $e');
    }
  }

  Future<void> syncHabitsFromCloud() async {
    try {
      final remoteHabits = await ApiService.fetchHabits();
      if (remoteHabits == null) return;
      final validRemote = remoteHabits.where((h) => !_deletedItemIds.contains(h.id)).toList();
      
      final Map<String, Habit> habitMap = {};
      final Map<String, String> titleToId = {};

      for (var h in _habits) {
        if (!_deletedItemIds.contains(h.id)) {
          habitMap[h.id] = h;
          final normTitle = h.title.trim().toLowerCase();
          if (normTitle.isNotEmpty) titleToId[normTitle] = h.id;
        }
      }

      for (var rh in validRemote) {
        final normTitle = rh.title.trim().toLowerCase();
        final existingId = habitMap.containsKey(rh.id) ? rh.id : (normTitle.isNotEmpty ? titleToId[normTitle] : null);
        if (existingId != null && habitMap.containsKey(existingId)) {
          final local = habitMap[existingId]!;
          local.title = rh.title.isNotEmpty ? rh.title : local.title;
          local.description = rh.description.isNotEmpty ? rh.description : local.description;
          local.category = rh.category;
          local.frequency = rh.frequency;
          if (rh.selectedDays.isNotEmpty) local.selectedDays = rh.selectedDays;
          local.colorHex = rh.colorHex;
          local.iconName = rh.iconName;
          final mergedHistory = {...local.completionHistory, ...rh.completionHistory}.toList();
          local.completionHistory = mergedHistory;
          local.isCompleted = local.isCompleted || rh.isCompleted;
          habitMap[existingId] = local;
        } else {
          habitMap[rh.id] = rh;
          if (normTitle.isNotEmpty) titleToId[normTitle] = rh.id;
        }
      }
      final Map<String, Habit> deduplicatedByTitle = {};
      for (var h in habitMap.values) {
        final t = h.title.trim().toLowerCase();
        if (!deduplicatedByTitle.containsKey(t)) {
          deduplicatedByTitle[t] = h;
        } else {
          final existing = deduplicatedByTitle[t]!;
          existing.completionHistory = {...existing.completionHistory, ...h.completionHistory}.toList();
          existing.isCompleted = existing.isCompleted || h.isCompleted;
        }
      }
      _habits = deduplicatedByTitle.values.where((h) => !_deletedItemIds.contains(h.id)).toList();
      for (final h in _habits) {
        h.recalculateStreaks(DateTime.now());
      }
      _saveHabits();
      notifyListeners();
    } catch (e) {
      debugPrint('[AppProvider] syncHabitsFromCloud error: $e');
    }
  }

  Future<void> syncExpensesFromCloud() async {
    try {
      final remoteExpenses = await ApiService.fetchExpenses();
      final validRemote = remoteExpenses.where((e) => !_deletedItemIds.contains(e.id)).toList();
      
      final Map<String, ExpenseTransaction> expMap = {};
      final Map<String, String> keyToId = {};

      for (var e in _expenses) {
        final key = '${e.title.trim().toLowerCase()}_${e.amount}_${e.isIncome}';
        if (!_deletedItemIds.contains(e.id)) {
          expMap[e.id] = e;
          keyToId[key] = e.id;
        }
      }

      for (var re in validRemote) {
        final key = '${re.title.trim().toLowerCase()}_${re.amount}_${re.isIncome}';
        final existingId = expMap.containsKey(re.id) ? re.id : keyToId[key];
        if (existingId == null) {
          expMap[re.id] = re;
          keyToId[key] = re.id;
        }
      }

      _expenses = expMap.values.where((e) => !_deletedItemIds.contains(e.id)).toList();
      _saveExpenses();
      notifyListeners();
    } catch (e) {
      debugPrint('[AppProvider] syncExpensesFromCloud error: $e');
    }
  }

  Future<void> syncSubjectsFromCloud() async {
    try {
      final remoteSubjects = await ApiService.fetchSubjects();
      final validRemote = remoteSubjects.where((s) => !_deletedItemIds.contains(s.id)).toList();
      final Map<String, StudySubject> subMap = {for (var s in _subjects) if (!_deletedItemIds.contains(s.id)) s.id: s};
      for (var rs in validRemote) {
        final local = subMap[rs.id];
        if (local != null) {
          local.progress = local.progress > rs.progress ? local.progress : rs.progress;
          subMap[rs.id] = local;
        } else {
          subMap[rs.id] = rs;
        }
      }
      _subjects = subMap.values.where((s) => !_deletedItemIds.contains(s.id)).toList();
      recalculateAllSubjectProgress();
      _saveSubjects();
      notifyListeners();
    } catch (e) {
      debugPrint('[AppProvider] syncSubjectsFromCloud error: $e');
    }
  }

  Future<void> syncStudyItemsFromCloud() async {
    try {
      final remoteItems = await ApiService.fetchStudyItems();
      final validRemote = remoteItems.where((i) => !_deletedItemIds.contains(i.id)).toList();
      final Map<String, StudyItem> itemMap = {for (var i in _studyItems) if (!_deletedItemIds.contains(i.id)) i.id: i};
      for (var ri in validRemote) {
        if (ri.subjectName == 'Subject' || ri.subjectName.isEmpty) {
          final matchedSub = _subjects.firstWhere(
            (s) => s.id == ri.subjectId,
            orElse: () => StudySubject(id: '', name: 'Subject'),
          );
          if (matchedSub.name != 'Subject') {
            ri.subjectName = matchedSub.name;
          }
        }
        final local = itemMap[ri.id];
        if (local != null) {
          local.isCompleted = ri.isCompleted;
          if (ri.title.isNotEmpty) local.title = ri.title;
          if (ri.type.isNotEmpty) local.type = ri.type;
          local.dueDate = ri.dueDate;
          if (ri.subjectName != 'Subject' && ri.subjectName.isNotEmpty) {
            local.subjectName = ri.subjectName;
          }
          itemMap[ri.id] = local;
        } else {
          itemMap[ri.id] = ri;
        }
      }
      _studyItems = itemMap.values.where((i) => !_deletedItemIds.contains(i.id)).toList();
      recalculateAllSubjectProgress();
      _saveStudyItems();
      reconcileAllReminders();
      notifyListeners();
    } catch (e) {
      debugPrint('[AppProvider] syncStudyItemsFromCloud error: $e');
    }
  }

  Future<void> syncStudyUnitsFromCloud() async {
    try {
      final remoteUnits = await ApiService.fetchStudyUnits();
      final validRemote = remoteUnits.where((u) => !_deletedItemIds.contains(u.id)).toList();
      final Map<String, StudyUnit> unitMap = {for (var u in _studyUnits) if (!_deletedItemIds.contains(u.id)) u.id: u};
      for (var ru in validRemote) {
        String? matchKey = ru.id;
        if (!unitMap.containsKey(matchKey)) {
          final titleMatch = unitMap.values.where((u) => u.title.trim().toLowerCase() == ru.title.trim().toLowerCase()).firstOrNull;
          if (titleMatch != null) matchKey = titleMatch.id;
        }

        final local = unitMap[matchKey];
        if (local != null) {
          local.title = ru.title.isNotEmpty ? ru.title : local.title;
          if (ru.description.isNotEmpty) local.description = ru.description;
          if (ru.subjectId.isNotEmpty) local.subjectId = ru.subjectId;
          local.isCompleted = local.isCompleted || ru.isCompleted;
          local.progress = local.progress > ru.progress ? local.progress : ru.progress;
          if (local.isCompleted && local.progress < 1.0) local.progress = 1.0;
          unitMap[matchKey!] = local;
        } else {
          unitMap[ru.id] = ru;
        }
      }
      _studyUnits = unitMap.values.where((u) => !_deletedItemIds.contains(u.id)).toList();
      _saveStudyUnits();
      recalculateAllUnitProgress();
      recalculateAllSubjectProgress();
      notifyListeners();
    } catch (e) {
      debugPrint('[AppProvider] syncStudyUnitsFromCloud error: $e');
    }
  }

  Future<void> syncStudyTopicsFromCloud() async {
    try {
      final remoteTopics = await ApiService.fetchStudyTopics();
      final validRemote = remoteTopics.where((t) => !_deletedItemIds.contains(t.id)).toList();
      final Map<String, StudyTopic> topicMap = {for (var t in _studyTopics) if (!_deletedItemIds.contains(t.id)) t.id: t};
      for (var rt in validRemote) {
        String? matchKey = rt.id;
        if (!topicMap.containsKey(matchKey)) {
          final titleMatch = topicMap.values.where((t) => t.title.trim().toLowerCase() == rt.title.trim().toLowerCase()).firstOrNull;
          if (titleMatch != null) matchKey = titleMatch.id;
        }

        final local = topicMap[matchKey];
        if (local != null) {
          local.title = rt.title.isNotEmpty ? rt.title : local.title;
          if (rt.description.isNotEmpty) local.description = rt.description;
          if (rt.unitId.isNotEmpty) local.unitId = rt.unitId;
          if (rt.subjectId.isNotEmpty) local.subjectId = rt.subjectId;
          local.isCompleted = rt.isCompleted;
          topicMap[matchKey!] = local;
        } else {
          topicMap[rt.id] = rt;
        }
      }
      _studyTopics = topicMap.values.where((t) => !_deletedItemIds.contains(t.id)).toList();
      _saveStudyTopics();
      recalculateAllUnitProgress();
      recalculateAllSubjectProgress();
      notifyListeners();
    } catch (e) {
      debugPrint('[AppProvider] syncStudyTopicsFromCloud error: $e');
    }
  }

  Future<void> syncCalendarEventsFromCloud() async {
    try {
      final remoteEvents = await ApiService.fetchCalendarEvents(existingEvents: _calendarEvents);
      final validRemote = remoteEvents.where((e) => !_deletedItemIds.contains(e.id)).toList();
      final Map<String, CalendarEvent> evtMap = {for (var e in _calendarEvents) if (!_deletedItemIds.contains(e.id)) e.id: e};
      for (var re in validRemote) {
        String? matchKey = re.id;
        if (!evtMap.containsKey(matchKey)) {
          final titleMatch = evtMap.values.where((e) =>
            e.title.trim().toLowerCase() == re.title.trim().toLowerCase() &&
            ((e.startTime.year == re.startTime.year &&
              e.startTime.month == re.startTime.month &&
              e.startTime.day == re.startTime.day) || (!re.hasExplicitEventDate))
          ).firstOrNull;
          if (titleMatch != null) matchKey = titleMatch.id;
        }

        final local = evtMap[matchKey];
        if (local != null) {
          local.title = re.title.isNotEmpty ? re.title : local.title;
          local.description = re.description;
          local.location = re.location.isNotEmpty ? re.location : local.location;
          local.type = (re.type.isNotEmpty && re.type.toLowerCase() != 'general') ? re.type : local.type;
          local.category = local.type;

          // SAFE DATE PRESERVATION:
          // Check if remote event has a safe, authoritative date or if it collapsed to today
          final now = DateTime.now();
          final isReToday = re.startTime.year == now.year && re.startTime.month == now.month && re.startTime.day == now.day;
          final isLocalNotToday = local.startTime.year != now.year || local.startTime.month != now.month || local.startTime.day != now.day;

          if (isReToday && isLocalNotToday && !re.hasExplicitEventDate) {
            // Remote record lacked an explicit event_date and got today's date:
            // PRESERVE the local event's date (year, month, day) and only update times!
            local.startTime = DateTime(local.startTime.year, local.startTime.month, local.startTime.day, re.startTime.hour, re.startTime.minute, re.startTime.second);
            local.endTime = DateTime(local.endTime.year, local.endTime.month, local.endTime.day, re.endTime.hour, re.endTime.minute, re.endTime.second);
            // Heal the remote record with the correct local date
            ApiService.updateCalendarEventOnBackend(local);
          } else {
            local.startTime = re.startTime;
            local.endTime = re.endTime;
          }

          if (local.updatedAt.isAfter(re.updatedAt)) {
            if (local.isCompleted != re.isCompleted) {
              ApiService.updateCalendarEventOnBackend(local);
            }
          } else {
            local.isCompleted = re.isCompleted;
            local.updatedAt = re.updatedAt;
          }
          evtMap[matchKey!] = local;
        } else {
          evtMap[re.id] = re;
        }
      }
      _calendarEvents = evtMap.values.where((e) => !_deletedItemIds.contains(e.id)).toList();
      _saveEvents();
      reconcileAllReminders();
      notifyListeners();
    } catch (e) {
      debugPrint('[AppProvider] syncCalendarEventsFromCloud error: $e');
    }
  }

  Future<void> syncCareerRoadmapFromCloud() async {
    try {
      final remoteNodes = await ApiService.fetchCareerRoadmapNodes();
      final validRemote = remoteNodes.where((n) => !_deletedItemIds.contains(n.id)).toList();
      
      final Map<String, CareerRoadmapNode> nodeMap = {};
      final Map<String, String> titleToId = {};
      
      for (var n in _careerNodes) {
        if (!_deletedItemIds.contains(n.id)) {
          nodeMap[n.id] = n;
          final normTitle = n.title.trim().toLowerCase();
          if (normTitle.isNotEmpty) titleToId[normTitle] = n.id;
        }
      }

      for (var rn in validRemote) {
        final normTitle = rn.title.trim().toLowerCase();
        final existingId = nodeMap.containsKey(rn.id) ? rn.id : (normTitle.isNotEmpty ? titleToId[normTitle] : null);
        if (existingId != null && nodeMap.containsKey(existingId)) {
          final local = nodeMap[existingId]!;
          local.title = rn.title.isNotEmpty ? rn.title : local.title;
          local.description = rn.description;
          local.section = rn.section;
          local.status = rn.status;
          local.order = rn.order;
          
          if (local.updatedAt.isAfter(rn.updatedAt)) {
            if (local.isCompleted != rn.isCompleted) {
              ApiService.updateCareerNodeOnBackend(local);
            }
          } else {
            local.isCompleted = rn.isCompleted;
            local.status = rn.status;
            local.updatedAt = rn.updatedAt;
          }
          nodeMap[existingId] = local;
        } else {
          nodeMap[rn.id] = rn;
          if (normTitle.isNotEmpty) titleToId[normTitle] = rn.id;
        }
      }

      _careerNodes = nodeMap.values.where((n) => !_deletedItemIds.contains(n.id)).toList();
      _saveCareerNodes();
      notifyListeners();
    } catch (e) {
      debugPrint('[AppProvider] syncCareerRoadmapFromCloud error: $e');
    }
  }

  Future<void> syncJournalEntriesFromCloud() async {
    try {
      final remoteEntries = await ApiService.fetchJournalEntries();
      final validRemote = remoteEntries.where((j) => !_deletedItemIds.contains(j.id)).toList();
      final Map<String, JournalEntry> entryMap = {for (var j in _journalEntries) if (!_deletedItemIds.contains(j.id)) j.id: j};
      for (var rj in validRemote) {
        String? matchKey = rj.id;
        if (!entryMap.containsKey(matchKey)) {
          final titleMatch = entryMap.values.where((j) =>
            j.title.trim().toLowerCase() == rj.title.trim().toLowerCase() &&
            j.date.year == rj.date.year &&
            j.date.month == rj.date.month &&
            j.date.day == rj.date.day
          ).firstOrNull;
          if (titleMatch != null) matchKey = titleMatch.id;
        }

        final local = entryMap[matchKey];
        if (local != null) {
          local.title = rj.title.isNotEmpty ? rj.title : local.title;
          local.content = rj.content.isNotEmpty ? rj.content : local.content;
          local.date = rj.date;
          local.mood = rj.mood.isNotEmpty ? rj.mood : local.mood;
          if (rj.tags.isNotEmpty) local.tags = rj.tags;
          entryMap[matchKey!] = local;
        } else {
          entryMap[rj.id] = rj;
        }
      }
      _journalEntries = entryMap.values.where((j) => !_deletedItemIds.contains(j.id)).toList();
      _saveJournalEntries();
      notifyListeners();
    } catch (e) {
      debugPrint('[AppProvider] syncJournalEntriesFromCloud error: $e');
    }
  }

  Future<void> syncUserProfileFromCloud() async {
    try {
      final res = await ApiService.fetchUserProfileFromBackend();
      if (res['user'] != null && res['user'] is Map) {
        final Map<String, dynamic> u = Map<String, dynamic>.from(res['user']);
        bool changed = false;

        // Restore Pro Subscription on reinstall or profile sync
        final isRemotePro = u['is_premium'] == true ||
            u['isPremium'] == true ||
            (u['subscription_plan'] ?? u['subscriptionPlan'] ?? '').toString().toUpperCase() == 'PRO' ||
            (u['subscription_plan'] ?? u['subscriptionPlan'] ?? '').toString().toUpperCase() == 'PREMIUM' ||
            (res['subscription'] != null &&
                (res['subscription']['isPro'] == true ||
                 res['subscription']['isPremium'] == true ||
                 (res['subscription']['plan'] ?? '').toString().toLowerCase() == 'pro' ||
                 (res['subscription']['plan'] ?? '').toString().toLowerCase() == 'premium'));

        if (isRemotePro && (!_user.isPremium || _user.subscriptionPlan != 'PRO' || !_subscription.isPro)) {
          _user.isPremium = true;
          _user.subscriptionPlan = 'PRO';
          _subscription = UserSubscription(
            id: 'sub_pro_${_user.id}',
            userId: _user.id,
            plan: 'pro',
            status: 'active',
            startedAt: DateTime.now(),
          );
          await _saveSession();
          await _saveSubscriptionState();
          changed = true;
        } else if (!isRemotePro && (_user.isPremium || _user.subscriptionPlan.toUpperCase() == 'PRO')) {
          // Remote says Free -> stale local cache (or expired subscription).
          // Downgrade locally; never push Pro back to the server.
          _user.isPremium = false;
          _user.subscriptionPlan = 'FREE';
          _subscription = UserSubscription.defaultFree(_user.id);
          await _saveSession();
          await _saveSubscriptionState();
          changed = true;
        }

        // 1. Sync Username
        final remoteUsername = (u['username'] ?? '').toString().trim();
        if (remoteUsername.isNotEmpty &&
            remoteUsername.toLowerCase() != 'user' &&
            remoteUsername.toLowerCase() != 'student user') {
          if (_user.username != remoteUsername) {
            _user.username = remoteUsername;
            changed = true;
          }
        }

        // 2. Sync Name (Strictly guard against 'Student User' / 'Alex Johnson' overwrite)
        final remoteName = (u['display_name'] ?? u['displayName'] ?? u['full_name'] ?? u['name'] ?? '').toString().trim();
        final isRemotePlaceholder = remoteName.isEmpty || remoteName == 'Student User' || remoteName == 'Alex Johnson';

        if (!isRemotePlaceholder && remoteName != _user.name) {
          _user.name = remoteName;
          changed = true;
        } else if (isRemotePlaceholder && (_user.name.isEmpty || _user.name == 'Student User' || _user.name == 'Alex Johnson')) {
          if (_user.username.isNotEmpty && _user.username.toLowerCase() != 'user') {
            _user.name = _user.username;
            changed = true;
          } else if (_user.email.contains('@')) {
            _user.name = _user.email.split('@')[0];
            changed = true;
          }
        }

        if (u['focus_score'] != null && u['focus_score'] is num) {
          _user.focusScore = (u['focus_score'] as num).toInt();
          changed = true;
        }
        if (u['active_streak'] != null && u['active_streak'] is num) {
          _user.activeStreak = (u['active_streak'] as num).toInt();
          changed = true;
        }
        if (changed) {
          _saveSession();
          notifyListeners();
        }
      }
    } catch (e) {
      debugPrint('[AppProvider] syncUserProfileFromCloud error: $e');
    }
  }
}
