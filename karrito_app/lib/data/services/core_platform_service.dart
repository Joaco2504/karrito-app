import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/config/supabase_config.dart';
import '../../domain/services/core_locality_helper.dart';

/// Literales oficiales aceptados por el RPC `core.track_ad_event`.
abstract final class CoreAdEventType {
  static const String impression = 'impression';
  static const String click = 'click';

  static bool isValid(String eventType) =>
      eventType == impression || eventType == click;
}

/// Resultado de consultar `core.get_active_banner`, distinguiendo una respuesta
/// válida vacía (`succeeded: true, rawResponse: null`) de un fallo de red o
/// timeout (`succeeded: false`) para preservar la caché offline.
@immutable
class CoreBannerFetchResult {
  const CoreBannerFetchResult.success(this.rawResponse) : succeeded = true;
  const CoreBannerFetchResult.failure() : succeeded = false, rawResponse = null;

  final bool succeeded;
  final dynamic rawResponse;
}

/// Módulo central dedicado a encapsular toda comunicación con el esquema
/// unificado `core` de Supabase (`supabase.schema('core')`) para `app_id = 'karrito'`.
///
/// Todas las operaciones:
/// - Usan el cliente autenticado del usuario (clave publishable/anon, nunca `service_role`).
/// - Capturan fallos de red y timeouts de forma silenciosa para nunca bloquear
///   el uso offline de las listas de compras.
abstract interface class CorePlatformService {
  bool get hasActiveSession;
  String? get currentUserId;

  /// Invoca `core.record_activity(p_app_id, p_locality_id, p_app_version)`.
  /// Devuelve la respuesta cruda del RPC, o `null` si no hay sesión/red o vence
  /// el timeout.
  Future<dynamic> recordActivityRaw({
    required String? rawLocality,
    required String appVersion,
  });

  /// Upsert del token FCM en `core.device_tokens` usando el índice único
  /// `device_tokens_user_id_app_id_fcm_token_key` (`onConflict: 'user_id,app_id,fcm_token'`).
  Future<bool> upsertDeviceToken({
    required String userId,
    required String fcmToken,
    required String platform,
  });

  /// Elimina únicamente el registro del token actual del dispositivo para
  /// `app_id = 'karrito'` al cerrar sesión de forma explícita.
  Future<bool> deleteDeviceToken({
    required String userId,
    required String fcmToken,
  });

  /// Invoca `core.get_active_banner(p_app_id, p_locality_id, p_placement)`.
  Future<CoreBannerFetchResult> getActiveBanner({
    required String? rawLocality,
    required String placement,
  });

  /// Invoca `core.track_ad_event(p_campaign_id, p_app_id, p_event_type)`
  /// aceptando únicamente `'impression'` y `'click'`.
  Future<bool> trackAdEvent({
    required String campaignId,
    required String eventType,
  });
}

typedef CoreSchemaRpcExecutor =
    Future<dynamic> Function(String fnName, Map<String, dynamic> params);
typedef CoreDeviceTokenUpserter =
    Future<void> Function(Map<String, dynamic> payload, String onConflict);
typedef CoreDeviceTokenDeleter =
    Future<void> Function({
      required String userId,
      required String appId,
      required String fcmToken,
    });

class SupabaseCorePlatformService implements CorePlatformService {
  SupabaseCorePlatformService(
    this._client, {
    @visibleForTesting this.rpcExecutor,
    @visibleForTesting this.deviceTokenUpserter,
    @visibleForTesting this.deviceTokenDeleter,
    @visibleForTesting this.hasActiveSessionOverride,
    @visibleForTesting this.currentUserIdOverride,
    @visibleForTesting DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  static const Duration activityTimeout = Duration(seconds: 4);
  static const Duration tokenTimeout = Duration(seconds: 5);
  static const Duration adsTimeout = Duration(seconds: 6);
  static const String deviceTokensTable = 'device_tokens';
  static const String deviceTokensOnConflict = 'user_id,app_id,fcm_token';

  final SupabaseClient? _client;

  @visibleForTesting
  final CoreSchemaRpcExecutor? rpcExecutor;

  @visibleForTesting
  final CoreDeviceTokenUpserter? deviceTokenUpserter;

  @visibleForTesting
  final CoreDeviceTokenDeleter? deviceTokenDeleter;

  @visibleForTesting
  final bool? hasActiveSessionOverride;

  @visibleForTesting
  final String? currentUserIdOverride;

  final DateTime Function() _clock;

  @override
  bool get hasActiveSession =>
      hasActiveSessionOverride ?? (_client?.auth.currentSession != null);

  @override
  String? get currentUserId =>
      currentUserIdOverride ?? _client?.auth.currentUser?.id;

  @override
  Future<dynamic> recordActivityRaw({
    required String? rawLocality,
    required String appVersion,
  }) async {
    if (!hasActiveSession) return null;
    final activeClient = _client;
    if (rpcExecutor == null && activeClient == null) return null;

    final localitySlug = CoreLocalityHelper.normalizeLocalityId(rawLocality);
    final params = <String, dynamic>{
      'p_app_id': SupabaseConfig.coreAppId,
      'p_locality_id': localitySlug,
      'p_app_version': appVersion,
    };

    try {
      return await (rpcExecutor != null
              ? rpcExecutor!('record_activity', params)
              : activeClient!
                    .schema(SupabaseConfig.coreSchema)
                    .rpc<dynamic>('record_activity', params: params))
          .timeout(activityTimeout);
    } on TimeoutException {
      debugPrint(
        'Karrito core.record_activity timed out after '
        '${activityTimeout.inSeconds}s; continuing offline.',
      );
      return null;
    } catch (e) {
      debugPrint('Karrito core.record_activity skipped: $e');
      return null;
    }
  }

  @override
  Future<bool> upsertDeviceToken({
    required String userId,
    required String fcmToken,
    required String platform,
  }) async {
    final trimmedToken = fcmToken.trim();
    final resolvedUserId = (currentUserId ?? userId).trim();
    if (resolvedUserId.isEmpty || trimmedToken.isEmpty) return false;
    if (!hasActiveSession && deviceTokenUpserter == null) return false;

    final activeClient = _client;
    if (deviceTokenUpserter == null && activeClient == null) return false;

    final normalizedPlatform = platform.trim().toLowerCase() == 'ios'
        ? 'ios'
        : 'android';
    final payload = <String, dynamic>{
      'user_id': resolvedUserId,
      'app_id': SupabaseConfig.coreAppId,
      'fcm_token': trimmedToken,
      'platform': normalizedPlatform,
      'updated_at': _clock().toUtc().toIso8601String(),
    };

    try {
      if (deviceTokenUpserter != null) {
        await deviceTokenUpserter!(
          payload,
          deviceTokensOnConflict,
        ).timeout(tokenTimeout);
      } else {
        await activeClient!
            .schema(SupabaseConfig.coreSchema)
            .from(deviceTokensTable)
            .upsert(payload, onConflict: deviceTokensOnConflict)
            .timeout(tokenTimeout);
      }
      return true;
    } catch (e) {
      debugPrint('Karrito core.device_tokens upsert skipped: $e');
      return false;
    }
  }

  @override
  Future<bool> deleteDeviceToken({
    required String userId,
    required String fcmToken,
  }) async {
    final trimmedToken = fcmToken.trim();
    final resolvedUserId = (userId.trim().isNotEmpty
        ? userId.trim()
        : (currentUserId ?? '').trim());
    if (resolvedUserId.isEmpty || trimmedToken.isEmpty) return false;
    if (!hasActiveSession && deviceTokenDeleter == null) return false;

    final activeClient = _client;
    if (deviceTokenDeleter == null && activeClient == null) return false;

    try {
      if (deviceTokenDeleter != null) {
        await deviceTokenDeleter!(
          userId: resolvedUserId,
          appId: SupabaseConfig.coreAppId,
          fcmToken: trimmedToken,
        ).timeout(tokenTimeout);
      } else {
        await activeClient!
            .schema(SupabaseConfig.coreSchema)
            .from(deviceTokensTable)
            .delete()
            .eq('user_id', resolvedUserId)
            .eq('app_id', SupabaseConfig.coreAppId)
            .eq('fcm_token', trimmedToken)
            .timeout(tokenTimeout);
      }
      return true;
    } catch (e) {
      debugPrint('Karrito core.device_tokens delete skipped: $e');
      return false;
    }
  }

  @override
  Future<CoreBannerFetchResult> getActiveBanner({
    required String? rawLocality,
    required String placement,
  }) async {
    if (!hasActiveSession && rpcExecutor == null) {
      return const CoreBannerFetchResult.failure();
    }
    final activeClient = _client;
    if (rpcExecutor == null && activeClient == null) {
      return const CoreBannerFetchResult.failure();
    }

    final localitySlug = CoreLocalityHelper.normalizeLocalityId(rawLocality);
    final params = <String, dynamic>{
      'p_app_id': SupabaseConfig.coreAppId,
      'p_locality_id': localitySlug,
      'p_placement': placement,
    };

    try {
      final dynamic raw =
          await (rpcExecutor != null
                  ? rpcExecutor!('get_active_banner', params)
                  : activeClient!
                        .schema(SupabaseConfig.coreSchema)
                        .rpc<dynamic>('get_active_banner', params: params))
              .timeout(adsTimeout);
      return CoreBannerFetchResult.success(raw);
    } catch (e) {
      debugPrint(
        'Karrito core.get_active_banner($placement) skipped (keeping cached banner): $e',
      );
      return const CoreBannerFetchResult.failure();
    }
  }

  @override
  Future<bool> trackAdEvent({
    required String campaignId,
    required String eventType,
  }) async {
    final trimmedId = campaignId.trim();
    if (trimmedId.isEmpty || !CoreAdEventType.isValid(eventType)) {
      return false;
    }
    if (!hasActiveSession && rpcExecutor == null) return false;
    final activeClient = _client;
    if (rpcExecutor == null && activeClient == null) return false;

    final params = <String, dynamic>{
      'p_campaign_id': trimmedId,
      'p_app_id': SupabaseConfig.coreAppId,
      'p_event_type': eventType,
    };

    try {
      if (rpcExecutor != null) {
        await rpcExecutor!('track_ad_event', params).timeout(adsTimeout);
      } else {
        await activeClient!
            .schema(SupabaseConfig.coreSchema)
            .rpc<dynamic>('track_ad_event', params: params)
            .timeout(adsTimeout);
      }
      return true;
    } catch (e) {
      debugPrint('Karrito core.track_ad_event($eventType) skipped: $e');
      return false;
    }
  }
}
