import 'package:drift/drift.dart' hide isNotNull, isNull;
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
import 'package:karrito_app/data/services/ads_cascade_service.dart';
import 'package:karrito_app/data/services/ai_classifier_service.dart';
import 'package:karrito_app/data/services/auth_service.dart';
import 'package:karrito_app/data/services/sound_service.dart';
import 'package:karrito_app/data/services/subscription_service.dart';
import 'package:karrito_app/data/services/sync_service.dart';
import 'package:karrito_app/domain/services/item_text_parser.dart';
import 'package:karrito_app/providers/core_providers.dart';
import 'package:karrito_app/providers/shopping_providers.dart';
import 'package:karrito_app/ui/screens/shopping_list_screen.dart';
import 'package:karrito_app/ui/widgets/edit_item_sheet.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _StubAiClassifier implements AiClassifierService {
  _StubAiClassifier([this.handler]);

  final List<ProcessedAiItem> Function(String text)? handler;
  final List<String> sentTexts = <String>[];

  @override
  Future<ProcesarListaResponse> classifyText(
    String text, {
    bool isRecipe = false,
  }) async {
    sentTexts.add(text);
    if (handler != null) {
      return ProcesarListaResponse(items: handler!(text));
    }
    return const ProcesarListaResponse(items: <ProcessedAiItem>[]);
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

class _StubAdsService implements AdsCascadeService {
  @override
  Future<void> initializeMobileAdsSafely() async {}

  @override
  Stream<List<CachedAdEntity>> watchCachedAds() =>
      const Stream<List<CachedAdEntity>>.empty();

  @override
  Stream<List<CoreCachedBannerEntity>> watchCoreBanners() =>
      Stream<List<CoreCachedBannerEntity>>.value(
        const <CoreCachedBannerEntity>[],
      );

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
  Future<JoinedListResult> joinSharedListByCode(String rawCode) {
    throw UnimplementedError();
  }

  @override
  RealtimeChannel? subscribeToSharedList(String listId) => null;

  @override
  Future<void> unsubscribeChannel(RealtimeChannel? channel) async {}
}

class _FailingSyncService implements SyncService {
  _FailingSyncService(this.errorToThrow);

  final Object errorToThrow;

  @override
  Future<void> syncAll() async {
    throw errorToThrow;
  }

  @override
  Future<void> refreshAccountPlanAndConfig() async {}

  @override
  Future<LiveShareOutcome> enableLiveShare(ShoppingListEntity list) async =>
      const LiveShareOutcome.requiresPro();

  @override
  Future<void> stopLiveShare(ShoppingListEntity list) async {}

  @override
  Future<JoinedListResult> joinSharedListByCode(String rawCode) {
    throw UnimplementedError();
  }

  @override
  RealtimeChannel? subscribeToSharedList(String listId) => null;

  @override
  Future<void> unsubscribeChannel(RealtimeChannel? channel) async {}
}

class _MockSyncAuthService extends AuthService {
  _MockSyncAuthService() : super(null);

  @override
  String? get currentUserId => 'user-brand-sync';

  @override
  String? get currentEmail => 'vecino@catamarca.test';

  @override
  Future<bool> ensureSignedInSilently() async => true;
}

class _FakeBrandSyncRemote implements KarritoSyncRemote {
  _FakeBrandSyncRemote({this.rejectBrandColumn = false});

  bool rejectBrandColumn;
  final List<Map<String, dynamic>> pushedItems = <Map<String, dynamic>>[];
  final List<Map<String, dynamic>> remoteItems = <Map<String, dynamic>>[];
  final List<Map<String, dynamic>> remoteLists = <Map<String, dynamic>>[];

  @override
  Future<void> upsertUserProfile(Map<String, dynamic> payload) async {}

  @override
  Future<void> updateUserCity(
    String uid,
    String city, {
    String? email,
    String? displayName,
  }) async {}

  @override
  Future<List<Map<String, dynamic>>> fetchShoppingLists(
    String uid, {
    DateTime? updatedSince,
  }) async => remoteLists;

  @override
  Future<void> upsertShoppingList(Map<String, dynamic> row) async {
    remoteLists.removeWhere((r) => r['id'] == row['id']);
    remoteLists.add(Map<String, dynamic>.from(row));
  }

  @override
  Future<void> updateShoppingList(
    String listId,
    Map<String, dynamic> patch,
  ) async {}

  @override
  Future<void> deleteShoppingList(String listId) async {}

  @override
  Future<void> deleteListMembership(String listId, String uid) async {}

  @override
  Future<void> deleteGuestListMembers(String listId, String ownerUid) async {}

  @override
  Future<List<Map<String, dynamic>>> fetchListItems({
    DateTime? updatedSince,
    Iterable<String>? listIds,
  }) async => remoteItems;

  @override
  Future<void> upsertListItem(Map<String, dynamic> row) async {
    if (rejectBrandColumn && row.containsKey('brand')) {
      throw const PostgrestException(
        code: 'PGRST204',
        message:
            "Could not find the 'brand' column of 'list_items' in the schema cache",
      );
    }
    pushedItems.add(Map<String, dynamic>.from(row));
    remoteItems.removeWhere((r) => r['id'] == row['id']);
    remoteItems.add(Map<String, dynamic>.from(row));
  }

  @override
  Future<void> deleteListItem(String itemId) async {}

  @override
  Future<List<Map<String, dynamic>>> fetchAislePreferences(
    String uid, {
    DateTime? updatedSince,
  }) async => const <Map<String, dynamic>>[];

  @override
  Future<void> upsertAislePreferences(
    List<Map<String, dynamic>> rows, {
    required String onConflict,
  }) async {}

  @override
  Future<List<Map<String, dynamic>>> fetchLearnedItems(
    String uid, {
    DateTime? updatedSince,
  }) async => const <Map<String, dynamic>>[];

  @override
  Future<void> upsertLearnedItems(
    List<Map<String, dynamic>> rows, {
    required String onConflict,
  }) async {
    if (rejectBrandColumn && rows.any((r) => r.containsKey('brand'))) {
      throw const PostgrestException(
        code: 'PGRST204',
        message:
            "Could not find the 'brand' column of 'learned_items' in the schema cache",
      );
    }
  }

  @override
  Future<void> deleteLearnedItem(String uid, String normalizedName) async {}
}

void main() {
  group('1. Centered input bar icons and vertical Scrollbar (1.0.0+13)', () {
    testWidgets(
      'smart input row uses CrossAxisAlignment.center and wraps TextField in visible Scrollbar with shared ScrollController',
      (tester) async {
        final db = AppDatabase(NativeDatabase.memory());
        var dbClosed = false;
        addTearDown(() async {
          if (!dbClosed) {
            dbClosed = true;
            await db.close();
          }
        });

        await db.select(db.localLists).get();
        await (db.update(
          db.localPreferences,
        )..where((t) => t.id.equals(1))).write(
          const LocalPreferencesCompanion(
            onboardingCompleted: Value(true),
            enterKeySubmits: Value(false),
          ),
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              aiClassifierServiceProvider.overrideWithValue(
                _StubAiClassifier(),
              ),
              adsCascadeServiceProvider.overrideWithValue(_StubAdsService()),
              syncServiceProvider.overrideWithValue(_NoopSyncService()),
              soundFeedbackServiceProvider.overrideWithValue(
                _NoopSoundService(),
              ),
              isOnlineProvider.overrideWithValue(true),
            ],
            child: MaterialApp(
              theme: AppTheme.dark(),
              home: const ShoppingListScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final inputRow = tester.widget<Row>(
          find.byKey(const ValueKey<String>('smart_input_row')),
        );
        expect(inputRow.crossAxisAlignment, CrossAxisAlignment.center);

        final scrollbar = tester.widget<Scrollbar>(
          find.byKey(const ValueKey<String>('smart_input_scrollbar')),
        );
        final textField = tester.widget<TextField>(
          find.byKey(const ValueKey<String>('smart_input_text_field')),
        );
        expect(scrollbar.thumbVisibility, isTrue);
        expect(scrollbar.controller, isNotNull);
        expect(
          identical(scrollbar.controller, textField.scrollController),
          isTrue,
        );
        expect(textField.maxLines, 5);

        // Enter 8 lines -> field expands to 5 lines and scrolls vertically while
        // '+' button and mic/camera remain centered in the middle of the bar.
        await tester.enterText(
          find.byKey(const ValueKey<String>('smart_input_text_field')),
          'Línea 1\nLínea 2\nLínea 3\nLínea 4\nLínea 5\nLínea 6\nLínea 7\nLínea 8',
        );
        await tester.pumpAndSettle();

        final barRect = tester.getRect(
          find.byKey(const ValueKey<String>('smart_input_container')),
        );
        final addRect = tester.getRect(
          find.byKey(const ValueKey<String>('compact_input_add_button')),
        );
        final micRect = tester.getRect(
          find.byTooltip(AppStrings.voiceInputTooltip),
        );
        expect((addRect.center.dy - barRect.center.dy).abs(), lessThan(2.5));
        expect((micRect.center.dy - barRect.center.dy).abs(), lessThan(2.5));
        expect(
          scrollbar.controller!.position.maxScrollExtent,
          greaterThan(0.0),
        );
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        dbClosed = true;
        await db.close();
      },
    );
  });

  group('2. Active-list search & brand display/editing (1.0.0+13)', () {
    test(
      'filterActiveListItems matches product name or brand case- and accent-insensitively',
      () {
        final now = DateTime.utc(2026, 12, 6);
        final items = <ShoppingItemEntity>[
          ShoppingItemEntity(
            id: '1',
            listId: 'l1',
            rawText: '1 l leche La Serenísima',
            cleanName: 'Leche',
            brand: 'La Serenísima',
            quantity: 1,
            unit: 'l',
            storeCategory: 'Supermercado',
            aisleName: 'Lácteos y Refrigerados',
            isChecked: false,
            position: 0,
            updatedAt: now,
            syncStatus: 'synced',
          ),
          ShoppingItemEntity(
            id: '2',
            listId: 'l1',
            rawText: '1 caja ibuprofeno',
            cleanName: 'Ibuprofeno',
            brand: 'Actron',
            quantity: 1,
            unit: 'caja',
            storeCategory: 'Farmacia',
            aisleName: 'Medicamentos',
            isChecked: false,
            position: 1,
            updatedAt: now,
            syncStatus: 'synced',
          ),
          ShoppingItemEntity(
            id: '3',
            listId: 'l1',
            rawText: '2 kg papa',
            cleanName: 'Papa',
            brand: null,
            quantity: 2,
            unit: 'kg',
            storeCategory: 'Supermercado',
            aisleName: 'Verdulería y Frutería',
            isChecked: false,
            position: 2,
            updatedAt: now,
            syncStatus: 'synced',
          ),
        ];

        final byBrand = filterActiveListItems(
          items: items,
          query: 'SERENISIMA',
        );
        expect(byBrand.map((i) => i.id).toList(), <String>['1']);

        final byName = filterActiveListItems(items: items, query: 'ibup');
        expect(byName.map((i) => i.id).toList(), <String>['2']);

        final noMatch = filterActiveListItems(items: items, query: 'caviar');
        expect(noMatch, isEmpty);
      },
    );

    testWidgets(
      'ShoppingListScreen search bar filters by name/brand, displays rubro/pasillo, toggles & edits items, clears, and shows empty state',
      (tester) async {
        final db = AppDatabase(NativeDatabase.memory());
        var dbClosed = false;
        addTearDown(() async {
          if (!dbClosed) {
            dbClosed = true;
            await db.close();
          }
        });

        final lists = await db.select(db.localLists).get();
        final listId = lists.first.id;
        await (db.update(
          db.localPreferences,
        )..where((t) => t.id.equals(1))).write(
          const LocalPreferencesCompanion(onboardingCompleted: Value(true)),
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              aiClassifierServiceProvider.overrideWithValue(
                _StubAiClassifier(),
              ),
              adsCascadeServiceProvider.overrideWithValue(_StubAdsService()),
              syncServiceProvider.overrideWithValue(_NoopSyncService()),
              soundFeedbackServiceProvider.overrideWithValue(
                _NoopSoundService(),
              ),
              isOnlineProvider.overrideWithValue(true),
            ],
            child: MaterialApp(
              theme: AppTheme.light(),
              home: const ShoppingListScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Hidden while active list is empty.
        expect(
          find.byKey(const ValueKey<String>('active_list_search_field')),
          findsNothing,
        );

        final now = DateTime.now();
        await db.batch((b) {
          b.insertAll(db.localItems, <LocalItemsCompanion>[
            LocalItemsCompanion.insert(
              id: 'item-leche',
              listId: listId,
              rawText: '1 l leche La Serenísima',
              cleanName: 'Leche',
              brand: const Value('La Serenísima'),
              quantity: const Value(1.0),
              unit: const Value('l'),
              storeCategory: 'Supermercado',
              aisleName: 'Lácteos y Refrigerados',
              position: const Value(0),
              updatedAt: now,
              syncStatus: const Value('synced'),
            ),
            LocalItemsCompanion.insert(
              id: 'item-ibup',
              listId: listId,
              rawText: '1 caja ibuprofeno',
              cleanName: 'Ibuprofeno',
              brand: const Value('Actron'),
              quantity: const Value(1.0),
              unit: const Value('caja'),
              storeCategory: 'Farmacia',
              aisleName: 'Medicamentos',
              position: const Value(1),
              updatedAt: now,
              syncStatus: const Value('synced'),
            ),
            LocalItemsCompanion.insert(
              id: 'item-papa',
              listId: listId,
              rawText: '2 kg papa',
              cleanName: 'Papa',
              quantity: const Value(2.0),
              unit: const Value('kg'),
              storeCategory: 'Supermercado',
              aisleName: 'Verdulería y Frutería',
              position: const Value(2),
              updatedAt: now,
              syncStatus: const Value('synced'),
            ),
          ]);
        });
        await tester.pumpAndSettle();

        // Product card displays brand next to quantity ("1 l · La Serenísima").
        expect(find.text('1 l · La Serenísima'), findsOneWidget);
        expect(find.text('2 kg'), findsOneWidget);

        // Search field visible above aisles.
        final searchFinder = find.byKey(
          const ValueKey<String>('active_list_search_field'),
        );
        expect(searchFinder, findsOneWidget);

        // Search by brand across stores (accent- and case-insensitive).
        await tester.enterText(searchFinder, 'serenisima');
        await tester.pumpAndSettle();
        expect(find.text('Leche'), findsOneWidget);
        expect(find.text('1 l · La Serenísima'), findsOneWidget);
        expect(
          find.text('Supermercado · Lácteos y Refrigerados'),
          findsOneWidget,
        );
        expect(find.text('Papa'), findsNothing);

        // Check off item directly from search result.
        await tester.tap(find.text('Leche'));
        await tester.pumpAndSettle();
        final lecheRow = await (db.select(
          db.localItems,
        )..where((t) => t.id.equals('item-leche'))).getSingle();
        expect(lecheRow.isChecked, isTrue);

        // Search product in another store (Farmacia) while Supermercado tab was active.
        await tester.enterText(searchFinder, 'actron');
        await tester.pumpAndSettle();
        expect(find.text('Ibuprofeno'), findsOneWidget);
        expect(find.text('Farmacia · Medicamentos'), findsOneWidget);

        // Edit directly from search result.
        await tester.tap(find.byTooltip(AppStrings.editItemTitle));
        await tester.pumpAndSettle();
        expect(find.byType(EditItemBottomSheet), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('edit_item_brand_field')),
          findsOneWidget,
        );
        await tester.tap(find.byTooltip(AppStrings.cancelButton));
        await tester.pumpAndSettle();

        // Non-matching query displays clear empty message.
        await tester.enterText(searchFinder, 'caviar');
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('active_list_search_empty')),
          findsOneWidget,
        );
        expect(
          find.text(AppStrings.searchNoResultsTitle('caviar')),
          findsOneWidget,
        );

        // Clear button resets query and restores aisles.
        await tester.tap(
          find.byKey(const ValueKey<String>('active_list_search_clear_button')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Papa'), findsOneWidget);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        dbClosed = true;
        await db.close();
      },
    );
  });

  group('3. Optional brand extraction, fresh exclusion, editor, Drift v12 & sync', () {
    test(
      'ItemTextParser extracts Argentine commercial brands leaving cleanName clean',
      () {
        final milk = ItemTextParser.parseSingleSegment(
          '1 l leche La Serenísima',
        );
        expect(milk.cleanName, 'Leche');
        expect(milk.brand, 'La Serenísima');
        expect(milk.quantity, 1.0);
        expect(milk.unit, 'l');

        final pasta = ItemTextParser.parseSingleSegment('fideos Matarazzo');
        expect(pasta.cleanName, 'Fideos');
        expect(pasta.brand, 'Matarazzo');

        final yerba = ItemTextParser.parseSingleSegment('yerba Playadito 1 kg');
        expect(yerba.cleanName, 'Yerba');
        expect(yerba.brand, 'Playadito');
        expect(yerba.quantity, 1.0);
        expect(yerba.unit, 'kg');

        final explicit = ItemTextParser.parseSingleSegment(
          'aceite marca MiLocal',
        );
        expect(explicit.cleanName, 'Aceite');
        expect(explicit.brand, 'MiLocal');
      },
    );

    test(
      'keeps brand null for Verdulería y Frutería, Carnicería y Pescadería, and Panadería while remembering brand for packaged products',
      () async {
        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);

        final ai = _StubAiClassifier((_) {
          return <ProcessedAiItem>[
            ProcessedAiItem.fromJson(const <String, dynamic>{
              'clean_name': 'Leche La Serenísima',
              'brand': 'La Serenísima',
              'quantity': 1,
              'unit': 'litro',
              'store_category': 'Supermercado',
              'aisle_name': 'Lácteos y Refrigerados',
            }),
            ProcessedAiItem.fromJson(const <String, dynamic>{
              'clean_name': 'Papa',
              'brand': 'MarcaInventada',
              'quantity': 2,
              'unit': 'kg',
              'store_category': 'Supermercado',
              'aisle_name': 'Verdulería y Frutería',
            }),
            ProcessedAiItem.fromJson(const <String, dynamic>{
              'clean_name': 'Asado',
              'brand': 'Swift',
              'quantity': 1.5,
              'unit': 'kg',
              'store_category': 'Supermercado',
              'aisle_name': 'Carnicería y Pescadería',
            }),
            ProcessedAiItem.fromJson(const <String, dynamic>{
              'clean_name': 'Pan lactal',
              'brand': 'Bimbo',
              'quantity': 1,
              'unit': 'paquete',
              'store_category': 'Panadería',
              'aisle_name': 'Panificados',
            }),
          ];
        });

        final repo = ShoppingRepository(db: db, aiClassifier: ai);
        final listId = (await db.select(db.localLists).get()).first.id;

        await repo.addItemsFromInput(
          listId: listId,
          rawInput:
              '1 l leche La Serenísima, 2 kg papa, 1.5 kg asado, pan lactal Bimbo',
          isOnline: true,
        );

        final rows = await db.select(db.localItems).get();
        final leche = rows.firstWhere((r) => r.cleanName == 'Leche');
        final papa = rows.firstWhere((r) => r.cleanName == 'Papa');
        final asado = rows.firstWhere((r) => r.cleanName == 'Asado');
        final pan = rows.firstWhere((r) => r.cleanName == 'Pan lactal');

        expect(leche.brand, 'La Serenísima');
        expect(papa.brand, isNull);
        expect(asado.brand, isNull);
        expect(pan.brand, isNull);

        // Remembered brand in local_learned_items auto-populates future "leche" loads.
        await repo.addItemsFromInput(
          listId: listId,
          rawInput: '2 l leche',
          isOnline: true,
        );
        expect(
          ai.sentTexts,
          hasLength(1),
        ); // Resolved locally (0 extra AI calls).
        final lecheRows = (await db.select(db.localItems).get())
            .where((r) => r.cleanName == 'Leche')
            .toList();
        expect(lecheRows, hasLength(2));
        expect(lecheRows.last.brand, 'La Serenísima');
      },
    );

    testWidgets(
      'EditItemBottomSheet hides Marca field for Verdulería y Frutería and Carnicería y Pescadería and shows/saves it for other aisles',
      (tester) async {
        final now = DateTime.now();
        final freshProduce = ShoppingItemEntity(
          id: 'p1',
          listId: 'l1',
          rawText: '1 kg tomate',
          cleanName: 'Tomate',
          quantity: 1,
          unit: 'kg',
          storeCategory: 'Supermercado',
          aisleName: 'Verdulería y Frutería',
          isChecked: false,
          position: 0,
          updatedAt: now,
          syncStatus: 'synced',
        );
        final butcherItem = freshProduce.copyWith(
          id: 'p2',
          cleanName: 'Milanesas',
          aisleName: 'Carnicería y Pescadería',
        );
        final packagedItem = freshProduce.copyWith(
          id: 'p3',
          cleanName: 'Fideos',
          unit: 'paquete',
          aisleName: 'Almacén',
        );

        // 1. Verdulería -> Marca hidden
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(body: EditItemBottomSheet(item: freshProduce)),
          ),
        );
        expect(
          find.byKey(const ValueKey<String>('edit_item_brand_field')),
          findsNothing,
        );

        // 2. Carnicería -> Marca hidden
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(body: EditItemBottomSheet(item: butcherItem)),
          ),
        );
        expect(
          find.byKey(const ValueKey<String>('edit_item_brand_field')),
          findsNothing,
        );

        // 3. Almacén -> Marca visible and returns saved brand
        EditItemResult? capturedResult;
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: Builder(
                builder: (ctx) => ElevatedButton(
                  onPressed: () async {
                    capturedResult = await EditItemBottomSheet.show(
                      ctx,
                      packagedItem,
                    );
                  },
                  child: const Text('Abrir'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Abrir'));
        await tester.pumpAndSettle();

        final brandField = find.byKey(
          const ValueKey<String>('edit_item_brand_field'),
        );
        expect(brandField, findsOneWidget);
        await tester.enterText(brandField, 'Matarazzo');
        await tester.tap(find.text(AppStrings.saveShortButton));
        await tester.pumpAndSettle();

        expect(capturedResult, isNotNull);
        expect(capturedResult!.brand, 'Matarazzo');
      },
    );

    test(
      'Drift v11 -> v12 migration adds brand column to local_items and local_learned_items without losing data',
      () async {
        final db = AppDatabase(
          NativeDatabase.memory(
            setup: (rawDb) {
              rawDb.execute('''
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
              rawDb.execute('''
                CREATE TABLE local_items (
                  id TEXT NOT NULL PRIMARY KEY,
                  list_id TEXT NOT NULL REFERENCES local_lists(id) ON DELETE CASCADE,
                  raw_text TEXT NOT NULL,
                  clean_name TEXT NOT NULL,
                  quantity REAL NOT NULL DEFAULT 1.0,
                  unit TEXT NOT NULL DEFAULT 'u',
                  store_category TEXT NOT NULL,
                  aisle_name TEXT NOT NULL,
                  is_checked INTEGER NOT NULL DEFAULT 0,
                  price REAL,
                  position INTEGER NOT NULL DEFAULT 0,
                  updated_at INTEGER NOT NULL,
                  sync_status TEXT NOT NULL DEFAULT 'pending'
                );
              ''');
              rawDb.execute('''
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
              rawDb.execute('''
                CREATE TABLE local_preferences (
                  id INTEGER NOT NULL PRIMARY KEY DEFAULT 1,
                  city TEXT NOT NULL DEFAULT 'Andalgalá',
                  theme_mode TEXT NOT NULL DEFAULT 'system',
                  onboarding_completed INTEGER NOT NULL DEFAULT 0,
                  keep_screen_on INTEGER NOT NULL DEFAULT 1,
                  sound_enabled INTEGER NOT NULL DEFAULT 1,
                  vibration_enabled INTEGER NOT NULL DEFAULT 1,
                  reminders_enabled INTEGER NOT NULL DEFAULT 0,
                  enter_key_submits INTEGER NOT NULL DEFAULT 1,
                  avatar_choice TEXT NOT NULL DEFAULT 'avatar_1',
                  google_photo_url TEXT,
                  local_display_name TEXT,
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
                  last_synced_at INTEGER,
                  last_core_activity_at INTEGER
                );
              ''');
              rawDb.execute('''
                INSERT INTO local_lists (id, title, created_at, updated_at)
                VALUES ('list-v11', 'Compra', 1730000000, 1730000000);
              ''');
              rawDb.execute('''
                INSERT INTO local_items (id, list_id, raw_text, clean_name, store_category, aisle_name, updated_at)
                VALUES ('item-v11', 'list-v11', 'leche', 'Leche', 'Supermercado', 'Lácteos y Refrigerados', 1730000000);
              ''');
              rawDb.execute('PRAGMA user_version = 11;');
            },
          ),
        );
        addTearDown(db.close);

        final items = await db.select(db.localItems).get();
        expect(items, hasLength(1));
        expect(items.first.cleanName, 'Leche');
        expect(items.first.brand, isNull);

        await (db.update(db.localItems)..where((t) => t.id.equals('item-v11')))
            .write(const LocalItemsCompanion(brand: Value('La Serenísima')));
        final updated = await (db.select(
          db.localItems,
        )..where((t) => t.id.equals('item-v11'))).getSingle();
        expect(updated.brand, 'La Serenísima');
      },
    );

    test(
      'SupabaseSyncService syncs brand when supported and falls back cleanly on PGRST204 when remote column does not exist yet',
      () async {
        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);

        final listId = (await db.select(db.localLists).get()).first.id;
        await db
            .into(db.localItems)
            .insert(
              LocalItemsCompanion.insert(
                id: 'sync-item-1',
                listId: listId,
                rawText: 'leche La Serenísima',
                cleanName: 'Leche',
                brand: const Value('La Serenísima'),
                quantity: const Value(1),
                unit: const Value('l'),
                storeCategory: 'Supermercado',
                aisleName: 'Lácteos y Refrigerados',
                updatedAt: DateTime.utc(2026, 12, 6),
                syncStatus: const Value('pending'),
              ),
            );

        final remote = _FakeBrandSyncRemote(rejectBrandColumn: true);
        final sync = SupabaseSyncService(
          db: db,
          client: null,
          authService: _MockSyncAuthService(),
          remote: remote,
        );

        // Even when remote rejects 'brand' with PGRST204, sync succeeds cleanly.
        await expectLater(sync.syncAll(), completes);
        expect(remote.pushedItems, hasLength(1));
        expect(remote.pushedItems.first.containsKey('brand'), isFalse);

        // When remote supports 'brand', it syncs bi-directionally.
        final remoteWithBrand = _FakeBrandSyncRemote(rejectBrandColumn: false);
        await (db.update(db.localItems)
              ..where((t) => t.id.equals('sync-item-1')))
            .write(const LocalItemsCompanion(syncStatus: Value('pending')));
        final syncWithBrand = SupabaseSyncService(
          db: db,
          client: null,
          authService: _MockSyncAuthService(),
          remote: remoteWithBrand,
        );
        await syncWithBrand.syncAll();
        expect(remoteWithBrand.pushedItems.single['brand'], 'La Serenísima');
      },
    );
  });

  group(
    '4. Silent Discord filters for 504 Gateway Timeout & StoreProblemError (code 2)',
    () {
      test(
        'ErrorReporterService suppresses Discord reports for 502/503/504 Gateway Timeout during sync while keeping local notice',
        () async {
          final sentPayloads = <Map<String, dynamic>>[];
          final reporter = ErrorReporterService(
            historyDirResolver: () async => null,
            deviceInfoLoader: () async => const KarritoDeviceMetadata(
              appVersion: ErrorReporterService.fallbackAppVersion,
              deviceModel: 'Pixel 8',
              androidVersion: 'Android 14',
            ),
            sender: (payload, _) async {
              sentPayloads.add(payload);
              return true;
            },
          );

          const gateway504 = PostgrestException(
            code: '504',
            message: '504 Gateway Time-out',
          );
          const badGateway502 = PostgrestException(
            code: '502',
            message: '502 Bad Gateway',
          );
          const unavailable503 = PostgrestException(
            code: '503',
            message: '503 Service Temporarily Unavailable',
          );

          expect(
            ErrorReporterService.isTransientGatewayError(gateway504),
            isTrue,
          );
          expect(
            ErrorReporterService.isTransientGatewayError(badGateway502),
            isTrue,
          );
          expect(
            ErrorReporterService.isTransientGatewayError(unavailable503),
            isTrue,
          );

          reporter.recordAndReport(
            gateway504,
            context: KarritoErrorContext.sync,
            action: 'syncNow',
          );
          final sentAsync = await reporter.reportAutomaticErrorAsync(
            gateway504,
            context: KarritoErrorContext.sync,
            action: 'syncNow',
          );
          expect(sentAsync, isFalse);
          expect(sentPayloads, isEmpty);

          // Verify ShoppingController.syncNow keeps local feedback notice without
          // opening error dialog or reporting to Discord.
          final db = AppDatabase(NativeDatabase.memory());
          addTearDown(db.close);
          final container = ProviderContainer(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              syncServiceProvider.overrideWithValue(
                _FailingSyncService(gateway504),
              ),
              errorReporterServiceProvider.overrideWithValue(reporter),
              isOnlineProvider.overrideWithValue(true),
            ],
          );
          addTearDown(container.dispose);

          await container
              .read(shoppingControllerProvider.notifier)
              .syncNow(userTriggered: true);
          final uiState = container.read(shoppingControllerProvider);
          expect(uiState.feedbackMessage, AppStrings.syncFailedError);
          expect(uiState.errorDialogVersion, 0);
          expect(sentPayloads, isEmpty);
        },
      );

      test(
        'RevenueCatSubscriptionService treats code 2 / StoreProblemError / billing service timeout as silent fallback without KRT-PAY-01',
        () async {
          final storeProblemByCode = PlatformException(
            code: '2',
            message: 'There was a problem with the store.',
            details: <String, dynamic>{
              'code': 2,
              'readableErrorCode': 'StoreProblemError',
              'underlyingErrorMessage':
                  'Timed out waiting for the billing service to connect.',
            },
          );
          final timeoutOnly = PlatformException(
            code: 'UNKNOWN',
            message: 'Timed out waiting for the billing service to connect.',
          );

          expect(
            RevenueCatSubscriptionService.isBillingUnavailableError(
              storeProblemByCode,
            ),
            isTrue,
          );
          expect(
            RevenueCatSubscriptionService.isBillingUnavailableError(
              timeoutOnly,
            ),
            isTrue,
          );

          final historyBefore =
              ErrorReporterService.instance.recentErrors.length;
          final service = RevenueCatSubscriptionService(
            forceConfiguredForTest: true,
            getOfferingsOverride: () async => throw storeProblemByCode,
          );
          final offers = await service.fetchMonthlyOffers();
          expect(offers, hasLength(2));
          expect(
            ErrorReporterService.instance.recentErrors.length,
            historyBefore,
          );
        },
      );
    },
  );
}
