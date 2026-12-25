import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'providers/app_provider.dart';
import 'services/fcm_service.dart';
import 'services/notification_service.dart';
import 'services/task_reminder_service.dart';
import 'theme/app_theme.dart';
import 'screens/main_navigation.dart';
import 'screens/auth_entry_screen.dart';
import 'screens/calendar_screen.dart';
import 'screens/notifications_screen.dart';
import 'screens/organize_matrix_screen.dart';
import 'screens/priority_matrix_screen.dart';
import 'screens/studies_screen.dart';
import 'screens/todo_screen.dart';

final GlobalKey<NavigatorState> appNavigatorKey = GlobalKey<NavigatorState>();

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  ErrorWidget.builder = (FlutterErrorDetails details) {
    return Container(
      color: const Color(0xFFFFF9F0),
      alignment: Alignment.center,
      padding: const EdgeInsets.all(16),
      child: SingleChildScrollView(
        child: Text(
          'Rendering notice: ${details.exceptionAsString()}',
          style: const TextStyle(color: Color(0xFF1E293B), fontSize: 12),
        ),
      ),
    );
  };

  // Initialize local notifications early (never blocks/crashes app startup)
  try {
    await NotificationService().initializeNotifications(
      onNotificationTap: _handleNotificationPayload,
    );
  } catch (e) {
    debugPrint('[main] NotificationService init error: $e');
  }

  runApp(
    ChangeNotifierProvider(
      create: (_) => AppProvider(),
      child: const ProductivityApp(),
    ),
  );
}

void _handleNotificationPayload(String? payload) {
  if (payload == null || payload.trim().isEmpty) {
    _navigateToScreen(const NotificationsScreen());
    return;
  }
  try {
    final decoded = jsonDecode(payload);
    if (decoded is Map) {
      _handleNotificationData(Map<String, dynamic>.from(decoded));
      return;
    }
  } catch (_) {}
  _navigateToScreen(const NotificationsScreen());
}

void _handleNotificationData(Map<String, dynamic> data) {
  final rawTarget =
      (data['routeTarget'] ?? data['module'] ?? data['entityType'] ?? '').toString();
  final type = (data['type'] ?? '').toString().toLowerCase();
  final recordId =
      (data['recordId'] ?? data['entityId'] ?? data['taskId'] ?? data['eventId'] ?? '')
          .toString();
  final cleanId = recordId.isNotEmpty ? recordId : null;

  final normalized = rawTarget.isNotEmpty
      ? TaskReminderService.normalizeModule(rawTarget)
      : '';

  if (normalized == ReminderModule.studies || type.contains('study')) {
    _navigateToScreen(StudiesScreen(highlightStudyItemId: cleanId));
  } else if (normalized == ReminderModule.calendar || type.contains('event')) {
    final rawEventDate = data['eventDate']?.toString() ?? data['deadline']?.toString();
    final parsedDate = rawEventDate != null
        ? DateTime.tryParse(rawEventDate)?.toLocal()
        : null;
    _navigateToScreen(
      CalendarScreen(initialDate: parsedDate, highlightEventId: cleanId),
    );
  } else if (normalized == ReminderModule.priorityMatrix) {
    _navigateToScreen(PriorityMatrixScreen(highlightTaskId: cleanId));
  } else if (normalized == ReminderModule.organizeMatrix) {
    _navigateToScreen(const OrganizeMatrixScreen());
  } else if (normalized == ReminderModule.todo || type.contains('task')) {
    _navigateToScreen(TodoScreen(highlightTaskId: cleanId));
  } else {
    _navigateToScreen(const NotificationsScreen());
  }
}

void _navigateToScreen(Widget screen) {
  final nav = appNavigatorKey.currentState;
  if (nav == null) return;
  nav.push(MaterialPageRoute(builder: (_) => screen));
}

class ProductivityApp extends StatefulWidget {
  const ProductivityApp({super.key});

  @override
  State<ProductivityApp> createState() => _ProductivityAppState();
}

class _ProductivityAppState extends State<ProductivityApp>
    with WidgetsBindingObserver {
  bool _messagingBootstrapped = false;
  bool _handledPendingLaunchTap = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _bootstrapNotificationsAndFCM();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      try {
        final provider = Provider.of<AppProvider>(context, listen: false);
        provider.drainQueuedBackgroundNotifications();
        provider.reconcileAllReminders();
      } catch (_) {}
    }
  }

  Future<void> _bootstrapNotificationsAndFCM() async {
    if (_messagingBootstrapped) return;
    _messagingBootstrapped = true;

    try {
      await NotificationService().initializeNotifications(
        onNotificationTap: _handleNotificationPayload,
      );
      await NotificationService().requestNotificationPermission();
    } catch (_) {}

    // Reconcile immediately after permission prompt so Android arms pending alarms
    if (mounted) {
      try {
        await Provider.of<AppProvider>(context, listen: false)
            .reconcileAllReminders();
      } catch (_) {}
    }

    try {
      await FCMService().initializeFCM(
        onForegroundMessage: (title, body, data) {
          if (!mounted) return;
          Provider.of<AppProvider>(context, listen: false)
              .ingestRemoteNotification(
            title: title,
            body: body,
            header: 'Alert',
            category: 'FCM',
            colorHex: 0xFF0D5CE5,
          );
        },
        onNotificationOpened: (data) {
          _handleNotificationData(data);
        },
      );
    } catch (e) {
      debugPrint('[ProductivityApp] FCM init error: $e');
    }

    _processPendingLaunchTapWhenReady();
  }

  void _processPendingLaunchTapWhenReady() {
    if (_handledPendingLaunchTap || !mounted) return;
    final provider = Provider.of<AppProvider>(context, listen: false);
    if (!provider.isInitialized || appNavigatorKey.currentState == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _processPendingLaunchTapWhenReady();
      });
      return;
    }

    final launchPayload = NotificationService().consumePendingLaunchPayload();
    if (launchPayload != null) {
      _handledPendingLaunchTap = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _handleNotificationPayload(launchPayload);
      });
      return;
    }

    final initialFcmData = FCMService().consumePendingInitialMessageData();
    if (initialFcmData != null) {
      _handledPendingLaunchTap = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final title = initialFcmData['title']?.toString();
        final body = initialFcmData['body']?.toString();
        if (title != null || body != null) {
          provider.ingestRemoteNotification(
            title: title ?? 'WRINDHA OS',
            body: body ?? '',
            header: 'Alert',
            category: 'FCM',
            colorHex: 0xFF0D5CE5,
          );
        }
        _handleNotificationData(initialFcmData);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = Provider.of<AppProvider>(context);

    if (!provider.isInitialized) {
      return MaterialApp(
        title: 'Wrindha OS',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.lightTheme,
        themeMode: ThemeMode.light,
        home: const Scaffold(
          backgroundColor: Color(0xFFFFF9F0),
          body: Center(
            child: CircularProgressIndicator(color: Color(0xFF2A85FF)),
          ),
        ),
      );
    }

    if (_messagingBootstrapped && !_handledPendingLaunchTap) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _processPendingLaunchTapWhenReady();
      });
    }

    return MaterialApp(
      navigatorKey: appNavigatorKey,
      title: 'Wrindha OS',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      themeMode: ThemeMode.light,
      home: provider.isLoggedIn
          ? const MainNavigationScreen()
          : const AuthEntryScreen(),
    );
  }
}
