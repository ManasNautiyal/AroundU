import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// Top-level background message handler required by Firebase Messaging.
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  try {
    await Firebase.initializeApp();
  } catch (_) {}
  debugPrint('[FCM] Handling background message: ${message.messageId}');
}

class NotificationService {
  static final _notifications = FlutterLocalNotificationsPlugin();
  static FirebaseMessaging get _fcm => FirebaseMessaging.instance;

  static StreamSubscription<String>? _tokenRefreshSub;
  static StreamSubscription<RemoteMessage>? _foregroundSub;
  static String? _activeUserId;

  /// Initialize local notifications for Android & iOS.
  static Future<void> initialize() async {
    if (kIsWeb) {
      debugPrint('[NotificationService] Local notifications skipped on Web.');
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
            importance: Importance.max,
            playSound: true,
            enableVibration: true,
          );
          await androidPlatform.createNotificationChannel(channel);
        }
      }
    } catch (e) {
      debugPrint('Failed to initialize local notifications: $e');
    }
  }

  /// Request permissions for showing notifications across local and remote platforms.
  static Future<bool> requestPermissions() async {
    bool localGranted = true;
    try {
      if (defaultTargetPlatform == TargetPlatform.android) {
        final androidPlatform = _notifications
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >();
        if (androidPlatform != null) {
          final granted =
              await androidPlatform.requestNotificationsPermission();
          localGranted = granted ?? false;
        }
      } else if (defaultTargetPlatform == TargetPlatform.iOS) {
        final iosPlatform = _notifications
            .resolvePlatformSpecificImplementation<
              IOSFlutterLocalNotificationsPlugin
            >();
        if (iosPlatform != null) {
          final granted = await iosPlatform.requestPermissions(
            alert: true,
            badge: true,
            sound: true,
          );
          localGranted = granted ?? false;
        }
      }

      final fcmSettings = await _fcm.requestPermission(
        alert: true,
        badge: true,
        sound: true,
        provisional: false,
      );

      final fcmGranted =
          fcmSettings.authorizationStatus == AuthorizationStatus.authorized ||
          fcmSettings.authorizationStatus == AuthorizationStatus.provisional;

      return localGranted && fcmGranted;
    } catch (e) {
      debugPrint('[NotificationService] Error requesting permissions: $e');
      return false;
    }
  }

  /// Setup Firebase Cloud Messaging for the authenticated user:
  /// - Sets background handler
  /// - Requests remote notification permissions
  /// - Fetches device FCM token and saves to /users/{uid}/private/account
  /// - Listens for token refresh updates
  /// - Listens for foreground push notifications
  static Future<void> setupFCM(String currentUserId) async {
    if (currentUserId.trim().isEmpty) return;
    if (_activeUserId == currentUserId) return;
    _activeUserId = currentUserId;

    try {
      if (!kIsWeb) {
        // Register background handler (mobile only)
        FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
      }

      // Request notification permissions
      await requestPermissions();

      // Configure foreground notification presentation options
      await _fcm.setForegroundNotificationPresentationOptions(
        alert: true,
        badge: true,
        sound: true,
      );

      // Fetch and persist current FCM token
      String? token;
      try {
        token = await _fcm.getToken();
      } catch (tokenErr) {
        if (kIsWeb) {
          debugPrint(
            '[NotificationService] Web Push FCM token skipped (requires VAPID key configuration): $tokenErr',
          );
        } else {
          rethrow;
        }
      }
      if (token != null && token.isNotEmpty) {
        await saveFcmToken(currentUserId, token);
      }

      // Listen for token refreshes
      await _tokenRefreshSub?.cancel();
      _tokenRefreshSub = _fcm.onTokenRefresh.listen((newToken) {
        if (_activeUserId != null && _activeUserId!.isNotEmpty) {
          saveFcmToken(_activeUserId!, newToken);
        }
      });

      // Handle foreground messages
      await _foregroundSub?.cancel();
      _foregroundSub = FirebaseMessaging.onMessage.listen((RemoteMessage message) {
        final notification = message.notification;
        if (notification != null) {
          showNotification(
            id: message.messageId.hashCode,
            title: notification.title ?? 'AroundU',
            body: notification.body ?? '',
          );
        }
      });

      debugPrint('[NotificationService] FCM setup completed for user $currentUserId');
    } catch (e) {
      debugPrint('[NotificationService] Error during FCM setup: $e');
    }
  }

  /// Persists the device FCM token to /users/{uid}/private/account in Firestore.
  static Future<void> saveFcmToken(String uid, String token) async {
    try {
      await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('private')
          .doc('account')
          .set({
            'fcmToken': token,
            'fcmUpdatedAt': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true));
      debugPrint('[NotificationService] Successfully saved device FCM token for $uid');
    } catch (e) {
      debugPrint('[NotificationService] Error saving FCM token to Firestore: $e');
    }
  }

  /// Removes the device FCM token on logout and unregisters device from notifications.
  static Future<void> removeFcmToken(String uid) async {
    try {
      await _tokenRefreshSub?.cancel();
      await _foregroundSub?.cancel();
      _activeUserId = null;

      if (uid.isNotEmpty) {
        try {
          await FirebaseFirestore.instance
              .collection('users')
              .doc(uid)
              .collection('private')
              .doc('account')
              .set({
                'fcmToken': FieldValue.delete(),
              }, SetOptions(merge: true))
              .timeout(const Duration(seconds: 2));
        } catch (e) {
          debugPrint('[NotificationService] Error removing token from Firestore: $e');
        }
      }

      if (!kIsWeb) {
        try {
          await _fcm.deleteToken().timeout(const Duration(seconds: 2));
        } catch (e) {
          debugPrint('[NotificationService] Error deleting FCM token: $e');
        }
      }
      debugPrint('[NotificationService] Cleaned up FCM token for $uid');
    } catch (e) {
      debugPrint('[NotificationService] Error in removeFcmToken: $e');
    }
  }

  /// Display a local system notification.
  static Future<void> showNotification({
    required int id,
    required String title,
    required String body,
  }) async {
    if (kIsWeb) {
      // On web, use the root navigator to show a SnackBar-style notification
      debugPrint('[NotificationService] Web notification: $title - $body');
      // Web notifications handled via foreground FCM listener + Flutter UI
      // TODO: Implement web Notifications API with VAPID key setup
      return;
    }
    const androidDetails = AndroidNotificationDetails(
      'aroundu_interactions',
      'Profile Interactions',
      channelDescription:
          'Notifications for likes, connection requests, and messages.',
      importance: Importance.max,
      priority: Priority.high,
      showWhen: true,
    );

    const iosDetails = DarwinNotificationDetails();

    const details = NotificationDetails(
      android: androidDetails,
      iOS: iosDetails,
    );

    try {
      await _notifications.show(id, title, body, details);
    } catch (e) {
      debugPrint('Failed to show notification: $e');
    }
  }
}
