import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:in_app_update/in_app_update.dart';
import 'package:karrito_app/core/constants/app_strings.dart';
import 'package:karrito_app/core/theme/app_theme.dart';
import 'package:karrito_app/data/local/app_database.dart';
import 'package:karrito_app/data/models/procesar_lista_response.dart';
import 'package:karrito_app/data/repositories/shopping_repository.dart';
import 'package:karrito_app/data/services/ai_classifier_service.dart';
import 'package:karrito_app/data/services/app_update_service.dart';
import 'package:karrito_app/data/services/home_widget_service.dart';
import 'package:karrito_app/data/services/push_notification_service.dart';
import 'package:karrito_app/data/services/share_service.dart';
import 'package:karrito_app/data/services/sound_service.dart';
import 'package:karrito_app/data/services/sync_service.dart';
import 'package:karrito_app/domain/services/item_text_parser.dart';
import 'package:karrito_app/domain/services/quantity_fraction_helper.dart';
import 'package:karrito_app/providers/core_providers.dart';
import 'package:karrito_app/providers/shopping_providers.dart';
import 'package:karrito_app/ui/screens/settings_screen.dart';
import 'package:karrito_app/ui/widgets/aisle_section_card.dart';
import 'package:karrito_app/ui/widgets/edit_item_sheet.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _StubAiClassifier implements AiClassifierService {
  _StubAiClassifier([this.response]);

  final ProcesarListaResponse? response;

  @override
  Future<ProcesarListaResponse> classifyText(
    String text, {
    bool isRecipe = false,
  }) async {
    return response ?? const ProcesarListaResponse(items: <ProcessedAiItem>[]);
  }

  @override
  Future<ProcesarListaResponse> classifyAudio({
    required String audioBase64,
    String mimeType = 'audio/m4a',
  }) async {
    return const ProcesarListaResponse(items: <ProcessedAiItem>[]);
  }

  @override
  Future<ProcesarListaResponse> classifyImage({
    required String imageBase64,
    String mimeType = 'image/jpeg',
    bool isRecipe = false,
    String? textHint,
  }) async {
    return const ProcesarListaResponse(items: <ProcessedAiItem>[]);
  }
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

class _NoopSoundService implements SoundFeedbackService {
  @override
  Future<void> playItemCheckedFeedback({
    bool playSound = true,
    bool triggerVibration = true,
  }) async {}

  @override
  Future<void> dispose() async {}
}

class _RecordingPushService implements PushNotificationService {
  bool permissionGranted = true;
  int cancelCalls = 0;
  final List<
    ({
      int pendingCount,
      String listTitle,
      List<String> sampleItemNames,
      Duration delay,
    })
  >
  scheduledCalls =
      <
        ({
          int pendingCount,
          String listTitle,
          List<String> sampleItemNames,
          Duration delay,
        })
      >[];
  final List<
    ({int pendingCount, String? listTitle, List<String> sampleItemNames})
  >
  testReminderCalls =
      <({int pendingCount, String? listTitle, List<String> sampleItemNames})>[];

  @override
  Future<void> initializeSafely() async {}

  @override
  Future<String?> syncDeviceTokenForActiveSession(String? userId) async => null;

  @override
  Future<String?> requestPermissionAndRegisterToken(String? userId) async =>
      null;

  @override
  Future<void> unregisterCurrentDeviceToken(String? userId) async {}

  @override
  Future<bool> requestLocalNotificationPermission() async => permissionGranted;

  @override
  Future<void> schedulePendingItemsReminder({
    required int pendingCount,
    required String listTitle,
    List<String> sampleItemNames = const <String>[],
    Duration delay =
        FirebasePushNotificationService.defaultPendingReminderDelay,
  }) async {
    scheduledCalls.add((
      pendingCount: pendingCount,
      listTitle: listTitle,
      sampleItemNames: sampleItemNames,
      delay: delay,
    ));
  }

  @override
  Future<bool> sendTestPendingReminder({
    required int pendingCount,
    required String? listTitle,
    List<String> sampleItemNames = const <String>[],
  }) async {
    testReminderCalls.add((
      pendingCount: pendingCount,
      listTitle: listTitle,
      sampleItemNames: sampleItemNames,
    ));
    return permissionGranted;
  }

  @override
  Future<void> cancelPendingItemsReminder() async {
    cancelCalls++;
  }

  @override
  Future<void> dispose() async {}
}

void main() {
  group('1. Fraction parsing, preservation, and Drift v12 -> v13 migration', () {
    test(
      'ItemTextParser detects simple and mixed fractions across units and products',
      () {
        final result = ItemTextParser.parseInput(
          '1/2 kg de tomate\n'
          '1/4 kg queso cremoso\n'
          '3/4 kg de asado\n'
          '1/3 l de aceite\n'
          '2/3 paquete de polenta\n'
          '1 1/2 l de gaseosa Coca-Cola\n'
          '1 1/4 kg de milanesas\n'
          '1 3/4 botella de jugo\n'
          '2 1/2 u de zapallo\n'
          'leche 1/2 l\n'
          'agua mineral 2 1/2 l',
        );

        expect(result.candidates, hasLength(11));

        expect(result.candidates[0].cleanName, 'Tomate');
        expect(result.candidates[0].quantity, closeTo(0.5, 1e-6));
        expect(result.candidates[0].quantityDisplay, '1/2');
        expect(result.candidates[0].unit, 'kg');

        expect(result.candidates[1].cleanName, 'Queso cremoso');
        expect(result.candidates[1].quantity, closeTo(0.25, 1e-6));
        expect(result.candidates[1].quantityDisplay, '1/4');
        expect(result.candidates[1].unit, 'kg');

        expect(result.candidates[2].cleanName, 'Asado');
        expect(result.candidates[2].quantity, closeTo(0.75, 1e-6));
        expect(result.candidates[2].quantityDisplay, '3/4');
        expect(result.candidates[2].unit, 'kg');

        expect(result.candidates[3].cleanName, 'Aceite');
        expect(result.candidates[3].quantity, closeTo(1 / 3, 1e-4));
        expect(result.candidates[3].quantityDisplay, '1/3');
        expect(result.candidates[3].unit, 'l');

        expect(result.candidates[4].cleanName, 'Polenta');
        expect(result.candidates[4].quantity, closeTo(2 / 3, 1e-4));
        expect(result.candidates[4].quantityDisplay, '2/3');
        expect(result.candidates[4].unit, 'paquete');

        expect(result.candidates[5].cleanName, 'Gaseosa');
        expect(result.candidates[5].brand, 'Coca-Cola');
        expect(result.candidates[5].quantity, closeTo(1.5, 1e-6));
        expect(result.candidates[5].quantityDisplay, '1 1/2');
        expect(result.candidates[5].unit, 'l');

        expect(result.candidates[6].cleanName, 'Milanesas');
        expect(result.candidates[6].quantity, closeTo(1.25, 1e-6));
        expect(result.candidates[6].quantityDisplay, '1 1/4');
        expect(result.candidates[6].unit, 'kg');

        expect(result.candidates[7].cleanName, 'Jugo');
        expect(result.candidates[7].quantity, closeTo(1.75, 1e-6));
        expect(result.candidates[7].quantityDisplay, '1 3/4');
        expect(result.candidates[7].unit, 'botella');

        expect(result.candidates[8].cleanName, 'Zapallo');
        expect(result.candidates[8].quantity, closeTo(2.5, 1e-6));
        expect(result.candidates[8].quantityDisplay, '2 1/2');
        expect(result.candidates[8].unit, 'u');

        expect(result.candidates[9].cleanName, 'Leche');
        expect(result.candidates[9].quantity, closeTo(0.5, 1e-6));
        expect(result.candidates[9].quantityDisplay, '1/2');
        expect(result.candidates[9].unit, 'l');

        expect(result.candidates[10].cleanName, 'Agua mineral');
        expect(result.candidates[10].quantity, closeTo(2.5, 1e-6));
        expect(result.candidates[10].quantityDisplay, '2 1/2');
        expect(result.candidates[10].unit, 'l');
      },
    );

    test(
      'ShoppingRepository preserves user fractions even when AI only returns decimals',
      () async {
        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);

        final ai = _StubAiClassifier(
          const ProcesarListaResponse(
            items: <ProcessedAiItem>[
              ProcessedAiItem(
                cleanName: 'Tomate',
                quantity: 0.5,
                unit: 'kg',
                storeCategory: 'Supermercado',
                aisleName: 'Verdulería y Frutería',
              ),
              ProcessedAiItem(
                cleanName: 'Gaseosa',
                brand: 'Coca-Cola',
                quantity: 1.5,
                unit: 'l',
                storeCategory: 'Supermercado',
                aisleName: 'Bebidas',
              ),
            ],
          ),
        );
        final repo = ShoppingRepository(db: db, aiClassifier: ai);
        final lists = await db.select(db.localLists).get();

        await repo.addItemsFromInput(
          listId: lists.first.id,
          rawInput: '1/2 kg de tomate, 1 1/2 l de gaseosa Coca-Cola',
          isOnline: true,
        );

        final saved = await db.select(db.localItems).get();
        expect(saved, hasLength(2));

        final tomate = saved.firstWhere((i) => i.cleanName == 'Tomate');
        expect(tomate.quantity, closeTo(0.5, 1e-6));
        expect(tomate.quantityDisplay, '1/2');
        expect(tomate.unit, 'kg');

        final gaseosa = saved.firstWhere((i) => i.cleanName == 'Gaseosa');
        expect(gaseosa.quantity, closeTo(1.5, 1e-6));
        expect(gaseosa.quantityDisplay, '1 1/2');
        expect(gaseosa.unit, 'l');
        expect(gaseosa.brand, 'Coca-Cola');

        final sharedText = ShareService.buildFormattedList(
          listTitle: 'Compra semanal',
          items: saved,
          aisleOrders: const <(String, String), int>{},
        );
        expect(sharedText, contains('- 1/2 kg Tomate'));
        expect(sharedText, contains('- 1 1/2 l Gaseosa · Coca-Cola'));
      },
    );

    test(
      'Drift migration from schemaVersion 12 to 13 adds quantity_display preserving existing items',
      () async {
        final tempDir = await Directory.systemTemp.createTemp(
          'karrito_v12_mig_',
        );
        final dbFile = File('${tempDir.path}${Platform.pathSeparator}test.db');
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
                  brand TEXT,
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
                  brand TEXT,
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
                CREATE TABLE local_core_banners (
                  placement TEXT NOT NULL PRIMARY KEY,
                  campaign_id TEXT NOT NULL,
                  title TEXT NOT NULL,
                  image_url TEXT,
                  action_type TEXT NOT NULL DEFAULT 'none',
                  action_value TEXT NOT NULL DEFAULT '',
                  is_house_ad INTEGER NOT NULL DEFAULT 0,
                  locality_id TEXT,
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
                "INSERT INTO local_lists (id, title, created_at, updated_at) VALUES ('l1', 'Semanal', 1700000000, 1700000000);",
              );
              raw.execute(
                'INSERT INTO local_items (id, list_id, raw_text, clean_name, brand, quantity, unit, store_category, aisle_name, updated_at) '
                "VALUES ('i1', 'l1', 'leche La Serenísima', 'Leche', 'La Serenísima', 1.0, 'l', 'Supermercado', 'Lácteos y Refrigerados', 1700000000);",
              );
              raw.execute('PRAGMA user_version = 12;');
            },
          ),
        );
        addTearDown(db.close);

        final items = await db.select(db.localItems).get();
        expect(items, hasLength(1));
        expect(items.first.cleanName, 'Leche');
        expect(items.first.brand, 'La Serenísima');
        expect(items.first.quantityDisplay, isNull);
      },
    );

    testWidgets('ShoppingItemTile renders fraction quantityDisplay cleanly', (
      tester,
    ) async {
      final item = ShoppingItemEntity(
        id: 'tile-1',
        listId: 'l1',
        rawText: '1/2 kg de tomate',
        cleanName: 'Tomate',
        quantity: 0.5,
        quantityDisplay: '1/2',
        unit: 'kg',
        storeCategory: 'Supermercado',
        aisleName: 'Verdulería y Frutería',
        isChecked: false,
        position: 0,
        updatedAt: DateTime(2026, 12, 7),
        syncStatus: 'pending',
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: ShoppingItemTile(item: item, onTap: () {}, onEdit: () {}),
          ),
        ),
      );

      expect(find.text('Tomate'), findsOneWidget);
      expect(find.text('1/2 kg'), findsOneWidget);
    });
  });

  group(
    '2. EditItemBottomSheet fraction/decimal toggle and metric unit conversion',
    () {
      testWidgets(
        'toggles between fraction and decimal (1/2 kg <-> 0.5 kg) and clears fraction on kg -> g',
        (tester) async {
          EditItemResult? savedResult;
          final item = ShoppingItemEntity(
            id: 'edit-frac-1',
            listId: 'l1',
            rawText: '1/2 kg de tomate',
            cleanName: 'Tomate',
            quantity: 0.5,
            quantityDisplay: '1/2',
            unit: 'kg',
            storeCategory: 'Supermercado',
            aisleName: 'Verdulería y Frutería',
            isChecked: false,
            position: 0,
            updatedAt: DateTime(2026, 12, 7),
            syncStatus: 'pending',
          );

          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.light(),
              home: Builder(
                builder: (context) => Scaffold(
                  body: ElevatedButton(
                    onPressed: () async {
                      savedResult = await EditItemBottomSheet.show(
                        context,
                        item,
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

          TextField qtyField() =>
              tester.widgetList<TextField>(find.byType(TextField)).elementAt(1);

          expect(qtyField().controller?.text, '1/2');
          expect(
            find.byKey(
              const ValueKey<String>('edit_item_fraction_toggle_chip'),
            ),
            findsOneWidget,
          );
          expect(find.text('Pasar a 0.5 kg'), findsOneWidget);

          // Toggle 1/2 kg -> 0.5 kg
          await tester.tap(
            find.byKey(
              const ValueKey<String>('edit_item_fraction_toggle_chip'),
            ),
          );
          await tester.pumpAndSettle();
          expect(qtyField().controller?.text, '0.5');
          expect(find.text('Pasar a 1/2 kg'), findsOneWidget);

          // Toggle back 0.5 kg -> 1/2 kg
          await tester.tap(
            find.byKey(
              const ValueKey<String>('edit_item_fraction_toggle_chip'),
            ),
          );
          await tester.pumpAndSettle();
          expect(qtyField().controller?.text, '1/2');

          // Step +1 -> 1 1/2
          await tester.tap(find.byTooltip('Sumar cantidad'));
          await tester.pumpAndSettle();
          expect(qtyField().controller?.text, '1 1/2');
          expect(find.text('Pasar a 1.5 kg'), findsOneWidget);

          // Step -1 -> 1/2
          await tester.tap(find.byTooltip('Restar cantidad'));
          await tester.pumpAndSettle();
          expect(qtyField().controller?.text, '1/2');

          // Convert kg -> g clears quantityDisplay and shows 500
          await tester.tap(
            find.byKey(const ValueKey<String>('quick_unit_chip::g')),
          );
          await tester.pumpAndSettle();
          expect(qtyField().controller?.text, '500');
          expect(
            find.byKey(
              const ValueKey<String>('edit_item_fraction_toggle_chip'),
            ),
            findsNothing,
          );

          await tester.tap(find.text(AppStrings.saveShortButton));
          await tester.pumpAndSettle();

          expect(savedResult, isNotNull);
          expect(savedResult!.quantity, closeTo(500.0, 1e-6));
          expect(savedResult!.quantityDisplay, isNull);
          expect(savedResult!.unit, 'g');
        },
      );

      testWidgets('converts 1 1/2 l to 1500 ml and toggles 1 1/2 l <-> 1.5 l', (
        tester,
      ) async {
        final item = ShoppingItemEntity(
          id: 'edit-frac-2',
          listId: 'l1',
          rawText: '1 1/2 l de gaseosa',
          cleanName: 'Gaseosa',
          quantity: 1.5,
          quantityDisplay: '1 1/2',
          unit: 'l',
          storeCategory: 'Supermercado',
          aisleName: 'Bebidas',
          isChecked: false,
          position: 0,
          updatedAt: DateTime(2026, 12, 7),
          syncStatus: 'pending',
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(body: EditItemBottomSheet(item: item)),
          ),
        );
        await tester.pumpAndSettle();

        TextField qtyField() =>
            tester.widgetList<TextField>(find.byType(TextField)).elementAt(1);
        expect(qtyField().controller?.text, '1 1/2');
        expect(find.text('Pasar a 1.5 l'), findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey<String>('quick_unit_chip::ml')),
        );
        await tester.pumpAndSettle();
        expect(qtyField().controller?.text, '1500');
      });
    },
  );

  group('3. PlayStoreAppUpdateService silent error handling and fallback', () {
    test(
      'returns none silently when InAppUpdate.checkForUpdate throws (offline/no GMS)',
      () async {
        final service = PlayStoreAppUpdateService(
          isAndroidOverride: true,
          checkOverride: () async => throw Exception('PLAY_STORE_UNAVAILABLE'),
        );
        final result = await service.checkForUpdateSafely();
        expect(result.updateAvailable, isFalse);
      },
    );

    test(
      'detects available update and falls back to Play Store URL when in-app update throws',
      () async {
        Uri? openedUri;
        final service = PlayStoreAppUpdateService(
          isAndroidOverride: true,
          checkOverride: () async => AppUpdateInfo(
            updateAvailability: UpdateAvailability.updateAvailable,
            immediateUpdateAllowed: true,
            immediateAllowedPreconditions: const <int>[],
            flexibleUpdateAllowed: true,
            flexibleAllowedPreconditions: const <int>[],
            availableVersionCode: 14,
            installStatus: InstallStatus.unknown,
            packageName: 'com.karrito.app',
            clientVersionStalenessDays: null,
            updatePriority: 0,
          ),
          performImmediateOverride: () async =>
              throw Exception('Install failed'),
          openStoreUrlOverride: (uri) async {
            openedUri = uri;
            return true;
          },
        );

        final info = await service.checkForUpdateSafely();
        expect(info.updateAvailable, isTrue);
        expect(info.immediateAllowed, isTrue);
        expect(info.availableVersionCode, 14);

        final started = await service.startUpdateOrOpenStore(
          immediateAllowed: info.immediateAllowed,
          flexibleAllowed: info.flexibleAllowed,
        );
        expect(started, isTrue);
        expect(
          openedUri?.toString(),
          'https://play.google.com/store/apps/details?id=com.karrito.app',
        );
      },
    );
  });

  group(
    '4. Pending reminders scheduling, auto-cancellation, and Settings test button',
    () {
      test(
        'schedules 4h reminder with pending items and cancels when all checked or purchase closed',
        () async {
          final db = AppDatabase(NativeDatabase.memory());
          final push = _RecordingPushService();
          final container = ProviderContainer(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              aiClassifierServiceProvider.overrideWithValue(
                _StubAiClassifier(),
              ),
              syncServiceProvider.overrideWithValue(_NoopSyncService()),
              soundFeedbackServiceProvider.overrideWithValue(
                _NoopSoundService(),
              ),
              pushNotificationServiceProvider.overrideWithValue(push),
              isOnlineProvider.overrideWithValue(false),
            ],
          );
          addTearDown(() async {
            container.dispose();
            await db.close();
          });

          final prefsSub = container.listen(preferencesProvider, (_, _) {});
          final listsSub = container.listen(shoppingListsProvider, (_, _) {});
          final itemsSub = container.listen(activeListItemsProvider, (_, _) {});
          addTearDown(prefsSub.close);
          addTearDown(listsSub.close);
          addTearDown(itemsSub.close);

          await container.read(preferencesProvider.future);
          final lists = await container.read(shoppingListsProvider.future);
          final listId = lists.first.id;
          final now = DateTime.now();

          final item = ShoppingItemEntity(
            id: 'rem-1',
            listId: listId,
            rawText: '1/2 kg de tomate',
            cleanName: 'Tomate',
            quantity: 0.5,
            quantityDisplay: '1/2',
            unit: 'kg',
            storeCategory: 'Supermercado',
            aisleName: 'Verdulería y Frutería',
            isChecked: false,
            price: 1500,
            position: 0,
            updatedAt: now,
            syncStatus: 'pending',
          );
          await db.into(db.localItems).insert(item);
          await Future<void>.delayed(const Duration(milliseconds: 30));

          final controller = container.read(
            shoppingControllerProvider.notifier,
          );

          // Enable reminders -> schedules immediately for pending item with 4h delay
          final enabled = await controller.setRemindersEnabled(true);
          expect(enabled, isTrue);
          expect(push.scheduledCalls, hasLength(1));
          expect(push.scheduledCalls.last.pendingCount, 1);
          expect(push.scheduledCalls.last.delay, const Duration(hours: 4));
          expect(
            push.scheduledCalls.last.sampleItemNames.first,
            '1/2 kg Tomate',
          );

          // Closing the purchase cancels pending reminder
          final prevCancels = push.cancelCalls;
          final saved = await controller.saveShoppingExpensesForActiveList();
          expect(saved, isTrue);
          expect(push.cancelCalls, greaterThan(prevCancels));

          // Checking the last item and syncing cancels reminder automatically
          await controller.toggleItemChecked(item);
          await Future<void>.delayed(const Duration(milliseconds: 30));
          final cancelsBeforeSync = push.cancelCalls;
          await controller.syncPendingItemsReminder();
          expect(push.cancelCalls, greaterThan(cancelsBeforeSync));
        },
      );

      testWidgets(
        'SettingsScreen shows Probar recordatorio de compra and sends test reminder',
        (tester) async {
          final db = AppDatabase(NativeDatabase.memory());
          final push = _RecordingPushService();
          addTearDown(db.close);

          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                appDatabaseProvider.overrideWithValue(db),
                aiClassifierServiceProvider.overrideWithValue(
                  _StubAiClassifier(),
                ),
                syncServiceProvider.overrideWithValue(_NoopSyncService()),
                pushNotificationServiceProvider.overrideWithValue(push),
                isOnlineProvider.overrideWithValue(false),
              ],
              child: MaterialApp(
                theme: AppTheme.light(),
                home: const SettingsScreen(),
              ),
            ),
          );
          await tester.pumpAndSettle();

          final testBtn = find.byKey(
            const ValueKey<String>('settings_test_reminder_button'),
          );
          await tester.scrollUntilVisible(testBtn, 300);
          await tester.pumpAndSettle();

          expect(
            find.text(AppStrings.settingsTestReminderTitle),
            findsOneWidget,
          );
          expect(testBtn, findsOneWidget);

          await tester.tap(testBtn);
          await tester.pumpAndSettle();

          expect(push.testReminderCalls, hasLength(1));
          expect(push.testReminderCalls.last.pendingCount, 0);

          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpAndSettle();
        },
      );
    },
  );

  group('5. Android Home Screen widgets JSON snapshot and deep link parsing', () {
    test(
      'KarritoWidgetSnapshot serializes unchecked items with fractions and brands in store order',
      () {
        final now = DateTime.utc(2026, 12, 7, 3, 30);
        final list = ShoppingListEntity(
          id: 'list-abc',
          title: 'Compra semanal',
          isShared: false,
          isJoinedRemote: false,
          createdAt: now,
          updatedAt: now,
          syncStatus: 'synced',
        );
        final items = <ShoppingItemEntity>[
          ShoppingItemEntity(
            id: 'i-checked',
            listId: 'list-abc',
            rawText: 'Pan',
            cleanName: 'Pan',
            quantity: 1,
            unit: 'kg',
            storeCategory: 'Panadería',
            aisleName: 'Panificados',
            isChecked: true,
            position: 0,
            updatedAt: now,
            syncStatus: 'synced',
          ),
          ShoppingItemEntity(
            id: 'i-brand',
            listId: 'list-abc',
            rawText: 'leche La Serenísima',
            cleanName: 'Leche',
            brand: 'La Serenísima',
            quantity: 1,
            unit: 'l',
            storeCategory: 'Supermercado',
            aisleName: 'Lácteos y Refrigerados',
            isChecked: false,
            position: 2,
            updatedAt: now,
            syncStatus: 'synced',
          ),
          ShoppingItemEntity(
            id: 'i-frac',
            listId: 'list-abc',
            rawText: '1/2 kg de tomate',
            cleanName: 'Tomate',
            quantity: 0.5,
            quantityDisplay: '1/2',
            unit: 'kg',
            storeCategory: 'Supermercado',
            aisleName: 'Verdulería y Frutería',
            isChecked: false,
            position: 1,
            updatedAt: now,
            syncStatus: 'synced',
          ),
        ];

        final snapshot = KarritoWidgetSnapshot.fromListAndItems(
          activeList: list,
          items: items,
          aisleOrderMap: const <(String, String), int>{
            ('Supermercado', 'Verdulería y Frutería'): 10,
            ('Supermercado', 'Lácteos y Refrigerados'): 40,
          },
          now: now,
        );

        final decoded =
            jsonDecode(snapshot.toJsonString()) as Map<String, dynamic>;
        expect(decoded['listId'], 'list-abc');
        expect(decoded['listTitle'], 'Compra semanal');
        expect(decoded['pendingCount'], 2);
        expect(decoded['totalCount'], 3);

        final jsonItems = decoded['items'] as List<dynamic>;
        expect(jsonItems, hasLength(2));

        final first = jsonItems[0] as Map<String, dynamic>;
        expect(first['name'], 'Tomate');
        expect(first['quantity'], 0.5);
        expect(first['quantityDisplay'], '1/2');
        expect(first['quantityLabel'], '1/2 kg');
        expect(first['subtitle'], '1/2 kg');
        expect(first['aisleName'], 'Verdulería y Frutería');

        final second = jsonItems[1] as Map<String, dynamic>;
        expect(second['name'], 'Leche');
        expect(second['brand'], 'La Serenísima');
        expect(second['subtitle'], '1 l · La Serenísima');
      },
    );

    test('KarritoWidgetLaunchAction parses list and quick-add deep links', () {
      final openList = KarritoWidgetLaunchAction.parseUri(
        'karrito://list?listId=list-99',
      );
      expect(openList?.type, KarritoWidgetActionType.openList);
      expect(openList?.listId, 'list-99');

      final textAction = KarritoWidgetLaunchAction.parseUri(
        'karrito://quick-add?mode=text',
      );
      expect(textAction?.type, KarritoWidgetActionType.quickAddText);

      final voiceAction = KarritoWidgetLaunchAction.parseUri(
        'karrito://quick-add?mode=voice',
      );
      expect(voiceAction?.type, KarritoWidgetActionType.quickAddVoice);

      final cameraAction = KarritoWidgetLaunchAction.parseUri(
        'karrito://quick-add?mode=camera',
      );
      expect(cameraAction?.type, KarritoWidgetActionType.quickAddCamera);

      expect(KarritoWidgetLaunchAction.parseUri('https://example.com'), isNull);
    });

    test('QuantityFractionHelper covers standard fraction edge cases', () {
      expect(QuantityFractionHelper.standardFractionFor(0.25), '1/4');
      expect(QuantityFractionHelper.standardFractionFor(0.5), '1/2');
      expect(QuantityFractionHelper.standardFractionFor(0.75), '3/4');
      expect(QuantityFractionHelper.standardFractionFor(1.25), '1 1/4');
      expect(QuantityFractionHelper.standardFractionFor(1.5), '1 1/2');
      expect(QuantityFractionHelper.standardFractionFor(1.75), '1 3/4');
      expect(QuantityFractionHelper.standardFractionFor(2.25), '2 1/4');
      expect(QuantityFractionHelper.standardFractionFor(2.5), '2 1/2');
      expect(QuantityFractionHelper.standardFractionFor(2.0), isNull);
    });
  });
}
