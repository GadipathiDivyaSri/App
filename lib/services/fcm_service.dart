import 'dart:convert';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'notification_service.dart';

const String _kFcmQueueKey = 'wrindha_fcm_inbox_queue_v1';
const String _kFcmTokenCacheKey = 'wrindha_fcm_token_cache_v1';

/// Top-level background/terminated FCM message handler required by Firebase Messaging.
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  try {
    await Firebase.initializeApp();
  } catch (_) {}
  await FCMService.handleBackgroundMessage(message);
}

/// Manages Firebase Cloud Messaging (FCM) initialization, token lifecycle,
/// foreground/background/terminated message handling, and notification taps.
///
/// NOTE: Per project requirements, FCM tokens are cached locally only and are
/// NOT transmitted to or stored in existing backend services.
class FCMService {
  FCMService._internal();
  static final FCMService _instance = FCMService._internal();
  factory FCMService() => _instance;

  bool _isInitialized = false;
  bool get isInitialized => _isInitialized;

  String? _currentToken;
  String? get currentToken => _currentToken;
  final ValueNotifier<String?> tokenNotifier = ValueNotifier<String?>(null);

  final NotificationService _notificationService = NotificationService();

  void Function(String title, String body, Map<String, dynamic> data)?
      _onMessageReceived;
  void Function(Map<String, dynamic> data)? _onNotificationOpened;

  Map<String, dynamic>? _pendingInitialMessageData;

  Map<String, dynamic>? consumePendingInitialMessageData() {
    final data = _pendingInitialMessageData;
    _pendingInitialMessageData = null;
    return data;
  }

  /// Safely persists an incoming background message so it appears inside the
  /// in-app Notifications & Reminders screen on next open.
  static Future<void> handleBackgroundMessage(RemoteMessage message) async {
    try {
      final title = message.notification?.title ??
          message.data['title']?.toString() ??
          'WRINDHA OS';
      final body = message.notification?.body ??
          message.data['body']?.toString() ??
          message.data['message']?.toString() ??
          '';
      if (title.isEmpty && body.isEmpty) return;

      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_kFcmQueueKey);
      final List<dynamic> list = raw != null && raw.isNotEmpty
          ? (jsonDecode(raw) as List<dynamic>)
          : [];
      list.insert(0, {
        'id': message.messageId ??
            'fcm_${DateTime.now().millisecondsSinceEpoch}',
        'title': title,
        'body': body,
        'timestamp': DateTime.now().toIso8601String(),
        'data': message.data,
      });
      // Cap queued background entries to keep storage small
      final trimmed = list.length > 50 ? list.sublist(0, 50) : list;
      await prefs.setString(_kFcmQueueKey, jsonEncode(trimmed));

      // For data-only FCM messages in background/terminated, show local banner
      if (message.notification == null && (title.isNotEmpty || body.isNotEmpty)) {
        final notifService = NotificationService();
        await notifService.initializeNotifications();
        final id = DateTime.now().millisecondsSinceEpoch % 1000000;
        await notifService.showInstantNotification(
          id: id,
          title: title,
          body: body,
          payload: jsonEncode({
            'type': 'fcm_push',
            ...message.data,
          }),
        );
      }
      debugPrint('[FCMService] Background message handled: ${message.messageId}');
    } catch (e) {
      debugPrint('[FCMService] handleBackgroundMessage failed safely: $e');
    }
  }

  /// Drains any FCM messages captured while the app was backgrounded/terminated.
  Future<List<Map<String, dynamic>>> consumeQueuedBackgroundMessages() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_kFcmQueueKey);
      if (raw == null || raw.isEmpty) return [];
      final List<dynamic> list = jsonDecode(raw);
      await prefs.remove(_kFcmQueueKey);
      return list
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    } catch (e) {
      debugPrint('[FCMService] consumeQueuedBackgroundMessages failed: $e');
      return [];
    }
  }

  Future<void> initializeFCM({
    void Function(String title, String body, Map<String, dynamic> data)?
        onForegroundMessage,
    void Function(Map<String, dynamic> data)? onNotificationOpened,
  }) async {
    if (onForegroundMessage != null) _onMessageReceived = onForegroundMessage;
    if (onNotificationOpened != null) _onNotificationOpened = onNotificationOpened;
    if (_isInitialized || kIsWeb) return;

    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp();
      }
    } catch (e) {
      debugPrint('[FCMService] Firebase.initializeApp failed safely: $e');
      return;
    }

    try {
      FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);

      final messaging = FirebaseMessaging.instance;

      await messaging.setForegroundNotificationPresentationOptions(
        alert: true,
        badge: true,
        sound: true,
      );

      // Request notification permissions safely
      try {
        final settings = await messaging.requestPermission(
          alert: true,
          badge: true,
          sound: true,
          provisional: false,
        );
        debugPrint(
          '[FCMService] Notification authorization status: ${settings.authorizationStatus}',
        );
      } catch (e) {
        debugPrint('[FCMService] requestPermission failed safely: $e');
      }

      // Generate & locally cache FCM token (do NOT send to existing backend)
      try {
        final token = await messaging.getToken();
        if (token != null && token.isNotEmpty) {
          await _cacheTokenLocally(token);
        }
      } catch (e) {
        debugPrint('[FCMService] getToken failed safely: $e');
      }

      // Listen for token refresh
      messaging.onTokenRefresh.listen(
        (newToken) async {
          if (newToken.isNotEmpty) {
            await _cacheTokenLocally(newToken);
            debugPrint('[FCMService] FCM token refreshed locally.');
          }
        },
        onError: (e) {
          debugPrint('[FCMService] onTokenRefresh error: $e');
        },
      );

      // Foreground message handler
      FirebaseMessaging.onMessage.listen(
        (RemoteMessage message) async {
          await handleForegroundMessage(message);
        },
        onError: (e) {
          debugPrint('[FCMService] onMessage error: $e');
        },
      );

      // App opened from background via notification tap
      FirebaseMessaging.onMessageOpenedApp.listen(
        (RemoteMessage message) {
          debugPrint('[FCMService] Opened from background message: ${message.messageId}');
          _onNotificationOpened?.call(Map<String, dynamic>.from(message.data));
        },
        onError: (e) {
          debugPrint('[FCMService] onMessageOpenedApp error: $e');
        },
      );

      // App opened from terminated state via notification tap
      final initialMessage = await messaging.getInitialMessage();
      if (initialMessage != null) {
        debugPrint('[FCMService] Opened from terminated message: ${initialMessage.messageId}');
        _pendingInitialMessageData = {
          ...initialMessage.data,
          if (initialMessage.notification?.title != null)
            'title': initialMessage.notification!.title,
          if (initialMessage.notification?.body != null)
            'body': initialMessage.notification!.body,
        };
      }

      _isInitialized = true;
      debugPrint('[FCMService] Initialized successfully.');
    } catch (e, stack) {
      debugPrint('[FCMService] Initialization failed safely: $e\n$stack');
    }
  }

  Future<void> _cacheTokenLocally(String token) async {
    _currentToken = token;
    tokenNotifier.value = token;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kFcmTokenCacheKey, token);
      debugPrint('[FCMService] FCM token generated (length=${token.length}).');
    } catch (e) {
      debugPrint('[FCMService] Token local cache failed: $e');
    }
  }

  Future<void> handleForegroundMessage(RemoteMessage message) async {
    try {
      final title = message.notification?.title ??
          message.data['title']?.toString() ??
          'WRINDHA OS';
      final body = message.notification?.body ??
          message.data['body']?.toString() ??
          message.data['message']?.toString() ??
          '';

      if (title.isEmpty && body.isEmpty) return;

      // Display an actual Android system notification bar banner
      final notifId = DateTime.now().millisecondsSinceEpoch % 1000000;
      await _notificationService.showInstantNotification(
        id: notifId,
        title: title,
        body: body,
        payload: jsonEncode({
          'type': 'fcm_push',
          ...message.data,
        }),
      );

      // Also notify the in-app provider so it appears in the Notifications screen
      _onMessageReceived?.call(
        title,
        body,
        Map<String, dynamic>.from(message.data),
      );
    } catch (e) {
      debugPrint('[FCMService] handleForegroundMessage failed safely: $e');
    }
  }
}
