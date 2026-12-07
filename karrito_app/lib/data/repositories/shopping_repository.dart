import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../core/config/monetization_config.dart';
import '../../core/constants/app_strings.dart';
import '../../core/constants/store_hierarchy.dart';
import '../../domain/services/item_text_parser.dart';
import '../../domain/services/quantity_fraction_helper.dart';
import '../../domain/services/recipe_package_normalizer.dart';
import '../local/app_database.dart';
import '../models/procesar_lista_response.dart';
import '../services/ai_classifier_service.dart';
import '../services/subscription_service.dart';

class ShoppingActionException implements Exception {
  const ShoppingActionException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Snapshot del consumo diario de IA y los topes activos del plan actual.
class AiUsageSnapshot {
  const AiUsageSnapshot({
    required this.planTier,
    required this.dateKey,
    required this.usedToday,
    required this.dailyLimit,
    required this.maxChars,
  });

  final String planTier;
  final String dateKey;
  final int usedToday;
  final int dailyLimit;
  final int maxChars;

  int get remainingToday => (dailyLimit - usedToday).clamp(0, dailyLimit);

  bool get isLimitReached => usedToday >= dailyLimit;

  bool get canUpgrade => !KarritoPlanTier.isPro(planTier);

  String get planDisplayName => MonetizationConfig.planDisplayName(planTier);
}

class AddItemsOutcome {
  const AddItemsOutcome({
    required this.addedCount,
    required this.fromLocalCount,
    required this.fromAiCount,
    required this.savedOfflineCount,
    this.quotaInfo,
  });

  final int addedCount;
  final int fromLocalCount;
  final int fromAiCount;
  final int savedOfflineCount;
  final AiQuotaInfo? quotaInfo;
}

class ShoppingRepository {
  ShoppingRepository({
    required this._db,
    required this._aiClassifier,
    Uuid? uuid,
    DateTime Function()? clock,
  }) : _uuid = uuid ?? const Uuid(),
       _clock = clock ?? DateTime.now;

  final AppDatabase _db;
  final AiClassifierService _aiClassifier;
  final Uuid _uuid;
  final DateTime Function() _clock;

  bool _isReprocessing = false;

  /// Formatea una fecha local en formato ISO corto `YYYY-MM-DD`.
  static String formatLocalDate(DateTime dateTime) {
    final local = dateTime.toLocal();
    final y = local.year.toString().padLeft(4, '0');
    final m = local.month.toString().padLeft(2, '0');
    final d = local.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  /// Resuelve el consumo de IA del día actual y los topes del plan a partir
  /// de las preferencias guardadas localmente.
  static AiUsageSnapshot resolveAiUsageSnapshot(
    UserPreferencesEntity? prefs, {
    DateTime? now,
  }) {
    final today = formatLocalDate(now ?? DateTime.now());
    final planTier = prefs?.planTier ?? KarritoPlanTier.free;
    final limits = MonetizationConfig.aiLimitsForPlan(
      planTier,
      freeDailyOverride: prefs?.freeDailyAiLimit,
      basicDailyOverride: prefs?.basicDailyAiLimit,
      proDailyOverride: prefs?.proDailyAiLimit,
      freeMaxCharsOverride: prefs?.freeMaxAiChars,
      basicMaxCharsOverride: prefs?.basicMaxAiChars,
      proMaxCharsOverride: prefs?.proMaxAiChars,
    );
    final usedToday = (prefs != null && prefs.lastAiDate == today)
        ? prefs.dailyAiCount
        : 0;
    return AiUsageSnapshot(
      planTier: planTier,
      dateKey: today,
      usedToday: usedToday < 0 ? 0 : usedToday,
      dailyLimit: limits.dailyUses,
      maxChars: limits.maxChars,
    );
  }

  Future<AiUsageSnapshot> getAiUsageSnapshot() async {
    final prefs = await (_db.select(
      _db.localPreferences,
    )..where((t) => t.id.equals(1))).getSingleOrNull();
    return resolveAiUsageSnapshot(prefs, now: _clock());
  }

  Future<AiUsageSnapshot> _assertAiAllowed({String? textToClassify}) async {
    final snapshot = await getAiUsageSnapshot();
    final trimmed = textToClassify?.trim();
    if (trimmed != null && trimmed.length > snapshot.maxChars) {
      throw AiCharacterLimitExceededException(
        userMessage: AppStrings.aiCharLimitDialogBody(
          maxChars: snapshot.maxChars,
          actualChars: trimmed.length,
          planName: snapshot.planDisplayName,
          canUpgrade: snapshot.canUpgrade,
        ),
        maxChars: snapshot.maxChars,
        actualChars: trimmed.length,
        planTier: snapshot.planTier,
      );
    }
    if (snapshot.isLimitReached) {
      throw AiQuotaExceededException(
        AppStrings.aiLimitDialogBody(
          limit: snapshot.dailyLimit,
          planName: snapshot.planDisplayName,
          canUpgrade: snapshot.canUpgrade,
        ),
        snapshot.dailyLimit,
        snapshot.usedToday,
        snapshot.planTier,
      );
    }
    return snapshot;
  }

  Future<void> _recordAiUsage({int? serverCount}) async {
    final today = formatLocalDate(_clock());
    final prefs = await (_db.select(
      _db.localPreferences,
    )..where((t) => t.id.equals(1))).getSingleOrNull();
    final currentToday = (prefs != null && prefs.lastAiDate == today)
        ? prefs.dailyAiCount
        : 0;
    final incremented = currentToday + 1;
    final nextCount = (serverCount != null && serverCount > incremented)
        ? serverCount
        : incremented;
    await _db
        .into(_db.localPreferences)
        .insertOnConflictUpdate(
          LocalPreferencesCompanion(
            id: const Value(1),
            dailyAiCount: Value(nextCount),
            lastAiDate: Value(today),
          ),
        );
  }

  Future<void> _syncQuotaFromExceededError(AiQuotaExceededException e) async {
    final used = e.usedToday ?? e.dailyLimit;
    if (used == null || used <= 0) return;
    final today = formatLocalDate(_clock());
    final prefs = await (_db.select(
      _db.localPreferences,
    )..where((t) => t.id.equals(1))).getSingleOrNull();
    final currentToday = (prefs != null && prefs.lastAiDate == today)
        ? prefs.dailyAiCount
        : 0;
    if (used > currentToday || prefs?.lastAiDate != today) {
      await _db
          .into(_db.localPreferences)
          .insertOnConflictUpdate(
            LocalPreferencesCompanion(
              id: const Value(1),
              dailyAiCount: Value(used > currentToday ? used : currentToday),
              lastAiDate: Value(today),
            ),
          );
    }
  }

  // ---------------------------------------------------------------------------
  // Streams & Queries
  // ---------------------------------------------------------------------------

  Stream<UserPreferencesEntity> watchPreferences() {
    final query = _db.select(_db.localPreferences)
      ..where((t) => t.id.equals(1));
    return query.watchSingleOrNull().map(
      (row) =>
          row ??
          const UserPreferencesEntity(
            id: 1,
            city: StoreHierarchy.defaultCity,
            themeMode: 'system',
            onboardingCompleted: false,
            keepScreenOn: true,
            soundEnabled: true,
            vibrationEnabled: true,
            remindersEnabled: false,
            enterKeySubmits: true,
            avatarChoice: 'avatar_1',
            planTier: 'free',
            freeMaxLists: 3,
            basicMaxLists: 10,
            proMaxLists: 999,
            dailyAiCount: 0,
            freeDailyAiLimit: MonetizationConfig.freeDailyAiUses,
            basicDailyAiLimit: MonetizationConfig.basicDailyAiUses,
            proDailyAiLimit: MonetizationConfig.proDailyAiUses,
            freeMaxAiChars: MonetizationConfig.freeMaxAiChars,
            basicMaxAiChars: MonetizationConfig.basicMaxAiChars,
            proMaxAiChars: MonetizationConfig.proMaxAiChars,
          ),
    );
  }

  Stream<List<ExpenseHistoryEntity>> watchExpenseHistory() {
    final query = _db.select(_db.localExpenseHistory)
      ..orderBy([
        (t) => OrderingTerm(expression: t.recordedAt, mode: OrderingMode.desc),
      ]);
    return query.watch();
  }

  Stream<List<ShoppingListEntity>> watchLists() {
    final query = _db.select(_db.localLists)
      ..orderBy([
        (t) => OrderingTerm(expression: t.createdAt, mode: OrderingMode.asc),
      ]);
    return query.watch();
  }

  Stream<List<ShoppingItemEntity>> watchItemsForList(String listId) {
    final query = _db.select(_db.localItems)
      ..where((t) => t.listId.equals(listId))
      ..orderBy([
        (t) => OrderingTerm(expression: t.isChecked, mode: OrderingMode.asc),
        (t) => OrderingTerm(expression: t.position, mode: OrderingMode.asc),
        (t) => OrderingTerm(expression: t.updatedAt, mode: OrderingMode.asc),
      ]);
    return query.watch();
  }

  Future<List<ShoppingItemEntity>> getItemsForList(String listId) {
    final query = _db.select(_db.localItems)
      ..where((t) => t.listId.equals(listId))
      ..orderBy([
        (t) => OrderingTerm(expression: t.isChecked, mode: OrderingMode.asc),
        (t) => OrderingTerm(expression: t.position, mode: OrderingMode.asc),
        (t) => OrderingTerm(expression: t.updatedAt, mode: OrderingMode.asc),
      ]);
    return query.get();
  }

  Stream<Map<(String, String), int>> watchAisleOrderMap() {
    return _db.select(_db.localAisleOrder).watch().map((rows) {
      return <(String, String), int>{
        for (final row in rows)
          (row.storeCategory, row.aisleName): row.sortOrder,
      };
    });
  }

  Future<Map<(String, String), int>> getAisleOrderMap() async {
    final rows = await _db.select(_db.localAisleOrder).get();
    return <(String, String), int>{
      for (final row in rows) (row.storeCategory, row.aisleName): row.sortOrder,
    };
  }

  Stream<List<LearnedItemEntity>> watchLearnedItems() {
    final query = _db.select(_db.localLearnedItems)
      ..orderBy([
        (t) => OrderingTerm(expression: t.useCount, mode: OrderingMode.desc),
        (t) => OrderingTerm(expression: t.updatedAt, mode: OrderingMode.desc),
      ]);
    return query.watch();
  }

  Stream<int> watchPendingAiCount(String listId) {
    final query = _db.select(_db.localItems)
      ..where(
        (t) => t.listId.equals(listId) & t.syncStatus.equals('pending_ai'),
      );
    return query.watch().map((rows) => rows.length);
  }

  // ---------------------------------------------------------------------------
  // Lists CRUD (Max 3 owned lists in free mode)
  // ---------------------------------------------------------------------------

  Future<String> createList(
    String rawTitle, {
    String? ownerId,
    int? maxActiveLists,
  }) async {
    final title = ItemTextParser.toSentenceCase(rawTitle);
    if (title.isEmpty) {
      throw const ShoppingActionException(AppStrings.invalidListNameError);
    }

    final existing = await _db.select(_db.localLists).get();
    final ownedCount = existing.where((l) => !l.isJoinedRemote).length;
    final effectiveLimit =
        maxActiveLists ?? StoreHierarchy.maxActiveListsPhase2;
    if (ownedCount >= effectiveLimit) {
      throw ShoppingActionException(
        AppStrings.maxListsReachedForLimit(effectiveLimit),
      );
    }

    final id = _uuid.v4();
    final now = DateTime.now();
    await _db
        .into(_db.localLists)
        .insert(
          LocalListsCompanion.insert(
            id: id,
            title: title,
            ownerId: Value(ownerId),
            createdAt: now,
            updatedAt: now,
            syncStatus: const Value('pending'),
          ),
        );
    return id;
  }

  Future<void> renameList(String listId, String rawTitle) async {
    final title = ItemTextParser.toSentenceCase(rawTitle);
    if (title.isEmpty) {
      throw const ShoppingActionException(AppStrings.invalidListNameError);
    }

    await (_db.update(_db.localLists)..where((t) => t.id.equals(listId))).write(
      LocalListsCompanion(
        title: Value(title),
        updatedAt: Value(DateTime.now()),
        syncStatus: const Value('pending'),
      ),
    );
  }

  Future<void> deleteList(String listId) async {
    final existing = await _db.select(_db.localLists).get();
    if (existing.length <= 1) {
      throw const ShoppingActionException(AppStrings.cannotDeleteLastList);
    }

    ShoppingListEntity? target;
    for (final list in existing) {
      if (list.id == listId) {
        target = list;
        break;
      }
    }

    await _db.transaction(() async {
      if (target != null) {
        await _db
            .into(_db.localPendingDeletions)
            .insert(
              LocalPendingDeletionsCompanion.insert(
                id: _uuid.v4(),
                entityType: 'list',
                entityKey: listId,
                isLeaveOnly: Value(target.isJoinedRemote),
                deletedAt: DateTime.now(),
              ),
            );
      }
      await (_db.delete(
        _db.localLists,
      )..where((t) => t.id.equals(listId))).go();
    });
  }

  /// Unlinks the current user from a remote shared list (`isJoinedRemote`) and
  /// removes the local copy. If it was the only local list, creates a fresh
  /// personal list so the app always keeps an active list.
  Future<String?> leaveSharedList(String listId) async {
    final existing = await _db.select(_db.localLists).get();
    ShoppingListEntity? target;
    for (final list in existing) {
      if (list.id == listId) {
        target = list;
        break;
      }
    }
    if (target == null) return null;

    String? replacementListId;
    await _db.transaction(() async {
      await _db
          .into(_db.localPendingDeletions)
          .insert(
            LocalPendingDeletionsCompanion.insert(
              id: _uuid.v4(),
              entityType: 'list',
              entityKey: listId,
              isLeaveOnly: const Value(true),
              deletedAt: DateTime.now(),
            ),
          );
      await (_db.delete(
        _db.localLists,
      )..where((t) => t.id.equals(listId))).go();

      if (existing.length <= 1) {
        final now = DateTime.now();
        final freshId = _uuid.v4();
        replacementListId = freshId;
        await _db
            .into(_db.localLists)
            .insert(
              LocalListsCompanion.insert(
                id: freshId,
                title: 'Mi lista',
                createdAt: now,
                updatedAt: now,
                syncStatus: const Value('pending'),
              ),
            );
      }
    });
    return replacementListId;
  }

  // ---------------------------------------------------------------------------
  // Aisle Ordering & Frequent Items
  // ---------------------------------------------------------------------------

  Future<List<String>> getAislesForStore(String storeCategory) async {
    final normalizedStore = StoreHierarchy.normalizeStore(storeCategory);
    final orderRows = await (_db.select(
      _db.localAisleOrder,
    )..where((t) => t.storeCategory.equals(normalizedStore))).get();
    final itemRows = await (_db.select(
      _db.localItems,
    )..where((t) => t.storeCategory.equals(normalizedStore))).get();

    final orderMap = <String, int>{
      for (final row in orderRows) row.aisleName: row.sortOrder,
    };

    final candidates = <String>{
      ...(StoreHierarchy.storeAisles[normalizedStore] ?? const <String>[]),
      ...orderRows.map((r) => r.aisleName),
      ...itemRows.map((r) => r.aisleName),
    }..remove(StoreHierarchy.offlinePendingAisle);

    final sorted = candidates.toList()
      ..sort((a, b) {
        final orderA = orderMap[a] ?? 500;
        final orderB = orderMap[b] ?? 500;
        if (orderA != orderB) return orderA.compareTo(orderB);
        return a.compareTo(b);
      });

    return sorted;
  }

  Future<void> saveAisleOrder({
    required String storeCategory,
    required List<String> orderedAisles,
  }) async {
    final normalizedStore = StoreHierarchy.normalizeStore(storeCategory);
    final now = DateTime.now();

    await _db.transaction(() async {
      for (var i = 0; i < orderedAisles.length; i++) {
        final aisle = orderedAisles[i];
        await _db
            .into(_db.localAisleOrder)
            .insertOnConflictUpdate(
              LocalAisleOrderCompanion.insert(
                storeCategory: normalizedStore,
                aisleName: aisle,
                sortOrder: (i + 1) * 10,
                updatedAt: Value(now),
                syncStatus: const Value('pending'),
              ),
            );
      }
    });
  }

  /// Adds a frequent product directly from `local_learned_items` into the
  /// active list with zero Gemini / `procesar-lista` API usage.
  Future<String> addLearnedItemToList({
    required String listId,
    required LearnedItemEntity learnedItem,
  }) async {
    final displayTitle = (learnedItem.displayName?.trim().isNotEmpty ?? false)
        ? learnedItem.displayName!.trim()
        : ItemTextParser.toSentenceCase(learnedItem.normalizedName);
    final effectiveBrand =
        StoreHierarchy.supportsManualBrandField(
          storeCategory: learnedItem.preferredStore,
          aisleName: learnedItem.preferredAisle,
        )
        ? learnedItem.brand
        : null;
    final now = DateTime.now();

    await _db.transaction(() async {
      final nextPos = await _nextPosition(listId);
      await _db
          .into(_db.localItems)
          .insert(
            LocalItemsCompanion.insert(
              id: _uuid.v4(),
              listId: listId,
              rawText: displayTitle,
              cleanName: displayTitle,
              brand: Value<String?>(effectiveBrand),
              quantity: const Value(1.0),
              unit: const Value('u'),
              storeCategory: learnedItem.preferredStore,
              aisleName: learnedItem.preferredAisle,
              isChecked: const Value(false),
              position: Value(nextPos),
              updatedAt: now,
              syncStatus: const Value('pending'),
            ),
          );

      await (_db.update(_db.localLearnedItems)
            ..where((t) => t.normalizedName.equals(learnedItem.normalizedName)))
          .write(
            LocalLearnedItemsCompanion(
              useCount: Value(learnedItem.useCount + 1),
              updatedAt: Value(now),
              syncStatus: const Value('pending'),
            ),
          );

      await _touchList(listId, now);
    });

    return displayTitle;
  }

  Future<void> removeLearnedItem(String normalizedName) async {
    await _db.transaction(() async {
      await (_db.delete(
        _db.localLearnedItems,
      )..where((t) => t.normalizedName.equals(normalizedName))).go();

      await _db
          .into(_db.localPendingDeletions)
          .insert(
            LocalPendingDeletionsCompanion.insert(
              id: _uuid.v4(),
              entityType: 'learned',
              entityKey: normalizedName,
              deletedAt: DateTime.now(),
            ),
          );
    });
  }

  // ---------------------------------------------------------------------------
  // Smart Input + Learned Items Token-Saving + Offline Fallback
  // ---------------------------------------------------------------------------

  Future<AddItemsOutcome> addItemsFromInput({
    required String listId,
    required String rawInput,
    required bool isOnline,
  }) async {
    final parseResult = await ItemTextParser.parseInputAsync(rawInput);
    if (parseResult.originalText.isEmpty) {
      throw const ShoppingActionException(AppStrings.emptyInputError);
    }

    var localAdded = 0;
    var aiAdded = 0;
    var offlineAdded = 0;
    AiQuotaInfo? quotaInfo;
    String? textForAi;
    var candidatesForOffline = parseResult.candidates;

    if (parseResult.candidates.isNotEmpty) {
      final lookupKeys = <String>{};
      for (final candidate in parseResult.candidates) {
        if (candidate.isComplex) continue;
        lookupKeys.addAll(
          ItemTextParser.lookupKeysForNormalizedName(candidate.normalizedName),
        );
      }

      final learnedRows = lookupKeys.isEmpty
          ? const <LearnedItemEntity>[]
          : await (_db.select(
              _db.localLearnedItems,
            )..where((t) => t.normalizedName.isIn(lookupKeys.toList()))).get();

      final learnedByKey = <String, LearnedItemEntity>{
        for (final row in learnedRows) row.normalizedName: row,
      };

      final matched = <(ParsedCandidate, LearnedItemEntity)>[];
      final unknown = <ParsedCandidate>[];

      for (final candidate in parseResult.candidates) {
        LearnedItemEntity? found;
        if (!candidate.isComplex) {
          for (final key in ItemTextParser.lookupKeysForNormalizedName(
            candidate.normalizedName,
          )) {
            final match = learnedByKey[key];
            if (match != null) {
              found = match;
              break;
            }
          }
        }
        if (found != null) {
          matched.add((candidate, found));
        } else {
          unknown.add(candidate);
        }
      }

      if (matched.isNotEmpty) {
        await _insertMatchedLocalItems(listId, matched);
        localAdded = matched.length;
      }

      if (unknown.isEmpty) {
        return AddItemsOutcome(
          addedCount: localAdded,
          fromLocalCount: localAdded,
          fromAiCount: 0,
          savedOfflineCount: 0,
        );
      }

      candidatesForOffline = unknown;
      textForAi =
          unknown.length == parseResult.candidates.length &&
              parseResult.isComplex
          ? parseResult.originalText
          : unknown.map((c) => c.rawText).join(', ');
    } else {
      textForAi = parseResult.originalText;
    }

    if (!isOnline) {
      offlineAdded = await _insertOfflinePendingItems(
        listId,
        candidatesForOffline.isEmpty
            ? <ParsedCandidate>[
                ItemTextParser.parseSingleSegment(parseResult.originalText),
              ]
            : candidatesForOffline,
      );
      return AddItemsOutcome(
        addedCount: localAdded + offlineAdded,
        fromLocalCount: localAdded,
        fromAiCount: 0,
        savedOfflineCount: offlineAdded,
      );
    }

    await _assertAiAllowed(textToClassify: textForAi);

    try {
      final response = await _aiClassifier.classifyText(textForAi);
      quotaInfo = response.quota;
      final normalizedItems = preserveExplicitFractions(
        preserveExplicitGrams(
          response.items,
          candidates: candidatesForOffline,
          rawText: textForAi,
        ),
        candidates: candidatesForOffline,
        rawText: textForAi,
      );
      if (normalizedItems.isNotEmpty) {
        await _recordAiUsage(serverCount: response.quota?.dailyAiCount);
      }
      aiAdded = await _insertAiItemsAndLearn(
        listId: listId,
        rawText: textForAi,
        items: normalizedItems,
      );
      return AddItemsOutcome(
        addedCount: localAdded + aiAdded,
        fromLocalCount: localAdded,
        fromAiCount: aiAdded,
        savedOfflineCount: 0,
        quotaInfo: quotaInfo,
      );
    } on AiQuotaExceededException catch (e) {
      await _syncQuotaFromExceededError(e);
      rethrow;
    } on AiOfflineOrNetworkException {
      offlineAdded = await _insertOfflinePendingItems(
        listId,
        candidatesForOffline.isEmpty
            ? <ParsedCandidate>[
                ItemTextParser.parseSingleSegment(parseResult.originalText),
              ]
            : candidatesForOffline,
      );
      return AddItemsOutcome(
        addedCount: localAdded + offlineAdded,
        fromLocalCount: localAdded,
        fromAiCount: 0,
        savedOfflineCount: offlineAdded,
      );
    }
  }

  /// Processes a Pro voice recording (M4A/AAC 48 kbps base64) via `procesar-lista`
  /// and inserts + learns all returned items in Drift.
  Future<AddItemsOutcome> addItemsFromAudio({
    required String listId,
    required String audioBase64,
    String mimeType = 'audio/m4a',
  }) async {
    await _assertAiAllowed();
    try {
      final response = await _aiClassifier.classifyAudio(
        audioBase64: audioBase64,
        mimeType: mimeType,
      );
      if (response.items.isNotEmpty) {
        await _recordAiUsage(serverCount: response.quota?.dailyAiCount);
      }
      final aiAdded = await _insertAiItemsAndLearn(
        listId: listId,
        rawText: 'Dictado por voz',
        items: response.items,
      );
      return AddItemsOutcome(
        addedCount: aiAdded,
        fromLocalCount: 0,
        fromAiCount: aiAdded,
        savedOfflineCount: 0,
        quotaInfo: response.quota,
      );
    } on AiQuotaExceededException catch (e) {
      await _syncQuotaFromExceededError(e);
      rethrow;
    }
  }

  /// Processes a Pro photo or WhatsApp screenshot (JPEG <= 1440 px, 82% quality)
  /// via `procesar-lista` and inserts + learns all returned items in Drift.
  Future<AddItemsOutcome> addItemsFromImage({
    required String listId,
    required String imageBase64,
    String mimeType = 'image/jpeg',
  }) async {
    await _assertAiAllowed();
    try {
      final response = await _aiClassifier.classifyImage(
        imageBase64: imageBase64,
        mimeType: mimeType,
      );
      if (response.items.isNotEmpty) {
        await _recordAiUsage(serverCount: response.quota?.dailyAiCount);
      }
      final aiAdded = await _insertAiItemsAndLearn(
        listId: listId,
        rawText: 'Lista escaneada por foto',
        items: response.items,
      );
      return AddItemsOutcome(
        addedCount: aiAdded,
        fromLocalCount: 0,
        fromAiCount: aiAdded,
        savedOfflineCount: 0,
        quotaInfo: response.quota,
      );
    } on AiQuotaExceededException catch (e) {
      await _syncQuotaFromExceededError(e);
      rethrow;
    }
  }

  /// Imports a recipe or hardware/DIY project text block (Pro feature).
  Future<AddItemsOutcome> importRecipeOrProject({
    required String listId,
    required String rawText,
    required bool isOnline,
  }) async {
    final normalizedItems = await previewRecipeFromText(
      rawText: rawText,
      isOnline: isOnline,
    );
    final aiAdded = await _insertAiItemsAndLearn(
      listId: listId,
      rawText: rawText.trim(),
      items: normalizedItems,
    );
    return AddItemsOutcome(
      addedCount: aiAdded,
      fromLocalCount: 0,
      fromAiCount: aiAdded,
      savedOfflineCount: 0,
    );
  }

  /// Calls `procesar-lista` with `is_recipe: true` and returns the normalized
  /// commercial-package ingredient preview so the user can pick which items to
  /// add before writing to Drift.
  Future<List<ProcessedAiItem>> previewRecipeFromText({
    required String rawText,
    required bool isOnline,
  }) async {
    final trimmed = rawText.trim();
    if (trimmed.isEmpty) {
      throw const ShoppingActionException(AppStrings.recipeEmptyError);
    }
    if (!isOnline) {
      throw const ShoppingActionException(AppStrings.proMediaOfflineError);
    }

    await _assertAiAllowed(textToClassify: trimmed);

    try {
      final response = await _aiClassifier.classifyText(
        trimmed,
        isRecipe: true,
      );
      if (response.items.isNotEmpty) {
        await _recordAiUsage(serverCount: response.quota?.dailyAiCount);
      }
      return RecipePackageNormalizer.normalizeRecipeItems(
        response.items,
        dishLabel: trimmed,
      );
    } on AiQuotaExceededException catch (e) {
      await _syncQuotaFromExceededError(e);
      rethrow;
    }
  }

  /// Calls `procesar-lista` with an uploaded recipe photo/screenshot
  /// (`is_recipe: true`, JPEG <= 1440 px 82%) and returns the normalized
  /// commercial-package ingredient preview.
  Future<List<ProcessedAiItem>> previewRecipeFromImage({
    required String imageBase64,
    String mimeType = 'image/jpeg',
    String? dishHint,
    required bool isOnline,
  }) async {
    if (!isOnline) {
      throw const ShoppingActionException(AppStrings.proMediaOfflineError);
    }

    await _assertAiAllowed(textToClassify: dishHint);

    try {
      final response = await _aiClassifier.classifyImage(
        imageBase64: imageBase64,
        mimeType: mimeType,
        isRecipe: true,
        textHint: dishHint,
      );
      if (response.items.isNotEmpty) {
        await _recordAiUsage(serverCount: response.quota?.dailyAiCount);
      }
      return RecipePackageNormalizer.normalizeRecipeItems(
        response.items,
        dishLabel: dishHint,
      );
    } on AiQuotaExceededException catch (e) {
      await _syncQuotaFromExceededError(e);
      rethrow;
    }
  }

  /// Persists the user-checked ingredients from the recipe preview into Drift
  /// (preserving each item's original recipe note and updating learned items).
  Future<int> addSelectedProcessedItems({
    required String listId,
    required List<ProcessedAiItem> items,
    String fallbackRawText = 'Receta importada',
  }) {
    return _insertAiItemsAndLearn(
      listId: listId,
      rawText: fallbackRawText,
      items: items,
    );
  }

  /// Conserva las cantidades expresadas en gramos (`100 grs`, `200 g`,
  /// `500 gr`) en listas comunes aunque la respuesta de IA las haya convertido
  /// a kilos decimales (`0.1 kg`, `0.2 kg`, `0.5 kg`).
  static List<ProcessedAiItem> preserveExplicitGrams(
    List<ProcessedAiItem> items, {
    required List<ParsedCandidate> candidates,
    required String rawText,
  }) {
    if (items.isEmpty) return items;

    final gramCandidates = candidates
        .where((c) => c.unit == 'g' && c.quantity > 0)
        .toList();
    final remainingGramMentions = ItemTextParser.extractExplicitGramQuantities(
      rawText,
    );
    if (gramCandidates.isEmpty && remainingGramMentions.isEmpty) {
      return items;
    }

    final usedCandidateIndices = <int>{};

    bool namesMatch(String aiNormalized, String candidateNormalized) {
      if (aiNormalized.isEmpty || candidateNormalized.isEmpty) return false;
      if (aiNormalized == candidateNormalized) return true;
      final aiKeys = ItemTextParser.lookupKeysForNormalizedName(aiNormalized);
      final candKeys = ItemTextParser.lookupKeysForNormalizedName(
        candidateNormalized,
      );
      if (aiKeys.any(candKeys.contains)) return true;
      if (aiNormalized.contains(candidateNormalized) ||
          candidateNormalized.contains(aiNormalized)) {
        return true;
      }
      return false;
    }

    void consumeMention(double grams) {
      final idx = remainingGramMentions.indexWhere(
        (val) => (val - grams).abs() < 0.5,
      );
      if (idx >= 0) {
        remainingGramMentions.removeAt(idx);
      }
    }

    // Consume gram mentions already respected by the server response.
    for (final item in items) {
      if (item.unit == 'g') {
        consumeMention(item.quantity);
      }
    }

    return items.map((item) {
      if (item.unit != 'kg' || item.quantity <= 0) {
        return item;
      }
      final asGrams = item.quantity * 1000.0;
      final aiNormalized = ItemTextParser.normalizeProductName(item.cleanName);

      // 1. Prefer matching an explicit gram candidate by name + equivalent weight.
      for (var i = 0; i < gramCandidates.length; i++) {
        if (usedCandidateIndices.contains(i)) continue;
        final candidate = gramCandidates[i];
        if ((candidate.quantity - asGrams).abs() < 0.5 &&
            namesMatch(aiNormalized, candidate.normalizedName)) {
          usedCandidateIndices.add(i);
          consumeMention(candidate.quantity);
          return ProcessedAiItem(
            cleanName: item.cleanName,
            quantity: candidate.quantity,
            unit: 'g',
            storeCategory: item.storeCategory,
            aisleName: item.aisleName,
            brand: item.brand,
            recipeNote: item.recipeNote,
          );
        }
      }

      // 2. Fallback for free-form text (e.g. "100 grs de jamón y 200 g de queso")
      // when the exact gram weight was explicitly written in rawText.
      final mentionIdx = remainingGramMentions.indexWhere(
        (grams) => (grams - asGrams).abs() < 0.5,
      );
      if (mentionIdx >= 0) {
        final matchedGrams = remainingGramMentions.removeAt(mentionIdx);
        return ProcessedAiItem(
          cleanName: item.cleanName,
          quantity: matchedGrams,
          unit: 'g',
          storeCategory: item.storeCategory,
          aisleName: item.aisleName,
          brand: item.brand,
          recipeNote: item.recipeNote,
        );
      }

      return item;
    }).toList();
  }

  /// Conserva la representación fraccionaria original escrita por el usuario
  /// (`1/2`, `1/4`, `3/4`, `1/3`, `2/3`, `1 1/2`, `1 1/4`, `1 3/4`, `2 1/2`,
  /// etc.) aunque la respuesta de IA solo haya devuelto el número decimal.
  static List<ProcessedAiItem> preserveExplicitFractions(
    List<ProcessedAiItem> items, {
    required List<ParsedCandidate> candidates,
    required String rawText,
  }) {
    if (items.isEmpty) return items;

    final fractionCandidates = candidates
        .where(
          (c) =>
              c.quantityDisplay != null && c.quantityDisplay!.trim().isNotEmpty,
        )
        .toList();
    final remainingMentions = QuantityFractionHelper.extractExplicitFractions(
      rawText,
    );
    if (fractionCandidates.isEmpty && remainingMentions.isEmpty) {
      return items;
    }

    final usedCandidateIndices = <int>{};

    bool namesMatch(String aiNormalized, String candidateNormalized) {
      if (aiNormalized.isEmpty || candidateNormalized.isEmpty) return false;
      if (aiNormalized == candidateNormalized) return true;
      final aiKeys = ItemTextParser.lookupKeysForNormalizedName(aiNormalized);
      final candKeys = ItemTextParser.lookupKeysForNormalizedName(
        candidateNormalized,
      );
      if (aiKeys.any(candKeys.contains)) return true;
      return aiNormalized.contains(candidateNormalized) ||
          candidateNormalized.contains(aiNormalized);
    }

    void consumeMention(double value) {
      final idx = remainingMentions.indexWhere(
        (m) => (m.value - value).abs() < 0.02,
      );
      if (idx >= 0) {
        remainingMentions.removeAt(idx);
      }
    }

    for (final item in items) {
      if (item.quantityDisplay != null &&
          item.quantityDisplay!.trim().isNotEmpty) {
        consumeMention(item.quantity);
      }
    }

    return items.map((item) {
      if (item.quantityDisplay != null &&
          item.quantityDisplay!.trim().isNotEmpty) {
        return item;
      }
      if (item.unit == 'g' || item.unit == 'ml') {
        return item;
      }

      final aiNormalized = ItemTextParser.normalizeProductName(item.cleanName);

      // 1. Prefer matching candidate by name + equivalent value.
      for (var i = 0; i < fractionCandidates.length; i++) {
        if (usedCandidateIndices.contains(i)) continue;
        final candidate = fractionCandidates[i];
        if ((candidate.quantity - item.quantity).abs() < 0.02 &&
            namesMatch(aiNormalized, candidate.normalizedName)) {
          usedCandidateIndices.add(i);
          consumeMention(candidate.quantity);
          return ProcessedAiItem(
            cleanName: item.cleanName,
            quantity: candidate.quantity,
            quantityDisplay: candidate.quantityDisplay,
            unit: item.unit,
            storeCategory: item.storeCategory,
            aisleName: item.aisleName,
            brand: item.brand,
            recipeNote: item.recipeNote,
          );
        }
      }

      // 2. Fallback for free-form text (e.g. "1/2 kg de tomate y 1 1/2 l de coca").
      final mentionIdx = remainingMentions.indexWhere((m) {
        if ((m.value - item.quantity).abs() >= 0.02) return false;
        if (m.rawUnit != null && m.rawUnit!.trim().isNotEmpty) {
          final normUnit = ItemTextParser.normalizeUnit(m.rawUnit);
          if (normUnit != item.unit) return false;
        }
        return true;
      });
      if (mentionIdx >= 0) {
        final matched = remainingMentions.removeAt(mentionIdx);
        return ProcessedAiItem(
          cleanName: item.cleanName,
          quantity: matched.value,
          quantityDisplay: matched.display,
          unit: item.unit,
          storeCategory: item.storeCategory,
          aisleName: item.aisleName,
          brand: item.brand,
          recipeNote: item.recipeNote,
        );
      }

      return item;
    }).toList();
  }

  /// Automatically reprocesses any items stored with `syncStatus == 'pending_ai'`
  /// when connectivity returns. Returns the number of resolved offline items.
  Future<int> reprocessPendingAiItems() async {
    if (_isReprocessing) return 0;
    _isReprocessing = true;

    try {
      final pendingRows =
          await (_db.select(_db.localItems)
                ..where((t) => t.syncStatus.equals('pending_ai'))
                ..orderBy([
                  (t) => OrderingTerm(
                    expression: t.position,
                    mode: OrderingMode.asc,
                  ),
                ]))
              .get();

      if (pendingRows.isEmpty) {
        return 0;
      }

      // Group by list so each list is sent in a single token-saving AI request.
      final byList = <String, List<ShoppingItemEntity>>{};
      for (final row in pendingRows) {
        byList.putIfAbsent(row.listId, () => <ShoppingItemEntity>[]).add(row);
      }

      var resolvedCount = 0;

      for (final entry in byList.entries) {
        final listId = entry.key;
        final rows = entry.value;
        final snapshot = await _assertAiAllowed();
        final chunks = _chunkRowsByMaxChars(rows, snapshot.maxChars);

        for (final chunk in chunks) {
          await _assertAiAllowed();
          final combinedText = chunk.map((r) => r.rawText).join('\n');
          try {
            final response = await _aiClassifier.classifyText(combinedText);
            final parsedCandidates = chunk
                .map((r) => ItemTextParser.parseSingleSegment(r.rawText))
                .toList();
            final normalizedItems = preserveExplicitFractions(
              preserveExplicitGrams(
                response.items,
                candidates: parsedCandidates,
                rawText: combinedText,
              ),
              candidates: parsedCandidates,
              rawText: combinedText,
            );
            if (normalizedItems.isEmpty) {
              continue;
            }
            await _recordAiUsage(serverCount: response.quota?.dailyAiCount);

            final resolved = await _replacePendingRowsWithAiResults(
              listId: listId,
              pendingRows: chunk,
              aiItems: normalizedItems,
            );
            resolvedCount += resolved;
          } on AiQuotaExceededException catch (e) {
            await _syncQuotaFromExceededError(e);
            rethrow;
          }
        }
      }

      return resolvedCount;
    } finally {
      _isReprocessing = false;
    }
  }

  List<List<ShoppingItemEntity>> _chunkRowsByMaxChars(
    List<ShoppingItemEntity> rows,
    int maxChars,
  ) {
    final chunks = <List<ShoppingItemEntity>>[];
    var current = <ShoppingItemEntity>[];
    var currentLength = 0;

    for (final row in rows) {
      final lineLength = row.rawText.length;
      final addedLength = current.isEmpty ? lineLength : lineLength + 1;
      if (current.isNotEmpty && currentLength + addedLength > maxChars) {
        chunks.add(current);
        current = <ShoppingItemEntity>[row];
        currentLength = lineLength;
      } else {
        current.add(row);
        currentLength += addedLength;
      }
    }
    if (current.isNotEmpty) {
      chunks.add(current);
    }
    return chunks;
  }

  // ---------------------------------------------------------------------------
  // Item interactions
  // ---------------------------------------------------------------------------

  Future<void> toggleItemChecked(ShoppingItemEntity item) async {
    final now = DateTime.now();
    await (_db.update(
      _db.localItems,
    )..where((t) => t.id.equals(item.id))).write(
      LocalItemsCompanion(
        isChecked: Value(!item.isChecked),
        updatedAt: Value(now),
        syncStatus: item.syncStatus == 'pending_ai'
            ? const Value.absent()
            : const Value('pending'),
      ),
    );
    await _touchList(item.listId, now);
  }

  /// Marca como comprados (`isChecked = true`) todos los productos pendientes
  /// del rubro [storeCategory] dentro de [listId] en una sola transacción y
  /// devuelve los IDs que efectivamente cambiaron (para soportar «Deshacer»).
  Future<List<String>> markAllPendingInStore({
    required String listId,
    required String storeCategory,
  }) async {
    final now = DateTime.now();
    return _db.transaction(() async {
      final pendingRows =
          await (_db.select(_db.localItems)..where(
                (t) =>
                    t.listId.equals(listId) &
                    t.storeCategory.equals(storeCategory) &
                    t.isChecked.equals(false),
              ))
              .get();

      if (pendingRows.isEmpty) {
        return const <String>[];
      }

      final pendingAiIds = <String>[];
      final regularIds = <String>[];
      for (final row in pendingRows) {
        if (row.syncStatus == 'pending_ai') {
          pendingAiIds.add(row.id);
        } else {
          regularIds.add(row.id);
        }
      }

      if (regularIds.isNotEmpty) {
        await (_db.update(
          _db.localItems,
        )..where((t) => t.id.isIn(regularIds))).write(
          LocalItemsCompanion(
            isChecked: const Value(true),
            updatedAt: Value(now),
            syncStatus: const Value('pending'),
          ),
        );
      }

      if (pendingAiIds.isNotEmpty) {
        await (_db.update(
          _db.localItems,
        )..where((t) => t.id.isIn(pendingAiIds))).write(
          LocalItemsCompanion(
            isChecked: const Value(true),
            updatedAt: Value(now),
          ),
        );
      }

      await _touchList(listId, now);
      return pendingRows.map((row) => row.id).toList(growable: false);
    });
  }

  /// Desmarca (`isChecked = false`) todos los productos comprados del rubro
  /// [storeCategory] dentro de [listId] en una sola transacción y devuelve los
  /// IDs modificados (para soportar «Deshacer»).
  Future<List<String>> unmarkAllCheckedInStore({
    required String listId,
    required String storeCategory,
  }) async {
    final now = DateTime.now();
    return _db.transaction(() async {
      final checkedRows =
          await (_db.select(_db.localItems)..where(
                (t) =>
                    t.listId.equals(listId) &
                    t.storeCategory.equals(storeCategory) &
                    t.isChecked.equals(true),
              ))
              .get();

      if (checkedRows.isEmpty) {
        return const <String>[];
      }

      final pendingAiIds = <String>[];
      final regularIds = <String>[];
      for (final row in checkedRows) {
        if (row.syncStatus == 'pending_ai') {
          pendingAiIds.add(row.id);
        } else {
          regularIds.add(row.id);
        }
      }

      if (regularIds.isNotEmpty) {
        await (_db.update(
          _db.localItems,
        )..where((t) => t.id.isIn(regularIds))).write(
          LocalItemsCompanion(
            isChecked: const Value(false),
            updatedAt: Value(now),
            syncStatus: const Value('pending'),
          ),
        );
      }

      if (pendingAiIds.isNotEmpty) {
        await (_db.update(
          _db.localItems,
        )..where((t) => t.id.isIn(pendingAiIds))).write(
          LocalItemsCompanion(
            isChecked: const Value(false),
            updatedAt: Value(now),
          ),
        );
      }

      await _touchList(listId, now);
      return checkedRows.map((row) => row.id).toList(growable: false);
    });
  }

  /// Actualiza el estado `isChecked` de un conjunto específico de ítems (usado
  /// por «Deshacer» al marcar todo un rubro).
  Future<void> setItemsCheckedByIds({
    required String listId,
    required List<String> itemIds,
    required bool isChecked,
  }) async {
    if (itemIds.isEmpty) return;
    final now = DateTime.now();
    await _db.transaction(() async {
      final rows = await (_db.select(
        _db.localItems,
      )..where((t) => t.listId.equals(listId) & t.id.isIn(itemIds))).get();
      if (rows.isEmpty) return;

      final pendingAiIds = <String>[];
      final regularIds = <String>[];
      for (final row in rows) {
        if (row.syncStatus == 'pending_ai') {
          pendingAiIds.add(row.id);
        } else {
          regularIds.add(row.id);
        }
      }

      if (regularIds.isNotEmpty) {
        await (_db.update(
          _db.localItems,
        )..where((t) => t.id.isIn(regularIds))).write(
          LocalItemsCompanion(
            isChecked: Value(isChecked),
            updatedAt: Value(now),
            syncStatus: const Value('pending'),
          ),
        );
      }
      if (pendingAiIds.isNotEmpty) {
        await (_db.update(
          _db.localItems,
        )..where((t) => t.id.isIn(pendingAiIds))).write(
          LocalItemsCompanion(
            isChecked: Value(isChecked),
            updatedAt: Value(now),
          ),
        );
      }
      await _touchList(listId, now);
    });
  }

  /// Aplica en Drift los `itemId` tildados directamente desde el widget nativo
  /// de pantalla de inicio (`pending_widget_toggles`), marcándolos como
  /// comprados (`isChecked = true`), preservando `pending_ai` y actualizando el
  /// `updatedAt` de cada lista afectada. Devuelve la cantidad de ítems
  /// efectivamente marcados.
  Future<int> applyPendingWidgetToggles(List<String> itemIds) async {
    final cleanIds = itemIds
        .map((id) => id.trim())
        .where((id) => id.isNotEmpty)
        .toSet()
        .toList(growable: false);
    if (cleanIds.isEmpty) return 0;

    final now = DateTime.now();
    return _db.transaction(() async {
      final rows = await (_db.select(
        _db.localItems,
      )..where((t) => t.id.isIn(cleanIds) & t.isChecked.equals(false))).get();
      if (rows.isEmpty) return 0;

      final pendingAiIds = <String>[];
      final regularIds = <String>[];
      final touchedListIds = <String>{};
      for (final row in rows) {
        touchedListIds.add(row.listId);
        if (row.syncStatus == 'pending_ai') {
          pendingAiIds.add(row.id);
        } else {
          regularIds.add(row.id);
        }
      }

      if (regularIds.isNotEmpty) {
        await (_db.update(
          _db.localItems,
        )..where((t) => t.id.isIn(regularIds))).write(
          LocalItemsCompanion(
            isChecked: const Value(true),
            updatedAt: Value(now),
            syncStatus: const Value('pending'),
          ),
        );
      }

      if (pendingAiIds.isNotEmpty) {
        await (_db.update(
          _db.localItems,
        )..where((t) => t.id.isIn(pendingAiIds))).write(
          LocalItemsCompanion(
            isChecked: const Value(true),
            updatedAt: Value(now),
          ),
        );
      }

      for (final listId in touchedListIds) {
        await _touchList(listId, now);
      }
      return rows.length;
    });
  }

  Future<void> updateItemAndLearn({
    required ShoppingItemEntity original,
    required String cleanName,
    required double quantity,
    required String unit,
    required String storeCategory,
    required String aisleName,
    String? quantityDisplay,
    bool updateQuantityDisplay = false,
    String? brand,
    bool updateBrand = false,
    double? price,
    bool updatePrice = false,
  }) async {
    final trimmedName = ItemTextParser.toSentenceCase(cleanName);
    if (trimmedName.isEmpty) {
      throw const ShoppingActionException(AppStrings.invalidItemNameError);
    }

    final normalizedStore = StoreHierarchy.normalizeStore(storeCategory);
    final normalizedAisle = StoreHierarchy.normalizeAisle(
      normalizedStore,
      aisleName,
    );
    final allowsBrand = StoreHierarchy.supportsManualBrandField(
      storeCategory: normalizedStore,
      aisleName: normalizedAisle,
    );
    final rawBrand = updateBrand ? brand?.trim() : original.brand?.trim();
    final resolvedBrand =
        (allowsBrand && rawBrand != null && rawBrand.isNotEmpty)
        ? rawBrand
        : null;
    final safeQty = quantity > 0 ? quantity : 1.0;
    final safeUnit = unit.trim().isEmpty
        ? 'u'
        : ItemTextParser.normalizeUnit(unit);
    final resolvedQuantityDisplay = updateQuantityDisplay
        ? QuantityFractionHelper.normalizeFractionDisplay(
            quantityDisplay,
            expectedQuantity: safeQty,
          )
        : ((safeQty - original.quantity).abs() < 1e-6
              ? original.quantityDisplay
              : null);
    final now = DateTime.now();

    await _db.transaction(() async {
      await (_db.update(
        _db.localItems,
      )..where((t) => t.id.equals(original.id))).write(
        LocalItemsCompanion(
          cleanName: Value(trimmedName),
          brand: (updateBrand || !allowsBrand)
              ? Value<String?>(resolvedBrand)
              : const Value.absent(),
          quantity: Value(safeQty),
          quantityDisplay: Value<String?>(resolvedQuantityDisplay),
          unit: Value(safeUnit),
          storeCategory: Value(normalizedStore),
          aisleName: Value(normalizedAisle),
          price: updatePrice ? Value<double?>(price) : const Value.absent(),
          updatedAt: Value(now),
          // Clear 'pending_ai' if the user already organized it manually.
          syncStatus: const Value('pending'),
        ),
      );

      await _ensureAisleOrderExists(normalizedStore, normalizedAisle);

      final learnedKey = ItemTextParser.normalizeProductName(trimmedName);
      if (learnedKey.isNotEmpty) {
        final existingLearned = await (_db.select(
          _db.localLearnedItems,
        )..where((t) => t.normalizedName.equals(learnedKey))).getSingleOrNull();

        final nextLearnedBrand = !allowsBrand
            ? null
            : (updateBrand ? resolvedBrand : existingLearned?.brand);

        await _db
            .into(_db.localLearnedItems)
            .insertOnConflictUpdate(
              LocalLearnedItemsCompanion.insert(
                normalizedName: learnedKey,
                displayName: Value(trimmedName),
                brand: Value<String?>(nextLearnedBrand),
                preferredStore: normalizedStore,
                preferredAisle: normalizedAisle,
                useCount: Value((existingLearned?.useCount ?? 0) + 1),
                updatedAt: now,
                syncStatus: const Value('pending'),
              ),
            );
      }

      await _touchList(original.listId, now);
    });
  }

  Future<void> deleteItem(ShoppingItemEntity item) async {
    await _db.transaction(() async {
      await _db
          .into(_db.localPendingDeletions)
          .insert(
            LocalPendingDeletionsCompanion.insert(
              id: _uuid.v4(),
              entityType: 'item',
              entityKey: item.id,
              deletedAt: DateTime.now(),
            ),
          );
      await (_db.delete(
        _db.localItems,
      )..where((t) => t.id.equals(item.id))).go();
      await _touchList(item.listId, DateTime.now());
    });
  }

  /// Removes all checked items in [listId] (optionally scoped to [storeCategory])
  /// and writes tombstones to `local_pending_deletions` so Supabase deletes them
  /// on the next sync. Returns the number of deleted items.
  Future<int> clearCheckedItems({
    required String listId,
    String? storeCategory,
  }) async {
    final now = DateTime.now();
    return _db.transaction(() async {
      final query = _db.select(_db.localItems)
        ..where((t) {
          final base = t.listId.equals(listId) & t.isChecked.equals(true);
          if (storeCategory != null) {
            return base & t.storeCategory.equals(storeCategory);
          }
          return base;
        });

      final checkedRows = await query.get();
      if (checkedRows.isEmpty) return 0;

      await _db.batch((batch) {
        batch.insertAll(
          _db.localPendingDeletions,
          checkedRows.map(
            (row) => LocalPendingDeletionsCompanion.insert(
              id: _uuid.v4(),
              entityType: 'item',
              entityKey: row.id,
              deletedAt: now,
            ),
          ),
        );
      });

      final ids = checkedRows.map((row) => row.id).toList();
      await (_db.delete(_db.localItems)..where((t) => t.id.isIn(ids))).go();
      await _touchList(listId, now);
      return checkedRows.length;
    });
  }

  // ---------------------------------------------------------------------------
  // Account Migration Helper & Preferences
  // ---------------------------------------------------------------------------

  /// Migrates local owned lists and preferences when a guest session switches
  /// to an existing permanent Google account UID.
  ///
  /// Regenerates fresh UUIDs for all non-joined local lists and their items so
  /// uploading them never collides with rows owned by the previous anonymous
  /// UID in Supabase (`42501` RLS violation), and resets `lastSyncedAt` so the
  /// first sync after switching pulls all remote data for the new account.
  /// Returns a map of `oldListId -> newListId` for remapping active UI state.
  Future<Map<String, String>> prepareLocalDataForAccountSwitch(
    String? newOwnerId,
  ) async {
    final remappedListIds = <String, String>{};
    final now = DateTime.now();

    await _db.transaction(() async {
      final ownedLists = await (_db.select(
        _db.localLists,
      )..where((t) => t.isJoinedRemote.equals(false))).get();

      for (final oldList in ownedLists) {
        final newListId = _uuid.v4();
        remappedListIds[oldList.id] = newListId;

        final oldItems = await (_db.select(
          _db.localItems,
        )..where((t) => t.listId.equals(oldList.id))).get();

        await _db
            .into(_db.localLists)
            .insert(
              LocalListsCompanion.insert(
                id: newListId,
                title: oldList.title,
                ownerId: Value(newOwnerId),
                isShared: const Value(false),
                shareCode: const Value(null),
                isJoinedRemote: const Value(false),
                createdAt: oldList.createdAt,
                updatedAt: now,
                syncStatus: const Value('pending'),
              ),
            );

        if (oldItems.isNotEmpty) {
          final newItemCompanions = oldItems.map((item) {
            return LocalItemsCompanion.insert(
              id: _uuid.v4(),
              listId: newListId,
              rawText: item.rawText,
              cleanName: item.cleanName,
              brand: Value<String?>(item.brand),
              quantity: Value(item.quantity),
              quantityDisplay: Value<String?>(item.quantityDisplay),
              unit: Value(item.unit),
              storeCategory: item.storeCategory,
              aisleName: item.aisleName,
              isChecked: Value(item.isChecked),
              price: Value<double?>(item.price),
              position: Value(item.position),
              updatedAt: now,
              syncStatus: Value(
                item.syncStatus == 'pending_ai' ? 'pending_ai' : 'pending',
              ),
            );
          }).toList();

          await _db.batch(
            (b) => b.insertAll(_db.localItems, newItemCompanions),
          );
        }

        await (_db.delete(
          _db.localLists,
        )..where((t) => t.id.equals(oldList.id))).go();
      }

      await (_db.update(_db.localAisleOrder)
            ..where((t) => t.syncStatus.equals('synced')))
          .write(const LocalAisleOrderCompanion(syncStatus: Value('pending')));

      await (_db.update(
        _db.localLearnedItems,
      )..where((t) => t.syncStatus.equals('synced'))).write(
        const LocalLearnedItemsCompanion(syncStatus: Value('pending')),
      );

      // Clear guest-session tombstones so they never attempt deletions on another account.
      await _db.delete(_db.localPendingDeletions).go();

      // Force a full initial pull on the newly signed-in account.
      await (_db.update(_db.localPreferences)..where((t) => t.id.equals(1)))
          .write(const LocalPreferencesCompanion(lastSyncedAt: Value(null)));
    });

    return remappedListIds;
  }

  Future<void> updateItemPrice({
    required ShoppingItemEntity item,
    required double? price,
  }) async {
    final now = DateTime.now();
    await (_db.update(
      _db.localItems,
    )..where((t) => t.id.equals(item.id))).write(
      LocalItemsCompanion(
        price: Value<double?>(price != null && price > 0 ? price : null),
        updatedAt: Value(now),
      ),
    );
  }

  /// Records totals per store from priced items into `local_expense_history`.
  /// Returns `(storesRecorded, totalRecorded)`.
  Future<({int storesRecorded, double totalRecorded})> recordShoppingExpenses({
    required ShoppingListEntity list,
    required List<ShoppingItemEntity> items,
  }) async {
    final totalsByStore = <String, double>{};
    final countsByStore = <String, int>{};

    for (final item in items) {
      final p = item.price;
      if (p == null || p <= 0) continue;
      totalsByStore[item.storeCategory] =
          (totalsByStore[item.storeCategory] ?? 0.0) + p;
      countsByStore[item.storeCategory] =
          (countsByStore[item.storeCategory] ?? 0) + 1;
    }

    if (totalsByStore.isEmpty) {
      throw const ShoppingActionException(AppStrings.cartNoPricesToSaveError);
    }

    final now = DateTime.now();
    var grandTotal = 0.0;
    final companions = <LocalExpenseHistoryCompanion>[];
    for (final entry in totalsByStore.entries) {
      final rounded = double.parse(entry.value.toStringAsFixed(2));
      grandTotal += rounded;
      companions.add(
        LocalExpenseHistoryCompanion.insert(
          id: _uuid.v4(),
          listId: Value(list.id),
          listTitle: list.title,
          storeCategory: entry.key,
          totalAmount: rounded,
          itemCount: Value(countsByStore[entry.key] ?? 0),
          recordedAt: now,
        ),
      );
    }

    await _db.batch((b) => b.insertAll(_db.localExpenseHistory, companions));
    return (
      storesRecorded: companions.length,
      totalRecorded: double.parse(grandTotal.toStringAsFixed(2)),
    );
  }

  Future<void> deleteExpenseRecord(String id) async {
    await (_db.delete(
      _db.localExpenseHistory,
    )..where((t) => t.id.equals(id))).go();
  }

  /// Completely wipes all user lists, items, learned products, custom aisles,
  /// expense history, and cloud sync metadata after `delete_my_account()`,
  /// then re-seeds a clean guest workspace (`Compra semanal` + default aisles).
  Future<String> wipeAllLocalDataForAccountDeletion() async {
    final freshListId = _uuid.v4();
    final now = DateTime.now();

    await _db.transaction(() async {
      await _db.delete(_db.localItems).go();
      await _db.delete(_db.localLists).go();
      await _db.delete(_db.localLearnedItems).go();
      await _db.delete(_db.localAisleOrder).go();
      await _db.delete(_db.localPendingDeletions).go();
      await _db.delete(_db.localExpenseHistory).go();
      await _db.delete(_db.localCoreBanners).go();

      final aisleEntries = StoreHierarchy.seedAisleOrder()
          .map(
            (entry) => LocalAisleOrderCompanion.insert(
              storeCategory: entry.store,
              aisleName: entry.aisle,
              sortOrder: entry.sortOrder,
              syncStatus: const Value('seeded'),
            ),
          )
          .toList();
      await _db.batch(
        (b) => b.insertAll(
          _db.localAisleOrder,
          aisleEntries,
          mode: InsertMode.insertOrIgnore,
        ),
      );

      await _db
          .into(_db.localLists)
          .insert(
            LocalListsCompanion.insert(
              id: freshListId,
              title: StoreHierarchy.defaultListName,
              createdAt: now,
              updatedAt: now,
              syncStatus: const Value('pending'),
            ),
          );

      await _db
          .into(_db.localPreferences)
          .insertOnConflictUpdate(
            const LocalPreferencesCompanion(
              id: Value(1),
              city: Value(StoreHierarchy.defaultCity),
              themeMode: Value('system'),
              onboardingCompleted: Value(true),
              keepScreenOn: Value(true),
              soundEnabled: Value(true),
              vibrationEnabled: Value(true),
              remindersEnabled: Value(false),
              enterKeySubmits: Value(true),
              avatarChoice: Value('avatar_1'),
              googlePhotoUrl: Value<String?>(null),
              localDisplayName: Value<String?>(null),
              planTier: Value('free'),
              freeMaxLists: Value(3),
              basicMaxLists: Value(10),
              proMaxLists: Value(999),
              dailyAiCount: Value(0),
              lastAiDate: Value<String?>(null),
              freeDailyAiLimit: Value(MonetizationConfig.freeDailyAiUses),
              basicDailyAiLimit: Value(MonetizationConfig.basicDailyAiUses),
              proDailyAiLimit: Value(MonetizationConfig.proDailyAiUses),
              freeMaxAiChars: Value(MonetizationConfig.freeMaxAiChars),
              basicMaxAiChars: Value(MonetizationConfig.basicMaxAiChars),
              proMaxAiChars: Value(MonetizationConfig.proMaxAiChars),
              monthlyBudgetArs: Value<double?>(null),
              lastSyncedAt: Value<DateTime?>(null),
              lastCoreActivityAt: Value<DateTime?>(null),
            ),
          );
    });

    return freshListId;
  }

  Future<void> updatePreferences({
    String? city,
    String? themeMode,
    bool? onboardingCompleted,
    bool? keepScreenOn,
    bool? soundEnabled,
    bool? vibrationEnabled,
    bool? remindersEnabled,
    bool? enterKeySubmits,
    String? avatarChoice,
    String? googlePhotoUrl,
    bool clearGooglePhotoUrl = false,
    String? localDisplayName,
    bool clearLocalDisplayName = false,
    String? planTier,
    int? freeMaxLists,
    int? basicMaxLists,
    int? proMaxLists,
    double? monthlyBudgetArs,
    bool clearMonthlyBudget = false,
  }) async {
    final trimmedLocalName = localDisplayName?.trim();
    await _db
        .into(_db.localPreferences)
        .insertOnConflictUpdate(
          LocalPreferencesCompanion(
            id: const Value(1),
            city: city != null ? Value(city) : const Value.absent(),
            themeMode: themeMode != null
                ? Value(themeMode)
                : const Value.absent(),
            onboardingCompleted: onboardingCompleted != null
                ? Value(onboardingCompleted)
                : const Value.absent(),
            keepScreenOn: keepScreenOn != null
                ? Value(keepScreenOn)
                : const Value.absent(),
            soundEnabled: soundEnabled != null
                ? Value(soundEnabled)
                : const Value.absent(),
            vibrationEnabled: vibrationEnabled != null
                ? Value(vibrationEnabled)
                : const Value.absent(),
            remindersEnabled: remindersEnabled != null
                ? Value(remindersEnabled)
                : const Value.absent(),
            enterKeySubmits: enterKeySubmits != null
                ? Value(enterKeySubmits)
                : const Value.absent(),
            avatarChoice: avatarChoice != null
                ? Value(avatarChoice)
                : const Value.absent(),
            googlePhotoUrl: clearGooglePhotoUrl
                ? const Value<String?>(null)
                : (googlePhotoUrl != null
                      ? Value<String?>(googlePhotoUrl)
                      : const Value.absent()),
            localDisplayName: clearLocalDisplayName
                ? const Value<String?>(null)
                : (trimmedLocalName != null && trimmedLocalName.isNotEmpty
                      ? Value<String?>(trimmedLocalName)
                      : const Value.absent()),
            planTier: planTier != null ? Value(planTier) : const Value.absent(),
            freeMaxLists: freeMaxLists != null
                ? Value(freeMaxLists)
                : const Value.absent(),
            basicMaxLists: basicMaxLists != null
                ? Value(basicMaxLists)
                : const Value.absent(),
            proMaxLists: proMaxLists != null
                ? Value(proMaxLists)
                : const Value.absent(),
            monthlyBudgetArs: clearMonthlyBudget
                ? const Value<double?>(null)
                : (monthlyBudgetArs != null
                      ? Value<double?>(monthlyBudgetArs)
                      : const Value.absent()),
          ),
        );
  }

  // ---------------------------------------------------------------------------
  // Internal transaction helpers
  // ---------------------------------------------------------------------------

  ({String cleanName, String? brand}) _resolveAutoBrandForCategory({
    required String cleanName,
    required String? incomingBrand,
    required String? learnedBrand,
    required String storeCategory,
    required String aisleName,
  }) {
    if (StoreHierarchy.isFreshNoAutoBrand(
      storeCategory: storeCategory,
      aisleName: aisleName,
    )) {
      final manualRemembered =
          StoreHierarchy.supportsManualBrandField(
            storeCategory: storeCategory,
            aisleName: aisleName,
          )
          ? learnedBrand?.trim()
          : null;
      return (
        cleanName: cleanName,
        brand: (manualRemembered != null && manualRemembered.isNotEmpty)
            ? manualRemembered
            : null,
      );
    }

    final trimmedIncoming = incomingBrand?.trim() ?? '';
    if (trimmedIncoming.isNotEmpty) {
      final cleaned = ItemTextParser.stripRedundantBrand(
        cleanName,
        trimmedIncoming,
      );
      return (
        cleanName: cleaned.isEmpty ? cleanName : cleaned,
        brand: trimmedIncoming,
      );
    }

    final localExtracted = ItemTextParser.extractBrand(cleanName);
    if (localExtracted.brand != null) {
      return (
        cleanName: ItemTextParser.toSentenceCase(localExtracted.cleanName),
        brand: localExtracted.brand,
      );
    }

    final trimmedLearned = learnedBrand?.trim() ?? '';
    return (
      cleanName: cleanName,
      brand: trimmedLearned.isNotEmpty ? trimmedLearned : null,
    );
  }

  Future<void> _insertMatchedLocalItems(
    String listId,
    List<(ParsedCandidate, LearnedItemEntity)> matched,
  ) async {
    final now = DateTime.now();
    await _db.transaction(() async {
      var nextPos = await _nextPosition(listId);
      final companions = <LocalItemsCompanion>[];
      final learnedUpdates =
          <String, ({int nextUseCount, String displayName, String? brand})>{};

      for (final (candidate, learned) in matched) {
        final resolved = _resolveAutoBrandForCategory(
          cleanName: candidate.cleanName,
          incomingBrand: candidate.brand,
          learnedBrand: learned.brand,
          storeCategory: learned.preferredStore,
          aisleName: learned.preferredAisle,
        );
        companions.add(
          LocalItemsCompanion.insert(
            id: _uuid.v4(),
            listId: listId,
            rawText: candidate.rawText,
            cleanName: resolved.cleanName,
            brand: Value<String?>(resolved.brand),
            quantity: Value(candidate.quantity),
            quantityDisplay: Value<String?>(candidate.quantityDisplay),
            unit: Value(candidate.unit),
            storeCategory: learned.preferredStore,
            aisleName: learned.preferredAisle,
            isChecked: const Value(false),
            position: Value(nextPos++),
            updatedAt: now,
            syncStatus: const Value('pending'),
          ),
        );

        final prev = learnedUpdates[learned.normalizedName];
        learnedUpdates[learned.normalizedName] = (
          nextUseCount: (prev?.nextUseCount ?? learned.useCount) + 1,
          displayName: resolved.cleanName,
          brand: resolved.brand ?? prev?.brand ?? learned.brand,
        );
      }

      await _db.batch((b) {
        b.insertAll(_db.localItems, companions);
        for (final entry in learnedUpdates.entries) {
          b.update(
            _db.localLearnedItems,
            LocalLearnedItemsCompanion(
              displayName: Value(entry.value.displayName),
              brand: Value<String?>(entry.value.brand),
              useCount: Value(entry.value.nextUseCount),
              updatedAt: Value(now),
              syncStatus: const Value('pending'),
            ),
            where: (t) => t.normalizedName.equals(entry.key),
          );
        }
        b.update(
          _db.localLists,
          LocalListsCompanion(updatedAt: Value(now)),
          where: (t) => t.id.equals(listId),
        );
      });
    });
  }

  Future<int> _insertOfflinePendingItems(
    String listId,
    List<ParsedCandidate> candidates,
  ) async {
    final now = DateTime.now();
    await _db.transaction(() async {
      var nextPos = await _nextPosition(listId);
      final companions = candidates.map((c) {
        return LocalItemsCompanion.insert(
          id: _uuid.v4(),
          listId: listId,
          rawText: c.rawText,
          cleanName: c.cleanName,
          brand: Value<String?>(c.brand),
          quantity: Value(c.quantity),
          quantityDisplay: Value<String?>(c.quantityDisplay),
          unit: Value(c.unit),
          storeCategory: StoreHierarchy.fallbackStore,
          aisleName: StoreHierarchy.offlinePendingAisle,
          isChecked: const Value(false),
          position: Value(nextPos++),
          updatedAt: now,
          syncStatus: const Value('pending_ai'),
        );
      }).toList();

      await _db.batch((b) {
        b.insertAll(_db.localItems, companions);
        b.update(
          _db.localLists,
          LocalListsCompanion(updatedAt: Value(now)),
          where: (t) => t.id.equals(listId),
        );
      });
    });
    return candidates.length;
  }

  Future<int> _insertAiItemsAndLearn({
    required String listId,
    required String rawText,
    required List<ProcessedAiItem> items,
  }) async {
    if (items.isEmpty) return 0;
    final now = DateTime.now();

    await _db.transaction(() async {
      var nextPos = await _nextPosition(listId);
      final keys = <String>{};
      for (final item in items) {
        final rawKey = ItemTextParser.normalizeProductName(item.cleanName);
        if (rawKey.isNotEmpty) keys.add(rawKey);
        final extractedName = ItemTextParser.extractBrand(
          item.cleanName,
        ).cleanName;
        final extractedKey = ItemTextParser.normalizeProductName(extractedName);
        if (extractedKey.isNotEmpty) keys.add(extractedKey);
      }

      final existingLearnedRows = keys.isEmpty
          ? const <LearnedItemEntity>[]
          : await (_db.select(
              _db.localLearnedItems,
            )..where((t) => t.normalizedName.isIn(keys.toList()))).get();
      final learnedByKey = <String, LearnedItemEntity>{
        for (final row in existingLearnedRows) row.normalizedName: row,
      };

      final companions = <LocalItemsCompanion>[];
      final aislePairs = <(String, String)>{};
      final learnedUpserts = <String, LocalLearnedItemsCompanion>{};
      final learnedUseCounts = <String, int>{};

      for (final item in items) {
        final initialKey = ItemTextParser.normalizeProductName(item.cleanName);
        final initialLearned = initialKey.isEmpty
            ? null
            : learnedByKey[initialKey];

        final prelimStore =
            initialLearned?.preferredStore ?? item.storeCategory;
        final prelimAisle = initialLearned?.preferredAisle ?? item.aisleName;
        final resolved = _resolveAutoBrandForCategory(
          cleanName: item.cleanName,
          incomingBrand: item.brand,
          learnedBrand: initialLearned?.brand,
          storeCategory: prelimStore,
          aisleName: prelimAisle,
        );

        final key = ItemTextParser.normalizeProductName(resolved.cleanName);
        final learned =
            (key.isEmpty ? null : learnedByKey[key]) ?? initialLearned;

        // Respect prior user corrections if already learned locally.
        final store = learned?.preferredStore ?? item.storeCategory;
        final aisle = learned?.preferredAisle ?? item.aisleName;
        final finalBrand =
            StoreHierarchy.isFreshNoAutoBrand(
              storeCategory: store,
              aisleName: aisle,
            )
            ? (StoreHierarchy.supportsManualBrandField(
                    storeCategory: store,
                    aisleName: aisle,
                  )
                  ? learned?.brand
                  : null)
            : (resolved.brand ?? learned?.brand);

        companions.add(
          LocalItemsCompanion.insert(
            id: _uuid.v4(),
            listId: listId,
            rawText: RecipePackageNormalizer.encodeRawText(
              fallbackRawText: rawText,
              recipeNote: item.recipeNote,
            ),
            cleanName: resolved.cleanName,
            brand: Value<String?>(finalBrand),
            quantity: Value(item.quantity),
            quantityDisplay: Value<String?>(item.quantityDisplay),
            unit: Value(item.unit),
            storeCategory: store,
            aisleName: aisle,
            isChecked: const Value(false),
            position: Value(nextPos++),
            updatedAt: now,
            syncStatus: const Value('pending'),
          ),
        );

        aislePairs.add((store, aisle));
        if (key.isNotEmpty) {
          final nextCount =
              (learnedUseCounts[key] ?? learned?.useCount ?? 0) + 1;
          learnedUseCounts[key] = nextCount;
          learnedUpserts[key] = LocalLearnedItemsCompanion.insert(
            normalizedName: key,
            displayName: Value(learned?.displayName ?? resolved.cleanName),
            brand: Value<String?>(finalBrand),
            preferredStore: store,
            preferredAisle: aisle,
            useCount: Value(nextCount),
            updatedAt: now,
            syncStatus: const Value('pending'),
          );
        }
      }

      final aisleCompanions = aislePairs
          .map(
            (pair) => LocalAisleOrderCompanion.insert(
              storeCategory: pair.$1,
              aisleName: pair.$2,
              sortOrder: 500,
              syncStatus: const Value('seeded'),
            ),
          )
          .toList();

      await _db.batch((b) {
        b.insertAll(_db.localItems, companions);
        if (aisleCompanions.isNotEmpty) {
          b.insertAll(
            _db.localAisleOrder,
            aisleCompanions,
            mode: InsertMode.insertOrIgnore,
          );
        }
        if (learnedUpserts.isNotEmpty) {
          b.insertAllOnConflictUpdate(
            _db.localLearnedItems,
            learnedUpserts.values.toList(),
          );
        }
        b.update(
          _db.localLists,
          LocalListsCompanion(updatedAt: Value(now)),
          where: (t) => t.id.equals(listId),
        );
      });
    });

    return items.length;
  }

  Future<int> _replacePendingRowsWithAiResults({
    required String listId,
    required List<ShoppingItemEntity> pendingRows,
    required List<ProcessedAiItem> aiItems,
  }) async {
    final now = DateTime.now();
    var replacedCount = 0;

    await _db.transaction(() async {
      final candidateIds = pendingRows.map((r) => r.id).toList();
      final stillPending =
          await (_db.select(_db.localItems)..where(
                (t) =>
                    t.id.isIn(candidateIds) & t.syncStatus.equals('pending_ai'),
              ))
              .get();

      if (stillPending.isEmpty) {
        return;
      }

      final checkedByNormalizedName = <String, bool>{};
      for (final row in stillPending) {
        if (row.isChecked) {
          checkedByNormalizedName[ItemTextParser.normalizeProductName(
                row.cleanName,
              )] =
              true;
        }
      }
      final singleWasChecked =
          stillPending.length == 1 && stillPending.first.isChecked;

      final minPos = stillPending
          .map((r) => r.position)
          .reduce((a, b) => a < b ? a : b);
      var pos = minPos;

      final keys = <String>{};
      for (final item in aiItems) {
        final rawKey = ItemTextParser.normalizeProductName(item.cleanName);
        if (rawKey.isNotEmpty) keys.add(rawKey);
        final extractedName = ItemTextParser.extractBrand(
          item.cleanName,
        ).cleanName;
        final extractedKey = ItemTextParser.normalizeProductName(extractedName);
        if (extractedKey.isNotEmpty) keys.add(extractedKey);
      }
      final existingLearnedRows = keys.isEmpty
          ? const <LearnedItemEntity>[]
          : await (_db.select(
              _db.localLearnedItems,
            )..where((t) => t.normalizedName.isIn(keys.toList()))).get();
      final learnedByKey = <String, LearnedItemEntity>{
        for (final row in existingLearnedRows) row.normalizedName: row,
      };

      final companions = <LocalItemsCompanion>[];
      final aislePairs = <(String, String)>{};
      final learnedUpserts = <String, LocalLearnedItemsCompanion>{};
      final learnedUseCounts = <String, int>{};

      for (var i = 0; i < aiItems.length; i++) {
        final item = aiItems[i];
        final initialKey = ItemTextParser.normalizeProductName(item.cleanName);
        final initialLearned = initialKey.isEmpty
            ? null
            : learnedByKey[initialKey];

        final prelimStore =
            initialLearned?.preferredStore ?? item.storeCategory;
        final prelimAisle = initialLearned?.preferredAisle ?? item.aisleName;
        final resolved = _resolveAutoBrandForCategory(
          cleanName: item.cleanName,
          incomingBrand: item.brand,
          learnedBrand: initialLearned?.brand,
          storeCategory: prelimStore,
          aisleName: prelimAisle,
        );

        final key = ItemTextParser.normalizeProductName(resolved.cleanName);
        final learned =
            (key.isEmpty ? null : learnedByKey[key]) ?? initialLearned;

        final store = learned?.preferredStore ?? item.storeCategory;
        final aisle = learned?.preferredAisle ?? item.aisleName;
        final finalBrand =
            StoreHierarchy.isFreshNoAutoBrand(
              storeCategory: store,
              aisleName: aisle,
            )
            ? (StoreHierarchy.supportsManualBrandField(
                    storeCategory: store,
                    aisleName: aisle,
                  )
                  ? learned?.brand
                  : null)
            : (resolved.brand ?? learned?.brand);
        final isChecked = singleWasChecked
            ? true
            : (checkedByNormalizedName[key] ?? false);

        companions.add(
          LocalItemsCompanion.insert(
            id: _uuid.v4(),
            listId: listId,
            rawText: stillPending.length == 1
                ? stillPending.first.rawText
                : resolved.cleanName,
            cleanName: resolved.cleanName,
            brand: Value<String?>(finalBrand),
            quantity: Value(item.quantity),
            quantityDisplay: Value<String?>(item.quantityDisplay),
            unit: Value(item.unit),
            storeCategory: store,
            aisleName: aisle,
            isChecked: Value(isChecked),
            position: Value(pos++),
            updatedAt: now,
            syncStatus: const Value('pending'),
          ),
        );

        aislePairs.add((store, aisle));
        if (key.isNotEmpty) {
          final nextCount =
              (learnedUseCounts[key] ?? learned?.useCount ?? 0) + 1;
          learnedUseCounts[key] = nextCount;
          learnedUpserts[key] = LocalLearnedItemsCompanion.insert(
            normalizedName: key,
            displayName: Value(learned?.displayName ?? resolved.cleanName),
            brand: Value<String?>(finalBrand),
            preferredStore: store,
            preferredAisle: aisle,
            useCount: Value(nextCount),
            updatedAt: now,
            syncStatus: const Value('pending'),
          );
        }
      }

      final aisleCompanions = aislePairs
          .map(
            (pair) => LocalAisleOrderCompanion.insert(
              storeCategory: pair.$1,
              aisleName: pair.$2,
              sortOrder: 500,
              syncStatus: const Value('seeded'),
            ),
          )
          .toList();

      final pendingIds = stillPending.map((r) => r.id).toList();
      await _db.batch((b) {
        b.deleteWhere(_db.localItems, (t) => t.id.isIn(pendingIds));
        b.insertAll(_db.localItems, companions);
        if (aisleCompanions.isNotEmpty) {
          b.insertAll(
            _db.localAisleOrder,
            aisleCompanions,
            mode: InsertMode.insertOrIgnore,
          );
        }
        if (learnedUpserts.isNotEmpty) {
          b.insertAllOnConflictUpdate(
            _db.localLearnedItems,
            learnedUpserts.values.toList(),
          );
        }
        b.update(
          _db.localLists,
          LocalListsCompanion(updatedAt: Value(now)),
          where: (t) => t.id.equals(listId),
        );
      });
      replacedCount = stillPending.length;
    });

    return replacedCount;
  }

  Future<int> _nextPosition(String listId) async {
    final rows =
        await (_db.select(_db.localItems)
              ..where((t) => t.listId.equals(listId))
              ..orderBy([
                (t) => OrderingTerm(
                  expression: t.position,
                  mode: OrderingMode.desc,
                ),
              ])
              ..limit(1))
            .get();
    if (rows.isEmpty) return 0;
    return rows.first.position + 1;
  }

  Future<void> _ensureAisleOrderExists(String store, String aisle) async {
    await _db
        .into(_db.localAisleOrder)
        .insert(
          LocalAisleOrderCompanion.insert(
            storeCategory: store,
            aisleName: aisle,
            sortOrder: 500,
            syncStatus: const Value('seeded'),
          ),
          mode: InsertMode.insertOrIgnore,
        );
  }

  Future<void> _touchList(String listId, DateTime now) async {
    await (_db.update(_db.localLists)..where((t) => t.id.equals(listId))).write(
      LocalListsCompanion(updatedAt: Value(now)),
    );
  }
}
