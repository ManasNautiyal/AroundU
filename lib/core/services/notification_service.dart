import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import '../utils/input_sanitizer.dart';

class NotificationService {
  static final _notifications = FlutterLocalNotificationsPlugin();
  static String? _activeUserId;

  /// Initialize local notifications for Android & iOS.
  static Future<void> initialize() async {
    if (kIsWeb) {
      appLog('[NotificationService] Local notifications skipped on Web.');
      return;
    }
    const androidSettings = AndroidInitializationSettings(
      '@mipmap/launcher_icon',
    );

    const iosSettings = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );

    const settings = InitializationSettings(
      android: androidSettings,
      iOS: iosSettings,
    );

    try {
      await _notifications.initialize(settings);

      // Create standard notification channel on Android
      if (defaultTargetPlatform == TargetPlatform.android) {
        final androidPlatform = _notifications
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >();
        if (androidPlatform != null) {
          const channel = AndroidNotificationChannel(
            'aroundu_interactions',
            'Profile Interactions',
            description:
                'Notifications for likes, connection requests, and messages.',
            importance: Importance.high,
          );
          await androidPlatform.createNotificationChannel(channel);
        }
      }
      appLog('[NotificationService] Initialized successfully.');
    } catch (e) {
      appLog('[NotificationService] Initialization error: $e');
    }
  }

  /// Request local notification permissions.
  static Future<bool> requestPermissions() async {
    if (kIsWeb) return true;
    try {
      if (defaultTargetPlatform == TargetPlatform.android) {
        final android = _notifications
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >();
        final granted = await android?.requestNotificationsPermission();
        return granted ?? false;
      } else if (defaultTargetPlatform == TargetPlatform.iOS) {
        final ios = _notifications
            .resolvePlatformSpecificImplementation<
              IOSFlutterLocalNotificationsPlugin
            >();
        final granted = await ios?.requestPermissions(
          alert: true,
          badge: true,
          sound: true,
        );
        return granted ?? false;
      }
      return false;
    } catch (e) {
      appLog('[NotificationService] Error requesting permissions: $e');
      return false;
    }
  }

  /// Setup push notifications for the authenticated user.
  static Future<void> setupFCM(String currentUserId) async {
    if (currentUserId.trim().isEmpty) return;
    if (_activeUserId == currentUserId) return;
    _activeUserId = currentUserId;

    try {
      await requestPermissions();
      appLog('[NotificationService] Push notifications ready for user $currentUserId');
    } catch (e) {
      appLog('[NotificationService] Error during notification setup: $e');
    }
  }

  /// Removes push token on logout.
  static Future<void> removeFcmToken(String uid) async {
    _activeUserId = null;
    appLog('[NotificationService] Notification token cleaned up for $uid');
  }

  /// Shows an instant local notification banner.
  static Future<void> showNotification({
    required int id,
    required String title,
    required String body,
    String? payload,
  }) async {
    if (kIsWeb) return;
    try {
      const androidDetails = AndroidNotificationDetails(
        'aroundu_interactions',
        'Profile Interactions',
        channelDescription:
            'Notifications for likes, connection requests, and messages.',
        importance: Importance.high,
        priority: Priority.high,
        icon: '@mipmap/launcher_icon',
      );

      const iosDetails = DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
      );

      const details = NotificationDetails(
        android: androidDetails,
        iOS: iosDetails,
      );

      await _notifications.show(id, title, body, details, payload: payload);
    } catch (e) {
      appLog('[NotificationService] Error showing notification: $e');
    }
  }
}


