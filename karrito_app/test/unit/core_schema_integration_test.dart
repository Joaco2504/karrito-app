import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:karrito_app/core/config/supabase_config.dart';
import 'package:karrito_app/core/constants/app_strings.dart';
import 'package:karrito_app/core/theme/app_theme.dart';
import 'package:karrito_app/data/local/app_database.dart';
import 'package:karrito_app/data/services/ads_cascade_service.dart';
import 'package:karrito_app/data/services/core_lifecycle_service.dart';
import 'package:karrito_app/data/services/subscription_service.dart';
import 'package:karrito_app/domain/services/core_ad_action_handler.dart';
import 'package:karrito_app/domain/services/core_locality_helper.dart';
import 'package:karrito_app/providers/core_providers.dart';
import 'package:karrito_app/ui/screens/core_gate_screen.dart';
import 'package:karrito_app/ui/screens/plans_screen.dart';
import 'package:karrito_app/ui/screens/support_screen.dart';
import 'package:karrito_app/ui/widgets/ads_banner_bar.dart';

void main() {
  group('1. Locality normalization & semantic version comparison', () {
    test(
      'CoreLocalityHelper.normalizeLocalityId strips accents, lowercases, replaces spaces with underscores, and returns null on empty',
      () {
        expect(
          CoreLocalityHelper.normalizeLocalityId('Andalgalá'),
          'andalgala',
        );
        expect(CoreLocalityHelper.normalizeLocalityId('Belén'), 'belen');
        expect(
          CoreLocalityHelper.normalizeLocalityId('Santa María'),
          'santa_maria',
        );
        expect(
          CoreLocalityHelper.normalizeLocalityId(
            '  San Fernando   del Valle de Catamarca ',
          ),
          'san_fernando_del_valle_de_catamarca',
        );
        // NFD-decomposed accents (a + combining acute U+0301)
        expect(
          CoreLocalityHelper.normalizeLocalityId('Andalgala\u0301'),
          'andalgala',
        );
        expect(CoreLocalityHelper.normalizeLocalityId(null), isNull);
        expect(CoreLocalityHelper.normalizeLocalityId(''), isNull);
        expect(CoreLocalityHelper.normalizeLocalityId('   '), isNull);
      },
    );

    test(
      'CoreVersionHelper.isVersionBelowMinimum compares major.minor.patch numerically',
      () {
        expect(
          CoreVersionHelper.isVersionBelowMinimum(
            currentVersion: '1.0.0',
            minVersion: '1.0.0',
          ),
          isFalse,
        );
        expect(
          CoreVersionHelper.isVersionBelowMinimum(
            currentVersion: '1.0.0+11',
            minVersion: '1.0.1',
          ),
          isTrue,
        );
        expect(
          CoreVersionHelper.isVersionBelowMinimum(
            currentVersion: '1.0.0',
            minVersion: '1.2.0',
          ),
          isTrue,
        );
        expect(
          CoreVersionHelper.isVersionBelowMinimum(
            currentVersion: '1.10.0',
            minVersion: '1.2.0',
          ),
          isFalse,
        );
        expect(
          CoreVersionHelper.isVersionBelowMinimum(
            currentVersion: '2.0.0',
            minVersion: '1.9.9',
          ),
          isFalse,
        );
        expect(
          CoreVersionHelper.isVersionBelowMinimum(
            currentVersion: '1.0.0',
            minVersion: null,
          ),
          isFalse,
        );
      },
    );

    test(
      'android/app/build.gradle.kts keeps applicationId = "com.karrito.app"',
      () {
        final gradleText = File(
          'android/app/build.gradle.kts',
        ).readAsStringSync();
        expect(gradleText, contains('applicationId = "com.karrito.app"'));
      },
    );
  });

  group('2. core.record_activity throttle (15m), timeout (4s), and tier sync', () {
    test(
      'enforces 15-minute local throttle, bypasses when forced, and syncs subscription_tier into Drift',
      () async {
        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        await db.select(db.localLists).get();

        var now = DateTime.utc(2026, 12, 4, 15, 0);
        final recordedCalls = <Map<String, dynamic>>[];
        var nextTier = 'no_ads';

        final service = SupabaseCoreLifecycleService(
          db: db,
          client: null,
          clock: () => now,
          appVersionLoader: () async => '1.0.0+11',
          rpcInvoker: (params) async {
            recordedCalls.add(params);
            return <String, dynamic>{
              'app_status': 'active',
              'min_version': '1.0.0',
              'maintenance_message': null,
              'membership_status': 'active',
              'subscription_tier': nextTier,
              'global_status': 'active',
            };
          },
        );

        // 1. First call runs and normalizes locality + semantic version.
        final first = await service.recordActivityIfNeeded(
          rawLocality: 'Andalgalá',
        );
        expect(first, isNotNull);
        expect(first!.skippedByThrottle, isFalse);
        expect(first.gateState.isBlocked, isFalse);
        expect(recordedCalls, hasLength(1));
        expect(recordedCalls.first['p_app_id'], SupabaseConfig.coreAppId);
        expect(recordedCalls.first['p_locality_id'], 'andalgala');
        expect(recordedCalls.first['p_app_version'], '1.0.0');

        final prefsAfterFirst = await (db.select(
          db.localPreferences,
        )..where((t) => t.id.equals(1))).getSingle();
        expect(prefsAfterFirst.planTier, KarritoPlanTier.basic);
        expect(prefsAfterFirst.lastCoreActivityAt, isNotNull);

        // 2. Call 10 minutes later is throttled (no RPC sent).
        now = now.add(const Duration(minutes: 10));
        final throttled = await service.recordActivityIfNeeded(
          rawLocality: 'Andalgalá',
        );
        expect(throttled, isNotNull);
        expect(throttled!.skippedByThrottle, isTrue);
        expect(recordedCalls, hasLength(1));

        // 3. Forced call (e.g. login or locality change) runs even within 15 min.
        nextTier = 'premium';
        final forced = await service.recordActivityIfNeeded(
          rawLocality: 'Santa María',
          force: true,
        );
        expect(forced, isNotNull);
        expect(forced!.skippedByThrottle, isFalse);
        expect(recordedCalls, hasLength(2));
        expect(recordedCalls.last['p_locality_id'], 'santa_maria');

        final prefsAfterForced = await (db.select(
          db.localPreferences,
        )..where((t) => t.id.equals(1))).getSingle();
        expect(prefsAfterForced.planTier, KarritoPlanTier.pro);

        // 4. After 15 minutes pass, normal call runs again.
        now = now.add(const Duration(minutes: 15, seconds: 1));
        final afterWindow = await service.recordActivityIfNeeded(
          rawLocality: null,
        );
        expect(afterWindow, isNotNull);
        expect(afterWindow!.skippedByThrottle, isFalse);
        expect(recordedCalls, hasLength(3));
        expect(recordedCalls.last['p_locality_id'], isNull);
      },
    );

    test(
      'times out cleanly after 4 seconds without throwing or blocking startup',
      () async {
        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        await db.select(db.localLists).get();

        final neverCompletes = Completer<dynamic>();
        final service = SupabaseCoreLifecycleService(
          db: db,
          client: null,
          appVersionLoader: () async => '1.0.0',
          rpcInvoker: (_) => neverCompletes.future,
        );

        final stopwatch = Stopwatch()..start();
        final outcome = await service.recordActivityIfNeeded(
          rawLocality: 'Belén',
        );
        stopwatch.stop();

        expect(outcome, isNull);
        expect(stopwatch.elapsedMilliseconds, greaterThanOrEqualTo(3800));
        expect(stopwatch.elapsedMilliseconds, lessThan(6000));

        // Timestamp must remain null so a subsequent resume can retry.
        final prefs = await (db.select(
          db.localPreferences,
        )..where((t) => t.id.equals(1))).getSingle();
        expect(prefs.lastCoreActivityAt, isNull);
      },
    );
  });

  group(
    '3. Blocking gates: maintenance, disabled, min_version, banned & suspended',
    () {
      test(
        'CoreAppGateState evaluates maintenance, disabled, min_version, banned, and suspended',
        () {
          final maintenance = CoreAppGateState.fromActivity(
            CoreActivitySnapshot.tryParse(<String, dynamic>{
              'app_status': 'maintenance',
              'maintenance_message': 'Volvemos a las 20:00 hs.',
              'min_version': '1.0.0',
              'membership_status': 'active',
              'global_status': 'active',
            })!,
            currentVersion: '1.0.0',
          );
          expect(maintenance.isBlocked, isTrue);
          expect(maintenance.reason, CoreGateReason.maintenance);
          expect(maintenance.message, 'Volvemos a las 20:00 hs.');

          final disabled = CoreAppGateState.fromActivity(
            CoreActivitySnapshot.tryParse(<String, dynamic>{
              'app_status': 'disabled',
              'membership_status': 'active',
              'global_status': 'active',
            })!,
            currentVersion: '1.0.0',
          );
          expect(disabled.isBlocked, isTrue);
          expect(disabled.reason, CoreGateReason.maintenance);
          expect(disabled.isDisabled, isTrue);

          final updateReq = CoreAppGateState.fromActivity(
            CoreActivitySnapshot.tryParse(<String, dynamic>{
              'app_status': 'active',
              'min_version': '1.2.0',
              'membership_status': 'active',
              'global_status': 'active',
            })!,
            currentVersion: '1.0.0',
          );
          expect(updateReq.isBlocked, isTrue);
          expect(updateReq.reason, CoreGateReason.updateRequired);
          expect(updateReq.minVersion, '1.2.0');

          final banned = CoreAppGateState.fromActivity(
            CoreActivitySnapshot.tryParse(<String, dynamic>{
              'app_status': 'active',
              'min_version': '1.0.0',
              'membership_status': 'active',
              'global_status': 'banned',
            })!,
            currentVersion: '1.0.0',
          );
          expect(banned.isBlocked, isTrue);
          expect(banned.reason, CoreGateReason.accountBlocked);

          final suspended = CoreAppGateState.fromActivity(
            CoreActivitySnapshot.tryParse(<String, dynamic>{
              'app_status': 'active',
              'min_version': '1.0.0',
              'membership_status': 'suspended',
              'global_status': 'active',
            })!,
            currentVersion: '1.0.0',
          );
          expect(suspended.isBlocked, isTrue);
          expect(suspended.reason, CoreGateReason.accountBlocked);
        },
      );

      testWidgets(
        'CoreGateScreen renders maintenance message, Play Store update action, and Support option on ban',
        (WidgetTester tester) async {
          // 1. Maintenance gate
          var retried = false;
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.light(),
              home: CoreGateScreen(
                gateState: const CoreAppGateState(
                  reason: CoreGateReason.maintenance,
                  message: 'Estamos actualizando los servidores.',
                ),
                onRetry: () async => retried = true,
              ),
            ),
          );
          expect(find.text(AppStrings.coreMaintenanceTitle), findsOneWidget);
          expect(
            find.text('Estamos actualizando los servidores.'),
            findsOneWidget,
          );
          await tester.tap(
            find.byKey(const ValueKey<String>('core_gate_primary_button')),
          );
          await tester.pumpAndSettle();
          expect(retried, isTrue);

          // 2. Min version update gate -> opens Google Play Store URL
          Uri? launchedStoreUri;
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.light(),
              home: CoreGateScreen(
                gateState: const CoreAppGateState(
                  reason: CoreGateReason.updateRequired,
                  minVersion: '1.3.0',
                  currentVersion: '1.0.0',
                ),
                onRetry: () async {},
                onOpenStoreOverride: (uri) async => launchedStoreUri = uri,
              ),
            ),
          );
          expect(find.text(AppStrings.coreUpdateRequiredTitle), findsOneWidget);
          expect(find.textContaining('1.3.0'), findsOneWidget);
          await tester.tap(
            find.byKey(const ValueKey<String>('core_gate_primary_button')),
          );
          await tester.pumpAndSettle();
          expect(
            launchedStoreUri.toString(),
            'https://play.google.com/store/apps/details?id=com.karrito.app',
          );

          // 3. Banned / suspended gate -> opens SupportScreen
          await tester.pumpWidget(
            ProviderScope(
              child: MaterialApp(
                theme: AppTheme.light(),
                home: CoreGateScreen(
                  gateState: const CoreAppGateState(
                    reason: CoreGateReason.accountBlocked,
                  ),
                  onRetry: () async {},
                ),
              ),
            ),
          );
          expect(find.text(AppStrings.coreAccountBlockedTitle), findsOneWidget);
          expect(find.text(AppStrings.contactSupportButton), findsOneWidget);
          await tester.tap(
            find.byKey(const ValueKey<String>('core_gate_primary_button')),
          );
          await tester.pumpAndSettle();
          expect(find.byType(SupportScreen), findsOneWidget);
        },
      );
    },
  );

  group(
    '4. core.get_active_banner, offline cache, paid-plan ad hiding & track_ad_event dedup',
    () {
      test(
        'hides both local banners and AdMob for no_ads (basic_2usd) and premium (pro_3usd)',
        () {
          final banners = <CoreCachedBannerEntity>[
            CoreCachedBannerEntity(
              placement: CoreAdPlacement.homeBanner,
              campaignId: 'camp-1',
              title: 'Despensa Don José',
              imageUrl: 'https://cdn.karrito.test/banner.png',
              actionType: 'whatsapp',
              actionValue: '5493835123456',
              isHouseAd: false,
              localityId: 'andalgala',
              cachedAt: DateTime.utc(2026, 12, 4),
            ),
          ];

          for (final tier in const <String>[
            'no_ads',
            KarritoPlanTier.basic,
            'premium',
            KarritoPlanTier.pro,
          ]) {
            expect(AdsCascadeSelector.shouldShowAds(tier), isFalse);
            expect(
              AdsCascadeSelector.resolveCorePlacement(
                coreBanners: banners,
                placement: CoreAdPlacement.homeBanner,
                planTier: tier,
              ).source,
              AdSlotSource.none,
            );
            expect(
              AdsCascadeSelector.resolveCorePlacement(
                coreBanners: banners,
                placement: CoreAdPlacement.interstitial,
                planTier: tier,
              ).source,
              AdSlotSource.none,
            );
          }

          // Free tier sees cached core banner when present, AdMob when placement empty.
          final freeHome = AdsCascadeSelector.resolveCorePlacement(
            coreBanners: banners,
            placement: CoreAdPlacement.homeBanner,
            planTier: KarritoPlanTier.free,
          );
          expect(freeHome.source, AdSlotSource.localAd);
          expect(freeHome.coreBanner?.campaignId, 'camp-1');

          final freeInterstitial = AdsCascadeSelector.resolveCorePlacement(
            coreBanners: banners,
            placement: CoreAdPlacement.interstitial,
            planTier: KarritoPlanTier.free,
          );
          expect(freeInterstitial.source, AdSlotSource.admob);
        },
      );

      test(
        'caches last valid banner per placement offline and keeps cache when RPC fails',
        () async {
          final db = AppDatabase(NativeDatabase.memory());
          addTearDown(db.close);
          await db.select(db.localLists).get();

          final rpcCalls = <Map<String, dynamic>>[];
          final prefetchedUrls = <String>[];
          var shouldFail = false;

          final service = SupabaseAdsCascadeService(
            db: db,
            client: null,
            imagePrefetcher: (url) async => prefetchedUrls.add(url),
            getActiveBannerRpc: (params) async {
              rpcCalls.add(params);
              if (shouldFail) {
                throw const SocketException('No internet');
              }
              if (params['p_placement'] == CoreAdPlacement.homeBanner) {
                return <Map<String, dynamic>>[
                  <String, dynamic>{
                    'campaign_id': 'camp-home-1',
                    'title': 'Verdulería El Sol',
                    'image_url': 'https://cdn.karrito.test/sol.jpg',
                    'action_type': 'whatsapp',
                    'action_value': '+54 9 3835 441122',
                    'is_house_ad': false,
                  },
                ];
              }
              return <Map<String, dynamic>>[
                <String, dynamic>{
                  'campaign_id': 'camp-inter-1',
                  'title': 'Pasate a Karrito Pro',
                  'image_url': 'https://cdn.karrito.test/pro.jpg',
                  'action_type': 'deep_link',
                  'action_value': 'karrito://plans',
                  'is_house_ad': true,
                },
              ];
            },
          );

          await service.refreshLocalAds(
            'Belén',
            planTier: KarritoPlanTier.free,
          );
          expect(rpcCalls, hasLength(2));
          expect(
            rpcCalls.every(
              (p) =>
                  p['p_app_id'] == SupabaseConfig.coreAppId &&
                  p['p_locality_id'] == 'belen',
            ),
            isTrue,
          );
          expect(
            prefetchedUrls,
            containsAll(<String>[
              'https://cdn.karrito.test/sol.jpg',
              'https://cdn.karrito.test/pro.jpg',
            ]),
          );

          final cached = await service.watchCoreBanners().first;
          expect(cached, hasLength(2));
          final home = cached.firstWhere(
            (b) => b.placement == CoreAdPlacement.homeBanner,
          );
          expect(home.campaignId, 'camp-home-1');
          expect(home.actionType, 'whatsapp');
          expect(home.isHouseAd, isFalse);

          // Simulate offline failure: cached banners MUST stay preserved!
          shouldFail = true;
          await service.refreshLocalAds(
            'Belén',
            planTier: KarritoPlanTier.free,
          );
          final stillCached = await service.watchCoreBanners().first;
          expect(stillCached, hasLength(2));

          // Upgrading to no_ads clears cached banners and makes zero RPC calls.
          final callsBeforePaid = rpcCalls.length;
          await service.refreshLocalAds('Belén', planTier: 'no_ads');
          expect(rpcCalls.length, callsBeforePaid);
          expect(await service.watchCoreBanners().first, isEmpty);
        },
      );

      test(
        'CoreAdActionHandler resolves whatsapp, url, deep_link, and none safely',
        () {
          expect(
            CoreAdActionHandler.resolveExternalUri(
              actionType: 'whatsapp',
              actionValue: '+54 9 3835 44-1122',
            ).toString(),
            'https://wa.me/5493835441122',
          );
          expect(
            CoreAdActionHandler.resolveExternalUri(
              actionType: 'whatsapp',
              actionValue: 'https://wa.me/5493835441122?text=Hola',
            ).toString(),
            'https://wa.me/5493835441122?text=Hola',
          );
          expect(
            CoreAdActionHandler.resolveExternalUri(
              actionType: 'url',
              actionValue: 'https://comercio.com.ar/ofertas',
            ).toString(),
            'https://comercio.com.ar/ofertas',
          );
          expect(
            CoreAdActionHandler.resolveExternalUri(
              actionType: 'url',
              actionValue: 'javascript:alert(1)',
            ),
            isNull,
          );
          expect(
            CoreAdActionHandler.resolveDeepLink('karrito://plans'),
            CoreDeepLinkTarget.plans,
          );
          expect(
            CoreAdActionHandler.hasExecutableAction(
              actionType: 'none',
              actionValue: 'https://example.com',
            ),
            isFalse,
          );
        },
      );

      test(
        'deduplicates impression events in memory and swallows track_ad_event network failures silently',
        () async {
          final db = AppDatabase(NativeDatabase.memory());
          addTearDown(db.close);

          final trackedEvents = <Map<String, dynamic>>[];
          var throwOnTrack = false;

          final service = SupabaseAdsCascadeService(
            db: db,
            client: null,
            trackAdEventRpc: (params) async {
              if (throwOnTrack) {
                throw const SocketException('Offline');
              }
              trackedEvents.add(params);
            },
          );

          // Multiple impression calls for the same campaign & placement fire ONLY once.
          await service.recordImpression('camp-42');
          await service.recordImpression('camp-42');
          await service.recordImpression('camp-42');
          expect(trackedEvents, hasLength(1));
          expect(trackedEvents.first, <String, dynamic>{
            'p_campaign_id': 'camp-42',
            'p_app_id': 'karrito',
            'p_event_type': 'impression',
          });

          // Clicks always track asynchronously and never throw on offline error.
          await service.recordClick('camp-42');
          expect(trackedEvents, hasLength(2));
          expect(trackedEvents.last['p_event_type'], 'click');

          throwOnTrack = true;
          await expectLater(service.recordClick('camp-42'), completes);
          await expectLater(service.recordImpression('camp-99'), completes);
        },
      );

      testWidgets(
        'KarritoAdsBannerBar tracks impression once across rebuilds, tracks click on tap, and opens deep_link',
        (WidgetTester tester) async {
          final db = AppDatabase(NativeDatabase.memory());
          var dbClosed = false;
          addTearDown(() async {
            if (!dbClosed) {
              dbClosed = true;
              await db.close();
            }
          });

          final trackedEvents = <Map<String, dynamic>>[];
          final adsService = SupabaseAdsCascadeService(
            db: db,
            client: null,
            trackAdEventRpc: (params) async => trackedEvents.add(params),
          );

          await db.select(db.localLists).get();
          await db
              .into(db.localCoreBanners)
              .insertOnConflictUpdate(
                LocalCoreBannersCompanion.insert(
                  placement: CoreAdPlacement.homeBanner,
                  campaignId: 'camp-house-pro',
                  title: 'Pasate a Karrito sin anuncios',
                  actionType: const Value('deep_link'),
                  actionValue: const Value('karrito://plans'),
                  isHouseAd: const Value(true),
                  cachedAt: DateTime.utc(2026, 12, 4),
                ),
              );

          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                appDatabaseProvider.overrideWithValue(db),
                adsCascadeServiceProvider.overrideWithValue(adsService),
                subscriptionServiceProvider.overrideWithValue(
                  _StubSubscriptionService(),
                ),
                isOnlineProvider.overrideWithValue(true),
              ],
              child: MaterialApp(
                theme: AppTheme.light(),
                home: const Scaffold(
                  bottomNavigationBar: KarritoAdsBannerBar(),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('Pasate a Karrito sin anuncios'), findsOneWidget);
          expect(find.text(AppStrings.houseAdBadge), findsOneWidget);

          // Trigger multiple rebuilds -> impression still recorded EXACTLY ONCE.
          await tester.pump();
          await tester.pump();
          final impressions = trackedEvents
              .where((e) => e['p_event_type'] == 'impression')
              .toList();
          expect(impressions, hasLength(1));
          expect(impressions.first['p_campaign_id'], 'camp-house-pro');

          // Tap banner -> fires click event asynchronously and navigates to PlansScreen.
          await tester.tap(
            find.byKey(const ValueKey<String>('core_home_banner_card')),
          );
          await tester.pumpAndSettle();

          final clicks = trackedEvents
              .where((e) => e['p_event_type'] == 'click')
              .toList();
          expect(clicks, hasLength(1));
          expect(clicks.first['p_campaign_id'], 'camp-house-pro');
          expect(find.byType(PlansScreen), findsOneWidget);

          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpAndSettle();
          dbClosed = true;
          await db.close();
        },
      );
    },
  );
}

class _StubSubscriptionService implements SubscriptionService {
  @override
  bool get isConfigured => true;

  @override
  Future<void> configure({String? appUserId}) async {}

  @override
  Future<void> identifyUser(String? appUserId) async {}

  @override
  Future<String?> fetchActivePlanTier() async => KarritoPlanTier.free;

  @override
  Future<List<SubscriptionPlanOffer>> fetchMonthlyOffers() async =>
      RevenueCatSubscriptionService.defaultFallbackOffers();

  @override
  Future<SubscriptionActionOutcome> purchaseMonthlyPlan(
    String targetTier,
  ) async => SubscriptionActionOutcome(planTier: targetTier, succeeded: false);

  @override
  Future<SubscriptionActionOutcome> restorePurchases() async =>
      const SubscriptionActionOutcome(
        planTier: KarritoPlanTier.free,
        succeeded: false,
      );
}
