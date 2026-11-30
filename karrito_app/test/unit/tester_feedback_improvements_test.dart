import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:karrito_app/core/config/monetization_config.dart';
import 'package:karrito_app/core/constants/app_strings.dart';
import 'package:karrito_app/core/errors/karrito_error_catalog.dart';
import 'package:karrito_app/core/theme/app_theme.dart';
import 'package:karrito_app/data/local/app_database.dart';
import 'package:karrito_app/data/models/procesar_lista_response.dart';
import 'package:karrito_app/data/repositories/shopping_repository.dart';
import 'package:karrito_app/data/services/ai_classifier_service.dart';
import 'package:karrito_app/data/services/auth_service.dart';
import 'package:karrito_app/data/services/media_capture_service.dart';
import 'package:karrito_app/data/services/subscription_service.dart';
import 'package:karrito_app/data/services/sync_service.dart';
import 'package:karrito_app/providers/core_providers.dart';
import 'package:karrito_app/providers/shopping_providers.dart';
import 'package:karrito_app/ui/screens/onboarding_screen.dart';
import 'package:karrito_app/ui/screens/plans_screen.dart';
import 'package:karrito_app/ui/widgets/edit_item_sheet.dart';
import 'package:karrito_app/ui/widgets/karrito_asset_icon.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _ProgrammableAi implements AiClassifierService {
  ProcesarListaResponse nextResponse = const ProcesarListaResponse(
    items: <ProcessedAiItem>[],
  );
  Object? nextError;

  @override
  Future<ProcesarListaResponse> classifyText(
    String text, {
    bool isRecipe = false,
  }) async {
    if (nextError != null) throw nextError!;
    return nextResponse;
  }

  @override
  Future<ProcesarListaResponse> classifyAudio({
    required String audioBase64,
    String mimeType = 'audio/m4a',
  }) async {
    if (nextError != null) throw nextError!;
    return nextResponse;
  }

  @override
  Future<ProcesarListaResponse> classifyImage({
    required String imageBase64,
    String mimeType = 'image/jpeg',
    bool isRecipe = false,
    String? textHint,
  }) async {
    if (nextError != null) throw nextError!;
    return nextResponse;
  }
}

class _StubAuthService extends AuthService {
  _StubAuthService() : super(null);

  @override
  bool get isAnonymous => true;

  @override
  String? get currentUserId => 'local-test-user';

  @override
  String? get currentEmail => null;

  @override
  Future<bool> ensureSignedInSilently() async => true;
}

class _StubSyncService implements SyncService {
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
  Future<JoinedListResult> joinSharedListByCode(String rawCode) async =>
      const JoinedListResult(listId: 'l1', title: 'Test');

  @override
  RealtimeChannel? subscribeToSharedList(String listId) => null;

  @override
  Future<void> unsubscribeChannel(RealtimeChannel? channel) async {}
}

class _StubSubscriptionService implements SubscriptionService {
  @override
  bool get isConfigured => true;

  @override
  Future<void> configure({String? appUserId}) async {}

  @override
  Future<void> identifyUser(String? appUserId) async {}

  @override
  Future<List<SubscriptionPlanOffer>> fetchMonthlyOffers() async {
    return const <SubscriptionPlanOffer>[
      SubscriptionPlanOffer(
        planTier: KarritoPlanTier.basic,
        packageId: MonetizationConfig.packageBasicMonthly,
        productId: MonetizationConfig.productBasicId,
        priceLabel: 'ARS 2.900',
      ),
      SubscriptionPlanOffer(
        planTier: KarritoPlanTier.pro,
        packageId: MonetizationConfig.packageProMonthly,
        productId: MonetizationConfig.productProId,
        priceLabel: 'ARS 4.350',
      ),
    ];
  }

  @override
  Future<String?> fetchActivePlanTier() async => null;

  @override
  Future<SubscriptionActionOutcome> purchaseMonthlyPlan(
    String planTier,
  ) async => SubscriptionActionOutcome(succeeded: false, planTier: planTier);

  @override
  Future<SubscriptionActionOutcome> restorePurchases() async =>
      const SubscriptionActionOutcome(
        succeeded: false,
        planTier: KarritoPlanTier.free,
      );
}

void main() {
  group('Quota protection on 0 items and timeouts', () {
    test(
      '0 items returned for text or recipe never deducts daily quota and emits Rioplatense notice',
      () async {
        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final ai = _ProgrammableAi()
          ..nextResponse = const ProcesarListaResponse(
            items: <ProcessedAiItem>[],
          );

        final container = ProviderContainer(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            aiClassifierServiceProvider.overrideWithValue(ai),
            authServiceProvider.overrideWithValue(_StubAuthService()),
            syncServiceProvider.overrideWithValue(_StubSyncService()),
            subscriptionServiceProvider.overrideWithValue(
              _StubSubscriptionService(),
            ),
            isOnlineProvider.overrideWithValue(true),
          ],
        );
        addTearDown(container.dispose);

        // Keep list stream active so activeListProvider resolves immediately.
        container.listen(shoppingListsProvider, (_, _) {});
        final lists = await container.read(shoppingListsProvider.future);
        container.read(activeListIdProvider.notifier).select(lists.first.id);
        final controller = container.read(shoppingControllerProvider.notifier);

        // 1. Text with 0 products (e.g. "test") -> returns false, 0 quota used, friendly message.
        final addedText = await controller.addItems('test');
        expect(addedText, isFalse);
        expect(
          container.read(shoppingControllerProvider).feedbackMessage,
          AppStrings.noProductsDetectedError,
        );
        var prefs = await container
            .read(shoppingRepositoryProvider)
            .watchPreferences()
            .first;
        expect(prefs.dailyAiCount, 0);

        // 2. Recipe with 0 ingredients (e.g. "receta test") -> returns false, 0 quota used, friendly message.
        final addedRecipe = await controller.importRecipeOrProjectText(
          'receta test',
        );
        expect(addedRecipe, isFalse);
        expect(
          container.read(shoppingControllerProvider).feedbackMessage,
          AppStrings.recipeNoItemsDetectedError,
        );
        prefs = await container
            .read(shoppingRepositoryProvider)
            .watchPreferences()
            .first;
        expect(prefs.dailyAiCount, 0);

        // 3. Timeout on image/recipe (KRT-LST-06) -> never deducts quota.
        ai.nextError = const AiOfflineOrNetworkException(
          'Timeout',
          KarritoErrorCatalog.lst06,
        );
        await expectLater(
          container
              .read(shoppingRepositoryProvider)
              .addItemsFromImage(listId: lists.first.id, imageBase64: 'AAAA'),
          throwsA(isA<AiOfflineOrNetworkException>()),
        );
        prefs = await container
            .read(shoppingRepositoryProvider)
            .watchPreferences()
            .first;
        expect(prefs.dailyAiCount, 0);

        // 4. Valid item returned -> DOES increment daily quota to 1.
        ai.nextError = null;
        ai.nextResponse = const ProcesarListaResponse(
          items: <ProcessedAiItem>[
            ProcessedAiItem(
              cleanName: 'Pan francés',
              quantity: 1,
              unit: 'kg',
              storeCategory: 'Panadería',
              aisleName: 'Panificados',
            ),
          ],
        );
        final addedValid = await controller.addItems('1 kg de pan');
        expect(addedValid, isTrue);
        prefs = await container
            .read(shoppingRepositoryProvider)
            .watchPreferences()
            .first;
        expect(prefs.dailyAiCount, 1);
      },
    );
  });

  group('Onboarding light/dark asset resolution & local display_name sync', () {
    tearDown(KarritoAssetRegistry.resetForTest);

    test('resolves light/dark onboarding variants with clean fallback chain', () {
      KarritoAssetRegistry.setKnownAssetsForTest(<String>{
        'assets/onboarding/step_1_light.png',
        'assets/onboarding/step_1_dark.png',
        'assets/onboarding/step_2_light.png',
        'assets/onboarding/step_3.png',
      });

      expect(
        OnboardingVisualFrame.resolveAssetPathForStep(1, isDark: false),
        'assets/onboarding/step_1_light.png',
      );
      expect(
        OnboardingVisualFrame.resolveAssetPathForStep(1, isDark: true),
        'assets/onboarding/step_1_dark.png',
      );
      // Dark mode falls back to light variant when dark variant is missing.
      expect(
        OnboardingVisualFrame.resolveAssetPathForStep(2, isDark: true),
        'assets/onboarding/step_2_light.png',
      );
      // Both themes fall back to legacy step_3.png when themed variants are missing.
      expect(
        OnboardingVisualFrame.resolveAssetPathForStep(3, isDark: false),
        'assets/onboarding/step_3.png',
      );
      expect(
        OnboardingVisualFrame.resolveAssetPathForStep(3, isDark: true),
        'assets/onboarding/step_3.png',
      );
      // Step 4 falls back to vector illustration (null) when no PNG exists yet.
      expect(
        OnboardingVisualFrame.resolveAssetPathForStep(4, isDark: false),
        isNull,
      );
      expect(
        OnboardingVisualFrame.resolveAssetPathForStep(4, isDark: true),
        isNull,
      );
    });

    testWidgets(
      'OnboardingVisualFrame switches PNG according to Theme brightness',
      (WidgetTester tester) async {
        KarritoAssetRegistry.setKnownAssetsForTest(<String>{
          'assets/onboarding/step_1_light.png',
          'assets/onboarding/step_1_dark.png',
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            themeAnimationDuration: Duration.zero,
            home: const Scaffold(
              body: OnboardingVisualFrame(
                stepNumber: 1,
                semanticLabel: 'Paso 1',
                fallbackIllustration: SizedBox(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final lightImage = tester.widget<Image>(find.byType(Image));
        expect(
          (lightImage.image as AssetImage).assetName,
          'assets/onboarding/step_1_light.png',
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.dark(),
            themeAnimationDuration: Duration.zero,
            home: const Scaffold(
              body: OnboardingVisualFrame(
                stepNumber: 1,
                semanticLabel: 'Paso 1',
                fallbackIllustration: SizedBox(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final darkImage = tester.widget<Image>(find.byType(Image));
        expect(
          (darkImage.image as AssetImage).assetName,
          'assets/onboarding/step_1_dark.png',
        );
      },
    );

    test(
      'SupabaseSyncService includes display_name in users_profile payload when set',
      () {
        final withName = SupabaseSyncService.buildUserProfileUpsertPayload(
          uid: 'u-1',
          city: 'Andalgalá',
          displayName: '  Sofi  ',
        );
        expect(withName['display_name'], 'Sofi');
        expect(withName.containsKey('email'), isFalse);

        final withoutName = SupabaseSyncService.buildUserProfileUpsertPayload(
          uid: 'u-2',
          city: 'Belén',
          displayName: '   ',
        );
        expect(withoutName.containsKey('display_name'), isFalse);
      },
    );
  });

  group('PlansScreen jargon-free copy & dynamic list limits', () {
    testWidgets(
      'shows jargon-free ads wording and dynamic active list limits per plan',
      (WidgetTester tester) async {
        final db = AppDatabase(NativeDatabase.memory());
        var dbClosed = false;
        addTearDown(() async {
          if (!dbClosed) {
            dbClosed = true;
            await db.close();
          }
        });
        await (db.update(db.localPreferences)..where((t) => t.id.equals(1)))
            .write(const LocalPreferencesCompanion(proMaxLists: Value(30)));

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              authServiceProvider.overrideWithValue(_StubAuthService()),
              syncServiceProvider.overrideWithValue(_StubSyncService()),
              subscriptionServiceProvider.overrideWithValue(
                _StubSubscriptionService(),
              ),
              isOnlineProvider.overrideWithValue(true),
            ],
            child: MaterialApp(
              theme: AppTheme.light(),
              home: const PlansScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Scroll through the entire PlansScreen list to verify every card.
        final scrollable = find.byType(Scrollable).first;
        expect(find.textContaining('AdMob'), findsNothing);
        expect(find.textContaining('Abmod'), findsNothing);
        expect(find.text('Sin publicidad'), findsWidgets);
        expect(
          find.text('Hasta 30 listas activas simultáneas'),
          findsOneWidget,
        );

        await tester.scrollUntilVisible(
          find.text('Incluye avisos publicitarios y de comercios locales'),
          300,
          scrollable: scrollable,
        );
        expect(
          find.text('Incluye avisos publicitarios y de comercios locales'),
          findsOneWidget,
        );
        expect(find.textContaining('AdMob'), findsNothing);

        // Unmount and settle before closing Drift so StreamQueryStore flushes cleanly.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        dbClosed = true;
        await db.close();
      },
    );
  });

  group('Bottom SafeArea protection on Android 3-button navigation bar', () {
    testWidgets(
      'EditItemBottomSheet keeps Quitar and Guardar strictly above a 48dp bottom nav bar',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final sampleItem = ShoppingItemEntity(
          id: 'it-1',
          listId: 'l-1',
          rawText: 'pan',
          cleanName: 'Pan francés',
          quantity: 1,
          unit: 'kg',
          storeCategory: 'Panadería',
          aisleName: 'Panificados',
          isChecked: false,
          position: 0,
          updatedAt: DateTime(2026, 11, 30),
          syncStatus: 'pending',
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(390, 844),
                viewPadding: EdgeInsets.only(bottom: 48),
                padding: EdgeInsets.only(bottom: 48),
              ),
              child: Scaffold(
                body: Align(
                  alignment: Alignment.bottomCenter,
                  child: EditItemBottomSheet(item: sampleItem),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final removeRect = tester.getRect(
          find.text(AppStrings.removeShortButton),
        );
        final saveRect = tester.getRect(find.text(AppStrings.saveShortButton));

        // 844 (viewport height) - 48 (3-button Android nav bar) = 796.
        expect(removeRect.bottom, lessThanOrEqualTo(796.0));
        expect(saveRect.bottom, lessThanOrEqualTo(796.0));
      },
    );
  });

  group('Media compression config & 70s timeout', () {
    test(
      'configures 1440px / 82% quality / 400KB adaptive cap / 70s timeout',
      () {
        expect(MonetizationConfig.maxImageDimensionPx, 1440);
        expect(MonetizationConfig.imageJpegQuality, 82);
        expect(MonetizationConfig.maxImageTargetBytes, 400 * 1024);
        expect(MonetizationConfig.mediaRequestTimeoutSeconds, 70);
        expect(
          KarritoMediaCaptureService.adaptiveImageFallbackSteps,
          isNotEmpty,
        );
      },
    );
  });

  group('Drift v8 -> v9 migration (localDisplayName & Panadería separation)', () {
    test(
      'adds localDisplayName, seeds Panadería aisles, and preserves legacy Supermercado -> Panadería rows',
      () async {
        final tempDir = await Directory.systemTemp.createTemp(
          'karrito_v8_panaderia_',
        );
        final dbFile = File(
          '${tempDir.path}${Platform.pathSeparator}test_v8.db',
        );
        addTearDown(() async {
          if (await tempDir.exists()) {
            await tempDir.delete(recursive: true);
          }
        });

        final db = AppDatabase(
          NativeDatabase(
            dbFile,
            setup: (raw) {
              if (raw.userVersion != 0) return;
              raw.execute('''
                CREATE TABLE local_lists (
                  id TEXT NOT NULL PRIMARY KEY,
                  title TEXT NOT NULL,
                  owner_id TEXT,
                  is_shared INTEGER NOT NULL DEFAULT 0,
                  share_code TEXT,
                  is_joined_remote INTEGER NOT NULL DEFAULT 0,
                  created_at INTEGER NOT NULL,
                  updated_at INTEGER NOT NULL,
                  sync_status TEXT NOT NULL DEFAULT 'pending'
                );
              ''');
              raw.execute('''
                CREATE TABLE local_items (
                  id TEXT NOT NULL PRIMARY KEY,
                  list_id TEXT NOT NULL REFERENCES local_lists(id) ON DELETE CASCADE,
                  raw_text TEXT NOT NULL,
                  clean_name TEXT NOT NULL,
                  quantity REAL NOT NULL DEFAULT 1.0,
                  unit TEXT NOT NULL DEFAULT 'u',
                  store_category TEXT NOT NULL,
                  aisle_name TEXT NOT NULL,
                  price REAL,
                  is_checked INTEGER NOT NULL DEFAULT 0,
                  position INTEGER NOT NULL DEFAULT 0,
                  updated_at INTEGER NOT NULL,
                  sync_status TEXT NOT NULL DEFAULT 'pending'
                );
              ''');
              raw.execute('''
                CREATE TABLE local_aisle_order (
                  store_category TEXT NOT NULL,
                  aisle_name TEXT NOT NULL,
                  sort_order INTEGER NOT NULL,
                  updated_at INTEGER,
                  sync_status TEXT NOT NULL DEFAULT 'seeded',
                  PRIMARY KEY (store_category, aisle_name)
                );
              ''');
              raw.execute('''
                CREATE TABLE local_learned_items (
                  normalized_name TEXT NOT NULL PRIMARY KEY,
                  display_name TEXT,
                  preferred_store TEXT NOT NULL,
                  preferred_aisle TEXT NOT NULL,
                  use_count INTEGER NOT NULL DEFAULT 1,
                  updated_at INTEGER NOT NULL,
                  sync_status TEXT NOT NULL DEFAULT 'pending'
                );
              ''');
              raw.execute('''
                CREATE TABLE local_preferences (
                  id INTEGER NOT NULL PRIMARY KEY DEFAULT 1,
                  city TEXT NOT NULL DEFAULT 'Andalgalá',
                  theme_mode TEXT NOT NULL DEFAULT 'system',
                  onboarding_completed INTEGER NOT NULL DEFAULT 0,
                  keep_screen_on INTEGER NOT NULL DEFAULT 1,
                  sound_enabled INTEGER NOT NULL DEFAULT 1,
                  vibration_enabled INTEGER NOT NULL DEFAULT 1,
                  reminders_enabled INTEGER NOT NULL DEFAULT 0,
                  avatar_choice TEXT NOT NULL DEFAULT 'avatar_1',
                  google_photo_url TEXT,
                  plan_tier TEXT NOT NULL DEFAULT 'free',
                  free_max_lists INTEGER NOT NULL DEFAULT 3,
                  basic_max_lists INTEGER NOT NULL DEFAULT 10,
                  pro_max_lists INTEGER NOT NULL DEFAULT 999,
                  daily_ai_count INTEGER NOT NULL DEFAULT 0,
                  last_ai_date TEXT,
                  free_daily_ai_limit INTEGER NOT NULL DEFAULT 3,
                  basic_daily_ai_limit INTEGER NOT NULL DEFAULT 15,
                  pro_daily_ai_limit INTEGER NOT NULL DEFAULT 50,
                  free_max_ai_chars INTEGER NOT NULL DEFAULT 500,
                  basic_max_ai_chars INTEGER NOT NULL DEFAULT 1500,
                  pro_max_ai_chars INTEGER NOT NULL DEFAULT 3000,
                  monthly_budget_ars REAL,
                  last_synced_at INTEGER
                );
              ''');
              raw.execute('''
                CREATE TABLE local_pending_deletions (
                  id TEXT NOT NULL PRIMARY KEY,
                  entity_type TEXT NOT NULL,
                  entity_key TEXT NOT NULL,
                  is_leave_only INTEGER NOT NULL DEFAULT 0,
                  deleted_at INTEGER NOT NULL
                );
              ''');
              raw.execute('''
                CREATE TABLE local_cached_ads (
                  id TEXT NOT NULL PRIMARY KEY,
                  business_name TEXT NOT NULL,
                  city TEXT NOT NULL,
                  tier TEXT NOT NULL,
                  banner_url TEXT,
                  interstitial_url TEXT,
                  action_url TEXT NOT NULL,
                  expires_at INTEGER NOT NULL,
                  is_active INTEGER NOT NULL DEFAULT 1,
                  cached_at INTEGER NOT NULL
                );
              ''');
              raw.execute('''
                CREATE TABLE local_expense_history (
                  id TEXT NOT NULL PRIMARY KEY,
                  list_id TEXT,
                  list_title TEXT NOT NULL,
                  store_category TEXT NOT NULL,
                  total_amount REAL NOT NULL,
                  item_count INTEGER NOT NULL DEFAULT 0,
                  recorded_at INTEGER NOT NULL
                );
              ''');
              raw.execute(
                'INSERT INTO local_preferences (id, city, plan_tier) '
                "VALUES (1, 'Andalgalá', 'free');",
              );
              raw.execute(
                'INSERT INTO local_lists (id, title, created_at, updated_at) '
                "VALUES ('l-v8', 'Compra semanal', 1730000000, 1730000000);",
              );
              raw.execute(
                'INSERT INTO local_items (id, list_id, raw_text, clean_name, store_category, aisle_name, updated_at) '
                "VALUES ('legacy-pan', 'l-v8', 'pan', 'Pan francés', 'Supermercado', 'Panadería', 1730000000);",
              );
              raw.execute(
                'INSERT INTO local_aisle_order (store_category, aisle_name, sort_order) '
                "VALUES ('Supermercado', 'Panadería', 50);",
              );
              raw.execute('PRAGMA user_version = 8;');
            },
          ),
        );
        addTearDown(db.close);

        final repo = ShoppingRepository(
          db: db,
          aiClassifier: _ProgrammableAi(),
        );
        final prefs = await repo.watchPreferences().first;
        expect(prefs.localDisplayName, isNull);

        await repo.updatePreferences(localDisplayName: 'Mati');
        final updatedPrefs = await repo.watchPreferences().first;
        expect(updatedPrefs.localDisplayName, 'Mati');

        // Legacy item under Supermercado -> Panadería survives untouched.
        final items = await repo.watchItemsForList('l-v8').first;
        expect(items, hasLength(1));
        expect(items.single.storeCategory, 'Supermercado');
        expect(items.single.aisleName, 'Panadería');

        final superAisles = await repo.getAislesForStore('Supermercado');
        expect(superAisles, contains('Panadería'));

        // New top-level Panadería store and its 5 exact subcategories are seeded cleanly.
        final panaderiaAisles = await repo.getAislesForStore('Panadería');
        expect(panaderiaAisles, <String>[
          'Panificados',
          'Facturas y medialunas',
          'Pastelería y tortas',
          'Prepizzas y tapas',
          'Pan rallado y grisines',
        ]);
      },
    );
  });
}
