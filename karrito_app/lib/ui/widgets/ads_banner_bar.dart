import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/config/monetization_config.dart';
import '../../core/constants/app_strings.dart';
import '../../core/theme/app_theme.dart';
import '../../data/local/app_database.dart';
import '../../data/services/ads_cascade_service.dart';
import '../../domain/services/core_ad_action_handler.dart';
import '../../domain/services/safe_url_validator.dart';
import '../../providers/core_providers.dart';
import '../../providers/shopping_providers.dart';

/// Fixed bottom banner slot on `ShoppingListScreen`:
/// - Completely hidden for `basic_2usd` (`no_ads`) and `pro_3usd` (`premium`).
/// - For `free`, shows the active `core.get_active_banner` (`home_banner`)
///   cached offline via Drift + `CachedNetworkImage`, tracking impressions once
///   and clicks asynchronously via `core.track_ad_event`.
/// - Falls back to Google AdMob banner when no active `core` banner exists.
class KarritoAdsBannerBar extends ConsumerStatefulWidget {
  const KarritoAdsBannerBar({this.urlLauncherOverride, super.key});

  @visibleForTesting
  final Future<bool> Function(Uri uri)? urlLauncherOverride;

  @override
  ConsumerState<KarritoAdsBannerBar> createState() =>
      _KarritoAdsBannerBarState();
}

class _KarritoAdsBannerBarState extends ConsumerState<KarritoAdsBannerBar> {
  final Set<String> _trackedImpressionIds = <String>{};
  BannerAd? _adMobBanner;
  bool _adMobLoaded = false;
  bool _adMobRequested = false;

  @override
  void dispose() {
    _adMobBanner?.dispose();
    super.dispose();
  }

  void _ensureAdMobBannerLoaded() {
    if (_adMobRequested) return;
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    _adMobRequested = true;

    try {
      final ad = BannerAd(
        adUnitId: MonetizationConfig.admobBannerUnitIdAndroid,
        size: AdSize.banner,
        request: const AdRequest(),
        listener: BannerAdListener(
          onAdLoaded: (loadedAd) {
            if (!mounted) {
              loadedAd.dispose();
              return;
            }
            setState(() {
              _adMobBanner = loadedAd as BannerAd;
              _adMobLoaded = true;
            });
          },
          onAdFailedToLoad: (failedAd, error) {
            failedAd.dispose();
            debugPrint('Karrito AdMob banner load skipped: $error');
          },
        ),
      );
      unawaited(
        ad.load().catchError((Object e) {
          ad.dispose();
          debugPrint('Karrito AdMob banner unavailable: $e');
        }),
      );
    } catch (e) {
      debugPrint('Karrito AdMob banner unavailable: $e');
    }
  }

  void _trackImpressionOnce(String campaignId) {
    final trimmed = campaignId.trim();
    if (trimmed.isEmpty || !_trackedImpressionIds.add(trimmed)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(
          ref
              .read(adsCascadeServiceProvider)
              .recordImpression(trimmed, placement: CoreAdPlacement.homeBanner),
        );
      }
    });
  }

  Future<void> _handleCoreBannerTap(CoreCachedBannerEntity banner) async {
    final actionType = CoreAdActionHandler.normalizeActionType(
      banner.actionType,
    );
    if (actionType == CoreAdActionHandler.typeNone) {
      return;
    }

    // Tracking asíncrono sin bloquear la apertura del destino.
    unawaited(
      ref.read(adsCascadeServiceProvider).recordClick(banner.campaignId),
    );
    await CoreAdActionHandler.execute(
      context,
      actionType: actionType,
      actionValue: banner.actionValue,
      urlLauncherOverride: widget.urlLauncherOverride,
    );
  }

  Future<void> _handleLegacyLocalAdTap(CachedAdEntity ad) async {
    final uri = SafeUrlValidator.parseSafeAdUri(ad.actionUrl);
    if (uri == null) {
      debugPrint('Karrito blocked unsafe local ad action_url.');
      return;
    }
    unawaited(ref.read(adsCascadeServiceProvider).recordClick(ad.id));
    try {
      if (widget.urlLauncherOverride != null) {
        await widget.urlLauncherOverride!(uri);
      } else {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      }
    } catch (e) {
      debugPrint('Karrito could not open ad action_url: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final decision = ref.watch(activeBannerDecisionProvider);
    if (decision.source == AdSlotSource.none) {
      return const SizedBox.shrink();
    }

    if (decision.source == AdSlotSource.localAd &&
        decision.coreBanner != null) {
      final banner = decision.coreBanner!;
      _trackImpressionOnce(banner.campaignId);
      final isInteractive =
          CoreAdActionHandler.normalizeActionType(banner.actionType) !=
          CoreAdActionHandler.typeNone;

      return _BannerShell(
        key: const ValueKey<String>('core_home_banner_card'),
        title: banner.title.trim().isNotEmpty
            ? banner.title.trim()
            : (banner.isHouseAd ? AppStrings.appName : 'Comercio local'),
        subtitle: banner.isHouseAd ? AppStrings.appName : null,
        badgeLabel: banner.isHouseAd
            ? AppStrings.houseAdBadge
            : 'Comercio local',
        imageUrl: banner.imageUrl,
        isInteractive: isInteractive,
        onTap: isInteractive ? () => _handleCoreBannerTap(banner) : null,
      );
    }

    if (decision.source == AdSlotSource.localAd && decision.localAd != null) {
      final ad = decision.localAd!;
      _trackImpressionOnce(ad.id);
      return _BannerShell(
        title: ad.businessName,
        subtitle: ad.city,
        badgeLabel: 'Comercio local',
        imageUrl: ad.bannerUrl,
        isInteractive: true,
        onTap: () => _handleLegacyLocalAdTap(ad),
      );
    }

    // Fallback: Google AdMob banner (exclusivo para Plan Gratis).
    _ensureAdMobBannerLoaded();
    if (!_adMobLoaded || _adMobBanner == null) {
      return const SafeArea(top: false, child: SizedBox.shrink());
    }

    return SafeArea(
      top: false,
      child: Container(
        alignment: Alignment.center,
        width: double.infinity,
        height: _adMobBanner!.size.height.toDouble() + 8,
        padding: const EdgeInsets.symmetric(vertical: 4),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface,
          border: Border(
            top: BorderSide(
              color: Theme.of(context).extension<KarritoColors>()!.border,
            ),
          ),
        ),
        child: SizedBox(
          width: _adMobBanner!.size.width.toDouble(),
          height: _adMobBanner!.size.height.toDouble(),
          child: AdWidget(ad: _adMobBanner!),
        ),
      ),
    );
  }
}

class _BannerShell extends StatelessWidget {
  const _BannerShell({
    required this.title,
    required this.badgeLabel,
    required this.isInteractive,
    this.subtitle,
    this.imageUrl,
    this.onTap,
    super.key,
  });

  final String title;
  final String? subtitle;
  final String badgeLabel;
  final String? imageUrl;
  final bool isInteractive;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final karritoColors = theme.extension<KarritoColors>()!;

    return SafeArea(
      top: false,
      child: Container(
        decoration: BoxDecoration(
          color: theme.colorScheme.surface,
          border: Border(
            top: BorderSide(color: karritoColors.border, width: 1),
          ),
        ),
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
        child: Semantics(
          button: isInteractive,
          label: 'Anuncio: $title',
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: onTap,
            child: Container(
              height: 54,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: karritoColors.fieldSurface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: karritoColors.border, width: 1),
              ),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (imageUrl != null && imageUrl!.trim().isNotEmpty)
                    CachedNetworkImage(
                      imageUrl: imageUrl!.trim(),
                      fit: BoxFit.cover,
                      errorWidget: (_, _, _) => _BannerFallback(
                        title: title,
                        subtitle: subtitle,
                        showArrow: isInteractive,
                      ),
                      placeholder: (_, _) => _BannerFallback(
                        title: title,
                        subtitle: subtitle,
                        showArrow: isInteractive,
                      ),
                    )
                  else
                    _BannerFallback(
                      title: title,
                      subtitle: subtitle,
                      showArrow: isInteractive,
                    ),
                  Positioned(
                    top: 4,
                    left: 6,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.65),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        badgeLabel,
                        style: const TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BannerFallback extends StatelessWidget {
  const _BannerFallback({
    required this.title,
    this.subtitle,
    this.showArrow = true,
  });

  final String title;
  final String? subtitle;
  final bool showArrow;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final karritoColors = theme.extension<KarritoColors>()!;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Row(
        children: [
          Icon(
            Icons.storefront_rounded,
            size: 20,
            color: karritoColors.accentSoft,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                if (subtitle != null && subtitle!.trim().isNotEmpty)
                  Text(
                    subtitle!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: karritoColors.textSecondary,
                    ),
                  ),
              ],
            ),
          ),
          if (showArrow)
            Icon(Icons.open_in_new_rounded, size: 17, color: karritoColors.cta),
        ],
      ),
    );
  }
}
