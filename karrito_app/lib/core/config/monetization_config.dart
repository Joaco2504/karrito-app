import 'package:flutter/foundation.dart';

/// Topes diarios de uso de IA y longitud máxima por envío para un plan.
@immutable
class AiPlanLimits {
  const AiPlanLimits({required this.dailyUses, required this.maxChars});

  final int dailyUses;
  final int maxChars;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AiPlanLimits &&
          other.dailyUses == dailyUses &&
          other.maxChars == maxChars;

  @override
  int get hashCode => Object.hash(dailyUses, maxChars);
}

/// Configuración centralizada de monetización (Google AdMob + RevenueCat),
/// topes de uso de IA por plan y límites de compresión multimedia para Karrito Android.
abstract final class MonetizationConfig {
  // ---------------------------------------------------------------------------
  // Google AdMob (IDs de producción de Karrito Android)
  // ---------------------------------------------------------------------------

  /// App ID de Google AdMob (sincronizado con AndroidManifest.xml).
  static const String admobAppIdAndroid =
      'ca-app-pub-3394998686748411~2905797025';

  /// Bloque `karrito_banner_lista` (banner adaptativo inferior).
  static const String admobBannerUnitIdAndroid =
      'ca-app-pub-3394998686748411/2518784212';

  /// Bloque `karrito_intersticial_lista` (intersticial de respaldo).
  static const String admobInterstitialUnitIdAndroid =
      'ca-app-pub-3394998686748411/3511255506';

  // ---------------------------------------------------------------------------
  // RevenueCat (proyecto Karrito · solo planes mensuales, sin plan anual)
  // ---------------------------------------------------------------------------

  /// Clave pública SDK de Google Play (`goog_...`) del proyecto `Karrito` en RevenueCat.
  static const String revenueCatGoogleApiKey =
      'goog_tRuWXSFayIybVuZOScsjAbrtZXH';

  /// Devuelve `true` solo cuando se cargó una clave real de RevenueCat.
  static bool get isRevenueCatConfigured {
    final trimmed = revenueCatGoogleApiKey.trim();
    return trimmed.isNotEmpty &&
        trimmed != 'REVENUECAT_GOOGLE_API_KEY' &&
        !trimmed.toUpperCase().contains('TODO');
  }

  /// Offering principal en RevenueCat.
  static const String revenueCatOfferingId = 'default';

  /// Entitlements fijos definidos en `.agents/memory.md` y `revenuecat-webhook`.
  static const String entitlementBasic = 'basic_access';
  static const String entitlementPro = 'pro_access';

  /// Paquetes mensuales dentro del offering `default` (sin opción anual).
  static const String packageBasicMonthly = 'basic_monthly';
  static const String packageProMonthly = 'pro_monthly';

  /// Base plans mensuales configurados en Google Play Console / RevenueCat.
  static const String basePlanBasicMonthly = 'basic-monthly';
  static const String basePlanProMonthly = 'pro-monthly';

  /// IDs de productos en Google Play / RevenueCat.
  static const String productBasicId = 'karrito_basic_2usd';
  static const String productProId = 'karrito_pro_3usd';

  // ---------------------------------------------------------------------------
  // Topes diarios de uso de IA y caracteres por envío según plan
  // ---------------------------------------------------------------------------

  /// Plan gratuito: 3 usos de IA por día y hasta 500 caracteres por envío.
  static const int freeDailyAiUses = 3;
  static const int freeMaxAiChars = 500;

  /// Plan básico (`basic_access`): 15 usos de IA por día y hasta 1.500 caracteres por envío.
  static const int basicDailyAiUses = 15;
  static const int basicMaxAiChars = 1500;

  /// Plan Pro (`pro_access`): 50 usos de IA por día y hasta 3.000 caracteres por envío.
  static const int proDailyAiUses = 50;
  static const int proMaxAiChars = 3000;

  /// Resuelve los límites de IA para un `planTier` (`free`, `basic_2usd`, `pro_3usd`)
  /// o identificador de entitlement (`basic_access`, `pro_access`).
  static AiPlanLimits aiLimitsForPlan(
    String planTier, {
    int? freeDailyOverride,
    int? basicDailyOverride,
    int? proDailyOverride,
    int? freeMaxCharsOverride,
    int? basicMaxCharsOverride,
    int? proMaxCharsOverride,
  }) {
    final normalized = planTier.trim().toLowerCase();
    if (normalized == 'pro_3usd' || normalized == entitlementPro) {
      return AiPlanLimits(
        dailyUses: (proDailyOverride != null && proDailyOverride > 0)
            ? proDailyOverride
            : proDailyAiUses,
        maxChars: (proMaxCharsOverride != null && proMaxCharsOverride > 0)
            ? proMaxCharsOverride
            : proMaxAiChars,
      );
    }
    if (normalized == 'basic_2usd' || normalized == entitlementBasic) {
      return AiPlanLimits(
        dailyUses: (basicDailyOverride != null && basicDailyOverride > 0)
            ? basicDailyOverride
            : basicDailyAiUses,
        maxChars: (basicMaxCharsOverride != null && basicMaxCharsOverride > 0)
            ? basicMaxCharsOverride
            : basicMaxAiChars,
      );
    }
    return AiPlanLimits(
      dailyUses: (freeDailyOverride != null && freeDailyOverride > 0)
          ? freeDailyOverride
          : freeDailyAiUses,
      maxChars: (freeMaxCharsOverride != null && freeMaxCharsOverride > 0)
          ? freeMaxCharsOverride
          : freeMaxAiChars,
    );
  }

  /// Nombre visible en español argentino para un plan o entitlement.
  static String planDisplayName(String planTier) {
    final normalized = planTier.trim().toLowerCase();
    if (normalized == 'pro_3usd' || normalized == entitlementPro) {
      return 'Plan Pro';
    }
    if (normalized == 'basic_2usd' || normalized == entitlementBasic) {
      return 'Plan Básico';
    }
    return 'Plan Gratis';
  }

  // ---------------------------------------------------------------------------
  // Límites de compresión multimedia (`karrito-media-guard`)
  // ---------------------------------------------------------------------------

  /// Duración máxima de dictado por voz antes de cortar/rechazar en cliente.
  static const int maxVoiceDurationSeconds = 60;

  /// Peso máximo del archivo M4A/AAC (500 KB) antes de enviar a `procesar-lista`.
  static const int maxVoiceBytes = 500 * 1024;

  /// Bitrate de grabación de voz en AAC-LC (48 kbps).
  static const int voiceBitRateBps = 48000;

  /// Frecuencia de muestreo de voz (16 kHz mono, óptimo para reconocimiento).
  static const int voiceSampleRateHz = 16000;

  /// Lado mayor máximo al comprimir fotos o capturas antes de enviar a IA.
  /// 1440 px con calidad 82% conserva la legibilidad de capturas largas de
  /// celular con compresión adaptativa hacia <= 400 KB.
  static const int maxImageDimensionPx = 1440;

  /// Calidad JPEG inicial (82%) para fotos y capturas de pantalla.
  static const int imageJpegQuality = 82;

  /// Peso objetivo máximo (400 KB) tras compresión adaptativa de imágenes.
  static const int maxImageTargetBytes = 400 * 1024;

  /// Timeout cliente (en segundos) para envíos de audio/imagen a `procesar-lista`.
  static const int mediaRequestTimeoutSeconds = 70;
}
