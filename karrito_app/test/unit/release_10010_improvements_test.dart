import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:karrito_app/core/constants/app_strings.dart';
import 'package:karrito_app/core/errors/error_reporter_service.dart';
import 'package:karrito_app/core/errors/karrito_error_catalog.dart';
import 'package:karrito_app/core/theme/app_theme.dart';
import 'package:karrito_app/data/local/app_database.dart';
import 'package:karrito_app/data/models/procesar_lista_response.dart';
import 'package:karrito_app/data/repositories/shopping_repository.dart';
import 'package:karrito_app/data/services/ai_classifier_service.dart';
import 'package:karrito_app/data/services/auth_service.dart';
import 'package:karrito_app/data/services/subscription_service.dart';
import 'package:karrito_app/data/services/sync_service.dart';
import 'package:karrito_app/domain/services/item_text_parser.dart';
import 'package:karrito_app/providers/core_providers.dart';
import 'package:karrito_app/ui/screens/settings_screen.dart';
import 'package:karrito_app/ui/screens/shopping_list_screen.dart';
import 'package:karrito_app/ui/widgets/edit_item_sheet.dart';
import 'package:purchases_flutter/purchases_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _RecordingAiClassifier implements AiClassifierService {
  _RecordingAiClassifier({this.customItems});

  final List<String> sentTexts = <String>[];
  final List<ProcessedAiItem>? customItems;

  @override
  Future<ProcesarListaResponse> classifyText(
    String text, {
    bool isRecipe = false,
  }) async {
    sentTexts.add(text);
    return ProcesarListaResponse(
      items:
          customItems ??
          const <ProcessedAiItem>[
            ProcessedAiItem(
              cleanName: 'Jamón',
              quantity: 100,
              unit: 'g',
              storeCategory: 'Supermercado',
              aisleName: 'Fiambrería y Quesos',
            ),
          ],
    );
  }

  @override
  Future<ProcesarListaResponse> classifyAudio({
    required String audioBase64,
    String mimeType = 'audio/m4a',
  }) async => const ProcesarListaResponse(items: <ProcessedAiItem>[]);

  @override
  Future<ProcesarListaResponse> classifyImage({
    required String imageBase64,
    String mimeType = 'image/jpeg',
    bool isRecipe = false,
    String? textHint,
  }) async => const ProcesarListaResponse(items: <ProcessedAiItem>[]);
}

class _StubAuthService extends AuthService {
  _StubAuthService() : super(null);

  @override
  bool get isAnonymous => true;

  @override
  String? get currentUserId => 'test-user-10010';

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
  Future<List<SubscriptionPlanOffer>> fetchMonthlyOffers() async =>
      RevenueCatSubscriptionService.defaultFallbackOffers();

  @override
  Future<String?> fetchActivePlanTier() async => KarritoPlanTier.pro;

  @override
  Future<SubscriptionActionOutcome> purchaseMonthlyPlan(
    String planTier,
  ) async => SubscriptionActionOutcome(succeeded: false, planTier: planTier);

  @override
  Future<SubscriptionActionOutcome> restorePurchases() async =>
      const SubscriptionActionOutcome(
        succeeded: false,
        planTier: KarritoPlanTier.pro,
      );
}

void main() {
  group('1 & 2. Compact Recetas row, expanding multiline input & Enter key setting', () {
    testWidgets(
      'ShoppingListScreen shows Pegar/Frecuentes/Recetas row (no + Agregar or wide Recetas), expands vertically up to 5 lines and respects enterKeySubmits preference',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final db = AppDatabase(NativeDatabase.memory());
        final ai = _RecordingAiClassifier();
        var dbClosed = false;
        addTearDown(() async {
          if (!dbClosed) {
            dbClosed = true;
            await db.close();
          }
        });

        await tester.runAsync(() async {
          await db.select(db.localLists).get();
          await (db.update(
            db.localPreferences,
          )..where((t) => t.id.equals(1))).write(
            const LocalPreferencesCompanion(
              planTier: Value(KarritoPlanTier.pro),
            ),
          );
        });

        await tester.pumpWidget(
          ProviderScope(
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
            child: MaterialApp(
              theme: AppTheme.dark(),
              home: const ShoppingListScreen(),
            ),
          ),
        );
        for (var i = 0; i < 6; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)),
          );
          await tester.pump(const Duration(milliseconds: 40));
        }

        // Single 3-button row: Pegar, Frecuentes, Recetas (no duplicate "+ Agregar" nor wide bar).
        expect(find.text(AppStrings.pasteClipboardButton), findsOneWidget);
        expect(find.text(AppStrings.frequentButton), findsOneWidget);
        expect(find.text(AppStrings.importRecipeButton), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('recipes_action_button')),
          findsOneWidget,
        );
        expect(find.text(AppStrings.addItemsButton), findsNothing);
        expect(
          find.byKey(const ValueKey<String>('wide_recipes_button')),
          findsNothing,
        );

        final pasteRect = tester.getRect(
          find.text(AppStrings.pasteClipboardButton),
        );
        final freqRect = tester.getRect(find.text(AppStrings.frequentButton));
        final recipesRect = tester.getRect(
          find.byKey(const ValueKey<String>('recipes_action_button')),
        );
        expect((pasteRect.center.dy - freqRect.center.dy).abs(), lessThan(2.5));
        expect(
          (freqRect.center.dy - recipesRect.center.dy).abs(),
          lessThan(2.5),
        );
        expect(pasteRect.right, lessThan(freqRect.left));
        expect(freqRect.right, lessThan(recipesRect.left));

        // Default enterKeySubmits == true -> TextInputAction.send, minLines: 1, maxLines: 5.
        final barFinder = find.byKey(
          const ValueKey<String>('smart_input_container'),
        );
        final initialHeight = tester.getSize(barFinder).height;
        expect(initialHeight, greaterThanOrEqualTo(64.0));

        final fieldEnabled = tester.widget<TextField>(find.byType(TextField));
        expect(fieldEnabled.minLines, 1);
        expect(fieldEnabled.maxLines, 5);
        expect(fieldEnabled.textInputAction, TextInputAction.send);
        expect(fieldEnabled.keyboardType, TextInputType.text);
        expect(fieldEnabled.onSubmitted, isNotNull);

        // Pressing Enter submits when enterKeySubmits is enabled.
        await tester.enterText(find.byType(TextField), '100 grs de jamón');
        await tester.testTextInput.receiveAction(TextInputAction.send);
        for (var i = 0; i < 6; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)),
          );
          await tester.pump(const Duration(milliseconds: 40));
        }
        expect(ai.sentTexts, contains('100 grs de jamón'));

        // Switch enterKeySubmits to false -> TextInputAction.newline + TextInputType.multiline.
        await tester.runAsync(() async {
          await (db.update(
            db.localPreferences,
          )..where((t) => t.id.equals(1))).write(
            const LocalPreferencesCompanion(enterKeySubmits: Value(false)),
          );
        });
        for (var i = 0; i < 6; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)),
          );
          await tester.pump(const Duration(milliseconds: 40));
        }

        final smartFieldFinder = find.byKey(
          const ValueKey<String>('smart_input_text_field'),
        );
        final fieldMultiline = tester.widget<TextField>(smartFieldFinder);
        expect(fieldMultiline.textInputAction, TextInputAction.newline);
        expect(fieldMultiline.keyboardType, TextInputType.multiline);
        expect(fieldMultiline.onSubmitted, isNull);

        // Entering 4 lines expands the pill bar height vertically with zero overflow!
        await tester.enterText(
          smartFieldFinder,
          '100 grs de jamón\n200 g de queso\n500 gr de salame\n1 kg de pan',
        );
        await tester.pump();
        final expandedHeight = tester.getSize(barFinder).height;
        expect(expandedHeight, greaterThan(initialHeight + 24.0));
        expect(tester.takeException(), isNull);

        // Submitting multiline input via circular '+' resolves already-learned
        // "100 grs de jamón" locally as 100 g and sends the 3 unknown lines to AI.
        await tester.tap(
          find.byKey(const ValueKey<String>('compact_input_add_button')),
        );
        for (var i = 0; i < 6; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)),
          );
          await tester.pump(const Duration(milliseconds: 40));
        }
        expect(
          ai.sentTexts.last,
          '200 g de queso, 500 gr de salame, 1 kg de pan',
        );
        final savedItems = await tester.runAsync(
          () => db.select(db.localItems).get(),
        );
        final localJamones = savedItems!
            .where((i) => i.cleanName == 'Jamón')
            .toList();
        expect(localJamones.length, greaterThanOrEqualTo(2));
        expect(
          localJamones.every((i) => i.quantity == 100.0 && i.unit == 'g'),
          isTrue,
        );

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 80));
        dbClosed = true;
        await tester.runAsync(db.close);
      },
    );

    testWidgets(
      'SettingsScreen renders Enter key toggle enabled by default and persists toggle in Drift',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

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
              aiClassifierServiceProvider.overrideWithValue(
                _RecordingAiClassifier(),
              ),
              authServiceProvider.overrideWithValue(_StubAuthService()),
              syncServiceProvider.overrideWithValue(_StubSyncService()),
              subscriptionServiceProvider.overrideWithValue(
                _StubSubscriptionService(),
              ),
              isOnlineProvider.overrideWithValue(true),
            ],
            child: MaterialApp(
              theme: AppTheme.light(),
              home: const SettingsScreen(),
            ),
          ),
        );
        for (var i = 0; i < 6; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)),
          );
          await tester.pump(const Duration(milliseconds: 40));
        }

        final switchFinder = find.byKey(
          const ValueKey<String>('settings_enter_key_submits_switch'),
        );
        await tester.scrollUntilVisible(
          switchFinder,
          220,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();

        expect(
          find.text(AppStrings.settingsEnterKeySubmitsTitle),
          findsOneWidget,
        );
        expect(
          find.text(AppStrings.settingsEnterKeySubmitsSubtitle),
          findsOneWidget,
        );
        expect(tester.widget<Switch>(switchFinder).value, isTrue);

        await tester.tap(switchFinder);
        for (var i = 0; i < 6; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)),
          );
          await tester.pump(const Duration(milliseconds: 40));
        }

        expect(tester.widget<Switch>(switchFinder).value, isFalse);
        final persisted = await tester.runAsync(
          () => (db.select(
            db.localPreferences,
          )..where((t) => t.id.equals(1))).getSingle(),
        );
        expect(persisted?.enterKeySubmits, isFalse);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 80));
        dbClosed = true;
        await tester.runAsync(db.close);
      },
    );
  });

  group(
    '3. Preserving grams (g) & automatic unit conversion in EditItemBottomSheet',
    () {
      test(
        'ItemTextParser preserves grams across grs, g, gr, trailing dot and trailing order',
        () {
          final parsed = ItemTextParser.parseInput(
            '100 grs de jamón, 200 g de queso, 500 gr de carne picada, 250 gr. de salame, mortadela 150 grs',
          );

          expect(parsed.candidates, hasLength(5));

          expect(parsed.candidates[0].quantity, 100.0);
          expect(parsed.candidates[0].unit, 'g');
          expect(parsed.candidates[0].cleanName, 'Jamón');

          expect(parsed.candidates[1].quantity, 200.0);
          expect(parsed.candidates[1].unit, 'g');
          expect(parsed.candidates[1].cleanName, 'Queso');

          expect(parsed.candidates[2].quantity, 500.0);
          expect(parsed.candidates[2].unit, 'g');
          expect(parsed.candidates[2].cleanName, 'Carne picada');

          expect(parsed.candidates[3].quantity, 250.0);
          expect(parsed.candidates[3].unit, 'g');
          expect(parsed.candidates[3].cleanName, 'Salame');

          expect(parsed.candidates[4].quantity, 150.0);
          expect(parsed.candidates[4].unit, 'g');
          expect(parsed.candidates[4].cleanName, 'Mortadela');
        },
      );

      test(
        'ShoppingRepository restores original grams when AI returns decimal kg for gram inputs while keeping explicit kg untouched',
        () async {
          final db = AppDatabase(NativeDatabase.memory());
          addTearDown(db.close);

          final ai = _RecordingAiClassifier(
            customItems: const <ProcessedAiItem>[
              ProcessedAiItem(
                cleanName: 'Jamón',
                quantity: 0.1,
                unit: 'kg',
                storeCategory: 'Supermercado',
                aisleName: 'Fiambrería y Quesos',
              ),
              ProcessedAiItem(
                cleanName: 'Queso',
                quantity: 0.2,
                unit: 'kg',
                storeCategory: 'Supermercado',
                aisleName: 'Fiambrería y Quesos',
              ),
              ProcessedAiItem(
                cleanName: 'Papa',
                quantity: 0.5,
                unit: 'kg',
                storeCategory: 'Supermercado',
                aisleName: 'Verdulería y Frutería',
              ),
            ],
          );

          final repo = ShoppingRepository(db: db, aiClassifier: ai);
          final listId = (await repo.watchLists().first).first.id;

          await repo.addItemsFromInput(
            listId: listId,
            rawInput: '100 grs de jamón, 200 g de queso, 0.5 kg de papa',
            isOnline: true,
          );

          final items = await repo.watchItemsForList(listId).first;
          final jamon = items.firstWhere((i) => i.cleanName == 'Jamón');
          final queso = items.firstWhere((i) => i.cleanName == 'Queso');
          final papa = items.firstWhere((i) => i.cleanName == 'Papa');

          expect(jamon.quantity, 100.0);
          expect(jamon.unit, 'g');
          expect(queso.quantity, 200.0);
          expect(queso.unit, 'g');
          expect(papa.quantity, 0.5);
          expect(papa.unit, 'kg');
        },
      );

      test(
        'KarritoUnitGroups converts kg <-> g and l <-> ml cleanly without trailing .0',
        () {
          expect(
            KarritoUnitGroups.formatQuantity(
              KarritoUnitGroups.convertQuantity(
                quantity: 0.2,
                fromUnit: 'kg',
                toUnit: 'g',
              ),
            ),
            '200',
          );
          expect(
            KarritoUnitGroups.formatQuantity(
              KarritoUnitGroups.convertQuantity(
                quantity: 200,
                fromUnit: 'g',
                toUnit: 'kg',
              ),
            ),
            '0.2',
          );
          expect(
            KarritoUnitGroups.formatQuantity(
              KarritoUnitGroups.convertQuantity(
                quantity: 1.5,
                fromUnit: 'l',
                toUnit: 'ml',
              ),
            ),
            '1500',
          );
          expect(
            KarritoUnitGroups.formatQuantity(
              KarritoUnitGroups.convertQuantity(
                quantity: 500,
                fromUnit: 'ml',
                toUnit: 'l',
              ),
            ),
            '0.5',
          );
          expect(
            KarritoUnitGroups.formatQuantity(
              KarritoUnitGroups.convertQuantity(
                quantity: 250,
                fromUnit: 'g',
                toUnit: 'kg',
              ),
            ),
            '0.25',
          );
          // Cross-family switch preserves original numeric quantity.
          expect(
            KarritoUnitGroups.convertQuantity(
              quantity: 2,
              fromUnit: 'kg',
              toUnit: 'paquete',
            ),
            2.0,
          );
        },
      );

      testWidgets(
        'EditItemBottomSheet auto-converts quantity on kg <-> g and l <-> ml switch and keeps quantity on cross-family change',
        (WidgetTester tester) async {
          tester.view.physicalSize = const Size(390, 844);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          final weightItem = ShoppingItemEntity(
            id: 'it-jamon',
            listId: 'l1',
            rawText: '0.2 kg jamón',
            cleanName: 'Jamón',
            quantity: 0.2,
            unit: 'kg',
            storeCategory: 'Supermercado',
            aisleName: 'Fiambrería y Quesos',
            isChecked: false,
            position: 0,
            updatedAt: DateTime(2026, 12, 3),
            syncStatus: 'pending',
          );

          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.light(),
              home: Scaffold(body: EditItemBottomSheet(item: weightItem)),
            ),
          );
          await tester.pumpAndSettle();

          TextField qtyField() =>
              tester.widgetList<TextField>(find.byType(TextField)).elementAt(1);

          expect(qtyField().controller?.text, '0.2');

          // kg -> g: 0.2 -> 200
          await tester.tap(
            find.byKey(const ValueKey<String>('quick_unit_chip::g')),
          );
          await tester.pumpAndSettle();
          expect(qtyField().controller?.text, '200');

          // g -> kg: 200 -> 0.2
          await tester.tap(
            find.byKey(const ValueKey<String>('quick_unit_chip::kg')),
          );
          await tester.pumpAndSettle();
          expect(qtyField().controller?.text, '0.2');

          // Cross-family kg -> l via modal preserves 0.2, then test l -> ml -> l.
          await tester.tap(
            find.byKey(const ValueKey<String>('other_presentation_chip')),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.text('l').last);
          await tester.pumpAndSettle();
          expect(qtyField().controller?.text, '0.2');

          // Enter 1.5 l and switch to ml -> 1500.
          await tester.enterText(find.byType(TextField).at(1), '1.5');
          await tester.pump();
          await tester.tap(
            find.byKey(const ValueKey<String>('quick_unit_chip::ml')),
          );
          await tester.pumpAndSettle();
          expect(qtyField().controller?.text, '1500');

          // Enter 500 ml and switch to l -> 0.5.
          await tester.enterText(find.byType(TextField).at(1), '500');
          await tester.pump();
          await tester.tap(
            find.byKey(const ValueKey<String>('quick_unit_chip::l')),
          );
          await tester.pumpAndSettle();
          expect(qtyField().controller?.text, '0.5');
        },
      );
    },
  );

  group('4. Silent fallback on BILLING_UNAVAILABLE without KRT-PAY-01', () {
    test(
      'isBillingUnavailableError detects PlatformException code 3, PurchaseNotAllowedError and BILLING_UNAVAILABLE',
      () {
        expect(
          RevenueCatSubscriptionService.isBillingUnavailableError(
            PlatformException(
              code: '3',
              message: 'Billing is not available in this device.',
              details: const <String, Object>{
                'code': 3,
                'readableErrorCode': 'PurchaseNotAllowedError',
                'underlyingErrorMessage': 'BILLING_UNAVAILABLE',
              },
            ),
          ),
          isTrue,
        );
        expect(
          RevenueCatSubscriptionService.isBillingUnavailableError(
            PlatformException(
              code: 'PurchaseNotAllowedError',
              message: 'Purchase not allowed on emulator',
            ),
          ),
          isTrue,
        );
        expect(
          RevenueCatSubscriptionService.isBillingUnavailableError(
            PlatformException(
              code: 'BILLING_UNAVAILABLE',
              message: 'Play Store billing unavailable',
            ),
          ),
          isTrue,
        );
        expect(
          RevenueCatSubscriptionService.isBillingUnavailableError(
            PlatformException(
              code: '10',
              message: 'Network error communicating with backend',
            ),
          ),
          isFalse,
        );
      },
    );

    test(
      'fetchMonthlyOffers silently returns fallback offers without recording KRT-PAY-01 on code 3 / PurchaseNotAllowedError / BILLING_UNAVAILABLE',
      () async {
        final exceptions = <PlatformException>[
          PlatformException(
            code: '3',
            message: 'Billing is not available in this device.',
            details: const <String, Object>{
              'readableErrorCode': 'PurchaseNotAllowedError',
              'underlyingErrorMessage': 'BILLING_UNAVAILABLE',
            },
          ),
          PlatformException(
            code: 'PurchaseNotAllowedError',
            message: 'Device does not allow purchases',
          ),
          PlatformException(
            code: 'BILLING_UNAVAILABLE',
            message: 'Google Play Billing unavailable',
          ),
        ];

        for (final ex in exceptions) {
          final pay01Before = ErrorReporterService.instance.recentErrors
              .where((e) => e.code == KarritoErrorCatalog.pay01)
              .length;

          final service = RevenueCatSubscriptionService(
            forceConfiguredForTest: true,
            getOfferingsOverride: () async => throw ex,
          );

          final offers = await service.fetchMonthlyOffers();
          expect(offers, hasLength(2));
          expect(offers.first.planTier, KarritoPlanTier.basic);
          expect(offers.first.priceLabel, 'USD 2 / mes');
          expect(offers.last.planTier, KarritoPlanTier.pro);
          expect(offers.last.priceLabel, 'USD 3 / mes');

          final pay01After = ErrorReporterService.instance.recentErrors
              .where((e) => e.code == KarritoErrorCatalog.pay01)
              .length;
          expect(pay01After, pay01Before);
        }

        // Also verify getProducts throwing BILLING_UNAVAILABLE stays silent.
        final pay01BeforeProducts = ErrorReporterService.instance.recentErrors
            .where((e) => e.code == KarritoErrorCatalog.pay01)
            .length;
        final productsFailService = RevenueCatSubscriptionService(
          forceConfiguredForTest: true,
          getOfferingsOverride: () async =>
              const Offerings(<String, Offering>{}),
          getProductsOverride:
              (ids, {productCategory = ProductCategory.subscription}) async {
                throw PlatformException(
                  code: 'BILLING_UNAVAILABLE',
                  message: 'Play Billing unavailable',
                );
              },
        );
        final fallbackOffers = await productsFailService.fetchMonthlyOffers();
        expect(fallbackOffers, hasLength(2));
        expect(
          ErrorReporterService.instance.recentErrors
              .where((e) => e.code == KarritoErrorCatalog.pay01)
              .length,
          pay01BeforeProducts,
        );
      },
    );
  });
}
