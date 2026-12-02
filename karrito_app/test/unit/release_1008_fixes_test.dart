import 'dart:async';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:karrito_app/core/constants/app_strings.dart';
import 'package:karrito_app/core/errors/error_reporter_service.dart';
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
import 'package:karrito_app/ui/screens/shopping_list_screen.dart';
import 'package:karrito_app/ui/widgets/aisle_reorder_sheet.dart';
import 'package:karrito_app/ui/widgets/karrito_bounce_button.dart';
import 'package:karrito_app/ui/widgets/pro_features_sheets.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _RecordingAiClassifier implements AiClassifierService {
  int callCount = 0;
  final List<String> sentTexts = <String>[];
  ProcesarListaResponse nextResponse = const ProcesarListaResponse(
    items: <ProcessedAiItem>[
      ProcessedAiItem(
        cleanName: 'Destapacañerías',
        quantity: 1,
        unit: 'u',
        storeCategory: 'Limpieza',
        aisleName: 'Baño',
      ),
    ],
  );

  @override
  Future<ProcesarListaResponse> classifyText(
    String text, {
    bool isRecipe = false,
  }) async {
    callCount++;
    sentTexts.add(text);
    return nextResponse;
  }

  @override
  Future<ProcesarListaResponse> classifyAudio({
    required String audioBase64,
    String mimeType = 'audio/m4a',
  }) async {
    callCount++;
    return nextResponse;
  }

  @override
  Future<ProcesarListaResponse> classifyImage({
    required String imageBase64,
    String mimeType = 'image/jpeg',
    bool isRecipe = false,
    String? textHint,
  }) async {
    callCount++;
    return nextResponse;
  }
}

class _ThrowingImagePicker extends ImagePicker {
  _ThrowingImagePicker(this.errorToThrow);

  final Object errorToThrow;

  @override
  Future<XFile?> pickImage({
    required ImageSource source,
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
    CameraDevice preferredCameraDevice = CameraDevice.rear,
    bool requestFullMetadata = true,
  }) async {
    throw errorToThrow;
  }
}

class _ThrowingMediaCaptureService implements MediaCaptureService {
  _ThrowingMediaCaptureService(this.errorToThrow);

  final Object errorToThrow;

  @override
  Future<bool> startVoiceRecording() async => false;

  @override
  Future<EncodedVoicePayload?> stopVoiceRecording({
    required int durationSeconds,
  }) async => null;

  @override
  Future<void> cancelVoiceRecording() async {}

  @override
  Future<EncodedImagePayload?> pickAndCompressImage(ImageSource source) async {
    throw errorToThrow;
  }

  @override
  Future<void> dispose() async {}
}

class _StubAuthService extends AuthService {
  _StubAuthService() : super(null);

  @override
  bool get isAnonymous => true;

  @override
  String? get currentUserId => 'test-user-1008';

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
      const <SubscriptionPlanOffer>[];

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

class _UnmountingBounceHarness extends StatefulWidget {
  const _UnmountingBounceHarness({super.key});

  @override
  State<_UnmountingBounceHarness> createState() =>
      _UnmountingBounceHarnessState();
}

class _UnmountingBounceHarnessState extends State<_UnmountingBounceHarness> {
  bool _showButton = true;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: _showButton
            ? KarritoBounceButton(
                child: Listener(
                  onPointerDown: (_) => setState(() => _showButton = false),
                  child: const SizedBox(
                    width: 140,
                    height: 52,
                    child: Center(child: Text('Desmontar ahora')),
                  ),
                ),
              )
            : const Text('Desmontado'),
      ),
    );
  }
}

void main() {
  group('1. KarritoBounceButton unmounted pointer safety & refresh_token filter', () {
    testWidgets(
      'KarritoBounceButton ignores pointer up/cancel when unmounted mid-gesture without _TypeError',
      (WidgetTester tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: const _UnmountingBounceHarness(),
          ),
        );

        final center = tester.getCenter(find.text('Desmontar ahora'));
        final gesture = await tester.startGesture(center);
        await tester.pump();
        expect(find.text('Desmontado'), findsOneWidget);

        // Pointer up & cancel after unmount must never throw _TypeError.
        await gesture.up();
        await tester.pump();
        expect(tester.takeException(), isNull);

        // Also verify pointer cancel after unmount on a second mount cycle.
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: const _UnmountingBounceHarness(
              key: ValueKey<String>('cycle2'),
            ),
          ),
        );
        final gesture2 = await tester.startGesture(
          tester.getCenter(find.text('Desmontar ahora')),
        );
        await tester.pump();
        await gesture2.cancel();
        await tester.pump();
        expect(tester.takeException(), isNull);
      },
    );

    test(
      'filters background Supabase /auth/v1/token network errors from Discord reporting',
      () async {
        final retryableRefreshError = AuthRetryableFetchException(
          message:
              'ClientException with SocketException: Failed host lookup: '
              "'jblsngzlpstojzwsdchb.supabase.co', "
              'uri=https://jblsngzlpstojzwsdchb.supabase.co/auth/v1/token?grant_type=refresh_token',
        );
        final authSocketError = const AuthException(
          'SocketException: Connection timed out, '
          'uri=https://jblsngzlpstojzwsdchb.supabase.co/auth/v1/token',
        );
        final gotrueStack = StackTrace.fromString(
          '#0 GoTrueClient._callRefreshToken (package:gotrue/src/gotrue_client.dart:1200)\n'
          '#1 GoTrueClient._autoRefreshTokenTick (package:gotrue/src/gotrue_client.dart:1280)',
        );
        final realCrash = StateError(
          'Null check operator used on a null value',
        );
        const realAuthError = AuthException('Invalid login credentials');

        expect(
          ErrorReporterService.isIgnorableBackgroundAuthNetworkError(
            retryableRefreshError,
          ),
          isTrue,
        );
        expect(
          ErrorReporterService.isIgnorableBackgroundAuthNetworkError(
            authSocketError,
          ),
          isTrue,
        );
        expect(
          ErrorReporterService.isIgnorableBackgroundAuthNetworkError(
            TimeoutException('Timed out'),
            gotrueStack,
          ),
          isTrue,
        );
        expect(
          ErrorReporterService.isIgnorableBackgroundAuthNetworkError(realCrash),
          isFalse,
        );
        expect(
          ErrorReporterService.isIgnorableBackgroundAuthNetworkError(
            realAuthError,
          ),
          isFalse,
        );

        var sentPayloads = 0;
        final reporter = ErrorReporterService(
          sender: (payload, token) async {
            sentPayloads++;
            return true;
          },
          historyDirResolver: () async => null,
        );

        reporter.recordAndReport(
          retryableRefreshError,
          context: KarritoErrorContext.general,
          action: 'PlatformDispatcher.onError',
          explicitCode: KarritoErrorCatalog.sys99,
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(sentPayloads, 0);

        reporter.recordAndReport(
          realCrash,
          context: KarritoErrorContext.general,
          action: 'PlatformDispatcher.onError',
          explicitCode: KarritoErrorCatalog.sys99,
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(sentPayloads, 1);
      },
    );
  });

  group('2. Camera & gallery permission cancellation without KRT-LST-03', () {
    test(
      'pickAndCompressImage cancels silently on single camera/gallery denial and throws MediaPermissionDeniedException only when permanent',
      () async {
        final singleCameraDeny = KarritoMediaCaptureService(
          picker: _ThrowingImagePicker(
            PlatformException(code: 'camera_access_denied'),
          ),
          checkPermanentlyDenied: (_) async => false,
        );
        expect(
          await singleCameraDeny.pickAndCompressImage(ImageSource.camera),
          isNull,
        );

        final singleGalleryDeny = KarritoMediaCaptureService(
          picker: _ThrowingImagePicker(
            PlatformException(code: 'photo_access_denied'),
          ),
          checkPermanentlyDenied: (_) async => false,
        );
        expect(
          await singleGalleryDeny.pickAndCompressImage(ImageSource.gallery),
          isNull,
        );

        final permanentCameraDeny = KarritoMediaCaptureService(
          picker: _ThrowingImagePicker(
            PlatformException(code: 'camera_access_denied'),
          ),
          checkPermanentlyDenied: (_) async => true,
        );
        await expectLater(
          permanentCameraDeny.pickAndCompressImage(ImageSource.camera),
          throwsA(
            isA<MediaPermissionDeniedException>()
                .having((e) => e.source, 'source', ImageSource.camera)
                .having((e) => e.isPermanentlyDenied, 'permanent', isTrue),
          ),
        );
      },
    );

    testWidgets(
      'ImportRecipeSheet handles camera_access_denied silently without KRT-LST-03 and shows friendly settings dialog when permanently denied',
      (WidgetTester tester) async {
        // Case A: single denial / back press -> silent cancel, zero KRT-LST-03.
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: ImportRecipeSheet(
                mediaService: _ThrowingMediaCaptureService(
                  PlatformException(code: 'camera_access_denied'),
                ),
                onPreviewText: (_) async => const <ProcessedAiItem>[],
                onPreviewImage: (_, {String? dishHint}) async =>
                    const <ProcessedAiItem>[],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text(AppStrings.importRecipeCameraButton));
        await tester.pumpAndSettle();

        expect(find.textContaining('KRT-LST-03'), findsNothing);
        expect(find.text(AppStrings.cameraPermissionTitle), findsNothing);

        // Case B: permanently denied -> friendly dialog with Abrir ajustes, zero KRT code.
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: ImportRecipeSheet(
                mediaService: _ThrowingMediaCaptureService(
                  const MediaPermissionDeniedException(
                    source: ImageSource.camera,
                    isPermanentlyDenied: true,
                  ),
                ),
                onPreviewText: (_) async => const <ProcessedAiItem>[],
                onPreviewImage: (_, {String? dishHint}) async =>
                    const <ProcessedAiItem>[],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text(AppStrings.importRecipeCameraButton));
        await tester.pumpAndSettle();

        expect(find.text(AppStrings.cameraPermissionTitle), findsOneWidget);
        expect(find.text(AppStrings.openAppSettingsButton), findsOneWidget);
        expect(find.textContaining('KRT-'), findsNothing);
      },
    );
  });

  group(
    '3. Fixed bottom Pro cart summary bar above Android 3-button nav bar',
    () {
      testWidgets(
        '_ProCartSummaryBar stays strictly above a 48dp Android 3-button nav bar on ShoppingListScreen',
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

          final repo = ShoppingRepository(
            db: db,
            aiClassifier: _RecordingAiClassifier(),
          );
          final listId = await tester.runAsync(() async {
            final id = (await repo.watchLists().first).first.id;
            await (db.update(
              db.localPreferences,
            )..where((t) => t.id.equals(1))).write(
              const LocalPreferencesCompanion(
                planTier: Value(KarritoPlanTier.pro),
              ),
            );
            await db
                .into(db.localItems)
                .insert(
                  LocalItemsCompanion.insert(
                    id: 'pro-item-1',
                    listId: id,
                    rawText: '1 kg pan',
                    cleanName: 'Pan francés',
                    quantity: const Value(1.0),
                    unit: const Value('kg'),
                    storeCategory: 'Panadería',
                    aisleName: 'Panificados',
                    price: const Value(2800.0),
                    updatedAt: DateTime(2026, 12, 2),
                  ),
                );
            return id;
          });
          expect(listId, isNotNull);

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
                home: const MediaQuery(
                  data: MediaQueryData(
                    size: Size(390, 844),
                    padding: EdgeInsets.only(bottom: 48),
                    viewPadding: EdgeInsets.only(bottom: 48),
                  ),
                  child: ShoppingListScreen(),
                ),
              ),
            ),
          );
          for (var i = 0; i < 6; i++) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 30)),
            );
            await tester.pump(const Duration(milliseconds: 50));
          }

          final summaryBarFinder = find.byKey(
            const ValueKey<String>('pro_cart_summary_bar'),
          );
          final saveTripFinder = find.text(AppStrings.cartCloseAndSaveButton);
          expect(summaryBarFinder, findsOneWidget);
          expect(saveTripFinder, findsOneWidget);

          // 844 viewport height - 48 Android 3-button nav bar = 796.
          expect(
            tester.getRect(summaryBarFinder).bottom,
            lessThanOrEqualTo(796.0),
          );
          expect(
            tester.getRect(saveTripFinder).bottom,
            lessThanOrEqualTo(796.0),
          );

          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(const Duration(milliseconds: 100));
          dbClosed = true;
          await tester.runAsync(db.close);
        },
      );
    },
  );

  group('4. AisleReorderSheet scroll with isolated 48x48 drag handle', () {
    testWidgets(
      'dragging on aisle cards scrolls vertically while drag handle has >= 48x48 touch target',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(390, 560);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final aisles = List<String>.generate(12, (i) => 'Pasillo ${i + 1}');

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: AisleReorderSheet(
                storeCategory: 'Supermercado',
                initialAisles: aisles,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final handleFinder = find.byKey(
          const ValueKey<String>('aisle_drag_handle::Pasillo 1'),
        );
        expect(handleFinder, findsOneWidget);
        final handleSize = tester.getSize(handleFinder);
        expect(handleSize.width, greaterThanOrEqualTo(48.0));
        expect(handleSize.height, greaterThanOrEqualTo(48.0));

        // Initially Pasillo 12 is below the fold.
        expect(find.text('Pasillo 12'), findsNothing);

        // Dragging vertically on card text (NOT the drag handle) scrolls normally.
        await tester.drag(find.text('Pasillo 2'), const Offset(0, -600));
        await tester.pumpAndSettle();
        await tester.drag(
          find.byType(ReorderableListView),
          const Offset(0, -600),
        );
        await tester.pumpAndSettle();

        expect(find.text('Pasillo 12'), findsOneWidget);
      },
    );
  });

  group('5. Completed aisles sorted to bottom of store', () {
    ShoppingItemEntity makeItem({
      required String id,
      required String aisle,
      required bool checked,
    }) {
      return ShoppingItemEntity(
        id: id,
        listId: 'l1',
        rawText: id,
        cleanName: id,
        quantity: 1,
        unit: 'u',
        storeCategory: 'Supermercado',
        aisleName: aisle,
        isChecked: checked,
        position: 0,
        updatedAt: DateTime(2026, 12, 2),
        syncStatus: 'pending',
      );
    }

    test(
      'moves fully checked aisles to bottom preserving user order and restores position when unchecked',
      () {
        const orderMap = <(String, String), int>{
          ('Supermercado', 'Verdulería y Frutería'): 10,
          ('Supermercado', 'Lácteos y Refrigerados'): 20,
          ('Supermercado', 'Almacén'): 30,
          ('Supermercado', 'Bebidas'): 40,
        };

        // 1. All pending -> follows user custom order.
        final initial = sortAislesForStore(
          storeCategory: 'Supermercado',
          itemsByAisle: <String, List<ShoppingItemEntity>>{
            'Bebidas': [makeItem(id: 'agua', aisle: 'Bebidas', checked: false)],
            'Verdulería y Frutería': [
              makeItem(
                id: 'papa',
                aisle: 'Verdulería y Frutería',
                checked: false,
              ),
            ],
            'Almacén': [
              makeItem(id: 'arroz', aisle: 'Almacén', checked: true),
              makeItem(id: 'fideos', aisle: 'Almacén', checked: false),
            ],
            'Lácteos y Refrigerados': [
              makeItem(
                id: 'leche',
                aisle: 'Lácteos y Refrigerados',
                checked: false,
              ),
            ],
          },
          aisleOrderMap: orderMap,
        );
        expect(initial, <String>[
          'Verdulería y Frutería',
          'Lácteos y Refrigerados',
          'Almacén',
          'Bebidas',
        ]);

        // 2. Verdulería & Lácteos fully checked -> both move to bottom keeping 10 < 20.
        //    Almacén has 1 checked + 1 unchecked -> stays in active section!
        final twoCompleted = sortAislesForStore(
          storeCategory: 'Supermercado',
          itemsByAisle: <String, List<ShoppingItemEntity>>{
            'Bebidas': [makeItem(id: 'agua', aisle: 'Bebidas', checked: false)],
            'Verdulería y Frutería': [
              makeItem(
                id: 'papa',
                aisle: 'Verdulería y Frutería',
                checked: true,
              ),
            ],
            'Almacén': [
              makeItem(id: 'arroz', aisle: 'Almacén', checked: true),
              makeItem(id: 'fideos', aisle: 'Almacén', checked: false),
            ],
            'Lácteos y Refrigerados': [
              makeItem(
                id: 'leche',
                aisle: 'Lácteos y Refrigerados',
                checked: true,
              ),
            ],
          },
          aisleOrderMap: orderMap,
        );
        expect(twoCompleted, <String>[
          'Almacén',
          'Bebidas',
          'Verdulería y Frutería',
          'Lácteos y Refrigerados',
        ]);

        // 3. Unchecking Verdulería returns it immediately to position #1 (order 10).
        final restored = sortAislesForStore(
          storeCategory: 'Supermercado',
          itemsByAisle: <String, List<ShoppingItemEntity>>{
            'Bebidas': [makeItem(id: 'agua', aisle: 'Bebidas', checked: false)],
            'Verdulería y Frutería': [
              makeItem(
                id: 'papa',
                aisle: 'Verdulería y Frutería',
                checked: false,
              ),
            ],
            'Almacén': [
              makeItem(id: 'arroz', aisle: 'Almacén', checked: true),
              makeItem(id: 'fideos', aisle: 'Almacén', checked: false),
            ],
            'Lácteos y Refrigerados': [
              makeItem(
                id: 'leche',
                aisle: 'Lácteos y Refrigerados',
                checked: true,
              ),
            ],
          },
          aisleOrderMap: orderMap,
        );
        expect(restored, <String>[
          'Verdulería y Frutería',
          'Almacén',
          'Bebidas',
          'Lácteos y Refrigerados',
        ]);
      },
    );
  });

  group(
    '6. Fast local pre-resolution & batch insert without AI quota deduction',
    () {
      test(
        'resolves known multi-line & plural items locally in one batch with 0 AI calls and 0 quota deducted even at daily limit',
        () async {
          final db = AppDatabase(NativeDatabase.memory());
          addTearDown(db.close);
          final fakeAi = _RecordingAiClassifier();
          final repo = ShoppingRepository(db: db, aiClassifier: fakeAi);
          final listId = (await repo.watchLists().first).first.id;
          final now = DateTime(2026, 12, 2);

          // Seed learned items directly in Drift.
          await db.batch((b) {
            b.insertAll(db.localLearnedItems, [
              LocalLearnedItemsCompanion.insert(
                normalizedName: 'papa',
                displayName: const Value('Papa'),
                preferredStore: 'Supermercado',
                preferredAisle: 'Verdulería y Frutería',
                useCount: const Value(3),
                updatedAt: now,
              ),
              LocalLearnedItemsCompanion.insert(
                normalizedName: 'leche',
                displayName: const Value('Leche'),
                preferredStore: 'Supermercado',
                preferredAisle: 'Lácteos y Refrigerados',
                useCount: const Value(2),
                updatedAt: now,
              ),
              LocalLearnedItemsCompanion.insert(
                normalizedName: 'yerba',
                displayName: const Value('Yerba'),
                preferredStore: 'Supermercado',
                preferredAisle: 'Almacén',
                useCount: const Value(4),
                updatedAt: now,
              ),
            ]);
          });

          // Simulate Free user who already exhausted 3/3 daily AI uses today.
          final todayKey = ShoppingRepository.formatLocalDate(DateTime.now());
          await (db.update(
            db.localPreferences,
          )..where((t) => t.id.equals(1))).write(
            LocalPreferencesCompanion(
              dailyAiCount: const Value(3),
              lastAiDate: Value(todayKey),
            ),
          );

          // Multi-line + comma input with plural "papas" resolves 100% locally!
          final outcome = await repo.addItemsFromInput(
            listId: listId,
            rawInput: '2 kg de papas\n1 l leche, 1 kg yerba',
            isOnline: true,
          );

          expect(outcome.addedCount, 3);
          expect(outcome.fromLocalCount, 3);
          expect(outcome.fromAiCount, 0);
          expect(fakeAi.callCount, 0);

          final prefs = await repo.watchPreferences().first;
          expect(prefs.dailyAiCount, 3);

          final items = await repo.watchItemsForList(listId).first;
          expect(items, hasLength(3));
          expect(
            items.any(
              (i) =>
                  i.cleanName == 'Papas' &&
                  i.quantity == 2.0 &&
                  i.unit == 'kg' &&
                  i.aisleName == 'Verdulería y Frutería',
            ),
            isTrue,
          );
        },
      );

      test(
        'in mixed known + complex/unknown multi-line input, resolves known locally and sends ONLY unknown to AI',
        () async {
          final db = AppDatabase(NativeDatabase.memory());
          addTearDown(db.close);
          final fakeAi = _RecordingAiClassifier();
          final repo = ShoppingRepository(db: db, aiClassifier: fakeAi);
          final listId = (await repo.watchLists().first).first.id;
          final now = DateTime(2026, 12, 2);

          await db.batch((b) {
            b.insertAll(db.localLearnedItems, [
              LocalLearnedItemsCompanion.insert(
                normalizedName: 'papa',
                displayName: const Value('Papa'),
                preferredStore: 'Supermercado',
                preferredAisle: 'Verdulería y Frutería',
                updatedAt: now,
              ),
              LocalLearnedItemsCompanion.insert(
                normalizedName: 'leche',
                displayName: const Value('Leche'),
                preferredStore: 'Supermercado',
                preferredAisle: 'Lácteos y Refrigerados',
                updatedAt: now,
              ),
            ]);
          });

          final mixedOutcome = await repo.addItemsFromInput(
            listId: listId,
            rawInput: '2 kg de papa\n1 l leche\nalgo para destapar cañerías',
            isOnline: true,
          );

          expect(mixedOutcome.fromLocalCount, 2);
          expect(mixedOutcome.fromAiCount, 1);
          expect(fakeAi.callCount, 1);
          expect(
            fakeAi.sentTexts.single.toLowerCase(),
            contains('destapar cañerías'),
          );
          expect(
            fakeAi.sentTexts.single.toLowerCase(),
            isNot(contains('papa')),
          );
          expect(
            fakeAi.sentTexts.single.toLowerCase(),
            isNot(contains('leche')),
          );
        },
      );
    },
  );
}
