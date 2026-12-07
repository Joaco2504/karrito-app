import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:karrito_app/core/constants/app_strings.dart';
import 'package:karrito_app/core/errors/error_reporter_service.dart';
import 'package:karrito_app/core/theme/app_theme.dart';
import 'package:karrito_app/data/local/app_database.dart';
import 'package:karrito_app/data/models/procesar_lista_response.dart';
import 'package:karrito_app/data/services/ads_cascade_service.dart';
import 'package:karrito_app/data/services/ai_classifier_service.dart';
import 'package:karrito_app/data/services/app_update_service.dart';
import 'package:karrito_app/data/services/home_widget_service.dart';
import 'package:karrito_app/data/services/push_notification_service.dart';
import 'package:karrito_app/data/services/sound_service.dart';
import 'package:karrito_app/data/services/sync_service.dart';
import 'package:karrito_app/data/services/wakelock_service.dart';
import 'package:karrito_app/main.dart';
import 'package:karrito_app/providers/core_providers.dart';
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
  int syncAllCalls = 0;

  @override
  Future<void> syncAll() async {
    syncAllCalls++;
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
  int cancelCalls = 0;
  final List<({int pendingCount, String listTitle})> scheduledCalls =
      <({int pendingCount, String listTitle})>[];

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
  Future<bool> requestLocalNotificationPermission() async => true;

  @override
  Future<void> schedulePendingItemsReminder({
    required int pendingCount,
    required String listTitle,
    List<String> sampleItemNames = const <String>[],
    Duration delay =
        FirebasePushNotificationService.defaultPendingReminderDelay,
  }) async {
    scheduledCalls.add((pendingCount: pendingCount, listTitle: listTitle));
  }

  @override
  Future<bool> sendTestPendingReminder({
    required int pendingCount,
    required String? listTitle,
    List<String> sampleItemNames = const <String>[],
  }) async => true;

  @override
  Future<void> cancelPendingItemsReminder() async {
    cancelCalls++;
  }

  @override
  Future<void> dispose() async {}
}

class _RecordingHomeWidgetService implements HomeWidgetService {
  final List<KarritoWidgetSnapshot> syncedSnapshots = <KarritoWidgetSnapshot>[];
  final List<bool> syncedForceFlags = <bool>[];
  final List<String> pendingToggles = <String>[];

  @override
  Future<void> syncActiveListSnapshot(
    KarritoWidgetSnapshot snapshot, {
    bool force = false,
  }) async {
    syncedSnapshots.add(snapshot);
    syncedForceFlags.add(force);
  }

  @override
  Future<KarritoWidgetLaunchAction?> consumeInitialDeepLink() async => null;

  @override
  Future<List<String>> consumePendingWidgetToggles() async {
    if (pendingToggles.isEmpty) return const <String>[];
    final drained = List<String>.from(pendingToggles);
    pendingToggles.clear();
    return drained;
  }

  @override
  void setOnDeepLinkListener(
    void Function(KarritoWidgetLaunchAction action)? listener,
  ) {}
}

class _NoopWakelockService implements WakelockService {
  @override
  Future<void> setEnabled(bool enabled) async {}
}

class _NoopAppUpdateService implements AppUpdateService {
  @override
  Future<AppUpdateAvailabilityInfo> checkForUpdateSafely() async =>
      const AppUpdateAvailabilityInfo.none();

  @override
  Future<bool> startUpdateOrOpenStore({
    required bool immediateAllowed,
    required bool flexibleAllowed,
  }) async => false;
}

ShoppingItemEntity _makeItem({
  required String id,
  required String listId,
  required String cleanName,
  required String storeCategory,
  required String aisleName,
  bool isChecked = false,
}) {
  final now = DateTime.utc(2026, 12, 7, 13, 0);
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
    syncStatus: 'synced',
    updatedAt: now,
  );
}

void main() {
  group('1. Tri-state circular store toggle next to Ordenar pasillos (1.0.0+15)', () {
    test(
      'resolveStoreSelectionToggleState maps none, partial, and all checked accurately',
      () {
        expect(
          resolveStoreSelectionToggleState(checkedCount: 0, totalCount: 3),
          StoreSelectionToggleState.noneChecked,
        );
        expect(
          resolveStoreSelectionToggleState(checkedCount: 1, totalCount: 3),
          StoreSelectionToggleState.partiallyChecked,
        );
        expect(
          resolveStoreSelectionToggleState(checkedCount: 3, totalCount: 3),
          StoreSelectionToggleState.allChecked,
        );
      },
    );

    testWidgets(
      'renders all 3 circle states on one horizontal row at 360dp, updates reminders + Android widget, and supports Undo on every tap',
      (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final db = AppDatabase(NativeDatabase.memory());
        final push = _RecordingPushService();
        final widgetSvc = _RecordingHomeWidgetService();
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
              id: 'sup-1',
              listId: list.id,
              cleanName: 'Arroz',
              storeCategory: 'Supermercado',
              aisleName: 'Almacén',
              isChecked: false,
            ),
            _makeItem(
              id: 'sup-2',
              listId: list.id,
              cleanName: 'Leche',
              storeCategory: 'Supermercado',
              aisleName: 'Lácteos',
              isChecked: false,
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
              soundFeedbackServiceProvider.overrideWithValue(sound),
              pushNotificationServiceProvider.overrideWithValue(push),
              homeWidgetServiceProvider.overrideWithValue(widgetSvc),
              isOnlineProvider.overrideWithValue(true),
            ],
            child: MaterialApp(
              theme: AppTheme.light(),
              home: const ShoppingListScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);

        // Single-line layout check at 360dp: left Flexible ellipsis text + toggle left of Ordenar pasillos.
        final summaryTextFinder = find.byKey(
          const ValueKey<String>('store_header_summary_text'),
        );
        final toggleFinder = find.byKey(
          const ValueKey<String>('store_selection_toggle_button'),
        );
        final reorderFinder = find.byKey(
          const ValueKey<String>('reorder_aisles_button'),
        );
        final circleFinder = find.byKey(
          const ValueKey<String>('store_selection_toggle_circle'),
        );

        expect(summaryTextFinder, findsOneWidget);
        expect(toggleFinder, findsOneWidget);
        expect(reorderFinder, findsOneWidget);

        final summaryWidget = tester.widget<Text>(summaryTextFinder);
        expect(summaryWidget.overflow, TextOverflow.ellipsis);
        expect(summaryWidget.maxLines, 1);
        expect(
          find.ancestor(of: summaryTextFinder, matching: find.byType(Flexible)),
          findsWidgets,
        );

        final toggleRect = tester.getRect(toggleFinder);
        final reorderRect = tester.getRect(reorderFinder);
        final summaryRect = tester.getRect(summaryTextFinder);
        expect(toggleRect.right, lessThanOrEqualTo(reorderRect.left));
        expect(
          (toggleRect.center.dy - reorderRect.center.dy).abs(),
          lessThan(2.5),
        );
        expect(
          (summaryRect.center.dy - toggleRect.center.dy).abs(),
          lessThan(3.0),
        );
        expect(reorderRect.right, lessThanOrEqualTo(360.0));

        // --- STATE 1: noneChecked (0/2) ---
        final emptyCircleSize = tester.getSize(circleFinder);
        expect(emptyCircleSize.width, closeTo(22.0, 0.5));
        expect(emptyCircleSize.height, closeTo(22.0, 0.5));
        final emptyContainer = tester.widget<AnimatedContainer>(circleFinder);
        final emptyDecoration = emptyContainer.decoration! as BoxDecoration;
        expect(emptyDecoration.shape, BoxShape.circle);
        expect(emptyDecoration.color, Colors.transparent);
        expect(emptyDecoration.border, isNotNull);
        expect(
          find.byKey(const ValueKey<String>('store_selection_icon_check')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey<String>('store_selection_icon_partial')),
          findsNothing,
        );
        expect(find.text(AppStrings.markAllStoreButton), findsOneWidget);

        // Tap in noneChecked -> marks all 2 items, cancels reminder, updates Android widget, shows SnackBar.
        final cancelsBeforeAll = push.cancelCalls;
        await tester.tap(toggleFinder);
        await tester.pumpAndSettle();

        expect(push.cancelCalls, greaterThan(cancelsBeforeAll));
        expect(widgetSvc.syncedSnapshots, isNotEmpty);
        expect(widgetSvc.syncedSnapshots.last.pendingCount, 0);
        expect(
          find.text(AppStrings.markAllStoreSuccessNotice(2, 'Supermercado')),
          findsOneWidget,
        );

        // --- STATE 2: allChecked (2/2) ---
        final checkedContainer = tester.widget<AnimatedContainer>(circleFinder);
        final checkedDecoration = checkedContainer.decoration! as BoxDecoration;
        expect(checkedDecoration.color, const Color(0xFF873FE8));
        expect(
          find.byKey(const ValueKey<String>('store_selection_icon_check')),
          findsOneWidget,
        );
        expect(find.text(AppStrings.unmarkAllStoreButton), findsOneWidget);
        expect(sound.playCalls, 1);

        // Tap in allChecked -> unmarks all 2 items, reschedules reminder, updates widget, shows Undo SnackBar.
        final scheduledBeforeUnmark = push.scheduledCalls.length;
        await tester.tap(toggleFinder);
        await tester.pumpAndSettle();

        expect(push.scheduledCalls.length, greaterThan(scheduledBeforeUnmark));
        expect(push.scheduledCalls.last.pendingCount, 2);
        expect(widgetSvc.syncedSnapshots.last.pendingCount, 2);
        expect(sound.playCalls, 1); // Unchecking stays silent.
        expect(find.text(AppStrings.markAllStoreButton), findsOneWidget);
        expect(
          find.text(AppStrings.unmarkAllStoreSuccessNotice(2, 'Supermercado')),
          findsOneWidget,
        );

        // Tap Deshacer after unmarking -> restores all 2 items back to checked (allChecked) & syncs widget.
        await tester.tap(find.text(AppStrings.undoButton));
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.unmarkAllStoreButton), findsOneWidget);
        expect(widgetSvc.syncedSnapshots.last.pendingCount, 0);

        // --- STATE 3: partiallyChecked (1/2) ---
        // Uncheck just sup-2 in Drift so sup-1 stays checked and sup-2 is pending.
        await (db.update(db.localItems)..where((t) => t.id.equals('sup-2')))
            .write(const LocalItemsCompanion(isChecked: Value(false)));
        await tester.pumpAndSettle();

        final partialContainer = tester.widget<AnimatedContainer>(circleFinder);
        final partialDecoration = partialContainer.decoration! as BoxDecoration;
        expect(partialDecoration.color, const Color(0xFF873FE8));
        expect(
          find.byKey(const ValueKey<String>('store_selection_icon_partial')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('store_selection_icon_check')),
          findsNothing,
        );
        expect(find.text(AppStrings.markAllStoreButton), findsOneWidget);

        // Tap in partiallyChecked -> marks ONLY the 1 remaining pending item (sup-2).
        await tester.tap(toggleFinder);
        await tester.pumpAndSettle();

        expect(
          find.text(AppStrings.markAllStoreSuccessNotice(1, 'Supermercado')),
          findsOneWidget,
        );
        expect(find.text(AppStrings.unmarkAllStoreButton), findsOneWidget);
        expect(widgetSvc.syncedSnapshots.last.pendingCount, 0);

        // Tap Deshacer -> restores ONLY sup-2 to pending, leaving sup-1 checked (back to partiallyChecked!).
        await tester.tap(find.text(AppStrings.undoButton));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('store_selection_icon_partial')),
          findsOneWidget,
        );
        expect(widgetSvc.syncedSnapshots.last.pendingCount, 1);

        final rows = await db.select(db.localItems).get();
        final byId = {for (final r in rows) r.id: r};
        expect(byId['sup-1']!.isChecked, isTrue);
        expect(byId['sup-2']!.isChecked, isFalse);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
    );
  });

  group('2. Redesigned 3-segment Theme Selector in SettingsScreen (1.0.0+15)', () {
    testWidgets(
      'renders equal-width Claro, Oscuro, Sistema segments on one line with exact Light & Dark colors and persists selection',
      (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        await db.select(db.localLists).get();

        Widget buildHarness(ThemeData themeData) {
          return ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              aiClassifierServiceProvider.overrideWithValue(
                _StubAiClassifier(),
              ),
              syncServiceProvider.overrideWithValue(_NoopSyncService()),
              pushNotificationServiceProvider.overrideWithValue(
                _RecordingPushService(),
              ),
              isOnlineProvider.overrideWithValue(false),
            ],
            child: MaterialApp(theme: themeData, home: const SettingsScreen()),
          );
        }

        // --- Light mode check (default themeMode is 'system') ---
        await tester.pumpWidget(buildHarness(AppTheme.light()));
        await tester.pumpAndSettle();

        final selectorFinder = find.byKey(
          const ValueKey<String>('settings_theme_selector'),
        );
        await tester.scrollUntilVisible(selectorFinder, 250);
        await tester.pumpAndSettle();

        expect(selectorFinder, findsOneWidget);
        expect(find.byType(SegmentedButton<String>), findsNothing);

        final lightSeg = find.byKey(
          const ValueKey<String>('theme_segment_light'),
        );
        final darkSeg = find.byKey(
          const ValueKey<String>('theme_segment_dark'),
        );
        final systemSeg = find.byKey(
          const ValueKey<String>('theme_segment_system'),
        );
        expect(lightSeg, findsOneWidget);
        expect(darkSeg, findsOneWidget);
        expect(systemSeg, findsOneWidget);

        // Equal widths across all 3 segments.
        final lightRect = tester.getRect(lightSeg);
        final darkRect = tester.getRect(darkSeg);
        final systemRect = tester.getRect(systemSeg);
        expect((lightRect.width - darkRect.width).abs(), lessThan(1.5));
        expect((darkRect.width - systemRect.width).abs(), lessThan(1.5));

        // Verify icons centered above single-line 12px labels (Sistema never wraps).
        for (final entry in <(Finder, IconData, String)>[
          (lightSeg, Icons.light_mode_rounded, AppStrings.themeLightLabel),
          (darkSeg, Icons.dark_mode_rounded, AppStrings.themeDarkLabel),
          (
            systemSeg,
            Icons.brightness_auto_rounded,
            AppStrings.themeSystemLabel,
          ),
        ]) {
          final iconFinder = find.descendant(
            of: entry.$1,
            matching: find.byIcon(entry.$2),
          );
          final labelFinder = find.descendant(
            of: entry.$1,
            matching: find.text(entry.$3),
          );
          expect(iconFinder, findsOneWidget);
          expect(labelFinder, findsOneWidget);
          expect(
            tester.getRect(iconFinder).bottom,
            lessThan(tester.getRect(labelFinder).top),
          );
          final textWidget = tester.widget<Text>(labelFinder);
          expect(textWidget.maxLines, 1);
          expect(textWidget.softWrap, isFalse);
          expect(textWidget.style?.fontSize, 12);
          expect(tester.getSize(labelFinder).height, lessThan(22.0));
        }

        // Verify exact colors in Light mode when 'system' is selected.
        BoxDecoration segmentDecoration(Finder seg) {
          final anim = tester.widget<AnimatedContainer>(
            find.descendant(of: seg, matching: find.byType(AnimatedContainer)),
          );
          return anim.decoration! as BoxDecoration;
        }

        Color segmentIconColor(Finder seg, IconData icon) => tester
            .widget<Icon>(find.descendant(of: seg, matching: find.byIcon(icon)))
            .color!;

        expect(segmentDecoration(systemSeg).color, const Color(0xFF873FE8));
        expect(
          segmentIconColor(systemSeg, Icons.brightness_auto_rounded),
          Colors.white,
        );
        expect(segmentDecoration(lightSeg).color, const Color(0xFFEFE9FA));
        expect(segmentDecoration(darkSeg).color, const Color(0xFFEFE9FA));

        // Tap Claro -> persists 'light' and turns Claro violet #873FE8.
        await tester.tap(lightSeg);
        await tester.pumpAndSettle();
        var prefs = await (db.select(
          db.localPreferences,
        )..where((t) => t.id.equals(1))).getSingle();
        expect(prefs.themeMode, 'light');
        expect(segmentDecoration(lightSeg).color, const Color(0xFF873FE8));
        expect(
          segmentIconColor(lightSeg, Icons.light_mode_rounded),
          Colors.white,
        );

        // Tap Oscuro -> persists 'dark'.
        await tester.tap(darkSeg);
        await tester.pumpAndSettle();
        prefs = await (db.select(
          db.localPreferences,
        )..where((t) => t.id.equals(1))).getSingle();
        expect(prefs.themeMode, 'dark');

        // Re-render in Dark theme and verify exact Dark mode inactive color #251B35 + active #873FE8.
        await tester.pumpWidget(buildHarness(AppTheme.dark()));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(selectorFinder, 250);
        await tester.pumpAndSettle();

        expect(segmentDecoration(darkSeg).color, const Color(0xFF873FE8));
        expect(
          segmentIconColor(darkSeg, Icons.dark_mode_rounded),
          Colors.white,
        );
        expect(segmentDecoration(lightSeg).color, const Color(0xFF251B35));
        expect(segmentDecoration(systemSeg).color, const Color(0xFF251B35));

        // Tap Sistema -> persists 'system'.
        await tester.tap(systemSeg);
        await tester.pumpAndSettle();
        prefs = await (db.select(
          db.localPreferences,
        )..where((t) => t.id.equals(1))).getSingle();
        expect(prefs.themeMode, 'system');

        expect(ErrorReporterService.fallbackAppVersion, '1.0.0+15');
        expect(
          File('pubspec.yaml').readAsStringSync(),
          contains('version: 1.0.0+15'),
        );

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
    );
  });

  group(
    '3. Safe karrito:// deep-link routing & direct Android widget toggle sync (1.0.0+15)',
    () {
      testWidgets(
        'KarritoApp handles karrito://list?... via pushRouteInformation, pushNamed, and onUnknownRoute without _TypeError',
        (tester) async {
          final db = AppDatabase(NativeDatabase.memory());
          final sync = _NoopSyncService();
          final widgetSvc = _RecordingHomeWidgetService();
          addTearDown(db.close);

          await db.select(db.localLists).get();
          final now = DateTime.utc(2026, 12, 7, 13, 30);
          await db
              .into(db.localLists)
              .insert(
                LocalListsCompanion.insert(
                  id: 'list-widget-target',
                  title: 'Ferretería sábado',
                  createdAt: now,
                  updatedAt: now,
                ),
              );
          await (db.update(
            db.localPreferences,
          )..where((t) => t.id.equals(1))).write(
            const LocalPreferencesCompanion(onboardingCompleted: Value(true)),
          );

          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                supabaseInitializerProvider.overrideWithValue(
                  () async => false,
                ),
                appDatabaseProvider.overrideWithValue(db),
                aiClassifierServiceProvider.overrideWithValue(
                  _StubAiClassifier(),
                ),
                adsCascadeServiceProvider.overrideWithValue(_StubAdsService()),
                syncServiceProvider.overrideWithValue(sync),
                soundFeedbackServiceProvider.overrideWithValue(
                  _CountingSoundService(),
                ),
                pushNotificationServiceProvider.overrideWithValue(
                  _RecordingPushService(),
                ),
                homeWidgetServiceProvider.overrideWithValue(widgetSvc),
                wakelockServiceProvider.overrideWithValue(
                  _NoopWakelockService(),
                ),
                appUpdateServiceProvider.overrideWithValue(
                  _NoopAppUpdateService(),
                ),
                isOnlineProvider.overrideWithValue(false),
              ],
              child: const KarritoApp(),
            ),
          );
          await tester.pumpAndSettle();

          final materialApp = tester.widget<MaterialApp>(
            find.byType(MaterialApp),
          );
          expect(materialApp.onGenerateRoute, isNotNull);
          expect(materialApp.onUnknownRoute, isNotNull);

          // Simulate Android passing a karrito:// URI through didPushRouteInformation.
          final encoded = const JSONMethodCodec().encodeMethodCall(
            const MethodCall('pushRouteInformation', <String, dynamic>{
              'location': 'karrito://list?listId=list-widget-target',
              'state': null,
            }),
          );
          await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
            'flutter/navigation',
            encoded,
            (_) {},
          );
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
          expect(find.byType(ShoppingListScreen), findsOneWidget);
          expect(find.text('Ferretería sábado'), findsOneWidget);

          // Directly verify onUnknownRoute never throws on unknown or karrito:// routes.
          final unknownRoute = materialApp.onUnknownRoute!(
            const RouteSettings(name: 'karrito://unknown/path?x=1'),
          );
          expect(unknownRoute, isNotNull);

          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpAndSettle();
        },
      );

      test(
        'AndroidHomeWidgetService.consumePendingWidgetToggles reads & deduplicates MethodChannel IDs safely',
        () async {
          TestWidgetsFlutterBinding.ensureInitialized();
          const channel = MethodChannel(AndroidHomeWidgetService.channelName);
          final messenger =
              TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
          final recordedMethods = <String>[];

          messenger.setMockMethodCallHandler(channel, (call) async {
            recordedMethods.add(call.method);
            if (call.method == 'consumePendingWidgetToggles') {
              return <String>['item-a', ' item-b ', 'item-a', ''];
            }
            return true;
          });
          addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

          final service = AndroidHomeWidgetService(isAndroidOverride: true);
          final ids = await service.consumePendingWidgetToggles();
          expect(ids, ['item-a', 'item-b']);
          expect(recordedMethods, contains('consumePendingWidgetToggles'));

          final nonAndroid = AndroidHomeWidgetService(isAndroidOverride: false);
          expect(await nonAndroid.consumePendingWidgetToggles(), isEmpty);
        },
      );

      testWidgets(
        'syncPendingWidgetToggles applies queued widget check-offs on startup and AppLifecycleState.resumed into Drift, preserves pending_ai, triggers remote sync, and refreshes widget snapshot',
        (tester) async {
          final db = AppDatabase(NativeDatabase.memory());
          final sync = _NoopSyncService();
          final push = _RecordingPushService();
          final widgetSvc = _RecordingHomeWidgetService();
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

          final now = DateTime.utc(2026, 12, 7, 13, 35);
          await db.batch((batch) {
            batch.insertAll(db.localItems, [
              ShoppingItemEntity(
                id: 'w-item-1',
                listId: list.id,
                rawText: 'Tomate',
                cleanName: 'Tomate',
                quantity: 1,
                unit: 'kg',
                storeCategory: 'Supermercado',
                aisleName: 'Verdulería y Frutería',
                isChecked: false,
                position: 0,
                syncStatus: 'synced',
                updatedAt: now,
              ),
              ShoppingItemEntity(
                id: 'w-item-2',
                listId: list.id,
                rawText: 'Aceite',
                cleanName: 'Aceite',
                quantity: 1,
                unit: 'l',
                storeCategory: 'Supermercado',
                aisleName: 'Almacén',
                isChecked: false,
                position: 1,
                syncStatus: 'pending_ai',
                updatedAt: now,
              ),
            ]);
          });

          // Queue w-item-1 before startup.
          widgetSvc.pendingToggles.add('w-item-1');

          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                supabaseInitializerProvider.overrideWithValue(
                  () async => false,
                ),
                appDatabaseProvider.overrideWithValue(db),
                aiClassifierServiceProvider.overrideWithValue(
                  _StubAiClassifier(),
                ),
                adsCascadeServiceProvider.overrideWithValue(_StubAdsService()),
                syncServiceProvider.overrideWithValue(sync),
                soundFeedbackServiceProvider.overrideWithValue(
                  _CountingSoundService(),
                ),
                pushNotificationServiceProvider.overrideWithValue(push),
                homeWidgetServiceProvider.overrideWithValue(widgetSvc),
                wakelockServiceProvider.overrideWithValue(
                  _NoopWakelockService(),
                ),
                appUpdateServiceProvider.overrideWithValue(
                  _NoopAppUpdateService(),
                ),
                isOnlineProvider.overrideWithValue(true),
              ],
              child: const KarritoApp(),
            ),
          );
          await tester.pumpAndSettle();

          var rows = await db.select(db.localItems).get();
          var byId = {for (final r in rows) r.id: r};
          expect(byId['w-item-1']!.isChecked, isTrue);
          expect(byId['w-item-1']!.syncStatus, 'pending');
          expect(byId['w-item-2']!.isChecked, isFalse);
          expect(widgetSvc.pendingToggles, isEmpty);
          expect(sync.syncAllCalls, greaterThanOrEqualTo(1));

          // Now simulate checking w-item-2 on the Home Screen widget while paused, then resuming app.
          final syncCallsBeforeResume = sync.syncAllCalls;
          widgetSvc.pendingToggles.add('w-item-2');
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.inactive,
          );
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.hidden,
          );
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.paused,
          );
          await tester.pump();
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.hidden,
          );
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.inactive,
          );
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.resumed,
          );
          await tester.pumpAndSettle();

          rows = await db.select(db.localItems).get();
          byId = {for (final r in rows) r.id: r};
          expect(byId['w-item-2']!.isChecked, isTrue);
          expect(byId['w-item-2']!.syncStatus, 'pending_ai');
          expect(widgetSvc.pendingToggles, isEmpty);
          expect(sync.syncAllCalls, greaterThan(syncCallsBeforeResume));
          expect(widgetSvc.syncedSnapshots.last.pendingCount, 0);
          expect(widgetSvc.syncedForceFlags, contains(true));

          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpAndSettle();
        },
      );

      test(
        'Android native widget sources sanitize karrito:// Intent data and wire broadcast toggle + pending_widget_toggles',
        () {
          final mainActivity = File(
            'android/app/src/main/kotlin/com/karrito/karrito_app/MainActivity.kt',
          ).readAsStringSync();
          expect(mainActivity, contains('incomingIntent.data = null'));
          expect(mainActivity, contains('consumePendingWidgetToggles'));
          expect(
            mainActivity.indexOf(
              'captureAndSanitizeWidgetIntent(intent, dispatchLive = false)',
            ),
            lessThan(
              mainActivity.indexOf('super.onCreate(savedInstanceState)'),
            ),
          );
          expect(
            mainActivity.indexOf(
              'captureAndSanitizeWidgetIntent(intent, dispatchLive = true)',
            ),
            lessThan(mainActivity.indexOf('super.onNewIntent(intent)')),
          );

          final provider = File(
            'android/app/src/main/kotlin/com/karrito/karrito_app/KarritoListWidgetProvider.kt',
          ).readAsStringSync();
          expect(provider, contains('ACTION_WIDGET_ITEM_CLICK'));
          expect(provider, contains('PendingIntent.getBroadcast'));
          expect(provider, contains('PendingIntent.FLAG_MUTABLE'));
          expect(provider, contains('markItemCheckedInSnapshotAndQueue'));

          final store = File(
            'android/app/src/main/kotlin/com/karrito/karrito_app/KarritoWidgetStore.kt',
          ).readAsStringSync();
          expect(store, contains('pending_widget_toggles'));
          expect(store, contains('consumePendingWidgetToggles'));

          final manifest = File(
            'android/app/src/main/AndroidManifest.xml',
          ).readAsStringSync();
          expect(
            manifest,
            contains('com.karrito.app.widget.ACTION_WIDGET_ITEM_CLICK'),
          );

          final itemLayout = File(
            'android/app/src/main/res/layout/widget_active_list_item.xml',
          ).readAsStringSync();
          expect(itemLayout, contains('widget_item_check_target'));
          expect(itemLayout, contains('widget_item_open_area'));
          expect(RegExp(r'<View\b').hasMatch(itemLayout), isFalse);

          // Keep version 1.0.0+15 unchanged since it has not been uploaded to Play yet.
          expect(
            File('pubspec.yaml').readAsStringSync(),
            contains('version: 1.0.0+15'),
          );
        },
      );
    },
  );
}
