import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../../core/config/monetization_config.dart';
import '../../core/constants/store_hierarchy.dart';
import '../../core/errors/error_reporter_service.dart';
import '../../core/errors/karrito_error_catalog.dart';

part 'app_database.g.dart';

@DataClassName('ShoppingListEntity')
class LocalLists extends Table {
  @override
  String get tableName => 'local_lists';

  TextColumn get id => text()();
  TextColumn get title => text()();
  TextColumn get ownerId => text().nullable()();
  BoolColumn get isShared => boolean().withDefault(const Constant(false))();
  TextColumn get shareCode => text().nullable()();
  BoolColumn get isJoinedRemote =>
      boolean().withDefault(const Constant(false))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  TextColumn get syncStatus => text().withDefault(const Constant('pending'))();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

@DataClassName('ShoppingItemEntity')
class LocalItems extends Table {
  @override
  String get tableName => 'local_items';

  TextColumn get id => text()();
  TextColumn get listId =>
      text().references(LocalLists, #id, onDelete: KeyAction.cascade)();
  TextColumn get rawText => text()();
  TextColumn get cleanName => text()();
  TextColumn get brand => text().nullable()();
  RealColumn get quantity => real().withDefault(const Constant(1.0))();
  TextColumn get quantityDisplay => text().nullable()();
  TextColumn get unit => text().withDefault(const Constant('u'))();
  TextColumn get storeCategory => text()();
  TextColumn get aisleName => text()();
  BoolColumn get isChecked => boolean().withDefault(const Constant(false))();
  RealColumn get price => real().nullable()();
  IntColumn get position => integer().withDefault(const Constant(0))();
  DateTimeColumn get updatedAt => dateTime()();
  TextColumn get syncStatus => text().withDefault(const Constant('pending'))();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

@DataClassName('AisleOrderEntity')
class LocalAisleOrder extends Table {
  @override
  String get tableName => 'local_aisle_order';

  TextColumn get storeCategory => text()();
  TextColumn get aisleName => text()();
  IntColumn get sortOrder => integer()();
  DateTimeColumn get updatedAt => dateTime().nullable()();
  TextColumn get syncStatus => text().withDefault(const Constant('seeded'))();

  @override
  Set<Column<Object>> get primaryKey => {storeCategory, aisleName};
}

@DataClassName('LearnedItemEntity')
class LocalLearnedItems extends Table {
  @override
  String get tableName => 'local_learned_items';

  TextColumn get normalizedName => text()();
  TextColumn get displayName => text().nullable()();
  TextColumn get brand => text().nullable()();
  TextColumn get preferredStore => text()();
  TextColumn get preferredAisle => text()();
  IntColumn get useCount => integer().withDefault(const Constant(1))();
  DateTimeColumn get updatedAt => dateTime()();
  TextColumn get syncStatus => text().withDefault(const Constant('pending'))();

  @override
  Set<Column<Object>> get primaryKey => {normalizedName};
}

@DataClassName('UserPreferencesEntity')
class LocalPreferences extends Table {
  @override
  String get tableName => 'local_preferences';

  IntColumn get id => integer().withDefault(const Constant(1))();
  TextColumn get city =>
      text().withDefault(const Constant(StoreHierarchy.defaultCity))();
  TextColumn get themeMode => text().withDefault(const Constant('system'))();
  BoolColumn get onboardingCompleted =>
      boolean().withDefault(const Constant(false))();
  BoolColumn get keepScreenOn => boolean().withDefault(const Constant(true))();
  BoolColumn get soundEnabled => boolean().withDefault(const Constant(true))();
  BoolColumn get vibrationEnabled =>
      boolean().withDefault(const Constant(true))();
  BoolColumn get remindersEnabled =>
      boolean().withDefault(const Constant(false))();
  BoolColumn get enterKeySubmits =>
      boolean().withDefault(const Constant(true))();
  TextColumn get avatarChoice =>
      text().withDefault(const Constant('avatar_1'))();
  TextColumn get googlePhotoUrl => text().nullable()();
  TextColumn get localDisplayName => text().nullable()();
  TextColumn get planTier => text().withDefault(const Constant('free'))();
  IntColumn get freeMaxLists => integer().withDefault(const Constant(3))();
  IntColumn get basicMaxLists => integer().withDefault(const Constant(10))();
  IntColumn get proMaxLists => integer().withDefault(const Constant(999))();
  IntColumn get dailyAiCount => integer().withDefault(const Constant(0))();
  TextColumn get lastAiDate => text().nullable()();
  IntColumn get freeDailyAiLimit => integer().withDefault(
    const Constant(MonetizationConfig.freeDailyAiUses),
  )();
  IntColumn get basicDailyAiLimit => integer().withDefault(
    const Constant(MonetizationConfig.basicDailyAiUses),
  )();
  IntColumn get proDailyAiLimit => integer().withDefault(
    const Constant(MonetizationConfig.proDailyAiUses),
  )();
  IntColumn get freeMaxAiChars => integer().withDefault(
    const Constant(MonetizationConfig.freeMaxAiChars),
  )();
  IntColumn get basicMaxAiChars => integer().withDefault(
    const Constant(MonetizationConfig.basicMaxAiChars),
  )();
  IntColumn get proMaxAiChars =>
      integer().withDefault(const Constant(MonetizationConfig.proMaxAiChars))();
  RealColumn get monthlyBudgetArs => real().nullable()();
  DateTimeColumn get lastSyncedAt => dateTime().nullable()();
  DateTimeColumn get lastCoreActivityAt => dateTime().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

@DataClassName('CoreCachedBannerEntity')
class LocalCoreBanners extends Table {
  @override
  String get tableName => 'local_core_banners';

  TextColumn get placement => text()();
  TextColumn get campaignId => text()();
  TextColumn get title => text()();
  TextColumn get imageUrl => text().nullable()();
  TextColumn get actionType => text().withDefault(const Constant('none'))();
  TextColumn get actionValue => text().withDefault(const Constant(''))();
  BoolColumn get isHouseAd => boolean().withDefault(const Constant(false))();
  TextColumn get localityId => text().nullable()();
  DateTimeColumn get cachedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {placement};
}

@DataClassName('CachedAdEntity')
class LocalCachedAds extends Table {
  @override
  String get tableName => 'local_cached_ads';

  TextColumn get id => text()();
  TextColumn get businessName => text()();
  TextColumn get city => text()();
  TextColumn get tier => text()();
  TextColumn get bannerUrl => text().nullable()();
  TextColumn get interstitialUrl => text().nullable()();
  TextColumn get actionUrl => text()();
  DateTimeColumn get expiresAt => dateTime()();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  DateTimeColumn get cachedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

@DataClassName('ExpenseHistoryEntity')
class LocalExpenseHistory extends Table {
  @override
  String get tableName => 'local_expense_history';

  TextColumn get id => text()();
  TextColumn get listId => text().nullable()();
  TextColumn get listTitle => text()();
  TextColumn get storeCategory => text()();
  RealColumn get totalAmount => real()();
  IntColumn get itemCount => integer().withDefault(const Constant(0))();
  DateTimeColumn get recordedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

@DataClassName('PendingDeletionEntity')
class LocalPendingDeletions extends Table {
  @override
  String get tableName => 'local_pending_deletions';

  TextColumn get id => text()();
  TextColumn get entityType => text()();
  TextColumn get entityKey => text()();
  BoolColumn get isLeaveOnly => boolean().withDefault(const Constant(false))();
  DateTimeColumn get deletedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

@DriftDatabase(
  tables: [
    LocalLists,
    LocalItems,
    LocalAisleOrder,
    LocalLearnedItems,
    LocalPreferences,
    LocalPendingDeletions,
    LocalCachedAds,
    LocalCoreBanners,
    LocalExpenseHistory,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor]) : super(executor ?? _openConnection());

  @override
  int get schemaVersion => 13;

  @override
  MigrationStrategy get migration {
    return MigrationStrategy(
      onCreate: (Migrator m) async {
        await m.createAll();
        await _createPerformanceIndexes();
        await _createPhase5Indexes();
        await _seedInitialData();
      },
      onUpgrade: (Migrator m, int from, int to) async {
        try {
          if (from < 2) {
            await _addColumnIfMissing(m, localLists, localLists.ownerId);
            await _addColumnIfMissing(m, localLists, localLists.isShared);
            await _addColumnIfMissing(m, localLists, localLists.shareCode);
            await _addColumnIfMissing(m, localLists, localLists.isJoinedRemote);
            await _addColumnIfMissing(
              m,
              localAisleOrder,
              localAisleOrder.updatedAt,
            );
            await _addColumnIfMissing(
              m,
              localAisleOrder,
              localAisleOrder.syncStatus,
            );
            await _addColumnIfMissing(
              m,
              localLearnedItems,
              localLearnedItems.displayName,
            );
            await _addColumnIfMissing(
              m,
              localLearnedItems,
              localLearnedItems.syncStatus,
            );
            await _createTableIfMissing(m, localPendingDeletions);
          }
          if (from < 3) {
            await _addColumnIfMissing(
              m,
              localPreferences,
              localPreferences.lastSyncedAt,
            );
            await _createPerformanceIndexes();
          }
          if (from < 4) {
            await _addColumnIfMissing(
              m,
              localPreferences,
              localPreferences.soundEnabled,
            );
          }
          if (from < 5) {
            await _addColumnIfMissing(
              m,
              localPreferences,
              localPreferences.vibrationEnabled,
            );
            await _addColumnIfMissing(
              m,
              localPreferences,
              localPreferences.avatarChoice,
            );
            await _addColumnIfMissing(
              m,
              localPreferences,
              localPreferences.googlePhotoUrl,
            );
            await _seedAisleOrderOnly();
          }
          if (from < 6) {
            await _addColumnIfMissing(m, localItems, localItems.price);
            await _addColumnIfMissing(
              m,
              localPreferences,
              localPreferences.planTier,
            );
            await _addColumnIfMissing(
              m,
              localPreferences,
              localPreferences.freeMaxLists,
            );
            await _addColumnIfMissing(
              m,
              localPreferences,
              localPreferences.basicMaxLists,
            );
            await _addColumnIfMissing(
              m,
              localPreferences,
              localPreferences.proMaxLists,
            );
            await _addColumnIfMissing(
              m,
              localPreferences,
              localPreferences.monthlyBudgetArs,
            );
            await _createTableIfMissing(m, localCachedAds);
            await _createTableIfMissing(m, localExpenseHistory);
            await _createPhase5Indexes();
          }
          if (from < 7) {
            await _addColumnIfMissing(
              m,
              localPreferences,
              localPreferences.remindersEnabled,
            );
          }
          if (from < 8) {
            await _addColumnIfMissing(
              m,
              localPreferences,
              localPreferences.dailyAiCount,
            );
            await _addColumnIfMissing(
              m,
              localPreferences,
              localPreferences.lastAiDate,
            );
            await _addColumnIfMissing(
              m,
              localPreferences,
              localPreferences.freeDailyAiLimit,
            );
            await _addColumnIfMissing(
              m,
              localPreferences,
              localPreferences.basicDailyAiLimit,
            );
            await _addColumnIfMissing(
              m,
              localPreferences,
              localPreferences.proDailyAiLimit,
            );
            await _addColumnIfMissing(
              m,
              localPreferences,
              localPreferences.freeMaxAiChars,
            );
            await _addColumnIfMissing(
              m,
              localPreferences,
              localPreferences.basicMaxAiChars,
            );
            await _addColumnIfMissing(
              m,
              localPreferences,
              localPreferences.proMaxAiChars,
            );
            // Seed the new "Limpieza" top-level store and its 5 aisles
            // idempotently without disturbing legacy "Supermercado -> Limpieza" rows.
            await _seedAisleOrderOnly();
          }
          if (from < 9) {
            await _addColumnIfMissing(
              m,
              localPreferences,
              localPreferences.localDisplayName,
            );
            // Seed the new "Panadería" top-level store and its 5 aisles
            // idempotently without disturbing legacy "Supermercado -> Panadería" rows.
            await _seedAisleOrderOnly();
          }
          if (from < 10) {
            await _addColumnIfMissing(
              m,
              localPreferences,
              localPreferences.enterKeySubmits,
            );
          }
          if (from < 11) {
            await _addColumnIfMissing(
              m,
              localPreferences,
              localPreferences.lastCoreActivityAt,
            );
            await _createTableIfMissing(m, localCoreBanners);
          }
          if (from < 12) {
            await _addColumnIfMissing(m, localItems, localItems.brand);
            await _addColumnIfMissing(
              m,
              localLearnedItems,
              localLearnedItems.brand,
            );
          }
          if (from < 13) {
            await _addColumnIfMissing(
              m,
              localItems,
              localItems.quantityDisplay,
            );
          }
        } catch (e, st) {
          ErrorReporterService.instance.recordAndReport(
            e,
            context: KarritoErrorContext.localMigration,
            action: 'drift_upgrade_${from}_to_$to',
            explicitCode: KarritoErrorCatalog.sync04,
            stackTrace: st,
          );
          rethrow;
        }
      },
      beforeOpen: (details) async {
        await customStatement('PRAGMA foreign_keys = ON');
      },
    );
  }

  Future<bool> _tableExists(String tableName) async {
    final rows = await customSelect(
      "SELECT name FROM sqlite_master WHERE type = 'table' AND name = ?",
      variables: [Variable.withString(tableName)],
    ).get();
    return rows.isNotEmpty;
  }

  Future<bool> _columnExists(String tableName, String columnName) async {
    final rows = await customSelect("PRAGMA table_info('$tableName')").get();
    return rows.any((row) => row.read<String>('name') == columnName);
  }

  Future<void> _addColumnIfMissing(
    Migrator m,
    TableInfo<Table, dynamic> table,
    GeneratedColumn<Object> column,
  ) async {
    final exists = await _columnExists(table.actualTableName, column.name);
    if (!exists) {
      await m.addColumn(table, column);
    }
  }

  Future<void> _createTableIfMissing(
    Migrator m,
    TableInfo<Table, dynamic> table,
  ) async {
    final exists = await _tableExists(table.actualTableName);
    if (!exists) {
      await m.createTable(table);
    }
  }

  Future<void> _createPerformanceIndexes() async {
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_local_items_list_store_aisle '
      'ON local_items (list_id, store_category, aisle_name, is_checked, position)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_local_items_sync_status '
      'ON local_items (sync_status, updated_at)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_local_learned_use_count '
      'ON local_learned_items (use_count DESC)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_local_aisle_order_lookup '
      'ON local_aisle_order (store_category, sort_order)',
    );
  }

  Future<void> _createPhase5Indexes() async {
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_local_cached_ads_city_tier '
      'ON local_cached_ads (city, tier, is_active, expires_at)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_local_expense_history_recorded '
      'ON local_expense_history (recorded_at DESC)',
    );
  }

  Future<void> _seedAisleOrderOnly() async {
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

    await batch((b) {
      b.insertAll(
        localAisleOrder,
        aisleEntries,
        mode: InsertMode.insertOrIgnore,
      );
    });
  }

  Future<void> _seedInitialData() async {
    await _seedAisleOrderOnly();

    final now = DateTime.now();
    await into(localLists).insert(
      LocalListsCompanion.insert(
        id: const Uuid().v4(),
        title: StoreHierarchy.defaultListName,
        createdAt: now,
        updatedAt: now,
        syncStatus: const Value('pending'),
      ),
      mode: InsertMode.insertOrIgnore,
    );

    await into(localPreferences).insert(
      LocalPreferencesCompanion.insert(
        id: const Value(1),
        city: const Value(StoreHierarchy.defaultCity),
        themeMode: const Value('system'),
        onboardingCompleted: const Value(false),
        keepScreenOn: const Value(true),
        soundEnabled: const Value(true),
        vibrationEnabled: const Value(true),
        enterKeySubmits: const Value(true),
        avatarChoice: const Value('avatar_1'),
      ),
      mode: InsertMode.insertOrIgnore,
    );
  }

  static QueryExecutor _openConnection() {
    return driftDatabase(
      name: 'karrito_db',
      native: const DriftNativeOptions(
        databaseDirectory: getApplicationSupportDirectory,
      ),
    );
  }
}
