import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import '../../core/constants/app_strings.dart';
import '../../domain/services/quantity_fraction_helper.dart';
import '../local/app_database.dart';
import 'core_platform_service.dart';

abstract interface class PushNotificationService {
  Future<void> initializeSafely();

  /// Registra o actualiza el token FCM actual del dispositivo en
  /// `core.device_tokens` (y mantiene compatibilidad con `karrito.users_profile`)
  /// para la sesión activa sin forzar un diálogo de permisos del sistema.
  Future<String?> syncDeviceTokenForActiveSession(String? userId);

  /// Solicita permiso de notificaciones del sistema y registra el token FCM.
  Future<String?> requestPermissionAndRegisterToken(String? userId);

  /// Al cerrar sesión explícitamente, elimina únicamente el token actual de
  /// este dispositivo en `core.device_tokens` para `app_id = 'karrito'`.
  Future<void> unregisterCurrentDeviceToken(String? userId);

  Future<bool> requestLocalNotificationPermission();
  Future<void> schedulePendingItemsReminder({
    required int pendingCount,
    required String listTitle,
    List<String> sampleItemNames = const <String>[],
    Duration delay = const Duration(hours: 4),
  });
  Future<bool> sendTestPendingReminder({
    required int pendingCount,
    required String? listTitle,
    List<String> sampleItemNames = const <String>[],
  });
  Future<void> cancelPendingItemsReminder();
  Future<void> dispose();
}

/// Manages Firebase Cloud Messaging and local scheduled reminders for pending
/// shopping items. Every native SDK call is isolated inside `try / catch` so
/// neither startup nor headless tests can ever crash.
class FirebasePushNotificationService implements PushNotificationService {
  FirebasePushNotificationService(
    this._client, {
    CorePlatformService? corePlatform,
    FlutterLocalNotificationsPlugin? localNotifications,
    @visibleForTesting this.fcmTokenFetcher,
    @visibleForTesting this.tokenRefreshStream,
    @visibleForTesting this.platformOverride,
    @visibleForTesting this.legacyProfileTokenSaver,
  }) : _corePlatform = corePlatform ?? SupabaseCorePlatformService(_client),
       _localNotifications =
           localNotifications ?? FlutterLocalNotificationsPlugin();

  static const int pendingReminderNotificationId = 5301;
  static const int testReminderNotificationId = 5302;
  static const Duration defaultPendingReminderDelay = Duration(hours: 4);
  static const String _reminderChannelId = 'karrito_pending_reminders';
  static const String _reminderChannelName = 'Recordatorios de compras';
  static const String _reminderChannelDescription =
      'Avisos cuando te quedan productos pendientes sin tachar en tu lista.';

  /// Arma una lista corta (hasta 3 productos) con cantidad/fracción y nombre
  /// para mostrar en las notificaciones locales de recordatorio.
  static List<String> buildSampleItemLabels(
    List<ShoppingItemEntity> uncheckedItems,
  ) {
    return uncheckedItems.take(3).map((item) {
      final qty = QuantityFractionHelper.formatDisplayQuantity(
        item.quantity,
        quantityDisplay: item.quantityDisplay,
      );
      final showQty =
          item.quantityDisplay != null ||
          item.quantity != 1 ||
          item.unit != 'u';
      return showQty ? '$qty ${item.unit} ${item.cleanName}' : item.cleanName;
    }).toList();
  }

  final SupabaseClient? _client;
  final CorePlatformService _corePlatform;
  final FlutterLocalNotificationsPlugin _localNotifications;

  @visibleForTesting
  final Future<String?> Function()? fcmTokenFetcher;

  @visibleForTesting
  final Stream<String>? tokenRefreshStream;

  @visibleForTesting
  final String? platformOverride;

  @visibleForTesting
  final Future<void> Function(String userId, String token)?
  legacyProfileTokenSaver;

  bool _firebaseReady = false;
  bool _localNotificationsReady = false;
  bool _timezonesInitialized = false;
  String? _lastRegisteredToken;
  String? _activeUserId;
  StreamSubscription<String>? _tokenRefreshSub;

  @override
  Future<void> initializeSafely() async {
    await Future.wait<void>(<Future<void>>[
      _initializeFirebaseSafely(),
      _initializeLocalNotificationsSafely(),
    ]);
  }

  Future<void> _initializeFirebaseSafely() async {
    if (_firebaseReady) return;
    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp();
      }
      _firebaseReady = true;
    } catch (e) {
      debugPrint('Karrito Firebase init skipped in current environment: $e');
      _firebaseReady = false;
    }
  }

  Future<void> _initializeLocalNotificationsSafely() async {
    if (!_timezonesInitialized) {
      try {
        tz_data.initializeTimeZones();
        _timezonesInitialized = true;
      } catch (e) {
        debugPrint('Karrito timezone init skipped: $e');
      }
    }

    if (_localNotificationsReady) return;
    try {
      const androidSettings = AndroidInitializationSettings(
        '@mipmap/ic_launcher',
      );
      const settings = InitializationSettings(android: androidSettings);
      await _localNotifications.initialize(settings: settings);
      final androidPlugin = _localNotifications
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      await androidPlugin?.createNotificationChannel(
        const AndroidNotificationChannel(
          _reminderChannelId,
          _reminderChannelName,
          description: _reminderChannelDescription,
          importance: Importance.defaultImportance,
        ),
      );
      _localNotificationsReady = true;
    } catch (e) {
      debugPrint('Karrito local notifications init skipped: $e');
      _localNotificationsReady = false;
    }
  }

  @override
  Future<bool> requestLocalNotificationPermission() async {
    await _initializeLocalNotificationsSafely();
    if (!_localNotificationsReady) return false;

    try {
      final androidPlugin = _localNotifications
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      if (androidPlugin != null) {
        final granted = await androidPlugin.requestNotificationsPermission();
        if (granted != null) return granted;
        final enabled = await androidPlugin.areNotificationsEnabled();
        return enabled ?? true;
      }
      return true;
    } catch (e) {
      debugPrint('Karrito local notification permission request skipped: $e');
      return false;
    }
  }

  @override
  Future<void> schedulePendingItemsReminder({
    required int pendingCount,
    required String listTitle,
    List<String> sampleItemNames = const <String>[],
    Duration delay = defaultPendingReminderDelay,
  }) async {
    if (pendingCount <= 0) {
      await cancelPendingItemsReminder();
      return;
    }

    await _initializeLocalNotificationsSafely();
    if (!_localNotificationsReady || !_timezonesInitialized) return;

    try {
      await _localNotifications.cancel(id: pendingReminderNotificationId);
      final scheduledAt = tz.TZDateTime.now(tz.UTC).add(delay);
      const details = NotificationDetails(
        android: AndroidNotificationDetails(
          _reminderChannelId,
          _reminderChannelName,
          channelDescription: _reminderChannelDescription,
          importance: Importance.defaultImportance,
          priority: Priority.defaultPriority,
          icon: '@mipmap/ic_launcher',
        ),
      );

      await _localNotifications.zonedSchedule(
        id: pendingReminderNotificationId,
        title: AppStrings.reminderNotificationTitle,
        body: AppStrings.reminderNotificationBodyWithItems(
          pendingCount,
          listTitle,
          sampleItemNames,
        ),
        scheduledDate: scheduledAt,
        notificationDetails: details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      );
    } catch (e) {
      debugPrint('Karrito local reminder schedule skipped: $e');
    }
  }

  @override
  Future<bool> sendTestPendingReminder({
    required int pendingCount,
    required String? listTitle,
    List<String> sampleItemNames = const <String>[],
  }) async {
    final granted = await requestLocalNotificationPermission();
    if (!granted) return false;
    if (!_localNotificationsReady) return false;

    try {
      const details = NotificationDetails(
        android: AndroidNotificationDetails(
          _reminderChannelId,
          _reminderChannelName,
          channelDescription: _reminderChannelDescription,
          importance: Importance.high,
          priority: Priority.high,
          icon: '@mipmap/ic_launcher',
        ),
      );

      final hasRealPending =
          pendingCount > 0 && listTitle != null && listTitle.trim().isNotEmpty;
      final title = hasRealPending
          ? AppStrings.reminderNotificationTitle
          : AppStrings.testReminderExampleTitle;
      final body = hasRealPending
          ? AppStrings.reminderNotificationBodyWithItems(
              pendingCount,
              listTitle.trim(),
              sampleItemNames,
            )
          : AppStrings.testReminderExampleBody;

      await _localNotifications.show(
        id: testReminderNotificationId,
        title: title,
        body: body,
        notificationDetails: details,
      );
      return true;
    } catch (e) {
      debugPrint('Karrito test reminder notification skipped: $e');
      return false;
    }
  }

  @override
  Future<void> cancelPendingItemsReminder() async {
    await _initializeLocalNotificationsSafely();
    if (!_localNotificationsReady) return;
    try {
      await _localNotifications.cancel(id: pendingReminderNotificationId);
    } catch (e) {
      debugPrint('Karrito local reminder cancel skipped: $e');
    }
  }

  String get _currentPlatform =>
      platformOverride ??
      (defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android');

  void _attachTokenRefreshListener() {
    if (_tokenRefreshSub != null) return;
    final Stream<String> stream;
    if (tokenRefreshStream != null) {
      stream = tokenRefreshStream!;
    } else {
      // ignore: deprecated_member_use
      stream = FirebaseMessaging.instance.onTokenRefresh;
    }

    _tokenRefreshSub = stream.listen((refreshedToken) {
      final trimmed = refreshedToken.trim();
      if (trimmed.isEmpty) return;
      _lastRegisteredToken = trimmed;
      final activeUid =
          _corePlatform.currentUserId ??
          _client?.auth.currentUser?.id ??
          _activeUserId;
      if (activeUid == null || activeUid.trim().isEmpty) return;
      unawaited(_saveToken(activeUid.trim(), trimmed));
    });
  }

  Future<String?> _obtainCurrentFcmToken({
    Duration timeout = const Duration(seconds: 4),
  }) async {
    if (fcmTokenFetcher != null) {
      final fetched = (await fcmTokenFetcher!()).toString().trim();
      return (fetched.isEmpty || fetched == 'null') ? null : fetched;
    }

    final messaging = FirebaseMessaging.instance;
    try {
      // `getToken()` devuelve el token FCM estándar compatible con HTTP v1 y
      // `core.device_tokens.fcm_token` (`register()` devuelve FID).
      // ignore: deprecated_member_use
      final fcmToken = (await messaging.getToken().timeout(timeout))?.trim();
      if (fcmToken != null && fcmToken.isNotEmpty) {
        return fcmToken;
      }
    } catch (e) {
      debugPrint('Karrito FCM getToken skipped: $e');
    }

    return _lastRegisteredToken;
  }

  @override
  Future<String?> syncDeviceTokenForActiveSession(String? userId) async {
    final trimmedUid = userId?.trim() ?? '';
    if (trimmedUid.isEmpty) return null;
    _activeUserId = trimmedUid;

    if (fcmTokenFetcher == null) {
      await _initializeFirebaseSafely();
      if (!_firebaseReady) return null;
    }

    try {
      _attachTokenRefreshListener();
      final token = (await _obtainCurrentFcmToken())?.trim();
      if (token != null && token.isNotEmpty) {
        _lastRegisteredToken = token;
        await _saveToken(trimmedUid, token);
        return token;
      }
      return _lastRegisteredToken;
    } catch (e) {
      debugPrint('Karrito FCM token sync skipped: $e');
      return null;
    }
  }

  @override
  Future<String?> requestPermissionAndRegisterToken(String? userId) async {
    final trimmedUid = userId?.trim() ?? '';
    if (trimmedUid.isEmpty) return null;

    if (fcmTokenFetcher == null) {
      await _initializeFirebaseSafely();
      if (!_firebaseReady) return null;

      try {
        final settings = await FirebaseMessaging.instance.requestPermission(
          alert: true,
          badge: true,
          sound: true,
        );
        final authorized =
            settings.authorizationStatus == AuthorizationStatus.authorized ||
            settings.authorizationStatus == AuthorizationStatus.provisional;
        if (!authorized) {
          return null;
        }
      } catch (e) {
        debugPrint('Karrito FCM permission request skipped: $e');
        return null;
      }
    }

    return syncDeviceTokenForActiveSession(trimmedUid);
  }

  @override
  Future<void> unregisterCurrentDeviceToken(String? userId) async {
    final targetUserId = (userId?.trim().isNotEmpty == true)
        ? userId!.trim()
        : (_corePlatform.currentUserId ?? _activeUserId ?? '').trim();
    _activeUserId = null;
    if (targetUserId.isEmpty) return;

    var tokenToRemove = _lastRegisteredToken?.trim();
    if (tokenToRemove == null || tokenToRemove.isEmpty) {
      if (fcmTokenFetcher != null) {
        try {
          tokenToRemove = (await _obtainCurrentFcmToken(
            timeout: const Duration(seconds: 2),
          ))?.trim();
        } catch (_) {
          tokenToRemove = null;
        }
      } else {
        await _initializeFirebaseSafely();
        if (_firebaseReady) {
          try {
            tokenToRemove = (await _obtainCurrentFcmToken(
              timeout: const Duration(seconds: 2),
            ))?.trim();
          } catch (_) {
            tokenToRemove = null;
          }
        }
      }
    }

    if (tokenToRemove == null || tokenToRemove.isEmpty) return;
    await _corePlatform.deleteDeviceToken(
      userId: targetUserId,
      fcmToken: tokenToRemove,
    );
  }

  Future<void> _saveToken(String userId, String token) async {
    // 1. Destino principal: `core.device_tokens` (`user_id,app_id,fcm_token`).
    await _corePlatform.upsertDeviceToken(
      userId: userId,
      fcmToken: token,
      platform: _currentPlatform,
    );

    // 2. Compatibilidad temporal: mantener `karrito.users_profile.fcm_token`.
    if (legacyProfileTokenSaver != null) {
      try {
        await legacyProfileTokenSaver!(userId, token);
      } catch (e) {
        debugPrint('Karrito legacy FCM token save skipped: $e');
      }
      return;
    }

    final client = _client;
    if (client == null) return;
    try {
      await client
          .from('users_profile')
          .update(<String, dynamic>{'fcm_token': token})
          .eq('id', userId);
    } catch (e) {
      debugPrint('Karrito legacy users_profile FCM token save skipped: $e');
    }
  }

  @override
  Future<void> dispose() async {
    await _tokenRefreshSub?.cancel();
    _tokenRefreshSub = null;
  }
}
