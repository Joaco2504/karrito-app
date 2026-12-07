import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:purchases_flutter/purchases_flutter.dart';

import '../../core/config/monetization_config.dart';
import '../../core/errors/error_reporter_service.dart';
import '../../core/errors/karrito_error_catalog.dart';

/// Canonical Karrito subscription tier strings stored in `karrito.users_profile.plan_tier`.
class KarritoPlanTier {
  KarritoPlanTier._();

  static const String free = 'free';
  static const String basic = 'basic_2usd';
  static const String pro = 'pro_3usd';

  static bool isBasic(String tier) {
    final normalized = tier.trim().toLowerCase();
    return normalized == basic || normalized == 'no_ads';
  }

  static bool isPro(String tier) {
    final normalized = tier.trim().toLowerCase();
    return normalized == pro || normalized == 'premium';
  }

  static bool isPaid(String tier) => isBasic(tier) || isPro(tier);

  /// Traduce `subscription_tier` del esquema `core` (`free`, `no_ads`, `premium`)
  /// al identificador canónico de Karrito (`free`, `basic_2usd`, `pro_3usd`).
  static String? fromCoreTier(String? coreTier) {
    switch (coreTier?.trim().toLowerCase()) {
      case 'free':
        return free;
      case 'no_ads':
      case 'basic':
      case 'basic_2usd':
        return basic;
      case 'premium':
      case 'pro':
      case 'pro_3usd':
        return pro;
      default:
        return null;
    }
  }

  static String displayName(String tier) {
    if (isPro(tier)) return 'Plan Pro';
    if (isBasic(tier)) return 'Plan Básico';
    return 'Plan Gratis';
  }
}

class SubscriptionPlanOffer {
  const SubscriptionPlanOffer({
    required this.planTier,
    required this.packageId,
    required this.productId,
    required this.priceLabel,
    this.storePackage,
    this.fallbackProduct,
  });

  final String planTier;
  final String packageId;
  final String productId;
  final String priceLabel;
  final Package? storePackage;
  final StoreProduct? fallbackProduct;
}

class SubscriptionActionOutcome {
  const SubscriptionActionOutcome({
    required this.planTier,
    required this.succeeded,
    this.cancelled = false,
    this.message,
    this.errorCode,
    this.technicalDetail,
  });

  final String planTier;
  final bool succeeded;
  final bool cancelled;
  final String? message;
  final String? errorCode;
  final String? technicalDetail;
}

abstract interface class SubscriptionService {
  bool get isConfigured;
  Future<void> configure({String? appUserId});
  Future<void> identifyUser(String? appUserId);
  Future<String?> fetchActivePlanTier();
  Future<List<SubscriptionPlanOffer>> fetchMonthlyOffers();
  Future<SubscriptionActionOutcome> purchaseMonthlyPlan(String targetTier);
  Future<SubscriptionActionOutcome> restorePurchases();
}

/// Manages Google Play monthly subscriptions (`basic_access` and `pro_access`)
/// via RevenueCat (`purchases_flutter`), safely degrading to development mode
/// while [MonetizationConfig.revenueCatGoogleApiKey] still holds its placeholder.
class RevenueCatSubscriptionService implements SubscriptionService {
  RevenueCatSubscriptionService({
    @visibleForTesting this.getOfferingsOverride,
    @visibleForTesting this.getProductsOverride,
    @visibleForTesting this.forceConfiguredForTest = false,
  });

  @visibleForTesting
  final Future<Offerings> Function()? getOfferingsOverride;

  @visibleForTesting
  final Future<List<StoreProduct>> Function(
    List<String> productIdentifiers, {
    ProductCategory productCategory,
  })?
  getProductsOverride;

  @visibleForTesting
  final bool forceConfiguredForTest;

  bool _sdkConfigured = false;
  String? _identifiedUserId;

  @override
  bool get isConfigured =>
      forceConfiguredForTest ||
      (_sdkConfigured && MonetizationConfig.isRevenueCatConfigured);

  /// Detecta fallas esperables cuando el dispositivo o emulador (por ejemplo,
  /// las pruebas automáticas de Google Play Console) no soporta Google Play
  /// Billing o pierde conexión con el servicio de tienda (`PlatformException`
  /// código `2` / `StoreProblemError` / `Timed out waiting for the billing
  /// service to connect`, o código `3` / `PurchaseNotAllowedError` /
  /// `BILLING_UNAVAILABLE`). En estos casos se degradan precios silenciosamente
  /// sin registrar ni reportar `KRT-PAY-01` a Discord.
  static bool isBillingUnavailableError(Object error) {
    bool matchesMessage(String upperText) {
      return upperText.contains('PURCHASENOTALLOWEDERROR') ||
          upperText.contains('BILLING_UNAVAILABLE') ||
          upperText.contains('BILLING IS NOT AVAILABLE') ||
          upperText.contains('STOREPROBLEMERROR') ||
          upperText.contains('STORE_PROBLEM') ||
          upperText.contains(
            'TIMED OUT WAITING FOR THE BILLING SERVICE TO CONNECT',
          ) ||
          upperText.contains('BILLING SERVICE DISCONNECTED');
    }

    if (error is PlatformException) {
      final rawCode = error.code.trim();
      final upperCode = rawCode.toUpperCase();
      if (rawCode == '2' ||
          rawCode == '3' ||
          upperCode == 'STOREPROBLEMERROR' ||
          upperCode == 'PURCHASENOTALLOWEDERROR' ||
          upperCode.contains('BILLING_UNAVAILABLE')) {
        return true;
      }

      try {
        final parsedCode = PurchasesErrorHelper.getErrorCode(error);
        if (parsedCode == PurchasesErrorCode.purchaseNotAllowedError ||
            parsedCode == PurchasesErrorCode.storeProblemError) {
          return true;
        }
      } catch (_) {
        // Ignore parser errors on non-numeric PlatformException codes.
      }

      final details = error.details;
      if (details is Map) {
        final readable = details['readableErrorCode']?.toString().toUpperCase();
        final underlying = details['underlyingErrorMessage']
            ?.toString()
            .toUpperCase();
        final detailCode = details['code']?.toString().trim();
        if (detailCode == '2' ||
            detailCode == '3' ||
            readable == 'STOREPROBLEMERROR' ||
            readable == 'PURCHASENOTALLOWEDERROR' ||
            (readable != null && matchesMessage(readable)) ||
            (underlying != null && matchesMessage(underlying))) {
          return true;
        }
      }

      final combined = '${error.message ?? ''} ${error.details ?? ''}'
          .toUpperCase();
      if (matchesMessage(combined)) {
        return true;
      }
      return false;
    }

    return matchesMessage(error.toString().toUpperCase());
  }

  /// Pure entitlement resolver matching `supabase/functions/revenuecat-webhook`.
  static String resolveTierFromEntitlements(Iterable<String> activeKeys) {
    final set = activeKeys.map((e) => e.trim()).toSet();
    if (set.contains(MonetizationConfig.entitlementPro)) {
      return KarritoPlanTier.pro;
    }
    if (set.contains(MonetizationConfig.entitlementBasic)) {
      return KarritoPlanTier.basic;
    }
    return KarritoPlanTier.free;
  }

  static List<SubscriptionPlanOffer> defaultFallbackOffers() {
    return const <SubscriptionPlanOffer>[
      SubscriptionPlanOffer(
        planTier: KarritoPlanTier.basic,
        packageId: MonetizationConfig.packageBasicMonthly,
        productId: MonetizationConfig.productBasicId,
        priceLabel: 'USD 2 / mes',
      ),
      SubscriptionPlanOffer(
        planTier: KarritoPlanTier.pro,
        packageId: MonetizationConfig.packageProMonthly,
        productId: MonetizationConfig.productProId,
        priceLabel: 'USD 3 / mes',
      ),
    ];
  }

  @override
  Future<void> configure({String? appUserId}) async {
    if (!MonetizationConfig.isRevenueCatConfigured) {
      debugPrint(
        'Karrito RevenueCat: modo desarrollo (reemplazá REVENUECAT_GOOGLE_API_KEY en monetization_config.dart antes de subir a Google Play).',
      );
      return;
    }
    if (_sdkConfigured) {
      await identifyUser(appUserId);
      return;
    }
    try {
      final config = PurchasesConfiguration(
        MonetizationConfig.revenueCatGoogleApiKey.trim(),
      );
      if (appUserId != null && appUserId.trim().isNotEmpty) {
        config.appUserID = appUserId.trim();
        _identifiedUserId = appUserId.trim();
      }
      await Purchases.configure(config);
      _sdkConfigured = true;
    } catch (e) {
      debugPrint('Karrito RevenueCat configure skipped: $e');
    }
  }

  @override
  Future<void> identifyUser(String? appUserId) async {
    if (!isConfigured) return;
    final trimmed = appUserId?.trim();
    if (trimmed == null || trimmed.isEmpty || trimmed == _identifiedUserId) {
      return;
    }
    try {
      await Purchases.logIn(trimmed);
      _identifiedUserId = trimmed;
    } catch (e) {
      debugPrint('Karrito RevenueCat logIn skipped: $e');
    }
  }

  @override
  Future<String?> fetchActivePlanTier() async {
    if (!isConfigured) return null;
    try {
      final info = await Purchases.getCustomerInfo();
      return resolveTierFromEntitlements(info.entitlements.active.keys);
    } catch (e, st) {
      debugPrint('Karrito RevenueCat getCustomerInfo skipped: $e');
      ErrorReporterService.instance.recordAndReport(
        e,
        context: KarritoErrorContext.planVerification,
        action: 'revenuecat_get_customer_info',
        explicitCode: KarritoErrorCatalog.pay04,
        stackTrace: st,
      );
      return null;
    }
  }

  static String _cleanPriceLabel(StoreProduct? product, String fallback) {
    final price = product?.priceString.trim();
    if (price != null && price.isNotEmpty) {
      return price;
    }
    return fallback;
  }

  static bool _matchesPlanProduct(
    StoreProduct product, {
    required String productId,
    required String basePlanId,
  }) {
    final idLower = product.identifier.trim().toLowerCase();
    final targetProd = productId.trim().toLowerCase();
    final targetBase = basePlanId.trim().toLowerCase();

    if (idLower == targetProd ||
        idLower.startsWith('$targetProd:') ||
        idLower.contains(targetProd)) {
      return true;
    }

    final defaultOpt = product.defaultOption;
    if (defaultOpt != null) {
      final optId = defaultOpt.id.trim().toLowerCase();
      final optProd = defaultOpt.productId.trim().toLowerCase();
      final optStoreProd = defaultOpt.storeProductId.trim().toLowerCase();
      if (optId == targetBase ||
          optId.startsWith('$targetBase:') ||
          optProd == targetProd ||
          optStoreProd == targetProd ||
          optStoreProd.startsWith('$targetProd:')) {
        return true;
      }
    }

    final options = product.subscriptionOptions;
    if (options != null) {
      for (final opt in options) {
        final optId = opt.id.trim().toLowerCase();
        final optProd = opt.productId.trim().toLowerCase();
        final optStoreProd = opt.storeProductId.trim().toLowerCase();
        if (optId == targetBase ||
            optId.startsWith('$targetBase:') ||
            optProd == targetProd ||
            optStoreProd == targetProd ||
            optStoreProd.startsWith('$targetProd:')) {
          return true;
        }
      }
    }
    return false;
  }

  static bool _matchesPlanPackage(
    Package pkg, {
    required List<String> packageIds,
    required String productId,
    required String basePlanId,
  }) {
    final pkgIdLower = pkg.identifier.trim().toLowerCase();
    for (final candidate in packageIds) {
      if (pkgIdLower == candidate.toLowerCase()) {
        return true;
      }
    }
    return _matchesPlanProduct(
      pkg.storeProduct,
      productId: productId,
      basePlanId: basePlanId,
    );
  }

  /// Resolves both monthly plans from RevenueCat [Offerings].
  ///
  /// Searches `offerings.current` first, then `offerings.getOffering('default')`,
  /// and finally all other offerings in `offerings.all.values` so that both
  /// `karrito_basic_2usd` (`basic-monthly`) and `karrito_pro_3usd` (`pro-monthly`)
  /// always read their localized Google Play `storeProduct.priceString` (e.g. ARS)
  /// even if RevenueCat dashboard has them split across separate offerings.
  static List<SubscriptionPlanOffer> resolveMonthlyOffersFromOfferings(
    Offerings offerings,
  ) {
    final orderedPackages = <Package>[];
    final seenOfferingIds = <String>{};

    void addOfferingPackages(Offering? offering) {
      if (offering == null) return;
      if (!seenOfferingIds.add(offering.identifier)) return;
      orderedPackages.addAll(offering.availablePackages);
    }

    addOfferingPackages(offerings.current);
    addOfferingPackages(
      offerings.getOffering(MonetizationConfig.revenueCatOfferingId),
    );
    for (final offering in offerings.all.values) {
      addOfferingPackages(offering);
    }

    Package? findMatching({
      required List<String> packageIds,
      required String productId,
      required String basePlanId,
    }) {
      for (final pkg in orderedPackages) {
        if (_matchesPlanPackage(
          pkg,
          packageIds: packageIds,
          productId: productId,
          basePlanId: basePlanId,
        )) {
          return pkg;
        }
      }
      return null;
    }

    final basicPkg = findMatching(
      packageIds: const <String>[
        MonetizationConfig.packageBasicMonthly,
        MonetizationConfig.basePlanBasicMonthly,
        MonetizationConfig.productBasicId,
      ],
      productId: MonetizationConfig.productBasicId,
      basePlanId: MonetizationConfig.basePlanBasicMonthly,
    );
    final proPkg = findMatching(
      packageIds: const <String>[
        MonetizationConfig.packageProMonthly,
        MonetizationConfig.basePlanProMonthly,
        MonetizationConfig.productProId,
      ],
      productId: MonetizationConfig.productProId,
      basePlanId: MonetizationConfig.basePlanProMonthly,
    );

    return <SubscriptionPlanOffer>[
      SubscriptionPlanOffer(
        planTier: KarritoPlanTier.basic,
        packageId:
            basicPkg?.identifier ?? MonetizationConfig.packageBasicMonthly,
        productId: MonetizationConfig.productBasicId,
        priceLabel: _cleanPriceLabel(basicPkg?.storeProduct, 'USD 2 / mes'),
        storePackage: basicPkg,
      ),
      SubscriptionPlanOffer(
        planTier: KarritoPlanTier.pro,
        packageId: proPkg?.identifier ?? MonetizationConfig.packageProMonthly,
        productId: MonetizationConfig.productProId,
        priceLabel: _cleanPriceLabel(proPkg?.storeProduct, 'USD 3 / mes'),
        storePackage: proPkg,
      ),
    ];
  }

  @override
  Future<List<SubscriptionPlanOffer>> fetchMonthlyOffers() async {
    final fallback = defaultFallbackOffers();
    if (!isConfigured && MonetizationConfig.isRevenueCatConfigured) {
      await configure();
    }
    if (!isConfigured) return fallback;

    try {
      final offerings = await (getOfferingsOverride != null
          ? getOfferingsOverride!()
          : Purchases.getOfferings());
      var resolved = resolveMonthlyOffersFromOfferings(offerings);

      final missingProductIds = <String>[
        for (final offer in resolved)
          if (offer.storePackage == null) offer.productId,
      ];

      if (missingProductIds.isNotEmpty) {
        debugPrint(
          'Karrito RevenueCat: missing packages in offerings ($missingProductIds); '
          'current=${offerings.current?.identifier}, all=${offerings.all.keys.toList()}. '
          'Querying Google Play products directly.',
        );
        try {
          final storeProducts = await (getProductsOverride != null
              ? getProductsOverride!(
                  missingProductIds,
                  productCategory: ProductCategory.subscription,
                )
              : Purchases.getProducts(
                  missingProductIds,
                  productCategory: ProductCategory.subscription,
                ));
          resolved = resolved.map((offer) {
            if (offer.storePackage != null) return offer;
            final basePlanId = offer.planTier == KarritoPlanTier.pro
                ? MonetizationConfig.basePlanProMonthly
                : MonetizationConfig.basePlanBasicMonthly;
            StoreProduct? matched;
            for (final prod in storeProducts) {
              if (_matchesPlanProduct(
                prod,
                productId: offer.productId,
                basePlanId: basePlanId,
              )) {
                matched = prod;
                break;
              }
            }
            if (matched == null) return offer;
            return SubscriptionPlanOffer(
              planTier: offer.planTier,
              packageId: offer.packageId,
              productId: offer.productId,
              priceLabel: _cleanPriceLabel(matched, offer.priceLabel),
              fallbackProduct: matched,
            );
          }).toList();
        } catch (e) {
          debugPrint('Karrito RevenueCat getProducts fallback skipped: $e');
        }
      }

      return resolved;
    } catch (e, st) {
      debugPrint('Karrito RevenueCat getOfferings fallback: $e');
      if (isBillingUnavailableError(e)) {
        return fallback;
      }
      ErrorReporterService.instance.recordAndReport(
        e,
        context: KarritoErrorContext.plansFetch,
        action: 'revenuecat_get_offerings',
        explicitCode: KarritoErrorCatalog.pay01,
        stackTrace: st,
      );
      return fallback;
    }
  }

  @override
  Future<SubscriptionActionOutcome> purchaseMonthlyPlan(
    String targetTier,
  ) async {
    if (!MonetizationConfig.isRevenueCatConfigured) {
      return const SubscriptionActionOutcome(
        planTier: KarritoPlanTier.free,
        succeeded: false,
        message:
            'Las compras con Google Play se habilitan al cargar la clave real de RevenueCat antes de publicar en la tienda.',
      );
    }

    try {
      final offers = await fetchMonthlyOffers();
      final selected = offers.firstWhere(
        (o) => o.planTier == targetTier,
        orElse: () => offers.last,
      );
      final pkg = selected.storePackage;
      final fallbackProduct = selected.fallbackProduct;
      if (pkg == null && fallbackProduct == null) {
        return const SubscriptionActionOutcome(
          planTier: KarritoPlanTier.free,
          succeeded: false,
          message:
              'No encontramos este plan disponible en Google Play ahora. Probá de nuevo en unos minutos.',
        );
      }

      final params = pkg != null
          ? PurchaseParams.package(pkg)
          : PurchaseParams.storeProduct(fallbackProduct!);
      final result = await Purchases.purchase(params);
      final resolvedTier = resolveTierFromEntitlements(
        result.customerInfo.entitlements.active.keys,
      );
      return SubscriptionActionOutcome(
        planTier: resolvedTier,
        succeeded: resolvedTier != KarritoPlanTier.free,
        message: resolvedTier == KarritoPlanTier.pro
            ? 'Plan Pro activado. Ya tenés todas las herramientas desbloqueadas.'
            : (resolvedTier == KarritoPlanTier.basic
                  ? 'Plan Básico activado. Ya podés comprar sin anuncios y hasta 10 listas.'
                  : 'La compra quedó pendiente de confirmación en Google Play.'),
      );
    } on PlatformException catch (e) {
      final errorCode = PurchasesErrorHelper.getErrorCode(e);
      if (errorCode == PurchasesErrorCode.purchaseCancelledError) {
        return const SubscriptionActionOutcome(
          planTier: KarritoPlanTier.free,
          succeeded: false,
          cancelled: true,
        );
      }
      return SubscriptionActionOutcome(
        planTier: KarritoPlanTier.free,
        succeeded: false,
        message: KarritoErrorCatalog.byCode(
          KarritoErrorCatalog.pay02,
        ).userMessage,
        errorCode: KarritoErrorCatalog.pay02,
        technicalDetail: KarritoErrorCatalog.formatTechnicalDetail(e),
      );
    } catch (e) {
      debugPrint('Karrito RevenueCat purchase error: $e');
      return SubscriptionActionOutcome(
        planTier: KarritoPlanTier.free,
        succeeded: false,
        message: KarritoErrorCatalog.byCode(
          KarritoErrorCatalog.pay02,
        ).userMessage,
        errorCode: KarritoErrorCatalog.pay02,
        technicalDetail: KarritoErrorCatalog.formatTechnicalDetail(e),
      );
    }
  }

  @override
  Future<SubscriptionActionOutcome> restorePurchases() async {
    if (!MonetizationConfig.isRevenueCatConfigured) {
      return const SubscriptionActionOutcome(
        planTier: KarritoPlanTier.free,
        succeeded: false,
        message:
            'La restauración de compras se activa cuando la app está conectada a Google Play y RevenueCat.',
      );
    }

    try {
      final info = await Purchases.restorePurchases();
      final tier = resolveTierFromEntitlements(info.entitlements.active.keys);
      return SubscriptionActionOutcome(
        planTier: tier,
        succeeded: true,
        message: tier == KarritoPlanTier.free
            ? 'No encontramos una suscripción activa en esta cuenta de Google Play.'
            : 'Restauramos tu suscripción correctamente.',
      );
    } catch (e) {
      debugPrint('Karrito RevenueCat restore error: $e');
      return SubscriptionActionOutcome(
        planTier: KarritoPlanTier.free,
        succeeded: false,
        message: KarritoErrorCatalog.byCode(
          KarritoErrorCatalog.pay03,
        ).userMessage,
        errorCode: KarritoErrorCatalog.pay03,
        technicalDetail: KarritoErrorCatalog.formatTechnicalDetail(e),
      );
    }
  }
}
