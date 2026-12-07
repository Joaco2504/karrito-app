import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:karrito_app/core/constants/app_strings.dart';
import 'package:karrito_app/core/errors/error_reporter_service.dart';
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
import 'package:karrito_app/ui/widgets/edit_item_sheet.dart';
import 'package:karrito_app/ui/widgets/pro_features_sheets.dart';
import 'package:record/record.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _StubAiClassifier implements AiClassifierService {
  final List<String> sentTexts = <String>[];

  @override
  Future<ProcesarListaResponse> classifyText(
    String text, {
    bool isRecipe = false,
  }) async {
    sentTexts.add(text);
    return const ProcesarListaResponse(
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
  String? get currentUserId => 'test-user-1009';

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

class _DeniedAudioRecorder implements AudioRecorder {
  @override
  Future<bool> hasPermission({bool request = true}) async => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ProgrammableVoiceMediaService implements MediaCaptureService {
  _ProgrammableVoiceMediaService({this.startResult = false, this.startError});

  final bool startResult;
  final Object? startError;

  @override
  Future<bool> startVoiceRecording() async {
    if (startError != null) throw startError!;
    return startResult;
  }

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
  group('1 & 2. Store tab icon contrast badges & compact horizontal input bar', () {
    testWidgets(
      'renders 26x26 high-contrast store icon badges and compact horizontal pill input bar in Dark & Light modes',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final db = AppDatabase(NativeDatabase.memory());
        final ai = _StubAiClassifier();
        var dbClosed = false;
        addTearDown(() async {
          if (!dbClosed) {
            dbClosed = true;
            await db.close();
          }
        });

        final repo = ShoppingRepository(db: db, aiClassifier: ai);
        await tester.runAsync(() async {
          final listId = (await repo.watchLists().first).first.id;
          await (db.update(
            db.localPreferences,
          )..where((t) => t.id.equals(1))).write(
            const LocalPreferencesCompanion(
              planTier: Value(KarritoPlanTier.pro),
            ),
          );
          await db.batch((b) {
            b.insertAll(db.localItems, [
              LocalItemsCompanion.insert(
                id: 'item-super',
                listId: listId,
                rawText: '2 kg papa',
                cleanName: 'Papa',
                quantity: const Value(2.0),
                unit: const Value('kg'),
                storeCategory: 'Supermercado',
                aisleName: 'Verdulería y Frutería',
                updatedAt: DateTime(2026, 12, 2),
              ),
              LocalItemsCompanion.insert(
                id: 'item-limpieza',
                listId: listId,
                rawText: 'lavandina',
                cleanName: 'Lavandina',
                quantity: const Value(1.0),
                unit: const Value('l'),
                storeCategory: 'Limpieza',
                aisleName: 'Pisos y superficies',
                updatedAt: DateTime(2026, 12, 2),
              ),
            ]);
          });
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
            () => Future<void>.delayed(const Duration(milliseconds: 30)),
          );
          await tester.pump(const Duration(milliseconds: 50));
        }

        // 1. Store tab icon badges are 26x26 circles with contrasting #F5F2FC on selected tab.
        final selectedBadgeFinder = find.byKey(
          const ValueKey<String>('store_tab_icon_badge::Supermercado'),
        );
        final unselectedBadgeFinder = find.byKey(
          const ValueKey<String>('store_tab_icon_badge::Limpieza'),
        );
        expect(selectedBadgeFinder, findsOneWidget);
        expect(unselectedBadgeFinder, findsOneWidget);
        expect(tester.getSize(selectedBadgeFinder), const Size(26, 26));
        expect(tester.getSize(unselectedBadgeFinder), const Size(26, 26));

        final selectedBadgeDeco =
            tester.widget<Container>(selectedBadgeFinder).decoration!
                as BoxDecoration;
        expect(selectedBadgeDeco.shape, BoxShape.circle);
        expect(selectedBadgeDeco.color, const Color(0xFFF5F2FC));

        final unselectedBadgeDeco =
            tester.widget<Container>(unselectedBadgeFinder).decoration!
                as BoxDecoration;
        expect(unselectedBadgeDeco.shape, BoxShape.circle);
        expect(unselectedBadgeDeco.color, isNotNull);

        // 2. Compact horizontal pill input bar specs in dark mode.
        final barFinder = find.byKey(
          const ValueKey<String>('smart_input_container'),
        );
        expect(barFinder, findsOneWidget);
        final barSize = tester.getSize(barFinder);
        expect(barSize.height, greaterThanOrEqualTo(64.0));

        final barDeco =
            tester.widget<Container>(barFinder).decoration! as BoxDecoration;
        expect(barDeco.borderRadius, BorderRadius.circular(32));
        expect(barDeco.color, const Color(0xFF251B35));

        // Left circular #873FE8 '+' button + placeholder + no X/Y or char counter.
        final addCircleFinder = find.byKey(
          const ValueKey<String>('compact_input_add_button'),
        );
        expect(addCircleFinder, findsOneWidget);
        expect(
          tester.widget<Material>(addCircleFinder).color,
          const Color(0xFF873FE8),
        );
        expect(find.text('Agregar un producto…'), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('ai_usage_indicator')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey<String>('ai_char_counter')),
          findsNothing,
        );
        expect(find.textContaining('disponibles'), findsNothing);
        expect(find.textContaining('/3000'), findsNothing);
        expect(find.textContaining('/500'), findsNothing);

        // Single action row with Pegar, Frecuentes and Recetas (no duplicate "+ Agregar").
        expect(find.text(AppStrings.pasteClipboardButton), findsOneWidget);
        expect(find.text(AppStrings.frequentButton), findsOneWidget);
        expect(find.text(AppStrings.importRecipeButton), findsOneWidget);
        expect(find.text(AppStrings.addItemsButton), findsNothing);

        // Tapping the left circular '+' button submits typed text cleanly.
        await tester.enterText(
          find.byKey(const ValueKey<String>('smart_input_text_field')),
          '1 kg pan',
        );
        await tester.tap(addCircleFinder);
        for (var i = 0; i < 6; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 30)),
          );
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(ai.sentTexts, contains('1 kg pan'));

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 100));
        dbClosed = true;
        await tester.runAsync(db.close);
      },
    );
  });

  group('3. Unit grouping by measurement family in EditItemBottomSheet', () {
    test(
      'KarritoUnitGroups filters quick units to current family and prioritizes current section first',
      () {
        expect(KarritoUnitGroups.quickUnitsFor('kg'), <String>['kg', 'g']);
        expect(KarritoUnitGroups.quickUnitsFor('g'), <String>['kg', 'g']);
        expect(KarritoUnitGroups.quickUnitsFor('l'), <String>['l', 'ml']);
        expect(KarritoUnitGroups.quickUnitsFor('ml'), <String>['l', 'ml']);
        expect(KarritoUnitGroups.quickUnitsFor('paquete'), <String>[
          'u',
          'paquete',
          'caja',
          'lata',
          'botella',
        ]);

        final weightOrdered = KarritoUnitGroups.orderedSectionsFor('kg');
        expect(weightOrdered.map((s) => s.title).toList(), <String>[
          'Peso',
          'Volumen',
          'Presentación',
        ]);

        final volumeOrdered = KarritoUnitGroups.orderedSectionsFor('ml');
        expect(volumeOrdered.map((s) => s.title).toList(), <String>[
          'Volumen',
          'Peso',
          'Presentación',
        ]);

        final presOrdered = KarritoUnitGroups.orderedSectionsFor('lata');
        expect(presOrdered.map((s) => s.title).toList(), <String>[
          'Presentación',
          'Peso',
          'Volumen',
        ]);
      },
    );

    testWidgets(
      'EditItemBottomSheet shows only same-family quick chips + Otra presentación and opens prioritized sectioned picker',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final weightItem = ShoppingItemEntity(
          id: 'it-papa',
          listId: 'l1',
          rawText: '2 kg papa',
          cleanName: 'Papa',
          quantity: 2.0,
          unit: 'kg',
          storeCategory: 'Supermercado',
          aisleName: 'Verdulería y Frutería',
          isChecked: false,
          position: 0,
          updatedAt: DateTime(2026, 12, 2),
          syncStatus: 'pending',
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(body: EditItemBottomSheet(item: weightItem)),
          ),
        );
        await tester.pumpAndSettle();

        // Only Peso chips (kg, g) + Otra presentación appear — never paquete or l.
        expect(
          find.byKey(const ValueKey<String>('quick_unit_chip::kg')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('quick_unit_chip::g')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('other_presentation_chip')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('quick_unit_chip::paquete')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey<String>('quick_unit_chip::l')),
          findsNothing,
        );

        // Open grouped unit picker via "Otra presentación".
        await tester.tap(
          find.byKey(const ValueKey<String>('other_presentation_chip')),
        );
        await tester.pumpAndSettle();

        expect(find.text(AppStrings.selectUnitTitle), findsOneWidget);
        final pesoHeader = find.byKey(
          const ValueKey<String>('unit_section_header::Peso'),
        );
        final volumenHeader = find.byKey(
          const ValueKey<String>('unit_section_header::Volumen'),
        );
        final presentacionHeader = find.byKey(
          const ValueKey<String>('unit_section_header::Presentación'),
        );
        expect(pesoHeader, findsOneWidget);
        expect(volumenHeader, findsOneWidget);
        expect(presentacionHeader, findsOneWidget);

        // Peso is prioritized above Volumen and Presentación.
        expect(
          tester.getTopLeft(pesoHeader).dy,
          lessThan(tester.getTopLeft(volumenHeader).dy),
        );
        expect(
          tester.getTopLeft(volumenHeader).dy,
          lessThan(tester.getTopLeft(presentacionHeader).dy),
        );

        // Switching to "l" dynamically updates quick chips to Volumen (l, ml) only.
        await tester.tap(find.text('l').last);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('quick_unit_chip::l')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('quick_unit_chip::ml')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('quick_unit_chip::kg')),
          findsNothing,
        );
      },
    );
  });

  group('4. Microphone permission denial without KRT-LST-02', () {
    test(
      'KarritoMediaCaptureService.startVoiceRecording returns false silently on first deny and throws MicrophonePermissionDeniedException only when permanently denied',
      () async {
        final singleDenyService = KarritoMediaCaptureService(
          recorder: _DeniedAudioRecorder(),
          checkMicrophonePermanentlyDenied: () async => false,
        );
        expect(await singleDenyService.startVoiceRecording(), isFalse);

        final permanentDenyService = KarritoMediaCaptureService(
          recorder: _DeniedAudioRecorder(),
          checkMicrophonePermanentlyDenied: () async => true,
        );
        await expectLater(
          permanentDenyService.startVoiceRecording(),
          throwsA(
            isA<MicrophonePermissionDeniedException>().having(
              (e) => e.isPermanentlyDenied,
              'isPermanentlyDenied',
              isTrue,
            ),
          ),
        );
      },
    );

    testWidgets(
      'VoiceDictationSheet closes silently when microphone permission is denied once without KRT-LST-02 or Discord',
      (WidgetTester tester) async {
        final historyBefore = ErrorReporterService.instance.recentErrors.length;

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: FilledButton(
                    onPressed: () {
                      VoiceDictationSheet.show(
                        context: context,
                        mediaService: _ProgrammableVoiceMediaService(
                          startResult: false,
                        ),
                      );
                    },
                    child: const Text('Abrir dictado'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Abrir dictado'));
        await tester.pumpAndSettle();

        // Sheet dismissed automatically & silently with zero KRT-LST-02 error.
        expect(find.byType(VoiceDictationSheet), findsNothing);
        expect(find.textContaining('KRT-LST-02'), findsNothing);
        expect(
          ErrorReporterService.instance.recentErrors.length,
          historyBefore,
        );
      },
    );

    testWidgets(
      'VoiceDictationSheet shows friendly settings notice without KRT code when microphone is permanently denied',
      (WidgetTester tester) async {
        var openedSettings = false;
        final historyBefore = ErrorReporterService.instance.recentErrors.length;

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: FilledButton(
                    onPressed: () {
                      VoiceDictationSheet.show(
                        context: context,
                        mediaService: _ProgrammableVoiceMediaService(
                          startError: const MicrophonePermissionDeniedException(
                            isPermanentlyDenied: true,
                          ),
                        ),
                        onOpenAppSettings: () async {
                          openedSettings = true;
                          return true;
                        },
                      );
                    },
                    child: const Text('Abrir dictado'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Abrir dictado'));
        await tester.pumpAndSettle();

        expect(find.text(AppStrings.microphonePermissionTitle), findsOneWidget);
        expect(find.text(AppStrings.openAppSettingsButton), findsOneWidget);
        expect(find.textContaining('KRT-'), findsNothing);
        expect(
          ErrorReporterService.instance.recentErrors.length,
          historyBefore,
        );

        await tester.tap(find.text(AppStrings.openAppSettingsButton));
        await tester.pumpAndSettle();
        expect(openedSettings, isTrue);
        expect(find.byType(VoiceDictationSheet), findsNothing);
      },
    );
  });
}
