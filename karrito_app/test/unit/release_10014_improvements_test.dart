import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:karrito_app/core/constants/app_strings.dart';
import 'package:karrito_app/core/errors/error_reporter_service.dart';
import 'package:karrito_app/core/theme/app_theme.dart';
import 'package:karrito_app/data/local/app_database.dart';
import 'package:karrito_app/data/models/procesar_lista_response.dart';
import 'package:karrito_app/data/services/ads_cascade_service.dart';
import 'package:karrito_app/data/services/ai_classifier_service.dart';
import 'package:karrito_app/data/services/push_notification_service.dart';
import 'package:karrito_app/data/services/sound_service.dart';
import 'package:karrito_app/data/services/sync_service.dart';
import 'package:karrito_app/providers/core_providers.dart';
import 'package:karrito_app/providers/shopping_providers.dart';
import 'package:karrito_app/ui/screens/settings_screen.dart';
import 'package:karrito_app/ui/screens/shopping_list_screen.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _StubAiClassifier implements AiClassifierService {
  @override
  Future<ProcesarListaResponse> classifyText(
    String text, {
    bool isRecipe = false,
  }) async => const ProcesarListaResponse(items: <ProcessedAiItem>[]);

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

class _CountingSoundService implements SoundFeedbackService {
  int playCalls = 0;

  @override
  Future<void> playItemCheckedFeedback({
    bool playSound = true,
    bool triggerVibration = true,
  }) async {
    playCalls++;
  }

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
  }) async => permissionGranted;

  @override
  Future<void> cancelPendingItemsReminder() async {
    cancelCalls++;
  }

  @override
  Future<void> dispose() async {}
}

ShoppingItemEntity _makeItem({
  required String id,
  required String listId,
  required String cleanName,
  required String storeCategory,
  required String aisleName,
  bool isChecked = false,
  String syncStatus = 'synced',
}) {
  final now = DateTime.utc(2026, 12, 7, 12, 0);
  return ShoppingItemEntity(
    id: id,
    listId: listId,
    rawText: cleanName,
    cleanName: cleanName,
    quantity: 1,
    unit: 'unidad',
    storeCategory: storeCategory,
    aisleName: aisleName,
    isChecked: isChecked,
    position: 0,
    syncStatus: syncStatus,
    updatedAt: now,
  );
}

void main() {
  group('1. Settings screen removes test reminder card (1.0.0+14)', () {
    testWidgets(
      'SettingsScreen hides Probar recordatorio de compra while keeping automatic reminders switch functional',
      (tester) async {
        final db = AppDatabase(NativeDatabase.memory());
        final push = _RecordingPushService();
        addTearDown(db.close);

        await db.select(db.localLists).get();
        final activeList = (await db.select(db.localLists).get()).first;
        await db
            .into(db.localItems)
            .insert(
              _makeItem(
                id: 'rem-item-1',
                listId: activeList.id,
                cleanName: 'Leche',
                storeCategory: 'Supermercado',
                aisleName: 'Lácteos',
              ),
            );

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
              home: Consumer(
                builder: (context, ref, _) {
                  // Keep active list & items streams alive as ShoppingListScreen does.
                  ref.watch(shoppingListsProvider);
                  ref.watch(activeListItemsProvider);
                  return const SettingsScreen();
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final remindersTitle = find.text(AppStrings.settingsRemindersTitle);
        await tester.scrollUntilVisible(remindersTitle, 250);
        await tester.pumpAndSettle();

        expect(remindersTitle, findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('settings_test_reminder_button')),
          findsNothing,
        );
        expect(find.text(AppStrings.settingsTestReminderTitle), findsNothing);
        expect(find.text(AppStrings.settingsTestReminderButton), findsNothing);

        // Toggling reminders ON schedules the 4-hour reminder automatically.
        final remindersRow = find.ancestor(
          of: remindersTitle,
          matching: find.byType(Row),
        );
        final switchFinder = find.descendant(
          of: remindersRow.first,
          matching: find.byType(Switch),
        );
        expect(switchFinder, findsOneWidget);
        await tester.tap(switchFinder);
        await tester.pumpAndSettle();

        expect(push.scheduledCalls, isNotEmpty);
        expect(push.scheduledCalls.last.delay, const Duration(hours: 4));

        // Toggling reminders OFF cancels pending reminders.
        final cancelsBefore = push.cancelCalls;
        await tester.tap(switchFinder);
        await tester.pumpAndSettle();
        expect(push.cancelCalls, greaterThan(cancelsBefore));

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
    );
  });

  group('2. Mark all pending items in active store + Undo (1.0.0+14)', () {
    test(
      'marks only pending items in selected store, cancels reminder when 0 pending remain overall, and Undo restores only newly checked items',
      () async {
        final db = AppDatabase(NativeDatabase.memory());
        final push = _RecordingPushService();
        final sound = _CountingSoundService();
        addTearDown(db.close);

        await db.select(db.localLists).get();
        final list = (await db.select(db.localLists).get()).first;
        await (db.update(
          db.localPreferences,
        )..where((t) => t.id.equals(1))).write(
          const LocalPreferencesCompanion(
            onboardingCompleted: Value(true),
            remindersEnabled: Value(true),
          ),
        );

        await db.batch((batch) {
          batch.insertAll(db.localItems, [
            _makeItem(
              id: 'sup-p1',
              listId: list.id,
              cleanName: 'Leche',
              storeCategory: 'Supermercado',
              aisleName: 'Lácteos',
              isChecked: false,
            ),
            _makeItem(
              id: 'sup-p2',
              listId: list.id,
              cleanName: 'Tomate',
              storeCategory: 'Supermercado',
              aisleName: 'Verdulería',
              isChecked: false,
              syncStatus: 'pending_ai',
            ),
            _makeItem(
              id: 'sup-already',
              listId: list.id,
              cleanName: 'Sal',
              storeCategory: 'Supermercado',
              aisleName: 'Almacén',
              isChecked: true,
            ),
            _makeItem(
              id: 'limp-p1',
              listId: list.id,
              cleanName: 'Lavandina',
              storeCategory: 'Limpieza',
              aisleName: 'Limpieza',
              isChecked: false,
            ),
          ]);
        });

        final container = ProviderContainer(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            aiClassifierServiceProvider.overrideWithValue(_StubAiClassifier()),
            syncServiceProvider.overrideWithValue(_NoopSyncService()),
            soundFeedbackServiceProvider.overrideWithValue(sound),
            pushNotificationServiceProvider.overrideWithValue(push),
            isOnlineProvider.overrideWithValue(false),
          ],
        );
        addTearDown(container.dispose);

        final listsSub = container.listen(shoppingListsProvider, (_, _) {});
        final itemsSub = container.listen(activeListItemsProvider, (_, _) {});
        final prefsSub = container.listen(preferencesProvider, (_, _) {});
        addTearDown(listsSub.close);
        addTearDown(itemsSub.close);
        addTearDown(prefsSub.close);
        await Future<void>.delayed(const Duration(milliseconds: 60));

        final controller = container.read(shoppingControllerProvider.notifier);
        final markedSupIds = await controller
            .markAllPendingInStoreForActiveList('Supermercado');

        expect(markedSupIds.toSet(), {'sup-p1', 'sup-p2'});
        expect(sound.playCalls, 1);

        final itemsAfterSup = await (db.select(
          db.localItems,
        )..where((t) => t.listId.equals(list.id))).get();
        final byIdAfterSup = {for (final i in itemsAfterSup) i.id: i};
        expect(byIdAfterSup['sup-p1']!.isChecked, isTrue);
        expect(byIdAfterSup['sup-p2']!.isChecked, isTrue);
        expect(byIdAfterSup['sup-p2']!.syncStatus, 'pending_ai');
        expect(byIdAfterSup['sup-already']!.isChecked, isTrue);
        expect(byIdAfterSup['limp-p1']!.isChecked, isFalse);

        // Reminder is rescheduled for the 1 remaining item in Limpieza (not cancelled yet).
        expect(push.scheduledCalls, isNotEmpty);
        expect(push.scheduledCalls.last.pendingCount, 1);

        // Now mark all pending in Limpieza -> 0 pending left in entire list -> cancels reminder.
        final cancelsBeforeLimpieza = push.cancelCalls;
        final markedLimpIds = await controller
            .markAllPendingInStoreForActiveList('Limpieza');
        expect(markedLimpIds, ['limp-p1']);
        expect(push.cancelCalls, greaterThan(cancelsBeforeLimpieza));

        // Undo Supermercado batch -> restores sup-p1 and sup-p2 only; sup-already stays checked.
        await controller.undoMarkItemsChecked(markedSupIds);
        final itemsAfterUndo = await (db.select(
          db.localItems,
        )..where((t) => t.listId.equals(list.id))).get();
        final byIdAfterUndo = {for (final i in itemsAfterUndo) i.id: i};
        expect(byIdAfterUndo['sup-p1']!.isChecked, isFalse);
        expect(byIdAfterUndo['sup-p2']!.isChecked, isFalse);
        expect(byIdAfterUndo['sup-already']!.isChecked, isTrue);
        expect(byIdAfterUndo['limp-p1']!.isChecked, isTrue);
      },
    );

    testWidgets(
      'ShoppingListScreen shows Marcar todo, marks store, offers floating Deshacer SnackBar, and stays overflow-free at 360dp 1.3x scale',
      (tester) async {
        tester.view.physicalSize = const Size(360, 680);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final db = AppDatabase(NativeDatabase.memory());
        final push = _RecordingPushService();
        addTearDown(db.close);

        await db.select(db.localLists).get();
        final list = (await db.select(db.localLists).get()).first;
        await (db.update(
          db.localPreferences,
        )..where((t) => t.id.equals(1))).write(
          const LocalPreferencesCompanion(onboardingCompleted: Value(true)),
        );

        await db.batch((batch) {
          batch.insertAll(db.localItems, [
            _makeItem(
              id: 'w-sup-1',
              listId: list.id,
              cleanName: 'Arroz',
              storeCategory: 'Supermercado',
              aisleName: 'Almacén',
            ),
            _makeItem(
              id: 'w-sup-2',
              listId: list.id,
              cleanName: 'Queso',
              storeCategory: 'Supermercado',
              aisleName: 'Lácteos',
            ),
            _makeItem(
              id: 'w-limp-1',
              listId: list.id,
              cleanName: 'Detergente',
              storeCategory: 'Limpieza',
              aisleName: 'Limpieza',
            ),
          ]);
        });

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
                _CountingSoundService(),
              ),
              pushNotificationServiceProvider.overrideWithValue(push),
              isOnlineProvider.overrideWithValue(false),
            ],
            child: MaterialApp(
              theme: AppTheme.light(),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: const TextScaler.linear(1.3)),
                child: child!,
              ),
              home: const ShoppingListScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final overflowErr = tester.takeException();
        expect(overflowErr, isNull, reason: overflowErr?.toString());

        final markAllButton = find.byKey(
          const ValueKey<String>('store_selection_toggle_button'),
        );
        await tester.ensureVisible(markAllButton);
        await tester.pumpAndSettle();
        expect(markAllButton, findsOneWidget);
        expect(find.text(AppStrings.markAllStoreButton), findsOneWidget);
        expect(find.text(AppStrings.reorderAislesButton), findsOneWidget);

        await tester.tap(markAllButton);
        await tester.pumpAndSettle();

        // Control stays visible and transitions to «Desmarcar todo» when all items are checked.
        expect(markAllButton, findsOneWidget);
        expect(find.text(AppStrings.unmarkAllStoreButton), findsOneWidget);

        // Floating SnackBar with Deshacer appears.
        expect(
          find.byKey(const ValueKey<String>('mark_all_store_snackbar')),
          findsOneWidget,
        );
        expect(
          find.text(AppStrings.markAllStoreSuccessNotice(2, 'Supermercado')),
          findsOneWidget,
        );
        final undoFinder = find.text(AppStrings.undoButton);
        expect(undoFinder, findsOneWidget);

        // Tap Deshacer -> items in Supermercado become pending again and label returns to Marcar todo.
        await tester.tap(undoFinder);
        await tester.pumpAndSettle();

        expect(markAllButton, findsOneWidget);
        expect(find.text(AppStrings.markAllStoreButton), findsOneWidget);
        final supItems =
            await (db.select(db.localItems)..where(
                  (t) =>
                      t.listId.equals(list.id) &
                      t.storeCategory.equals('Supermercado'),
                ))
                .get();
        expect(supItems.every((i) => !i.isChecked), isTrue);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
    );
  });

  group(
    '3. Limpiar tachados clears checked items across entire active list (1.0.0+14)',
    () {
      testWidgets(
        'deletes checked items across Supermercado, Limpieza, and Panadería with tombstones while keeping pending items intact',
        (tester) async {
          final db = AppDatabase(NativeDatabase.memory());
          addTearDown(db.close);

          await db.select(db.localLists).get();
          final list = (await db.select(db.localLists).get()).first;
          await (db.update(
            db.localPreferences,
          )..where((t) => t.id.equals(1))).write(
            const LocalPreferencesCompanion(onboardingCompleted: Value(true)),
          );

          await db.batch((batch) {
            batch.insertAll(db.localItems, [
              _makeItem(
                id: 'chk-sup',
                listId: list.id,
                cleanName: 'Fideos',
                storeCategory: 'Supermercado',
                aisleName: 'Almacén',
                isChecked: true,
              ),
              _makeItem(
                id: 'pend-sup',
                listId: list.id,
                cleanName: 'Yerba',
                storeCategory: 'Supermercado',
                aisleName: 'Almacén',
                isChecked: false,
              ),
              _makeItem(
                id: 'chk-limp',
                listId: list.id,
                cleanName: 'Jabón',
                storeCategory: 'Limpieza',
                aisleName: 'Limpieza',
                isChecked: true,
              ),
              _makeItem(
                id: 'pend-limp',
                listId: list.id,
                cleanName: 'Esponja',
                storeCategory: 'Limpieza',
                aisleName: 'Limpieza',
                isChecked: false,
              ),
              _makeItem(
                id: 'chk-pan',
                listId: list.id,
                cleanName: 'Medialunas',
                storeCategory: 'Panadería',
                aisleName: 'Panadería',
                isChecked: true,
              ),
            ]);
          });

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
                  _CountingSoundService(),
                ),
                pushNotificationServiceProvider.overrideWithValue(
                  _RecordingPushService(),
                ),
                isOnlineProvider.overrideWithValue(false),
              ],
              child: MaterialApp(
                theme: AppTheme.light(),
                home: const ShoppingListScreen(),
              ),
            ),
          );
          await tester.pumpAndSettle();

          // Viewing Supermercado (only 1 checked item), button must show total checked across ALL rubros (3).
          final clearBtn = find.byKey(
            const ValueKey<String>('clear_checked_all_button'),
          );
          expect(clearBtn, findsOneWidget);
          expect(find.text(AppStrings.clearCheckedButton(3)), findsOneWidget);

          await tester.tap(clearBtn);
          await tester.pumpAndSettle();

          expect(
            find.text(AppStrings.clearCheckedConfirmBody(3)),
            findsOneWidget,
          );
          await tester.tap(find.text(AppStrings.clearCheckedConfirmButton));
          await tester.pumpAndSettle();

          final remaining = await (db.select(
            db.localItems,
          )..where((t) => t.listId.equals(list.id))).get();
          expect(remaining.map((i) => i.id).toSet(), {'pend-sup', 'pend-limp'});

          final tombstones = await db.select(db.localPendingDeletions).get();
          expect(tombstones.map((t) => t.entityKey).toSet(), {
            'chk-sup',
            'chk-limp',
            'chk-pan',
          });

          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpAndSettle();
        },
      );
    },
  );

  group(
    '4. Android native widgets RemoteViews safety & release config (1.0.0+14)',
    () {
      test(
        'all Android widget XML layouts use only @RemoteView-compatible tags and no foreground attrs',
        () {
          final layoutPaths = <String>[
            'android/app/src/main/res/layout/widget_active_list.xml',
            'android/app/src/main/res/layout/widget_active_list_preview.xml',
            'android/app/src/main/res/layout/widget_active_list_item.xml',
            'android/app/src/main/res/layout/widget_quick_add.xml',
          ];
          for (final path in layoutPaths) {
            final file = File(path);
            expect(file.existsSync(), isTrue, reason: 'Missing $path');
            final content = file.readAsStringSync();
            expect(
              RegExp(r'<View\b').hasMatch(content),
              isFalse,
              reason: '$path must not use non-@RemoteView <View>',
            );
            expect(
              RegExp(r'<ImageButton\b').hasMatch(content),
              isFalse,
              reason: '$path should use <ImageView> instead of <ImageButton>',
            );
            expect(
              content.contains('android:foreground'),
              isFalse,
              reason: '$path must not use android:foreground',
            );
          }
        },
      );

      test(
        'widget provider XML metadata declares previewLayout and keep/proguard preserve all widget assets and classes',
        () {
          final listInfo = File(
            'android/app/src/main/res/xml/karrito_list_widget_info.xml',
          ).readAsStringSync();
          final quickInfo = File(
            'android/app/src/main/res/xml/karrito_quick_add_widget_info.xml',
          ).readAsStringSync();
          expect(
            listInfo,
            contains(
              'android:previewLayout="@layout/widget_active_list_preview"',
            ),
          );
          expect(
            quickInfo,
            contains('android:previewLayout="@layout/widget_quick_add"'),
          );

          final keepXml = File(
            'android/app/src/main/res/raw/keep.xml',
          ).readAsStringSync();
          for (final token in <String>[
            '@layout/widget_*',
            '@drawable/widget_*',
            '@drawable/ic_widget_*',
            '@xml/karrito_*_widget_info',
            '@color/widget_*',
            '@string/widget_*',
          ]) {
            expect(keepXml, contains(token));
          }

          final proguard = File(
            'android/app/proguard-rules.pro',
          ).readAsStringSync();
          for (final className in <String>[
            'com.karrito.karrito_app.KarritoListWidgetProvider',
            'com.karrito.karrito_app.KarritoListWidgetService',
            'com.karrito.karrito_app.KarritoListRemoteViewsFactory',
            'com.karrito.karrito_app.KarritoQuickAddWidgetProvider',
            'com.karrito.karrito_app.KarritoWidgetStore',
            'com.karrito.karrito_app.WidgetItemData',
            'com.karrito.karrito_app.WidgetSnapshotData',
          ]) {
            expect(proguard, contains(className));
          }

          expect(ErrorReporterService.fallbackAppVersion, '1.0.0+15');
          expect(
            File('pubspec.yaml').readAsStringSync(),
            contains('version: 1.0.0+15'),
          );
        },
      );
    },
  );
}
