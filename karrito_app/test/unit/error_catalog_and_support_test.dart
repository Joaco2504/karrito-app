import 'dart:async';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:image_picker/image_picker.dart';
import 'package:karrito_app/core/constants/app_strings.dart';
import 'package:karrito_app/core/errors/error_reporter_service.dart';
import 'package:karrito_app/core/errors/karrito_error_catalog.dart';
import 'package:karrito_app/core/theme/app_theme.dart';
import 'package:karrito_app/data/local/app_database.dart';
import 'package:karrito_app/data/models/procesar_lista_response.dart';
import 'package:karrito_app/data/services/ads_cascade_service.dart';
import 'package:karrito_app/data/services/ai_classifier_service.dart';
import 'package:karrito_app/data/services/media_capture_service.dart';
import 'package:karrito_app/data/services/push_notification_service.dart';
import 'package:karrito_app/data/services/sound_service.dart';
import 'package:karrito_app/data/services/subscription_service.dart';
import 'package:karrito_app/data/services/sync_service.dart';
import 'package:karrito_app/data/services/wakelock_service.dart';
import 'package:karrito_app/providers/core_providers.dart';
import 'package:karrito_app/ui/screens/guide_faq_screen.dart';
import 'package:karrito_app/ui/screens/shopping_list_screen.dart';
import 'package:karrito_app/ui/screens/support_screen.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _NoopAiClassifier implements AiClassifierService {
  @override
  Future<ProcesarListaResponse> classifyText(
    String text, {
    bool isRecipe = false,
  }) async {
    throw const AiOfflineOrNetworkException();
  }

  @override
  Future<ProcesarListaResponse> classifyAudio({
    required String audioBase64,
    String mimeType = 'audio/m4a',
  }) async {
    throw const AiOfflineOrNetworkException();
  }

  @override
  Future<ProcesarListaResponse> classifyImage({
    required String imageBase64,
    String mimeType = 'image/jpeg',
    bool isRecipe = false,
    String? textHint,
  }) async {
    throw const AiOfflineOrNetworkException();
  }
}

class _NoopWakelock implements WakelockService {
  @override
  Future<void> setEnabled(bool enabled) async {}
}

class _NoopPush implements PushNotificationService {
  @override
  Future<void> initializeSafely() async {}

  @override
  Future<bool> requestLocalNotificationPermission() async => false;

  @override
  Future<String?> syncDeviceTokenForActiveSession(String? userId) async => null;

  @override
  Future<String?> requestPermissionAndRegisterToken(String? userId) async =>
      null;

  @override
  Future<void> unregisterCurrentDeviceToken(String? userId) async {}

  @override
  Future<void> schedulePendingItemsReminder({
    required int pendingCount,
    required String listTitle,
    List<String> sampleItemNames = const <String>[],
    Duration delay = const Duration(hours: 4),
  }) async {}

  @override
  Future<bool> sendTestPendingReminder({
    required int pendingCount,
    required String? listTitle,
    List<String> sampleItemNames = const <String>[],
  }) async => false;

  @override
  Future<void> cancelPendingItemsReminder() async {}

  @override
  Future<void> dispose() async {}
}

class _NoopSyncService implements SyncService {
  @override
  Future<void> syncAll() async {}

  @override
  Future<void> refreshAccountPlanAndConfig() async {}

  @override
  Future<LiveShareOutcome> enableLiveShare(ShoppingListEntity list) async =>
      const LiveShareOutcome.requiresPro();

  @override
  Future<void> stopLiveShare(ShoppingListEntity list) async {}

  @override
  Future<JoinedListResult> joinSharedListByCode(String code) async =>
      throw UnimplementedError();

  @override
  RealtimeChannel? subscribeToSharedList(String listId) => null;

  @override
  Future<void> unsubscribeChannel(RealtimeChannel? channel) async {}
}

class _NoopSubscriptionService implements SubscriptionService {
  @override
  bool get isConfigured => false;

  @override
  Future<void> configure({String? appUserId}) async {}

  @override
  Future<void> identifyUser(String? appUserId) async {}

  @override
  Future<List<SubscriptionPlanOffer>> fetchMonthlyOffers() async =>
      RevenueCatSubscriptionService.defaultFallbackOffers();

  @override
  Future<String?> fetchActivePlanTier() async => null;

  @override
  Future<SubscriptionActionOutcome> purchaseMonthlyPlan(
    String targetTier,
  ) async => const SubscriptionActionOutcome(
    planTier: KarritoPlanTier.free,
    succeeded: false,
    cancelled: true,
  );

  @override
  Future<SubscriptionActionOutcome> restorePurchases() async =>
      const SubscriptionActionOutcome(
        planTier: KarritoPlanTier.free,
        succeeded: false,
        message: 'Sin compras.',
      );
}

class _NoopAdsService implements AdsCascadeService {
  _NoopAdsService(this.db);
  final AppDatabase db;

  @override
  Future<void> initializeMobileAdsSafely() async {}

  @override
  Stream<List<CachedAdEntity>> watchCachedAds() =>
      db.select(db.localCachedAds).watch();

  @override
  Stream<List<CoreCachedBannerEntity>> watchCoreBanners() =>
      db.select(db.localCoreBanners).watch();

  @override
  Future<void> refreshLocalAds(String? userCity, {String? planTier}) async {}

  @override
  Future<void> recordImpression(
    String campaignId, {
    String placement = CoreAdPlacement.homeBanner,
  }) async {}

  @override
  Future<void> recordClick(String campaignId) async {}

  @override
  Future<void> preloadAdMobInterstitial() async {}

  @override
  Future<bool> showAdMobInterstitialIfReady() async => false;

  @override
  Future<void> dispose() async {}
}

class _NoopSoundService implements SoundFeedbackService {
  @override
  Future<void> playItemCheckedFeedback({
    bool playSound = true,
    bool triggerVibration = true,
  }) async {}

  @override
  Future<void> dispose() async {}
}

class _NoopMediaService implements MediaCaptureService {
  @override
  Future<bool> startVoiceRecording() async => false;

  @override
  Future<EncodedVoicePayload?> stopVoiceRecording({
    required int durationSeconds,
  }) async => null;

  @override
  Future<void> cancelVoiceRecording() async {}

  @override
  Future<EncodedImagePayload?> pickAndCompressImage(ImageSource source) async =>
      null;

  @override
  Future<void> dispose() async {}
}

void main() {
  group('KarritoErrorCatalog', () {
    test('defines all 23 official KRT codes with clean Spanish copy', () {
      const expectedCodes = <String>[
        'KRT-AUTH-01',
        'KRT-AUTH-02',
        'KRT-AUTH-03',
        'KRT-AUTH-04',
        'KRT-AUTH-05',
        'KRT-LST-01',
        'KRT-LST-02',
        'KRT-LST-03',
        'KRT-LST-04',
        'KRT-LST-05',
        'KRT-LST-06',
        'KRT-SYNC-01',
        'KRT-SYNC-02',
        'KRT-SYNC-03',
        'KRT-SYNC-04',
        'KRT-PAY-01',
        'KRT-PAY-02',
        'KRT-PAY-03',
        'KRT-PAY-04',
        'KRT-NET-01',
        'KRT-NET-02',
        'KRT-NET-03',
        'KRT-SYS-99',
      ];

      expect(KarritoErrorCatalog.definitions.length, expectedCodes.length);
      for (final code in expectedCodes) {
        final def = KarritoErrorCatalog.definitions[code];
        expect(def, isNotNull, reason: 'Missing code $code');
        expect(def!.userTitle.trim(), isNotEmpty);
        expect(def.userMessage.trim(), isNotEmpty);
        expect(def.shortTitle.trim(), isNotEmpty);
        expect(def.module.trim(), isNotEmpty);
        for (final forbidden in const <String>[
          'Exception',
          'Postgrest',
          'GoogleSignIn',
          'app_sha1',
          'PlatformException',
          'SocketException',
          'stack',
        ]) {
          expect(
            def.userMessage.toLowerCase(),
            isNot(contains(forbidden.toLowerCase())),
            reason: '$code leaked technical term "$forbidden"',
          );
        }
      }
    });

    test('maps technical exceptions accurately across every module', () {
      expect(
        KarritoErrorCatalog.classify(
          const GoogleSignInException(
            code: GoogleSignInExceptionCode.unknownError,
            description: '[16] Account reauth failed.',
          ),
          context: KarritoErrorContext.googleAuth,
          action: 'linkGoogleAccount',
        ).code,
        KarritoErrorCatalog.auth01,
      );

      expect(
        KarritoErrorCatalog.classify(
          const AuthException('JWT expired', statusCode: '401'),
          context: KarritoErrorContext.googleAuth,
          action: 'auth',
        ).code,
        KarritoErrorCatalog.auth02,
      );

      expect(
        KarritoErrorCatalog.classify(
          const AuthException(
            'Identity already linked',
            code: 'identity_already_exists',
          ),
          context: KarritoErrorContext.googleAuth,
          action: 'link',
        ).code,
        KarritoErrorCatalog.auth04,
      );

      expect(
        KarritoErrorCatalog.classify(
          const PostgrestException(message: 'permission denied', code: '42501'),
          context: KarritoErrorContext.profile,
          action: 'profile',
        ).code,
        KarritoErrorCatalog.auth03,
      );

      expect(
        KarritoErrorCatalog.classify(
          const PostgrestException(message: 'permission denied', code: '42501'),
          context: KarritoErrorContext.sync,
          action: 'syncAll',
        ).code,
        KarritoErrorCatalog.sync01,
      );

      expect(
        KarritoErrorCatalog.classify(
          const PostgrestException(message: 'share error', code: '42501'),
          context: KarritoErrorContext.liveShare,
          action: 'enableLiveShare',
        ).code,
        KarritoErrorCatalog.sync02,
      );

      expect(
        KarritoErrorCatalog.classify(
          TimeoutException('Request timeout'),
          context: KarritoErrorContext.textList,
          action: 'classifyText',
        ).code,
        KarritoErrorCatalog.lst06,
      );

      expect(
        KarritoErrorCatalog.classify(
          const SocketException('Failed host lookup'),
          context: KarritoErrorContext.general,
          action: 'network',
        ).code,
        KarritoErrorCatalog.net01,
      );

      expect(
        KarritoErrorCatalog.classify(
          const FormatException('Unexpected end of input'),
          context: KarritoErrorContext.textList,
          action: 'parse',
        ).code,
        KarritoErrorCatalog.lst05,
      );

      expect(
        KarritoErrorCatalog.classify(
          const FunctionException(status: 502, details: 'Bad Gateway'),
          context: KarritoErrorContext.textList,
          action: 'procesar-lista',
        ).code,
        KarritoErrorCatalog.net02,
      );

      expect(
        KarritoErrorCatalog.classify(
          const FunctionException(status: 429, details: 'Too Many Requests'),
          context: KarritoErrorContext.textList,
          action: 'procesar-lista',
        ).code,
        KarritoErrorCatalog.net03,
      );

      expect(
        KarritoErrorCatalog.classify(
          Exception('SqliteException(13): database or disk is full'),
          context: KarritoErrorContext.localDb,
          action: 'createList',
        ).code,
        KarritoErrorCatalog.sync03,
      );

      expect(
        KarritoErrorCatalog.classify(
          Exception('Migration step v6 failed'),
          context: KarritoErrorContext.localMigration,
          action: 'onUpgrade',
        ).code,
        KarritoErrorCatalog.sync04,
      );

      expect(
        KarritoErrorCatalog.classify(
          PlatformException(code: 'PURCHASE_ERROR', message: 'Billing error'),
          context: KarritoErrorContext.purchase,
          action: 'purchaseMonthlyPlan',
        ).code,
        KarritoErrorCatalog.pay02,
      );

      expect(
        KarritoErrorCatalog.classify(
          StateError('Unexpected crash'),
          context: KarritoErrorContext.general,
          action: 'unknown',
        ).code,
        KarritoErrorCatalog.sys99,
      );
    });
  });

  group('ErrorReporterService', () {
    test(
      'deduplicates same code for 60 seconds and persists circular 5-error history',
      () async {
        final tempDir = await Directory.systemTemp.createTemp(
          'karrito_err_test_',
        );
        addTearDown(() async {
          if (await tempDir.exists()) {
            await tempDir.delete(recursive: true);
          }
        });

        var now = DateTime(2026, 6, 1, 14, 0, 0);
        final sentPayloads = <Map<String, dynamic>>[];

        final reporter = ErrorReporterService(
          clock: () => now,
          historyDirResolver: () async => tempDir,
          deviceInfoLoader: () async => const KarritoDeviceMetadata(
            appVersion: '1.0.0+6',
            deviceModel: 'Samsung Galaxy A54',
            androidVersion: 'Android 14 (API 34)',
          ),
          sender: (payload, accessToken) async {
            sentPayloads.add(payload);
            return true;
          },
        );

        reporter.updateSessionContext(
          userId: '12345678-abcd-ef00-1111-222233334444',
          planTier: KarritoPlanTier.pro,
        );

        // First KRT-NET-02 sends immediately.
        final firstSent = await reporter.reportAutomaticErrorAsync(
          const FunctionException(status: 502),
          context: KarritoErrorContext.textList,
          action: 'test1',
        );
        expect(firstSent, isTrue);
        expect(sentPayloads, hasLength(1));
        expect(sentPayloads.first['error_code'], KarritoErrorCatalog.net02);
        expect(sentPayloads.first['user_id_short'], '12345678');
        expect(sentPayloads.first['plan_name'], 'Pro');

        // Duplicate KRT-NET-02 30 seconds later is suppressed.
        now = now.add(const Duration(seconds: 30));
        final dupSent = await reporter.reportAutomaticErrorAsync(
          const FunctionException(status: 503),
          context: KarritoErrorContext.textList,
          action: 'test2',
        );
        expect(dupSent, isFalse);
        expect(sentPayloads, hasLength(1));

        // Different code KRT-AUTH-01 sends immediately even inside the 60s window.
        final diffSent = await reporter.reportAutomaticErrorAsync(
          const GoogleSignInException(
            code: GoogleSignInExceptionCode.unknownError,
            description: 'reauth',
          ),
          context: KarritoErrorContext.googleAuth,
          action: 'test3',
        );
        expect(diffSent, isTrue);
        expect(sentPayloads, hasLength(2));

        // After 61 seconds from first KRT-NET-02, KRT-NET-02 can send again.
        now = now.add(const Duration(seconds: 31));
        final retrySent = await reporter.reportAutomaticErrorAsync(
          const FunctionException(status: 500),
          context: KarritoErrorContext.textList,
          action: 'test4',
        );
        expect(retrySent, isTrue);
        expect(sentPayloads, hasLength(3));

        // Record 4 more errors so total recorded is 7 -> history capped at 5.
        for (var i = 5; i <= 8; i++) {
          now = now.add(const Duration(seconds: 5));
          await reporter.reportAutomaticErrorAsync(
            StateError('error $i'),
            context: KarritoErrorContext.general,
            action: 'test$i',
          );
        }

        expect(reporter.recentErrors, hasLength(5));
        expect(reporter.recentErrors.first.action, 'test8');
        expect(reporter.recentErrors.last.action, 'test4');

        // Fresh instance loads the persisted circular 5-error file cleanly.
        final freshReporter = ErrorReporterService(
          historyDirResolver: () async => tempDir,
          sender: (_, _) async => true,
        );
        final reloaded = await freshReporter.loadRecentErrors();
        expect(reloaded, hasLength(5));
        expect(reloaded.first.action, 'test8');
      },
    );

    test('never rethrows when network sender throws', () async {
      final reporter = ErrorReporterService(
        historyDirResolver: () async => null,
        sender: (_, _) async => throw const SocketException('offline'),
      );

      final ok = await reporter.reportAutomaticErrorAsync(
        StateError('boom'),
        context: KarritoErrorContext.general,
        action: 'safeCheck',
      );
      expect(ok, isFalse);
      expect(reporter.recentErrors, hasLength(1));
    });
  });

  group('SupportScreen & GuideFaqScreen & IA copy cleanup', () {
    testWidgets(
      'SupportScreen prefills code, sends metadata online, and offers mailto fallback offline',
      (tester) async {
        final sentPayloads = <Map<String, dynamic>>[];
        var shouldFailServer = false;

        final reporter = ErrorReporterService(
          historyDirResolver: () async => null,
          deviceInfoLoader: () async => const KarritoDeviceMetadata(
            appVersion: '1.0.0+6',
            deviceModel: 'Motorola Moto G54',
            androidVersion: 'Android 14 (API 34)',
          ),
          sender: (payload, _) async {
            sentPayloads.add(payload);
            return !shouldFailServer;
          },
        );
        reporter.recordAndReport(
          const SocketException('no route'),
          context: KarritoErrorContext.sync,
          action: 'preError',
          sendToServer: false,
        );

        Uri? launchedMailto;

        final db = AppDatabase(NativeDatabase.memory());
        var dbClosed = false;
        addTearDown(() async {
          if (!dbClosed) {
            dbClosed = true;
            await db.close();
          }
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              supabaseClientProvider.overrideWithValue(null),
              aiClassifierServiceProvider.overrideWithValue(
                _NoopAiClassifier(),
              ),
              syncServiceProvider.overrideWithValue(_NoopSyncService()),
              wakelockServiceProvider.overrideWithValue(_NoopWakelock()),
              pushNotificationServiceProvider.overrideWithValue(_NoopPush()),
              subscriptionServiceProvider.overrideWithValue(
                _NoopSubscriptionService(),
              ),
              errorReporterServiceProvider.overrideWithValue(reporter),
              isOnlineProvider.overrideWithValue(true),
            ],
            child: MaterialApp(
              theme: AppTheme.light(),
              home: SupportScreen(
                initialErrorCode: 'KRT-AUTH-01',
                emailLauncher: (uri) async {
                  launchedMailto = uri;
                  return true;
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Prefilled code check
        final codeField = tester.widget<TextField>(
          find.byKey(const ValueKey<String>('support_error_code_field')),
        );
        expect(codeField.controller?.text, 'KRT-AUTH-01');

        // Enter description and fail server to trigger mailto fallback
        shouldFailServer = true;
        await tester.enterText(
          find.byKey(const ValueKey<String>('support_description_field')),
          'No pude ingresar con mi cuenta de Google.',
        );
        final submitBtn = find.byKey(
          const ValueKey<String>('support_submit_button'),
        );
        await tester.ensureVisible(submitBtn);
        await tester.pumpAndSettle();
        await tester.tap(submitBtn);
        await tester.pumpAndSettle();

        expect(sentPayloads, hasLength(1));
        expect(sentPayloads.first['kind'], 'support');
        expect(sentPayloads.first['error_code'], 'KRT-AUTH-01');
        expect(sentPayloads.first['device_model'], 'Motorola Moto G54');
        expect(sentPayloads.first['recent_errors'], hasLength(1));

        // Fallback email button appears and launches mailto:jooako7@gmail.com
        final mailBtn = find.byKey(
          const ValueKey<String>('support_email_fallback_button'),
        );
        expect(mailBtn, findsOneWidget);
        await tester.ensureVisible(mailBtn);
        await tester.pumpAndSettle();
        await tester.tap(mailBtn);
        await tester.pumpAndSettle();

        expect(launchedMailto, isNotNull);
        expect(launchedMailto!.scheme, 'mailto');
        expect(launchedMailto!.path, 'jooako7@gmail.com');
        expect(Uri.decodeFull(launchedMailto!.query), contains('KRT-AUTH-01'));
        expect(
          Uri.decodeFull(launchedMailto!.query),
          contains('Motorola Moto G54'),
        );

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        dbClosed = true;
        await db.close();
      },
    );

    testWidgets(
      'GuideFaqScreen explains availability & character counters without overflow at 360dp and 1.3x scale',
      (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: const MediaQuery(
              data: MediaQueryData(
                size: Size(360, 780),
                textScaler: TextScaler.linear(1.3),
              ),
              child: GuideFaqScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(
          find.byKey(const ValueKey<String>('guide_counters_card')),
          findsOneWidget,
        );
        expect(
          find.text(AppStrings.guideCountersSectionTitle.toUpperCase()),
          findsOneWidget,
        );
        expect(
          find.text(AppStrings.guideAvailableCounterTitle),
          findsOneWidget,
        );
        expect(find.text(AppStrings.guideCharCounterTitle), findsOneWidget);
      },
    );

    testWidgets(
      'ShoppingListScreen renders compact input bar without IA copy, X/Y counters, or auto_awesome sparkle icon',
      (tester) async {
        expect(AppStrings.aiUsageAvailableLabel(50, 50), '50/50 disponibles');
        expect(AppStrings.aiUsageAvailableLabel(3, 3).contains('IA'), isFalse);

        final db = AppDatabase(NativeDatabase.memory());
        var dbClosed = false;
        addTearDown(() async {
          if (!dbClosed) {
            dbClosed = true;
            await db.close();
          }
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              supabaseClientProvider.overrideWithValue(null),
              aiClassifierServiceProvider.overrideWithValue(
                _NoopAiClassifier(),
              ),
              syncServiceProvider.overrideWithValue(_NoopSyncService()),
              wakelockServiceProvider.overrideWithValue(_NoopWakelock()),
              soundFeedbackServiceProvider.overrideWithValue(
                _NoopSoundService(),
              ),
              adsCascadeServiceProvider.overrideWithValue(_NoopAdsService(db)),
              mediaCaptureServiceProvider.overrideWithValue(
                _NoopMediaService(),
              ),
              pushNotificationServiceProvider.overrideWithValue(_NoopPush()),
              subscriptionServiceProvider.overrideWithValue(
                _NoopSubscriptionService(),
              ),
              isOnlineProvider.overrideWithValue(true),
            ],
            child: MaterialApp(
              theme: AppTheme.light(),
              home: const ShoppingListScreen(),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));

        expect(find.text(AppStrings.inputHint), findsOneWidget);
        expect(find.text('3/3 disponibles'), findsNothing);
        expect(find.byIcon(Icons.auto_awesome_rounded), findsNothing);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 100));
        dbClosed = true;
        await db.close();
      },
    );
  });
}
