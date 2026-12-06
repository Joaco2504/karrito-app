import 'dart:async';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/config/supabase_config.dart';
import '../../domain/services/core_locality_helper.dart';
import '../local/app_database.dart';
import 'core_platform_service.dart';
import 'subscription_service.dart';

/// Razón de bloqueo o acceso normal resuelta a partir de `core.record_activity`.
enum CoreGateReason { allowed, maintenance, updateRequired, accountBlocked }

/// Estado evaluado del acceso a la app según el control de plataforma `core`.
@immutable
class CoreAppGateState {
  const CoreAppGateState({
    required this.reason,
    this.message,
    this.minVersion,
    this.currentVersion,
    this.isDisabled = false,
  });

  const CoreAppGateState.allowed()
    : reason = CoreGateReason.allowed,
      message = null,
      minVersion = null,
      currentVersion = null,
      isDisabled = false;

  final CoreGateReason reason;
  final String? message;
  final String? minVersion;
  final String? currentVersion;
  final bool isDisabled;

  bool get isBlocked => reason != CoreGateReason.allowed;

  /// Evalúa la respuesta de `core.record_activity` contra la versión instalada.
  factory CoreAppGateState.fromActivity(
    CoreActivitySnapshot snapshot, {
    required String currentVersion,
  }) {
    final normalizedStatus = snapshot.appStatus.trim().toLowerCase();
    if (normalizedStatus.isNotEmpty && normalizedStatus != 'active') {
      return CoreAppGateState(
        reason: CoreGateReason.maintenance,
        message: snapshot.maintenanceMessage,
        isDisabled: normalizedStatus == 'disabled',
      );
    }

    if (CoreVersionHelper.isVersionBelowMinimum(
      currentVersion: currentVersion,
      minVersion: snapshot.minVersion,
    )) {
      return CoreAppGateState(
        reason: CoreGateReason.updateRequired,
        minVersion: snapshot.minVersion,
        currentVersion: CoreVersionHelper.extractSemanticVersion(
          currentVersion,
        ),
      );
    }

    final globalStatus = snapshot.globalStatus.trim().toLowerCase();
    final membershipStatus = snapshot.membershipStatus.trim().toLowerCase();
    if (globalStatus == 'banned' || membershipStatus == 'suspended') {
      return const CoreAppGateState(reason: CoreGateReason.accountBlocked);
    }

    return const CoreAppGateState.allowed();
  }
}

/// Respuesta estructurada del RPC `core.record_activity`.
@immutable
class CoreActivitySnapshot {
  const CoreActivitySnapshot({
    required this.appStatus,
    this.minVersion,
    this.maintenanceMessage,
    required this.membershipStatus,
    this.subscriptionTier,
    required this.globalStatus,
  });

  final String appStatus;
  final String? minVersion;
  final String? maintenanceMessage;
  final String membershipStatus;
  final String? subscriptionTier;
  final String globalStatus;

  /// Traduce `subscription_tier` de `core` (`free`, `no_ads`, `premium`) al
  /// identificador interno de plan de Karrito (`free`, `basic_2usd`, `pro_3usd`).
  String? get mappedKarritoPlanTier =>
      KarritoPlanTier.fromCoreTier(subscriptionTier);

  static CoreActivitySnapshot? tryParse(dynamic raw) {
    Map<String, dynamic>? map;
    if (raw is Map) {
      map = Map<String, dynamic>.from(raw);
    } else if (raw is List && raw.isNotEmpty && raw.first is Map) {
      map = Map<String, dynamic>.from(raw.first as Map);
    }
    if (map == null) return null;

    String? cleanOptional(dynamic value) {
      final s = value?.toString().trim();
      return (s == null || s.isEmpty) ? null : s;
    }

    return CoreActivitySnapshot(
      appStatus: cleanOptional(map['app_status']) ?? 'active',
      minVersion: cleanOptional(map['min_version']),
      maintenanceMessage: cleanOptional(map['maintenance_message']),
      membershipStatus: cleanOptional(map['membership_status']) ?? 'active',
      subscriptionTier: cleanOptional(map['subscription_tier']),
      globalStatus: cleanOptional(map['global_status']) ?? 'active',
    );
  }
}

@immutable
class CoreActivityCheckOutcome {
  const CoreActivityCheckOutcome({
    required this.gateState,
    this.snapshot,
    this.skippedByThrottle = false,
  });

  const CoreActivityCheckOutcome.throttled()
    : gateState = const CoreAppGateState.allowed(),
      snapshot = null,
      skippedByThrottle = true;

  final CoreAppGateState gateState;
  final CoreActivitySnapshot? snapshot;
  final bool skippedByThrottle;
}

typedef CoreActivityRpcInvoker =
    Future<dynamic> Function(Map<String, dynamic> params);
typedef CoreAppVersionLoader = Future<String> Function();

abstract interface class CoreLifecycleService {
  Future<CoreActivityCheckOutcome?> recordActivityIfNeeded({
    String? rawLocality,
    bool force = false,
  });
}

/// Gestiona el registro de actividad y el control remoto de acceso mediante el
/// RPC `core.record_activity` con throttle de 15 minutos persistido en Drift y
/// timeout máximo de 4 segundos para no bloquear nunca la apertura sin señal.
class SupabaseCoreLifecycleService implements CoreLifecycleService {
  SupabaseCoreLifecycleService({
    required this.db,
    required this.client,
    CorePlatformService? corePlatform,
    @visibleForTesting this.rpcInvoker,
    @visibleForTesting this.appVersionLoader,
    @visibleForTesting DateTime Function()? clock,
  }) : _corePlatform = corePlatform ?? SupabaseCorePlatformService(client),
       _clock = clock ?? DateTime.now;

  static const Duration throttleDuration = Duration(minutes: 15);
  static const Duration rpcTimeout = Duration(seconds: 4);
  static const String fallbackVersionName = '1.0.0';
  static const MethodChannel _diagnosticsChannel = MethodChannel(
    'com.karrito.app/diagnostics',
  );

  final AppDatabase db;
  final SupabaseClient? client;
  final CorePlatformService _corePlatform;

  @visibleForTesting
  final CoreActivityRpcInvoker? rpcInvoker;

  @visibleForTesting
  final CoreAppVersionLoader? appVersionLoader;

  final DateTime Function() _clock;

  String? _cachedVersionName;
  DateTime? _lastRecordedAtMemoryUtc;
  bool _inFlight = false;

  Future<String> _resolveAppVersion() async {
    if (_cachedVersionName != null) return _cachedVersionName!;
    if (appVersionLoader != null) {
      try {
        final loaded = await appVersionLoader!();
        final semver = CoreVersionHelper.extractSemanticVersion(loaded);
        _cachedVersionName = semver;
        return semver;
      } catch (_) {
        return fallbackVersionName;
      }
    }

    try {
      final raw = await _diagnosticsChannel
          .invokeMapMethod<String, dynamic>('getDeviceInfo')
          .timeout(const Duration(seconds: 2));
      final rawVersion =
          raw?['versionName']?.toString() ??
          raw?['appVersion']?.toString() ??
          fallbackVersionName;
      final semver = CoreVersionHelper.extractSemanticVersion(rawVersion);
      _cachedVersionName = semver;
      return semver;
    } catch (_) {
      return fallbackVersionName;
    }
  }

  Future<DateTime?> _readLastActivityAt() async {
    try {
      final row = await (db.select(
        db.localPreferences,
      )..where((t) => t.id.equals(1))).getSingleOrNull();
      return row?.lastCoreActivityAt;
    } catch (_) {
      return null;
    }
  }

  Future<void> _persistActivityResult({
    required DateTime recordedAtUtc,
    String? mappedPlanTier,
  }) async {
    try {
      await db
          .into(db.localPreferences)
          .insertOnConflictUpdate(
            LocalPreferencesCompanion(
              id: const Value(1),
              lastCoreActivityAt: Value<DateTime?>(recordedAtUtc),
              planTier: mappedPlanTier != null
                  ? Value(mappedPlanTier)
                  : const Value.absent(),
            ),
          );
    } catch (e) {
      debugPrint('Karrito core record_activity local persist skipped: $e');
    }
  }

  @override
  Future<CoreActivityCheckOutcome?> recordActivityIfNeeded({
    String? rawLocality,
    bool force = false,
  }) async {
    if (_inFlight && !force) return null;
    if (rpcInvoker == null && !_corePlatform.hasActiveSession) {
      return null;
    }

    final nowUtc = _clock().toUtc();
    if (!force) {
      if (_lastRecordedAtMemoryUtc != null &&
          nowUtc.difference(_lastRecordedAtMemoryUtc!) < throttleDuration) {
        return const CoreActivityCheckOutcome.throttled();
      }
      final lastAt = await _readLastActivityAt();
      if (lastAt != null &&
          nowUtc.difference(lastAt.toUtc()) < throttleDuration) {
        _lastRecordedAtMemoryUtc = lastAt.toUtc();
        return const CoreActivityCheckOutcome.throttled();
      }
    }

    _inFlight = true;
    try {
      final localitySlug = CoreLocalityHelper.normalizeLocalityId(rawLocality);
      final appVersion = await _resolveAppVersion();
      final params = <String, dynamic>{
        'p_app_id': SupabaseConfig.coreAppId,
        'p_locality_id': localitySlug,
        'p_app_version': appVersion,
      };

      final dynamic rawResponse = rpcInvoker != null
          ? await rpcInvoker!(params).timeout(rpcTimeout)
          : await _corePlatform.recordActivityRaw(
              rawLocality: rawLocality,
              appVersion: appVersion,
            );

      final snapshot = CoreActivitySnapshot.tryParse(rawResponse);
      if (snapshot == null) {
        return null;
      }

      _lastRecordedAtMemoryUtc = nowUtc;
      await _persistActivityResult(
        recordedAtUtc: nowUtc,
        mappedPlanTier: snapshot.mappedKarritoPlanTier,
      );

      final gateState = CoreAppGateState.fromActivity(
        snapshot,
        currentVersion: appVersion,
      );
      return CoreActivityCheckOutcome(gateState: gateState, snapshot: snapshot);
    } on TimeoutException {
      debugPrint(
        'Karrito core.record_activity timed out after ${rpcTimeout.inSeconds}s; opening app normally.',
      );
      return null;
    } catch (e) {
      debugPrint('Karrito core.record_activity skipped: $e');
      return null;
    } finally {
      _inFlight = false;
    }
  }
}
