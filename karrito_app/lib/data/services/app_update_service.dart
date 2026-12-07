import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:in_app_update/in_app_update.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/config/supabase_config.dart';

/// Resultado seguro de consultar Google Play sobre una actualización disponible.
@immutable
class AppUpdateAvailabilityInfo {
  const AppUpdateAvailabilityInfo({
    required this.updateAvailable,
    this.immediateAllowed = false,
    this.flexibleAllowed = false,
    this.availableVersionCode,
  });

  const AppUpdateAvailabilityInfo.none()
    : updateAvailable = false,
      immediateAllowed = false,
      flexibleAllowed = false,
      availableVersionCode = null;

  final bool updateAvailable;
  final bool immediateAllowed;
  final bool flexibleAllowed;
  final int? availableVersionCode;
}

abstract interface class AppUpdateService {
  /// Consulta silenciosamente si Google Play tiene una versión más nueva de
  /// Karrito. Nunca lanza excepciones ni bloquea el arranque offline.
  Future<AppUpdateAvailabilityInfo> checkForUpdateSafely();

  /// Inicia el flujo de actualización de Google Play (inmediata o flexible) y,
  /// si no está disponible o falla en el dispositivo, abre la ficha de Karrito
  /// en Google Play Store.
  Future<bool> startUpdateOrOpenStore({
    required bool immediateAllowed,
    required bool flexibleAllowed,
  });
}

class PlayStoreAppUpdateService implements AppUpdateService {
  PlayStoreAppUpdateService({
    @visibleForTesting this.checkOverride,
    @visibleForTesting this.performImmediateOverride,
    @visibleForTesting this.startFlexibleOverride,
    @visibleForTesting this.completeFlexibleOverride,
    @visibleForTesting this.openStoreUrlOverride,
    @visibleForTesting this.isAndroidOverride,
  });

  @visibleForTesting
  final Future<AppUpdateInfo> Function()? checkOverride;

  @visibleForTesting
  final Future<AppUpdateResult> Function()? performImmediateOverride;

  @visibleForTesting
  final Future<AppUpdateResult> Function()? startFlexibleOverride;

  @visibleForTesting
  final Future<void> Function()? completeFlexibleOverride;

  @visibleForTesting
  final Future<bool> Function(Uri uri)? openStoreUrlOverride;

  @visibleForTesting
  final bool? isAndroidOverride;

  bool get _isAndroid =>
      isAndroidOverride ??
      (!kIsWeb && defaultTargetPlatform == TargetPlatform.android);

  @override
  Future<AppUpdateAvailabilityInfo> checkForUpdateSafely() async {
    if (!_isAndroid) {
      return const AppUpdateAvailabilityInfo.none();
    }

    try {
      final info = await (checkOverride != null
          ? checkOverride!()
          : InAppUpdate.checkForUpdate());
      final available =
          info.updateAvailability == UpdateAvailability.updateAvailable;
      if (!available) {
        return const AppUpdateAvailabilityInfo.none();
      }
      return AppUpdateAvailabilityInfo(
        updateAvailable: true,
        immediateAllowed: info.immediateUpdateAllowed,
        flexibleAllowed: info.flexibleUpdateAllowed,
        availableVersionCode: info.availableVersionCode,
      );
    } catch (e) {
      debugPrint('Karrito in_app_update check skipped: $e');
      return const AppUpdateAvailabilityInfo.none();
    }
  }

  @override
  Future<bool> startUpdateOrOpenStore({
    required bool immediateAllowed,
    required bool flexibleAllowed,
  }) async {
    if (_isAndroid) {
      try {
        if (immediateAllowed) {
          final result = await (performImmediateOverride != null
              ? performImmediateOverride!()
              : InAppUpdate.performImmediateUpdate());
          if (result == AppUpdateResult.success ||
              result == AppUpdateResult.userDeniedUpdate) {
            return true;
          }
        } else if (flexibleAllowed) {
          final result = await (startFlexibleOverride != null
              ? startFlexibleOverride!()
              : InAppUpdate.startFlexibleUpdate());
          if (result == AppUpdateResult.success) {
            try {
              await (completeFlexibleOverride != null
                  ? completeFlexibleOverride!()
                  : InAppUpdate.completeFlexibleUpdate());
            } catch (e) {
              debugPrint('Karrito completeFlexibleUpdate skipped: $e');
            }
            return true;
          }
          if (result == AppUpdateResult.userDeniedUpdate) {
            return true;
          }
        }
      } catch (e) {
        debugPrint(
          'Karrito Play Store in-app update failed; opening Play Store listing: $e',
        );
      }
    }

    return _openPlayStoreListing();
  }

  Future<bool> _openPlayStoreListing() async {
    final uri = Uri.parse(SupabaseConfig.playStoreUrl);
    if (openStoreUrlOverride != null) {
      try {
        return await openStoreUrlOverride!(uri);
      } catch (_) {
        return false;
      }
    }
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (e) {
      debugPrint('Karrito could not open Play Store listing: $e');
      return false;
    }
  }
}
