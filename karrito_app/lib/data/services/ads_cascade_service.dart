import 'dart:async';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/config/monetization_config.dart';
import '../../core/config/supabase_config.dart';
import '../../domain/services/core_ad_action_handler.dart';
import '../../domain/services/core_locality_helper.dart';
import '../../domain/services/safe_url_validator.dart';
import '../local/app_database.dart';
import 'core_platform_service.dart';
import 'subscription_service.dart';

/// Placements oficiales del RPC `core.get_active_banner`.
class CoreAdPlacement {
  CoreAdPlacement._();

  static const String homeBanner = 'home_banner';
  static const String interstitial = 'interstitial';
}

/// Resolved ad slot outcome from the local-first cascade.
enum AdSlotSource { none, localAd, admob }

class AdCascadeDecision {
  const AdCascadeDecision.none()
    : source = AdSlotSource.none,
      localAd = null,
      coreBanner = null;
  const AdCascadeDecision.local(CachedAdEntity ad)
    : source = AdSlotSource.localAd,
      localAd = ad,
      coreBanner = null;
  const AdCascadeDecision.coreBanner(CoreCachedBannerEntity banner)
    : source = AdSlotSource.localAd,
      localAd = null,
      coreBanner = banner;
  const AdCascadeDecision.admob()
    : source = AdSlotSource.admob,
      localAd = null,
      coreBanner = null;

  final AdSlotSource source;
  final CachedAdEntity? localAd;
  final CoreCachedBannerEntity? coreBanner;
}

/// Pure, deterministic cascade selector:
/// - Paid tiers (`basic_2usd` / `no_ads`, `pro_3usd` / `premium`) NEVER see
///   local banners, house ads, or Google AdMob.
/// - Free users see the active cached `core` banner for the placement
///   (`home_banner` / `interstitial`), falling back to Google AdMob when empty.
class AdsCascadeSelector {
  AdsCascadeSelector._();

  static const String tierFeatured = 'featured_5usd';
  static const String tierBanner = 'banner_3usd';
  static const String allCitiesKey = 'Todas';

  static bool shouldShowAds(String planTier) {
    final normalized = planTier.trim().toLowerCase();
    return normalized == KarritoPlanTier.free;
  }

  /// Resuelve el anuncio activo desde el caché local de `core.get_active_banner`.
  /// Para planes `no_ads` (`basic_2usd`) o `premium` (`pro_3usd`), siempre
  /// devuelve `AdCascadeDecision.none()` (ni banner local ni AdMob).
  static AdCascadeDecision resolveCorePlacement({
    required List<CoreCachedBannerEntity> coreBanners,
    required String placement,
    required String planTier,
  }) {
    if (!shouldShowAds(planTier)) {
      return const AdCascadeDecision.none();
    }

    for (final banner in coreBanners) {
      final hasVisualContent =
          banner.title.trim().isNotEmpty ||
          (banner.imageUrl?.trim().isNotEmpty ?? false);
      if (banner.placement == placement &&
          banner.campaignId.trim().isNotEmpty &&
          hasVisualContent) {
        return AdCascadeDecision.coreBanner(banner);
      }
    }

    return const AdCascadeDecision.admob();
  }

  static String _fold(String input) {
    const accents = 'áéíóúüñÁÉÍÓÚÜÑ';
    const plain = 'aeiouunAEIOUUN';
    final sb = StringBuffer();
    for (final rune in input.trim().runes) {
      final ch = String.fromCharCode(rune);
      final idx = accents.indexOf(ch);
      sb.write(idx >= 0 ? plain[idx] : ch);
    }
    return sb.toString().toLowerCase();
  }

  static bool _matchesCity(String adCity, String userCity) {
    final fAd = _fold(adCity);
    return fAd == _fold(userCity) || fAd == _fold(allCitiesKey);
  }

  static int _rankAd(CachedAdEntity ad, String userCity) {
    final isFeatured = ad.tier == tierFeatured;
    final isExactCity = _fold(ad.city) == _fold(userCity);
    if (isFeatured && isExactCity) return 0;
    if (isFeatured) return 1;
    if (isExactCity) return 2;
    return 3;
  }

  static AdCascadeDecision resolveBanner({
    required List<CachedAdEntity> cachedAds,
    required String userCity,
    required String planTier,
    DateTime? now,
  }) {
    if (!shouldShowAds(planTier)) {
      return const AdCascadeDecision.none();
    }

    final reference = (now ?? DateTime.now()).toUtc();
    final eligible = cachedAds.where((ad) {
      final hasBanner = ad.bannerUrl != null && ad.bannerUrl!.trim().isNotEmpty;
      return ad.isActive &&
          hasBanner &&
          ad.expiresAt.toUtc().isAfter(reference) &&
          _matchesCity(ad.city, userCity);
    }).toList();

    if (eligible.isEmpty) {
      return const AdCascadeDecision.admob();
    }

    eligible.sort((a, b) {
      final rankCmp = _rankAd(a, userCity).compareTo(_rankAd(b, userCity));
      if (rankCmp != 0) return rankCmp;
      return b.cachedAt.compareTo(a.cachedAt);
    });

    return AdCascadeDecision.local(eligible.first);
  }

  static AdCascadeDecision resolveInterstitial({
    required List<CachedAdEntity> cachedAds,
    required String userCity,
    required String planTier,
    DateTime? now,
  }) {
    if (!shouldShowAds(planTier)) {
      return const AdCascadeDecision.none();
    }

    final reference = (now ?? DateTime.now()).toUtc();
    final eligible = cachedAds.where((ad) {
      final hasFlyer =
          ad.interstitialUrl != null && ad.interstitialUrl!.trim().isNotEmpty;
      return ad.isActive &&
          ad.tier == tierFeatured &&
          hasFlyer &&
          ad.expiresAt.toUtc().isAfter(reference) &&
          _matchesCity(ad.city, userCity);
    }).toList();

    if (eligible.isEmpty) {
      return const AdCascadeDecision.admob();
    }

    eligible.sort((a, b) {
      final rankCmp = _rankAd(a, userCity).compareTo(_rankAd(b, userCity));
      if (rankCmp != 0) return rankCmp;
      return b.cachedAt.compareTo(a.cachedAt);
    });

    return AdCascadeDecision.local(eligible.first);
  }
}

typedef CoreBannerRpcInvoker =
    Future<dynamic> Function(Map<String, dynamic> params);
typedef CoreTrackAdEventRpcInvoker =
    Future<void> Function(Map<String, dynamic> params);
typedef CoreImagePrefetcher = Future<void> Function(String imageUrl);

abstract interface class AdsCascadeService {
  Future<void> initializeMobileAdsSafely();
  Stream<List<CachedAdEntity>> watchCachedAds();
  Stream<List<CoreCachedBannerEntity>> watchCoreBanners();
  Future<void> refreshLocalAds(String? userCity, {String? planTier});
  Future<void> recordImpression(
    String campaignId, {
    String placement = CoreAdPlacement.homeBanner,
  });
  Future<void> recordClick(String campaignId);
  Future<void> preloadAdMobInterstitial();
  Future<bool> showAdMobInterstitialIfReady();
  Future<void> dispose();
}

/// Obtiene los anuncios activos exclusivamente a través del RPC
/// `core.get_active_banner` (`home_banner` e `interstitial`), cachea el último
/// anuncio válido por placement en Drift (`local_core_banners`) y sus imágenes
/// en disco (`DefaultCacheManager`) para uso sin señal, y registra impresiones
/// (deduplicadas en memoria) y clics mediante `core.track_ad_event`.
class SupabaseAdsCascadeService implements AdsCascadeService {
  SupabaseAdsCascadeService({
    required this.db,
    required this.client,
    CorePlatformService? corePlatform,
    @visibleForTesting this.getActiveBannerRpc,
    @visibleForTesting this.trackAdEventRpc,
    @visibleForTesting this.imagePrefetcher,
    @visibleForTesting DateTime Function()? clock,
  }) : _corePlatform = corePlatform ?? SupabaseCorePlatformService(client),
       _clock = clock ?? DateTime.now;

  static const Duration _rpcTimeout = Duration(seconds: 6);

  final AppDatabase db;
  final SupabaseClient? client;
  final CorePlatformService _corePlatform;

  @visibleForTesting
  final CoreBannerRpcInvoker? getActiveBannerRpc;

  @visibleForTesting
  final CoreTrackAdEventRpcInvoker? trackAdEventRpc;

  @visibleForTesting
  final CoreImagePrefetcher? imagePrefetcher;

  final DateTime Function() _clock;

  final Set<String> _trackedImpressionKeys = <String>{};
  bool _mobileAdsInitialized = false;
  InterstitialAd? _cachedAdMobInterstitial;
  bool _loadingInterstitial = false;

  @visibleForTesting
  static LocalCoreBannersCompanion? parseCoreBannerResponse({
    required dynamic rawResponse,
    required String placement,
    required String? localitySlug,
    required DateTime cachedAt,
  }) {
    Map<String, dynamic>? row;
    if (rawResponse is Map) {
      row = Map<String, dynamic>.from(rawResponse);
    } else if (rawResponse is List && rawResponse.isNotEmpty) {
      final first = rawResponse.first;
      if (first is Map) {
        row = Map<String, dynamic>.from(first);
      }
    }
    if (row == null) return null;

    final campaignId =
        (row['campaign_id'] ?? row['id'])?.toString().trim() ?? '';
    final title = row['title']?.toString().trim() ?? '';
    final rawImageUrl = row['image_url']?.toString().trim();
    final safeImageUrl = SafeUrlValidator.isSafeHttpsImageUrl(rawImageUrl)
        ? rawImageUrl
        : null;
    if (campaignId.isEmpty || (title.isEmpty && safeImageUrl == null)) {
      return null;
    }

    final actionType = CoreAdActionHandler.normalizeActionType(
      row['action_type']?.toString(),
    );
    final actionValue = row['action_value']?.toString().trim() ?? '';
    final isHouseAd = row['is_house_ad'] == true;

    return LocalCoreBannersCompanion.insert(
      placement: placement,
      campaignId: campaignId,
      title: title,
      imageUrl: Value<String?>(safeImageUrl),
      actionType: Value<String>(actionType),
      actionValue: Value<String>(actionValue),
      isHouseAd: Value<bool>(isHouseAd),
      localityId: Value<String?>(localitySlug),
      cachedAt: cachedAt,
    );
  }

  @override
  Future<void> initializeMobileAdsSafely() async {
    if (_mobileAdsInitialized) return;
    try {
      await MobileAds.instance.initialize();
      _mobileAdsInitialized = true;
    } catch (e) {
      debugPrint('Karrito MobileAds init skipped in current environment: $e');
    }
  }

  @override
  Stream<List<CachedAdEntity>> watchCachedAds() {
    return db.select(db.localCachedAds).watch();
  }

  @override
  Stream<List<CoreCachedBannerEntity>> watchCoreBanners() {
    return db.select(db.localCoreBanners).watch();
  }

  Future<void> _refreshPlacement({
    required String placement,
    required String? rawLocality,
    required String? localitySlug,
  }) async {
    try {
      dynamic raw;
      if (getActiveBannerRpc != null) {
        final params = <String, dynamic>{
          'p_app_id': SupabaseConfig.coreAppId,
          'p_locality_id': localitySlug,
          'p_placement': placement,
        };
        raw = await getActiveBannerRpc!(params).timeout(_rpcTimeout);
      } else {
        final result = await _corePlatform.getActiveBanner(
          rawLocality: rawLocality,
          placement: placement,
        );
        if (!result.succeeded) {
          // Corte de red, sin sesión o timeout: conservar caché offline.
          return;
        }
        raw = result.rawResponse;
      }

      final parsed = parseCoreBannerResponse(
        rawResponse: raw,
        placement: placement,
        localitySlug: localitySlug,
        cachedAt: _clock().toUtc(),
      );

      if (parsed == null) {
        // RPC succeeded and returned empty -> no active campaign for this placement.
        await (db.delete(
          db.localCoreBanners,
        )..where((t) => t.placement.equals(placement))).go();
        return;
      }

      await db.into(db.localCoreBanners).insertOnConflictUpdate(parsed);

      final imageUrl = parsed.imageUrl.value;
      if (imageUrl != null && imageUrl.isNotEmpty) {
        unawaited(_prefetchImageSafely(imageUrl));
      }
    } catch (e) {
      // Corte de red o timeout: conservar silenciosamente el último anuncio cacheado.
      debugPrint(
        'Karrito core.get_active_banner($placement) skipped (keeping cached banner): $e',
      );
    }
  }

  Future<void> _prefetchImageSafely(String imageUrl) async {
    try {
      if (imagePrefetcher != null) {
        await imagePrefetcher!(imageUrl);
        return;
      }
      await DefaultCacheManager().downloadFile(imageUrl);
    } catch (e) {
      debugPrint('Karrito core ad image prefetch skipped: $e');
    }
  }

  @override
  Future<void> refreshLocalAds(String? userCity, {String? planTier}) async {
    if (planTier != null && !AdsCascadeSelector.shouldShowAds(planTier)) {
      await db.delete(db.localCoreBanners).go();
      return;
    }

    final localitySlug = CoreLocalityHelper.normalizeLocalityId(userCity);
    await Future.wait<void>(<Future<void>>[
      _refreshPlacement(
        placement: CoreAdPlacement.homeBanner,
        rawLocality: userCity,
        localitySlug: localitySlug,
      ),
      _refreshPlacement(
        placement: CoreAdPlacement.interstitial,
        rawLocality: userCity,
        localitySlug: localitySlug,
      ),
    ]);
  }

  Future<void> _sendTrackAdEvent({
    required String campaignId,
    required String eventType,
  }) async {
    final trimmedId = campaignId.trim();
    if (trimmedId.isEmpty || !CoreAdEventType.isValid(eventType)) return;

    if (trackAdEventRpc != null) {
      final params = <String, dynamic>{
        'p_campaign_id': trimmedId,
        'p_app_id': SupabaseConfig.coreAppId,
        'p_event_type': eventType,
      };
      try {
        await trackAdEventRpc!(params).timeout(_rpcTimeout);
      } catch (e) {
        debugPrint('Karrito core.track_ad_event($eventType) skipped: $e');
      }
      return;
    }

    await _corePlatform.trackAdEvent(
      campaignId: trimmedId,
      eventType: eventType,
    );
  }

  @override
  Future<void> recordImpression(
    String campaignId, {
    String placement = CoreAdPlacement.homeBanner,
  }) async {
    final trimmedId = campaignId.trim();
    if (trimmedId.isEmpty) return;
    final dedupKey = '$placement::$trimmedId';
    if (!_trackedImpressionKeys.add(dedupKey)) {
      return;
    }
    await _sendTrackAdEvent(
      campaignId: trimmedId,
      eventType: CoreAdEventType.impression,
    );
  }

  @override
  Future<void> recordClick(String campaignId) async {
    await _sendTrackAdEvent(
      campaignId: campaignId,
      eventType: CoreAdEventType.click,
    );
  }

  @override
  Future<void> preloadAdMobInterstitial() async {
    if (_loadingInterstitial || _cachedAdMobInterstitial != null) return;
    await initializeMobileAdsSafely();
    if (!_mobileAdsInitialized) return;

    _loadingInterstitial = true;
    try {
      await InterstitialAd.load(
        adUnitId: MonetizationConfig.admobInterstitialUnitIdAndroid,
        request: const AdRequest(),
        adLoadCallback: InterstitialAdLoadCallback(
          onAdLoaded: (ad) {
            _loadingInterstitial = false;
            _cachedAdMobInterstitial = ad;
          },
          onAdFailedToLoad: (error) {
            _loadingInterstitial = false;
            debugPrint('Karrito AdMob interstitial preload failed: $error');
          },
        ),
      );
    } catch (e) {
      _loadingInterstitial = false;
      debugPrint('Karrito AdMob interstitial load skipped: $e');
    }
  }

  @override
  Future<bool> showAdMobInterstitialIfReady() async {
    final ad = _cachedAdMobInterstitial;
    if (ad == null) {
      unawaited(preloadAdMobInterstitial());
      return false;
    }

    _cachedAdMobInterstitial = null;
    final completer = Completer<bool>();
    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdDismissedFullScreenContent: (ad) {
        ad.dispose();
        unawaited(preloadAdMobInterstitial());
        if (!completer.isCompleted) completer.complete(true);
      },
      onAdFailedToShowFullScreenContent: (ad, error) {
        ad.dispose();
        unawaited(preloadAdMobInterstitial());
        if (!completer.isCompleted) completer.complete(false);
      },
    );
    try {
      await ad.show();
      return await completer.future.timeout(
        const Duration(seconds: 30),
        onTimeout: () => true,
      );
    } catch (e) {
      ad.dispose();
      return false;
    }
  }

  @override
  Future<void> dispose() async {
    _cachedAdMobInterstitial?.dispose();
    _cachedAdMobInterstitial = null;
  }
}
