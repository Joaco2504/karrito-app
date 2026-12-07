import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/constants/app_strings.dart';
import '../core/constants/store_hierarchy.dart';
import '../core/errors/error_reporter_service.dart';
import '../core/errors/karrito_error_catalog.dart';
import '../data/local/app_database.dart';
import '../data/models/procesar_lista_response.dart';
import '../data/repositories/shopping_repository.dart';
import '../data/services/ads_cascade_service.dart';
import '../data/services/ai_classifier_service.dart';
import '../data/services/auth_service.dart';
import '../data/services/core_lifecycle_service.dart';
import '../data/services/home_widget_service.dart';
import '../data/services/media_capture_service.dart';
import '../data/services/push_notification_service.dart';
import '../data/services/share_service.dart';
import '../data/services/subscription_service.dart';
import '../data/services/sync_service.dart';
import '../domain/services/currency_formatter.dart';
import '../domain/services/item_text_parser.dart';
import 'core_providers.dart';

class AccountStatus {
  const AccountStatus({
    required this.isAnonymous,
    this.email,
    this.userId,
    this.photoUrl,
    this.displayName,
  });

  final bool isAnonymous;
  final String? email;
  final String? userId;
  final String? photoUrl;
  final String? displayName;
}

class AccountStatusNotifier extends Notifier<AccountStatus> {
  @override
  AccountStatus build() {
    final auth = ref.watch(authServiceProvider);
    final sub = auth.onAuthStateChange.listen((_) {
      refresh();
    });
    ref.onDispose(sub.cancel);

    return AccountStatus(
      isAnonymous: auth.isAnonymous,
      email: auth.currentEmail,
      userId: auth.currentUserId,
      photoUrl: auth.currentPhotoUrl,
      displayName: auth.currentDisplayName,
    );
  }

  void refresh() {
    final auth = ref.read(authServiceProvider);
    state = AccountStatus(
      isAnonymous: auth.isAnonymous,
      email: auth.currentEmail,
      userId: auth.currentUserId,
      photoUrl: auth.currentPhotoUrl,
      displayName: auth.currentDisplayName,
    );
  }
}

final accountStatusProvider =
    NotifierProvider<AccountStatusNotifier, AccountStatus>(
      AccountStatusNotifier.new,
    );

final preferencesProvider = StreamProvider<UserPreferencesEntity>((ref) {
  return ref.watch(shoppingRepositoryProvider).watchPreferences();
});

final shoppingListsProvider = StreamProvider<List<ShoppingListEntity>>((ref) {
  return ref.watch(shoppingRepositoryProvider).watchLists();
});

final aisleOrderMapProvider = StreamProvider<Map<(String, String), int>>((ref) {
  return ref.watch(shoppingRepositoryProvider).watchAisleOrderMap();
});

final learnedItemsProvider = StreamProvider<List<LearnedItemEntity>>((ref) {
  return ref.watch(shoppingRepositoryProvider).watchLearnedItems();
});

class ActiveListIdNotifier extends Notifier<String?> {
  @override
  String? build() => null;

  void select(String listId) {
    state = listId;
  }
}

final activeListIdProvider = NotifierProvider<ActiveListIdNotifier, String?>(
  ActiveListIdNotifier.new,
);

final activeListProvider = Provider<ShoppingListEntity?>((ref) {
  final lists = ref.watch(shoppingListsProvider).value;
  if (lists == null || lists.isEmpty) {
    return null;
  }
  final selectedId = ref.watch(activeListIdProvider);
  if (selectedId == null) {
    return lists.first;
  }
  for (final list in lists) {
    if (list.id == selectedId) {
      return list;
    }
  }
  return lists.first;
});

final activeListItemsProvider = StreamProvider<List<ShoppingItemEntity>>((ref) {
  final activeList = ref.watch(activeListProvider);
  if (activeList == null) {
    return Stream<List<ShoppingItemEntity>>.value(const <ShoppingItemEntity>[]);
  }
  return ref.watch(shoppingRepositoryProvider).watchItemsForList(activeList.id);
});

/// Filtra los ítems de la lista activa por nombre del producto o marca sin
/// distinguir mayúsculas ni tildes, priorizando pendientes y orden oficial de
/// comercios.
List<ShoppingItemEntity> filterActiveListItems({
  required List<ShoppingItemEntity> items,
  required String query,
}) {
  final normalizedQuery = ItemTextParser.normalizeProductName(query);
  if (normalizedQuery.isEmpty) {
    return items;
  }

  final matched = items.where((item) {
    final normalizedName = ItemTextParser.normalizeProductName(item.cleanName);
    if (normalizedName.contains(normalizedQuery)) return true;
    final rawBrand = item.brand?.trim() ?? '';
    if (rawBrand.isNotEmpty) {
      final normalizedBrand = ItemTextParser.normalizeProductName(rawBrand);
      if (normalizedBrand.contains(normalizedQuery)) return true;
    }
    return false;
  }).toList();

  matched.sort((a, b) {
    if (a.isChecked != b.isChecked) {
      return a.isChecked ? 1 : -1;
    }
    final idxA = StoreHierarchy.storeOrder.indexOf(a.storeCategory);
    final idxB = StoreHierarchy.storeOrder.indexOf(b.storeCategory);
    final rankA = idxA >= 0 ? idxA : 999;
    final rankB = idxB >= 0 ? idxB : 999;
    if (rankA != rankB) return rankA.compareTo(rankB);
    final aisleCmp = a.aisleName.compareTo(b.aisleName);
    if (aisleCmp != 0) return aisleCmp;
    return a.position.compareTo(b.position);
  });

  return matched;
}

class ActiveListSearchQueryNotifier extends Notifier<String> {
  @override
  String build() => '';

  void setQuery(String query) {
    if (state != query) {
      state = query;
    }
  }

  void clear() {
    if (state.isNotEmpty) {
      state = '';
    }
  }
}

final activeListSearchQueryProvider =
    NotifierProvider<ActiveListSearchQueryNotifier, String>(
      ActiveListSearchQueryNotifier.new,
    );

final filteredActiveListItemsProvider = Provider<List<ShoppingItemEntity>>((
  ref,
) {
  final items =
      ref.watch(activeListItemsProvider).value ?? const <ShoppingItemEntity>[];
  final query = ref.watch(activeListSearchQueryProvider);
  return filterActiveListItems(items: items, query: query);
});

final activeListPendingAiCountProvider = StreamProvider<int>((ref) {
  final activeList = ref.watch(activeListProvider);
  if (activeList == null) {
    return Stream<int>.value(0);
  }
  return ref
      .watch(shoppingRepositoryProvider)
      .watchPendingAiCount(activeList.id);
});

final cachedAdsProvider = StreamProvider<List<CachedAdEntity>>((ref) {
  return ref.watch(adsCascadeServiceProvider).watchCachedAds();
});

final coreBannersProvider = StreamProvider<List<CoreCachedBannerEntity>>((ref) {
  return ref.watch(adsCascadeServiceProvider).watchCoreBanners();
});

class CoreAppGateNotifier extends Notifier<CoreAppGateState> {
  @override
  CoreAppGateState build() => const CoreAppGateState.allowed();

  void update(CoreAppGateState next) {
    state = next;
  }
}

final coreAppGateProvider =
    NotifierProvider<CoreAppGateNotifier, CoreAppGateState>(
      CoreAppGateNotifier.new,
    );

class PendingWidgetActionNotifier extends Notifier<KarritoWidgetLaunchAction?> {
  @override
  KarritoWidgetLaunchAction? build() => null;

  void dispatch(KarritoWidgetLaunchAction action) {
    state = action;
  }

  void clear() {
    state = null;
  }
}

final pendingWidgetActionProvider =
    NotifierProvider<PendingWidgetActionNotifier, KarritoWidgetLaunchAction?>(
      PendingWidgetActionNotifier.new,
    );

final expenseHistoryProvider = StreamProvider<List<ExpenseHistoryEntity>>((
  ref,
) {
  return ref.watch(shoppingRepositoryProvider).watchExpenseHistory();
});

final effectivePlanTierProvider = Provider<String>((ref) {
  return ref.watch(preferencesProvider).value?.planTier ?? KarritoPlanTier.free;
});

final aiUsageSnapshotProvider = Provider<AiUsageSnapshot>((ref) {
  final prefs = ref.watch(preferencesProvider).value;
  return ShoppingRepository.resolveAiUsageSnapshot(prefs);
});

final maxActiveListsForPlanProvider = Provider<int>((ref) {
  final prefs = ref.watch(preferencesProvider).value;
  final tier = prefs?.planTier ?? KarritoPlanTier.free;
  switch (tier) {
    case KarritoPlanTier.pro:
      return prefs?.proMaxLists ?? 999;
    case KarritoPlanTier.basic:
      return prefs?.basicMaxLists ?? 10;
    default:
      return prefs?.freeMaxLists ?? StoreHierarchy.maxActiveListsPhase2;
  }
});

final activeBannerDecisionProvider = Provider<AdCascadeDecision>((ref) {
  final prefsAsync = ref.watch(preferencesProvider);
  final prefs = prefsAsync.value;
  if (prefs == null) {
    return const AdCascadeDecision.none();
  }
  final banners =
      ref.watch(coreBannersProvider).value ?? const <CoreCachedBannerEntity>[];
  return AdsCascadeSelector.resolveCorePlacement(
    coreBanners: banners,
    placement: CoreAdPlacement.homeBanner,
    planTier: prefs.planTier,
  );
});

final activeInterstitialDecisionProvider = Provider<AdCascadeDecision>((ref) {
  final prefs = ref.watch(preferencesProvider).value;
  if (prefs == null) {
    return const AdCascadeDecision.none();
  }
  final banners =
      ref.watch(coreBannersProvider).value ?? const <CoreCachedBannerEntity>[];
  return AdsCascadeSelector.resolveCorePlacement(
    coreBanners: banners,
    placement: CoreAdPlacement.interstitial,
    planTier: prefs.planTier,
  );
});

class ShoppingUiState {
  const ShoppingUiState({
    this.isSubmitting = false,
    this.isReprocessing = false,
    this.isSyncing = false,
    this.isLinkingGoogle = false,
    this.isProcessingSubscription = false,
    this.isDeletingAccount = false,
    this.feedbackMessage,
    this.isError = false,
    this.messageVersion = 0,
    this.interstitialTriggerVersion = 0,
    this.errorDialogCode,
    this.errorDialogTitle,
    this.errorDialogMessage,
    this.errorDialogVersion = 0,
    this.aiLimitDialogTitle,
    this.aiLimitDialogMessage,
    this.aiLimitDialogShowPlansButton = true,
    this.aiLimitDialogVersion = 0,
  });

  final bool isSubmitting;
  final bool isReprocessing;
  final bool isSyncing;
  final bool isLinkingGoogle;
  final bool isProcessingSubscription;
  final bool isDeletingAccount;
  final String? feedbackMessage;
  final bool isError;
  final int messageVersion;
  final int interstitialTriggerVersion;
  final String? errorDialogCode;
  final String? errorDialogTitle;
  final String? errorDialogMessage;
  final int errorDialogVersion;
  final String? aiLimitDialogTitle;
  final String? aiLimitDialogMessage;
  final bool aiLimitDialogShowPlansButton;
  final int aiLimitDialogVersion;

  ShoppingUiState copyWith({
    bool? isSubmitting,
    bool? isReprocessing,
    bool? isSyncing,
    bool? isLinkingGoogle,
    bool? isProcessingSubscription,
    bool? isDeletingAccount,
    String? feedbackMessage,
    bool clearMessage = false,
    bool? isError,
    int? messageVersion,
    int? interstitialTriggerVersion,
    String? errorDialogCode,
    String? errorDialogTitle,
    String? errorDialogMessage,
    int? errorDialogVersion,
    String? aiLimitDialogTitle,
    String? aiLimitDialogMessage,
    bool? aiLimitDialogShowPlansButton,
    int? aiLimitDialogVersion,
  }) {
    return ShoppingUiState(
      isSubmitting: isSubmitting ?? this.isSubmitting,
      isReprocessing: isReprocessing ?? this.isReprocessing,
      isSyncing: isSyncing ?? this.isSyncing,
      isLinkingGoogle: isLinkingGoogle ?? this.isLinkingGoogle,
      isProcessingSubscription:
          isProcessingSubscription ?? this.isProcessingSubscription,
      isDeletingAccount: isDeletingAccount ?? this.isDeletingAccount,
      feedbackMessage: clearMessage
          ? null
          : (feedbackMessage ?? this.feedbackMessage),
      isError: isError ?? this.isError,
      messageVersion: messageVersion ?? this.messageVersion,
      interstitialTriggerVersion:
          interstitialTriggerVersion ?? this.interstitialTriggerVersion,
      errorDialogCode: errorDialogCode ?? this.errorDialogCode,
      errorDialogTitle: errorDialogTitle ?? this.errorDialogTitle,
      errorDialogMessage: errorDialogMessage ?? this.errorDialogMessage,
      errorDialogVersion: errorDialogVersion ?? this.errorDialogVersion,
      aiLimitDialogTitle: aiLimitDialogTitle ?? this.aiLimitDialogTitle,
      aiLimitDialogMessage: aiLimitDialogMessage ?? this.aiLimitDialogMessage,
      aiLimitDialogShowPlansButton:
          aiLimitDialogShowPlansButton ?? this.aiLimitDialogShowPlansButton,
      aiLimitDialogVersion: aiLimitDialogVersion ?? this.aiLimitDialogVersion,
    );
  }
}

class ShoppingController extends Notifier<ShoppingUiState> {
  @override
  ShoppingUiState build() => const ShoppingUiState();

  ShoppingRepository get _repo => ref.read(shoppingRepositoryProvider);
  SyncService get _sync => ref.read(syncServiceProvider);
  ErrorReporterService get _errorReporter =>
      ref.read(errorReporterServiceProvider);

  void _emitFeedback(String message, {bool isError = false}) {
    state = state.copyWith(
      feedbackMessage: message,
      isError: isError,
      messageVersion: state.messageVersion + 1,
    );
  }

  void _syncErrorReporterContext() {
    final auth = ref.read(authServiceProvider);
    final client = ref.read(supabaseClientProvider);
    final planTier = ref.read(effectivePlanTierProvider);
    _errorReporter.updateSessionContext(
      userId: auth.currentUserId,
      planTier: planTier,
      accessToken: client?.auth.currentSession?.accessToken,
    );
  }

  KarritoResolvedError _reportAndShowError(
    Object error, {
    required KarritoErrorContext context,
    required String action,
    String? explicitCode,
    String? extraTechnicalDetail,
    String? customUserMessage,
    StackTrace? stackTrace,
    bool showDialog = true,
  }) {
    _syncErrorReporterContext();
    final resolved = _errorReporter.recordAndReport(
      error,
      context: context,
      action: action,
      explicitCode: explicitCode,
      extraTechnicalDetail: extraTechnicalDetail,
      customUserMessage: customUserMessage,
      stackTrace: stackTrace,
    );
    if (showDialog) {
      state = state.copyWith(
        errorDialogCode: resolved.code,
        errorDialogTitle: resolved.userTitle,
        errorDialogMessage: resolved.userMessage,
        errorDialogVersion: state.errorDialogVersion + 1,
      );
    }
    return resolved;
  }

  /// Punto de entrada público para errores de captura multimedia (voz, cámara,
  /// galería o recetas) que ocurren antes de enviar la carga al controlador.
  void reportMediaError(
    Object error, {
    required KarritoErrorContext context,
    required String action,
    String? explicitCode,
    String? customUserMessage,
    StackTrace? stackTrace,
  }) {
    _reportAndShowError(
      error,
      context: context,
      action: action,
      explicitCode: explicitCode,
      customUserMessage: customUserMessage,
      stackTrace: stackTrace,
      showDialog: true,
    );
  }

  void _emitAiLimitDialog({required String title, required String message}) {
    final canUpgrade = ref.read(aiUsageSnapshotProvider).canUpgrade;
    state = state.copyWith(
      aiLimitDialogTitle: title,
      aiLimitDialogMessage: message,
      aiLimitDialogShowPlansButton: canUpgrade,
      aiLimitDialogVersion: state.aiLimitDialogVersion + 1,
    );
  }

  void _triggerBackgroundSync() {
    if (!ref.read(isOnlineProvider)) return;
    unawaited(
      _sync.syncAll().catchError((Object error, StackTrace stack) {
        debugPrint('Karrito background sync ignored: $error');
        if (ErrorReporterService.isTransientGatewayError(error)) {
          return;
        }
        if (ref.read(isOnlineProvider)) {
          _reportAndShowError(
            error,
            context: KarritoErrorContext.sync,
            action: 'backgroundSync',
            stackTrace: stack,
            showDialog: false,
          );
        }
      }),
    );
  }

  /// Adds items from user text. Returns `true` when input can be cleared
  /// (saved locally, via AI, or offline), and `false` on validation/quota errors.
  Future<bool> addItems(String rawText) async {
    final activeList = ref.read(activeListProvider);
    if (activeList == null) return false;
    if (state.isSubmitting) return false;

    state = state.copyWith(isSubmitting: true, clearMessage: true);
    try {
      final isOnline = ref.read(isOnlineProvider);
      final outcome = await _repo.addItemsFromInput(
        listId: activeList.id,
        rawInput: rawText,
        isOnline: isOnline,
      );

      if (outcome.savedOfflineCount > 0 && outcome.fromLocalCount == 0) {
        _emitFeedback(AppStrings.savedOfflineNotice);
      } else if (outcome.fromLocalCount == outcome.addedCount &&
          outcome.addedCount > 0) {
        _emitFeedback(
          AppStrings.addedItemsNotice(
            outcome.addedCount,
            fromLocal: outcome.fromLocalCount,
          ),
        );
      } else if (outcome.addedCount > 0) {
        _emitFeedback(AppStrings.addedItemsNotice(outcome.addedCount));
      } else {
        _emitFeedback(AppStrings.noProductsDetectedError, isError: true);
        return false;
      }

      if (outcome.fromAiCount > 0) {
        state = state.copyWith(
          interstitialTriggerVersion: state.interstitialTriggerVersion + 1,
        );
      }

      _triggerBackgroundSync();
      return true;
    } on ShoppingActionException catch (e) {
      _emitFeedback(e.message, isError: true);
      return false;
    } on AiQuotaExceededException catch (e) {
      _emitAiLimitDialog(
        title: AppStrings.aiLimitDialogTitle,
        message: e.userMessage,
      );
      return false;
    } on AiCharacterLimitExceededException catch (e) {
      _emitAiLimitDialog(
        title: AppStrings.aiCharLimitDialogTitle,
        message: e.userMessage,
      );
      return false;
    } on AiProRequiredException catch (e) {
      _emitFeedback(e.userMessage, isError: true);
      return false;
    } on AiUserBannedException catch (e) {
      _emitFeedback(e.userMessage, isError: true);
      return false;
    } on AiClassifierException catch (e, stack) {
      _reportAndShowError(
        e,
        context: KarritoErrorContext.textList,
        action: 'addItems',
        explicitCode: e.errorCode,
        extraTechnicalDetail: e.technicalDetail,
        customUserMessage: e.userMessage,
        stackTrace: stack,
      );
      return false;
    } catch (error, stack) {
      _reportAndShowError(
        error,
        context: KarritoErrorContext.textList,
        action: 'addItems',
        stackTrace: stack,
      );
      return false;
    } finally {
      state = state.copyWith(isSubmitting: false);
    }
  }

  Future<void> addFromFrequent(LearnedItemEntity learnedItem) async {
    final activeList = ref.read(activeListProvider);
    if (activeList == null) return;
    await _repo.addLearnedItemToList(
      listId: activeList.id,
      learnedItem: learnedItem,
    );
    _triggerBackgroundSync();
  }

  Future<void> removeFromFrequent(LearnedItemEntity learnedItem) async {
    await _repo.removeLearnedItem(learnedItem.normalizedName);
    _triggerBackgroundSync();
  }

  Future<List<String>> getAislesForStore(String storeCategory) {
    return _repo.getAislesForStore(storeCategory);
  }

  Future<void> saveAisleOrder({
    required String storeCategory,
    required List<String> orderedAisles,
  }) async {
    await _repo.saveAisleOrder(
      storeCategory: storeCategory,
      orderedAisles: orderedAisles,
    );
    _emitFeedback(AppStrings.reorderSuccessNotice(storeCategory));
    _triggerBackgroundSync();
  }

  Future<void> reprocessPendingAi({bool userTriggered = false}) async {
    if (state.isReprocessing) return;
    final isOnline = ref.read(isOnlineProvider);
    if (!isOnline) {
      if (userTriggered) {
        _emitFeedback(AppStrings.networkFallbackError, isError: true);
      }
      return;
    }

    state = state.copyWith(isReprocessing: true);
    try {
      final resolved = await _repo.reprocessPendingAiItems();
      if (resolved > 0) {
        _emitFeedback(AppStrings.reprocessSuccessNotice);
        _triggerBackgroundSync();
      }
    } on AiQuotaExceededException catch (e) {
      if (userTriggered) {
        _emitAiLimitDialog(
          title: AppStrings.aiLimitDialogTitle,
          message: e.userMessage,
        );
      }
    } on AiCharacterLimitExceededException catch (e) {
      if (userTriggered) {
        _emitAiLimitDialog(
          title: AppStrings.aiCharLimitDialogTitle,
          message: e.userMessage,
        );
      }
    } on AiProRequiredException catch (e) {
      if (userTriggered) {
        _emitFeedback(e.userMessage, isError: true);
      }
    } on AiUserBannedException catch (e) {
      if (userTriggered) {
        _emitFeedback(e.userMessage, isError: true);
      }
    } on AiClassifierException catch (e, stack) {
      _reportAndShowError(
        e,
        context: KarritoErrorContext.textList,
        action: 'reprocessPendingAi',
        explicitCode: e.errorCode,
        extraTechnicalDetail: e.technicalDetail,
        customUserMessage: e.userMessage,
        stackTrace: stack,
        showDialog: userTriggered,
      );
    } catch (error, stack) {
      _reportAndShowError(
        error,
        context: KarritoErrorContext.textList,
        action: 'reprocessPendingAi',
        stackTrace: stack,
        showDialog: userTriggered,
      );
    } finally {
      state = state.copyWith(isReprocessing: false);
    }
  }

  Future<void> syncNow({bool userTriggered = false}) async {
    if (state.isSyncing) return;
    if (!ref.read(isOnlineProvider)) {
      if (userTriggered) {
        _emitFeedback(AppStrings.syncFailedError, isError: true);
      }
      return;
    }

    state = state.copyWith(isSyncing: true);
    try {
      await _sync.syncAll();
      ref.read(accountStatusProvider.notifier).refresh();
      if (userTriggered) {
        _emitFeedback(AppStrings.syncCompletedNotice);
      }
    } catch (error, stack) {
      debugPrint('Karrito syncNow failed: $error');
      if (ErrorReporterService.isTransientGatewayError(error)) {
        if (userTriggered) {
          _emitFeedback(AppStrings.syncFailedError, isError: true);
        }
        return;
      }
      _reportAndShowError(
        error,
        context: KarritoErrorContext.sync,
        action: 'syncNow',
        stackTrace: stack,
        showDialog: userTriggered,
      );
    } finally {
      state = state.copyWith(isSyncing: false);
    }
  }

  Future<bool> linkGoogleAccount({
    bool completeOnboardingAfter = false,
    String? city,
  }) async {
    if (state.isLinkingGoogle) return false;
    if (!ref.read(isOnlineProvider)) {
      _emitFeedback(AppStrings.googleOfflineError, isError: true);
      return false;
    }

    state = state.copyWith(isLinkingGoogle: true);
    try {
      // Ensure deferred Supabase initialization has finished before Google auth
      // (important if the user taps Google Sign-In immediately on onboarding).
      if (ref.read(supabaseClientProvider) == null) {
        final ready = await ref.read(supabaseInitializerProvider)();
        if (ready && ref.read(supabaseClientProvider) == null) {
          ref.invalidate(supabaseClientProvider);
        }
      }

      GoogleLinkOutcome? outcome;
      try {
        outcome = await ref.read(authServiceProvider).linkOrSignInWithGoogle();
        if (outcome == null) {
          return false;
        }

        // Immediately refresh UI so the linked account shows up even if sync fails.
        ref.read(accountStatusProvider.notifier).refresh();
        unawaited(
          ref.read(subscriptionServiceProvider).identifyUser(outcome.userId),
        );
        unawaited(
          ref
              .read(pushNotificationServiceProvider)
              .syncDeviceTokenForActiveSession(outcome.userId),
        );

        final currentPrefs = ref.read(preferencesProvider).value;
        final hasGooglePhoto =
            outcome.photoUrl != null && outcome.photoUrl!.trim().isNotEmpty;
        final currentChoice = currentPrefs?.avatarChoice ?? 'avatar_1';
        final nextAvatarChoice =
            hasGooglePhoto &&
                (currentChoice == 'avatar_1' || currentChoice == 'google')
            ? 'google'
            : null;

        await _repo.updatePreferences(
          city: city,
          onboardingCompleted: completeOnboardingAfter ? true : null,
          googlePhotoUrl: hasGooglePhoto ? outcome.photoUrl!.trim() : null,
          avatarChoice: nextAvatarChoice,
        );

        if (outcome.switchedUid) {
          final remapped = await _repo.prepareLocalDataForAccountSwitch(
            outcome.userId,
          );
          final currentActiveId = ref.read(activeListIdProvider);
          if (currentActiveId != null &&
              remapped.containsKey(currentActiveId)) {
            ref
                .read(activeListIdProvider.notifier)
                .select(remapped[currentActiveId]!);
          }
        }
      } on AuthActionException catch (e, stack) {
        _reportAndShowError(
          e,
          context: KarritoErrorContext.googleAuth,
          action: 'linkGoogleAccount',
          explicitCode: e.errorCode,
          extraTechnicalDetail: e.technicalDetails,
          customUserMessage: e.message,
          stackTrace: stack,
        );
        return false;
      } catch (error, stack) {
        debugPrint('Karrito linkGoogleAccount auth error: $error');
        _reportAndShowError(
          error,
          context: KarritoErrorContext.googleAuth,
          action: 'linkGoogleAccount',
          stackTrace: stack,
        );
        return false;
      }

      try {
        await _sync.syncAll();
        ref.read(accountStatusProvider.notifier).refresh();
        unawaited(
          recordCoreActivityIfNeeded(force: true, localityOverride: city),
        );
        _emitFeedback(AppStrings.googleLinkedNotice);
      } catch (syncError, stack) {
        debugPrint(
          'Karrito linkGoogleAccount post-link sync deferred: $syncError',
        );
        ref.read(accountStatusProvider.notifier).refresh();
        _reportAndShowError(
          syncError,
          context: KarritoErrorContext.sync,
          action: 'linkGoogleAccount.postSync',
          customUserMessage: AppStrings.googleLinkedSyncPendingNotice,
          stackTrace: stack,
        );
      }
      return true;
    } finally {
      state = state.copyWith(isLinkingGoogle: false);
    }
  }

  Future<void> signOutToGuest() async {
    if (state.isLinkingGoogle) return;
    state = state.copyWith(isLinkingGoogle: true);
    try {
      // Eliminar únicamente el token FCM de este dispositivo en `core.device_tokens`
      // antes de cerrar sesión para que la RLS (`auth.uid() = user_id`) lo autorice.
      final previousUserId = ref.read(authServiceProvider).currentUserId;
      await ref
          .read(pushNotificationServiceProvider)
          .unregisterCurrentDeviceToken(previousUserId);

      await ref.read(authServiceProvider).signOutToGuest();
      ref.read(accountStatusProvider.notifier).refresh();

      final newGuestUid = ref.read(authServiceProvider).currentUserId;
      final remapped = await _repo.prepareLocalDataForAccountSwitch(
        newGuestUid,
      );
      final currentActiveId = ref.read(activeListIdProvider);
      if (currentActiveId != null && remapped.containsKey(currentActiveId)) {
        ref
            .read(activeListIdProvider.notifier)
            .select(remapped[currentActiveId]!);
      }

      final currentChoice =
          ref.read(preferencesProvider).value?.avatarChoice ?? 'avatar_1';
      await _repo.updatePreferences(
        clearGooglePhotoUrl: true,
        avatarChoice: currentChoice == 'google' ? 'avatar_1' : null,
      );

      _emitFeedback(AppStrings.signedOutNotice);
    } catch (error, stack) {
      debugPrint('Karrito signOutToGuest warning: $error');
      _reportAndShowError(
        error,
        context: KarritoErrorContext.signOut,
        action: 'signOutToGuest',
        explicitCode: KarritoErrorCatalog.auth05,
        stackTrace: stack,
        showDialog: false,
      );
      _emitFeedback(AppStrings.signedOutNotice);
    } finally {
      state = state.copyWith(isLinkingGoogle: false);
    }
  }

  Future<LiveShareOutcome?> enableLiveShareForActiveList() async {
    final activeList = ref.read(activeListProvider);
    if (activeList == null) return null;

    if (!ref.read(isOnlineProvider)) {
      _emitFeedback(AppStrings.liveOfflineError, isError: true);
      return null;
    }

    try {
      final outcome = await _sync.enableLiveShare(activeList);
      if (!outcome.requiresPro) {
        unawaited(
          ref
              .read(pushNotificationServiceProvider)
              .requestPermissionAndRegisterToken(
                ref.read(authServiceProvider).currentUserId,
              ),
        );
      }
      return outcome;
    } on ShoppingActionException catch (e) {
      _emitFeedback(e.message, isError: true);
      return null;
    } catch (error, stack) {
      _reportAndShowError(
        error,
        context: KarritoErrorContext.liveShare,
        action: 'enableLiveShare',
        stackTrace: stack,
      );
      return null;
    }
  }

  Future<bool> stopLiveShareForActiveList() async {
    final activeList = ref.read(activeListProvider);
    if (activeList == null) return false;
    if (!ref.read(isOnlineProvider)) {
      _emitFeedback(AppStrings.liveOfflineError, isError: true);
      return false;
    }

    try {
      await _sync.stopLiveShare(activeList);
      _emitFeedback(AppStrings.stopLiveShareSuccessNotice);
      return true;
    } on ShoppingActionException catch (e) {
      _emitFeedback(e.message, isError: true);
      return false;
    } catch (error, stack) {
      _reportAndShowError(
        error,
        context: KarritoErrorContext.liveShare,
        action: 'stopLiveShare',
        stackTrace: stack,
      );
      return false;
    }
  }

  Future<bool> leaveSharedListForActiveList() async {
    final activeList = ref.read(activeListProvider);
    if (activeList == null) return false;

    try {
      final replacementId = await _repo.leaveSharedList(activeList.id);
      if (replacementId != null) {
        ref.read(activeListIdProvider.notifier).select(replacementId);
      }
      _triggerBackgroundSync();
      _emitFeedback(AppStrings.leaveSharedListSuccessNotice(activeList.title));
      return true;
    } on ShoppingActionException catch (e) {
      _emitFeedback(e.message, isError: true);
      return false;
    } catch (error, stack) {
      _reportAndShowError(
        error,
        context: KarritoErrorContext.liveShare,
        action: 'leaveSharedList',
        stackTrace: stack,
      );
      return false;
    }
  }

  Future<String?> joinSharedListByCode(String code) async {
    if (!ref.read(isOnlineProvider)) {
      return AppStrings.liveOfflineError;
    }

    try {
      final result = await _sync.joinSharedListByCode(code);
      ref.read(activeListIdProvider.notifier).select(result.listId);
      unawaited(
        ref
            .read(pushNotificationServiceProvider)
            .requestPermissionAndRegisterToken(
              ref.read(authServiceProvider).currentUserId,
            ),
      );
      _emitFeedback(AppStrings.liveJoinedNotice(result.title));
      return null;
    } on ShoppingActionException catch (e) {
      return e.message;
    } catch (error, stack) {
      final resolved = _reportAndShowError(
        error,
        context: KarritoErrorContext.liveShare,
        action: 'joinSharedListByCode',
        stackTrace: stack,
        showDialog: false,
      );
      return '${resolved.userMessage} (${resolved.code})';
    }
  }

  Future<void> toggleItemChecked(ShoppingItemEntity item) async {
    final willCheck = !item.isChecked;
    if (willCheck) {
      final prefs = ref.read(preferencesProvider).value;
      final soundEnabled = prefs?.soundEnabled ?? true;
      final vibrationEnabled = prefs?.vibrationEnabled ?? true;
      if (soundEnabled || vibrationEnabled) {
        unawaited(
          ref
              .read(soundFeedbackServiceProvider)
              .playItemCheckedFeedback(
                playSound: soundEnabled,
                triggerVibration: vibrationEnabled,
              ),
        );
      }
    }
    await _repo.toggleItemChecked(item);
    _triggerBackgroundSync();
  }

  Future<void> _syncRemindersAndHomeWidgetForActiveList(
    ShoppingListEntity activeList, {
    bool forceWidgetSync = false,
  }) async {
    final currentItems = await _repo.getItemsForList(activeList.id);
    final remainingPending = currentItems.where((i) => !i.isChecked).toList();
    final prefs = ref.read(preferencesProvider).value;
    final pushService = ref.read(pushNotificationServiceProvider);
    if (remainingPending.isEmpty || prefs?.remindersEnabled != true) {
      unawaited(pushService.cancelPendingItemsReminder());
    } else {
      unawaited(
        pushService.schedulePendingItemsReminder(
          pendingCount: remainingPending.length,
          listTitle: activeList.title,
          sampleItemNames:
              FirebasePushNotificationService.buildSampleItemLabels(
                remainingPending,
              ),
        ),
      );
    }

    try {
      final aisleOrderMap = await _repo.getAisleOrderMap();
      unawaited(
        ref
            .read(homeWidgetServiceProvider)
            .syncActiveListSnapshot(
              KarritoWidgetSnapshot.fromListAndItems(
                activeList: activeList,
                items: currentItems,
                aisleOrderMap: aisleOrderMap,
              ),
              force: forceWidgetSync,
            ),
      );
    } catch (e) {
      debugPrint('Karrito widget sync after bulk toggle skipped: $e');
    }
  }

  /// Consume los `itemId` tildados directamente desde el widget de Android
  /// (`pending_widget_toggles`), los marca como comprados (`isChecked = true`)
  /// en Drift, dispara la sincronización remota y actualiza recordatorios y
  /// snapshot del widget.
  Future<int> syncPendingWidgetToggles() async {
    final toggledIds = await ref
        .read(homeWidgetServiceProvider)
        .consumePendingWidgetToggles();
    if (toggledIds.isEmpty) return 0;

    final updated = await _repo.applyPendingWidgetToggles(toggledIds);
    if (updated > 0) {
      _triggerBackgroundSync();
    }

    final activeList = ref.read(activeListProvider);
    if (activeList != null) {
      await _syncRemindersAndHomeWidgetForActiveList(
        activeList,
        forceWidgetSync: true,
      );
    }
    return updated;
  }

  /// Marca todos los productos pendientes de [storeCategory] en la lista activa
  /// en una sola operación, dispara sincronización, actualiza el widget nativo
  /// de Android y cancela o reprograma el recordatorio local. Devuelve los IDs
  /// modificados para habilitar «Deshacer».
  Future<List<String>> markAllPendingInStoreForActiveList(
    String storeCategory,
  ) async {
    final activeList = ref.read(activeListProvider);
    if (activeList == null) return const <String>[];

    final markedIds = await _repo.markAllPendingInStore(
      listId: activeList.id,
      storeCategory: storeCategory,
    );
    if (markedIds.isEmpty) return const <String>[];

    final prefs = ref.read(preferencesProvider).value;
    final soundEnabled = prefs?.soundEnabled ?? true;
    final vibrationEnabled = prefs?.vibrationEnabled ?? true;
    if (soundEnabled || vibrationEnabled) {
      unawaited(
        ref
            .read(soundFeedbackServiceProvider)
            .playItemCheckedFeedback(
              playSound: soundEnabled,
              triggerVibration: vibrationEnabled,
            ),
      );
    }

    _triggerBackgroundSync();
    await _syncRemindersAndHomeWidgetForActiveList(activeList);

    return markedIds;
  }

  /// Desmarca todos los productos tachados de [storeCategory] en la lista
  /// activa en una sola operación, sincroniza en segundo plano y actualiza los
  /// recordatorios locales y el widget nativo de Android. Devuelve los IDs
  /// modificados para habilitar «Deshacer».
  Future<List<String>> unmarkAllCheckedInStoreForActiveList(
    String storeCategory,
  ) async {
    final activeList = ref.read(activeListProvider);
    if (activeList == null) return const <String>[];

    final unmarkedIds = await _repo.unmarkAllCheckedInStore(
      listId: activeList.id,
      storeCategory: storeCategory,
    );
    if (unmarkedIds.isEmpty) return const <String>[];

    _triggerBackgroundSync();
    await _syncRemindersAndHomeWidgetForActiveList(activeList);

    return unmarkedIds;
  }

  /// Revierte un cambio masivo de selección del rubro restaurando
  /// `isChecked = restoreChecked` únicamente en [itemIds], sincronizando y
  /// actualizando los recordatorios locales y el widget de Android.
  Future<void> undoStoreSelectionChange({
    required List<String> itemIds,
    required bool restoreChecked,
  }) async {
    final activeList = ref.read(activeListProvider);
    if (activeList == null || itemIds.isEmpty) return;
    await _repo.setItemsCheckedByIds(
      listId: activeList.id,
      itemIds: itemIds,
      isChecked: restoreChecked,
    );
    _triggerBackgroundSync();
    await _syncRemindersAndHomeWidgetForActiveList(activeList);
  }

  /// Deshace un «Marcar todo» restaurando `isChecked = false` únicamente en
  /// [itemIds], sincronizando y re-evaluando recordatorios y widget nativo.
  Future<void> undoMarkItemsChecked(List<String> itemIds) {
    return undoStoreSelectionChange(itemIds: itemIds, restoreChecked: false);
  }

  Future<bool> updateItem({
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
    try {
      await _repo.updateItemAndLearn(
        original: original,
        cleanName: cleanName,
        quantity: quantity,
        unit: unit,
        storeCategory: storeCategory,
        aisleName: aisleName,
        quantityDisplay: quantityDisplay,
        updateQuantityDisplay: updateQuantityDisplay,
        brand: brand,
        updateBrand: updateBrand,
        price: price,
        updatePrice: updatePrice,
      );
      _triggerBackgroundSync();
      return true;
    } on ShoppingActionException catch (e) {
      _emitFeedback(e.message, isError: true);
      return false;
    } catch (error, stack) {
      _reportAndShowError(
        error,
        context: KarritoErrorContext.localDb,
        action: 'updateItem',
        stackTrace: stack,
      );
      return false;
    }
  }

  Future<void> updateItemPrice(ShoppingItemEntity item, double? price) async {
    await _repo.updateItemPrice(item: item, price: price);
  }

  Future<bool> saveShoppingExpensesForActiveList() async {
    final activeList = ref.read(activeListProvider);
    if (activeList == null) return false;
    final items = ref.read(activeListItemsProvider).value ?? const [];

    try {
      final result = await _repo.recordShoppingExpenses(
        list: activeList,
        items: items,
      );
      _emitFeedback(
        AppStrings.cartExpenseSavedNotice(
          CurrencyFormatter.formatArs(result.totalRecorded),
        ),
      );
      unawaited(
        ref.read(pushNotificationServiceProvider).cancelPendingItemsReminder(),
      );
      return true;
    } on ShoppingActionException catch (e) {
      _emitFeedback(e.message, isError: true);
      return false;
    } catch (error, stack) {
      _reportAndShowError(
        error,
        context: KarritoErrorContext.localDb,
        action: 'saveShoppingExpenses',
        stackTrace: stack,
      );
      return false;
    }
  }

  Future<void> deleteExpenseRecord(String id) async {
    await _repo.deleteExpenseRecord(id);
  }

  Future<void> setMonthlyBudget(double? budgetArs) async {
    if (budgetArs == null || budgetArs <= 0) {
      await _repo.updatePreferences(clearMonthlyBudget: true);
    } else {
      await _repo.updatePreferences(monthlyBudgetArs: budgetArs);
    }
  }

  Future<bool> addItemsFromVoicePayload(EncodedVoicePayload payload) async {
    final activeList = ref.read(activeListProvider);
    if (activeList == null || state.isSubmitting) return false;
    if (!ref.read(isOnlineProvider)) {
      _emitFeedback(AppStrings.proMediaOfflineError, isError: true);
      return false;
    }

    state = state.copyWith(isSubmitting: true, clearMessage: true);
    try {
      final outcome = await _repo.addItemsFromAudio(
        listId: activeList.id,
        audioBase64: payload.base64Data,
        mimeType: payload.mimeType,
      );
      if (outcome.addedCount > 0) {
        _emitFeedback(AppStrings.addedItemsNotice(outcome.addedCount));
      } else {
        _emitFeedback(
          'No detectamos productos claros en ese audio. Probá dictar más pausado.',
          isError: true,
        );
      }
      _triggerBackgroundSync();
      return outcome.addedCount > 0;
    } on AiQuotaExceededException catch (e) {
      _emitAiLimitDialog(
        title: AppStrings.aiLimitDialogTitle,
        message: e.userMessage,
      );
      return false;
    } on AiProRequiredException catch (e) {
      _emitFeedback(e.userMessage, isError: true);
      return false;
    } on AiUserBannedException catch (e) {
      _emitFeedback(e.userMessage, isError: true);
      return false;
    } on AiClassifierException catch (e, stack) {
      _reportAndShowError(
        e,
        context: KarritoErrorContext.voice,
        action: 'addItemsFromVoicePayload',
        explicitCode: e.errorCode,
        extraTechnicalDetail: e.technicalDetail,
        customUserMessage: e.userMessage,
        stackTrace: stack,
      );
      return false;
    } catch (error, stack) {
      _reportAndShowError(
        error,
        context: KarritoErrorContext.voice,
        action: 'addItemsFromVoicePayload',
        stackTrace: stack,
      );
      return false;
    } finally {
      state = state.copyWith(isSubmitting: false);
    }
  }

  Future<bool> addItemsFromImagePayload(EncodedImagePayload payload) async {
    final activeList = ref.read(activeListProvider);
    if (activeList == null || state.isSubmitting) return false;
    if (!ref.read(isOnlineProvider)) {
      _emitFeedback(AppStrings.proMediaOfflineError, isError: true);
      return false;
    }

    state = state.copyWith(isSubmitting: true, clearMessage: true);
    try {
      final outcome = await _repo.addItemsFromImage(
        listId: activeList.id,
        imageBase64: payload.base64Data,
        mimeType: payload.mimeType,
      );
      if (outcome.addedCount > 0) {
        _emitFeedback(AppStrings.addedItemsNotice(outcome.addedCount));
      } else {
        _emitFeedback(
          'No pudimos leer productos en esa foto. Probá con mejor luz o acercando la cámara.',
          isError: true,
        );
      }
      _triggerBackgroundSync();
      return outcome.addedCount > 0;
    } on AiQuotaExceededException catch (e) {
      _emitAiLimitDialog(
        title: AppStrings.aiLimitDialogTitle,
        message: e.userMessage,
      );
      return false;
    } on AiProRequiredException catch (e) {
      _emitFeedback(e.userMessage, isError: true);
      return false;
    } on AiUserBannedException catch (e) {
      _emitFeedback(e.userMessage, isError: true);
      return false;
    } on AiClassifierException catch (e, stack) {
      _reportAndShowError(
        e,
        context: KarritoErrorContext.photo,
        action: 'addItemsFromImagePayload',
        explicitCode: e.errorCode,
        extraTechnicalDetail: e.technicalDetail,
        customUserMessage: e.userMessage,
        stackTrace: stack,
      );
      return false;
    } catch (error, stack) {
      _reportAndShowError(
        error,
        context: KarritoErrorContext.photo,
        action: 'addItemsFromImagePayload',
        stackTrace: stack,
      );
      return false;
    } finally {
      state = state.copyWith(isSubmitting: false);
    }
  }

  Future<bool> importRecipeOrProjectText(String rawText) async {
    final activeList = ref.read(activeListProvider);
    if (activeList == null || state.isSubmitting) return false;

    state = state.copyWith(isSubmitting: true, clearMessage: true);
    try {
      final outcome = await _repo.importRecipeOrProject(
        listId: activeList.id,
        rawText: rawText,
        isOnline: ref.read(isOnlineProvider),
      );
      if (outcome.addedCount > 0) {
        _emitFeedback(AppStrings.addedItemsNotice(outcome.addedCount));
        _triggerBackgroundSync();
        return true;
      }
      _emitFeedback(AppStrings.recipeNoItemsDetectedError, isError: true);
      return false;
    } on ShoppingActionException catch (e) {
      _emitFeedback(e.message, isError: true);
      return false;
    } on AiQuotaExceededException catch (e) {
      _emitAiLimitDialog(
        title: AppStrings.aiLimitDialogTitle,
        message: e.userMessage,
      );
      return false;
    } on AiCharacterLimitExceededException catch (e) {
      _emitAiLimitDialog(
        title: AppStrings.aiCharLimitDialogTitle,
        message: e.userMessage,
      );
      return false;
    } on AiProRequiredException catch (e) {
      _emitFeedback(e.userMessage, isError: true);
      return false;
    } on AiUserBannedException catch (e) {
      _emitFeedback(e.userMessage, isError: true);
      return false;
    } on AiClassifierException catch (e, stack) {
      _reportAndShowError(
        e,
        context: KarritoErrorContext.recipe,
        action: 'importRecipeOrProjectText',
        explicitCode: e.errorCode,
        extraTechnicalDetail: e.technicalDetail,
        customUserMessage: e.userMessage,
        stackTrace: stack,
      );
      return false;
    } catch (error, stack) {
      _reportAndShowError(
        error,
        context: KarritoErrorContext.recipe,
        action: 'importRecipeOrProjectText',
        stackTrace: stack,
      );
      return false;
    } finally {
      state = state.copyWith(isSubmitting: false);
    }
  }

  /// Generates a normalized ingredient preview for a typed recipe or meal name.
  Future<List<ProcessedAiItem>> previewRecipeFromText(String rawText) {
    return _repo.previewRecipeFromText(
      rawText: rawText,
      isOnline: ref.read(isOnlineProvider),
    );
  }

  /// Generates a normalized ingredient preview from a compressed recipe photo
  /// or screenshot (`karrito-media-guard`: <= 1024 px JPEG 75%).
  Future<List<ProcessedAiItem>> previewRecipeFromImage(
    EncodedImagePayload payload, {
    String? dishHint,
  }) {
    return _repo.previewRecipeFromImage(
      imageBase64: payload.base64Data,
      mimeType: payload.mimeType,
      dishHint: dishHint,
      isOnline: ref.read(isOnlineProvider),
    );
  }

  /// Saves only the ingredients selected in the recipe preview checklist.
  Future<bool> addSelectedRecipeItems(
    List<ProcessedAiItem> selectedItems, {
    String fallbackRawText = 'Receta importada',
  }) async {
    final activeList = ref.read(activeListProvider);
    if (activeList == null || selectedItems.isEmpty) return false;
    final added = await _repo.addSelectedProcessedItems(
      listId: activeList.id,
      items: selectedItems,
      fallbackRawText: fallbackRawText,
    );
    if (added > 0) {
      _emitFeedback(AppStrings.addedItemsNotice(added));
      _triggerBackgroundSync();
    }
    return added > 0;
  }

  Future<bool> purchaseMonthlyPlan(String targetTier) async {
    if (state.isProcessingSubscription) return false;
    state = state.copyWith(isProcessingSubscription: true);
    try {
      final outcome = await ref
          .read(subscriptionServiceProvider)
          .purchaseMonthlyPlan(targetTier);
      if (outcome.succeeded) {
        await _repo.updatePreferences(planTier: outcome.planTier);
        unawaited(_sync.refreshAccountPlanAndConfig());
        if (outcome.message != null) {
          _emitFeedback(outcome.message!, isError: false);
        }
        return true;
      }
      // Voluntary cancellation in Google Play Billing stays silent.
      if (outcome.cancelled) {
        return false;
      }
      _reportAndShowError(
        outcome.technicalDetail ?? outcome.message ?? 'Purchase failed',
        context: KarritoErrorContext.purchase,
        action: 'purchaseMonthlyPlan',
        explicitCode: outcome.errorCode ?? KarritoErrorCatalog.pay02,
        extraTechnicalDetail: outcome.technicalDetail,
        customUserMessage: outcome.message,
      );
      return false;
    } catch (error, stack) {
      _reportAndShowError(
        error,
        context: KarritoErrorContext.purchase,
        action: 'purchaseMonthlyPlan',
        stackTrace: stack,
      );
      return false;
    } finally {
      state = state.copyWith(isProcessingSubscription: false);
    }
  }

  Future<void> restorePurchases() async {
    if (state.isProcessingSubscription) return;
    state = state.copyWith(isProcessingSubscription: true);
    try {
      final outcome = await ref
          .read(subscriptionServiceProvider)
          .restorePurchases();
      if (outcome.succeeded) {
        await _repo.updatePreferences(planTier: outcome.planTier);
        unawaited(_sync.refreshAccountPlanAndConfig());
        if (outcome.message != null) {
          _emitFeedback(outcome.message!, isError: false);
        }
        return;
      }
      if (outcome.errorCode != null) {
        _reportAndShowError(
          outcome.technicalDetail ?? outcome.message ?? 'Restore failed',
          context: KarritoErrorContext.restorePurchases,
          action: 'restorePurchases',
          explicitCode: outcome.errorCode,
          extraTechnicalDetail: outcome.technicalDetail,
          customUserMessage: outcome.message,
        );
      } else if (outcome.message != null) {
        _emitFeedback(outcome.message!, isError: false);
      }
    } catch (error, stack) {
      _reportAndShowError(
        error,
        context: KarritoErrorContext.restorePurchases,
        action: 'restorePurchases',
        stackTrace: stack,
      );
    } finally {
      state = state.copyWith(isProcessingSubscription: false);
    }
  }

  Future<void> recordCoreActivityIfNeeded({
    bool force = false,
    String? localityOverride,
  }) async {
    if (!ref.read(isOnlineProvider)) return;
    final prefs = ref.read(preferencesProvider).value;
    final rawLocality =
        localityOverride ??
        (prefs?.onboardingCompleted == true ? prefs?.city : null);
    final outcome = await ref
        .read(coreLifecycleServiceProvider)
        .recordActivityIfNeeded(rawLocality: rawLocality, force: force);
    if (outcome != null && !outcome.skippedByThrottle) {
      ref.read(coreAppGateProvider.notifier).update(outcome.gateState);
    }
  }

  Future<void> refreshPlanAndAds() async {
    if (!ref.read(isOnlineProvider)) return;
    final prefs = ref.read(preferencesProvider).value;
    final rawLocality = prefs?.onboardingCompleted == true ? prefs?.city : null;
    final subService = ref.read(subscriptionServiceProvider);
    final auth = ref.read(authServiceProvider);

    await subService.identifyUser(auth.currentUserId);
    final rcTier = await subService.fetchActivePlanTier();
    if (rcTier != null) {
      await _repo.updatePreferences(planTier: rcTier);
    }
    await _sync.refreshAccountPlanAndConfig();
    final effectiveTier = ref.read(effectivePlanTierProvider);
    await ref
        .read(adsCascadeServiceProvider)
        .refreshLocalAds(rawLocality, planTier: effectiveTier);
  }

  Future<void> refreshFromPull() async {
    if (!ref.read(isOnlineProvider)) {
      _emitFeedback(AppStrings.syncFailedError, isError: true);
      return;
    }

    try {
      await _sync.syncAll();
      await refreshPlanAndAds();
      ref.read(accountStatusProvider.notifier).refresh();
      _emitFeedback(AppStrings.pullToRefreshCompletedNotice);
    } catch (error, stack) {
      debugPrint('Karrito pull-to-refresh failed: $error');
      if (ErrorReporterService.isTransientGatewayError(error)) {
        _emitFeedback(AppStrings.syncFailedError, isError: true);
        return;
      }
      _reportAndShowError(
        error,
        context: KarritoErrorContext.sync,
        action: 'refreshFromPull',
        stackTrace: stack,
      );
    }
  }

  Future<bool> deleteAccountAndWipeData() async {
    if (state.isDeletingAccount) return false;
    if (!ref.read(isOnlineProvider)) {
      _emitFeedback(
        'Necesitás conexión a internet para borrar tu cuenta en la nube. Probá cuando vuelva la señal.',
        isError: true,
      );
      return false;
    }

    state = state.copyWith(isDeletingAccount: true);
    try {
      final previousUserId = ref.read(authServiceProvider).currentUserId;
      await ref
          .read(pushNotificationServiceProvider)
          .unregisterCurrentDeviceToken(previousUserId);
      await ref.read(authServiceProvider).deleteAccountPermanently();
      final freshListId = await _repo.wipeAllLocalDataForAccountDeletion();
      ref.read(activeListIdProvider.notifier).select(freshListId);
      ref.read(accountStatusProvider.notifier).refresh();
      _emitFeedback(AppStrings.accountDeletedNotice);
      return true;
    } on AuthActionException catch (e, stack) {
      _reportAndShowError(
        e,
        context: KarritoErrorContext.profile,
        action: 'deleteAccountAndWipeData',
        explicitCode: e.errorCode ?? KarritoErrorCatalog.auth03,
        extraTechnicalDetail: e.technicalDetails,
        customUserMessage: e.message,
        stackTrace: stack,
      );
      return false;
    } catch (error, stack) {
      _reportAndShowError(
        error,
        context: KarritoErrorContext.profile,
        action: 'deleteAccountAndWipeData',
        explicitCode: KarritoErrorCatalog.auth03,
        customUserMessage:
            'No pudimos eliminar tu cuenta ahora. Probá de nuevo en unos segundos.',
        stackTrace: stack,
      );
      return false;
    } finally {
      state = state.copyWith(isDeletingAccount: false);
    }
  }

  void triggerInterstitialForListCompletion() {
    state = state.copyWith(
      interstitialTriggerVersion: state.interstitialTriggerVersion + 1,
    );
  }

  Future<void> deleteItem(ShoppingItemEntity item) async {
    await _repo.deleteItem(item);
    _triggerBackgroundSync();
  }

  Future<int> clearCheckedItemsForActiveList({String? storeCategory}) async {
    final activeList = ref.read(activeListProvider);
    if (activeList == null) return 0;
    final removed = await _repo.clearCheckedItems(
      listId: activeList.id,
      storeCategory: storeCategory,
    );
    if (removed > 0) {
      _emitFeedback(AppStrings.clearCheckedSuccessNotice(removed));
      _triggerBackgroundSync();
    }
    return removed;
  }

  Future<bool> createList(String title) async {
    try {
      final limit = ref.read(maxActiveListsForPlanProvider);
      final newId = await _repo.createList(
        title,
        ownerId: ref.read(authServiceProvider).currentUserId,
        maxActiveLists: limit,
      );
      ref.read(activeListIdProvider.notifier).select(newId);
      _triggerBackgroundSync();
      return true;
    } on ShoppingActionException catch (e) {
      _emitFeedback(e.message, isError: true);
      return false;
    } catch (error, stack) {
      _reportAndShowError(
        error,
        context: KarritoErrorContext.localDb,
        action: 'createList',
        stackTrace: stack,
      );
      return false;
    }
  }

  Future<bool> renameList(String listId, String title) async {
    try {
      await _repo.renameList(listId, title);
      _triggerBackgroundSync();
      return true;
    } on ShoppingActionException catch (e) {
      _emitFeedback(e.message, isError: true);
      return false;
    } catch (error, stack) {
      _reportAndShowError(
        error,
        context: KarritoErrorContext.localDb,
        action: 'renameList',
        stackTrace: stack,
      );
      return false;
    }
  }

  Future<bool> deleteList(String listId) async {
    try {
      await _repo.deleteList(listId);
      _triggerBackgroundSync();
      return true;
    } on ShoppingActionException catch (e) {
      _emitFeedback(e.message, isError: true);
      return false;
    } catch (error, stack) {
      _reportAndShowError(
        error,
        context: KarritoErrorContext.localDb,
        action: 'deleteList',
        stackTrace: stack,
      );
      return false;
    }
  }

  Future<void> setCity(String city) async {
    await _repo.updatePreferences(city: city);
    _triggerBackgroundSync();
    if (ref.read(isOnlineProvider)) {
      final effectiveTier = ref.read(effectivePlanTierProvider);
      unawaited(
        recordCoreActivityIfNeeded(force: true, localityOverride: city),
      );
      unawaited(
        ref
            .read(adsCascadeServiceProvider)
            .refreshLocalAds(city, planTier: effectiveTier),
      );
    }
  }

  Future<void> setThemeMode(String themeMode) async {
    await _repo.updatePreferences(themeMode: themeMode);
  }

  Future<void> completeOnboarding({
    required String city,
    String? displayName,
  }) async {
    final trimmedName = displayName?.trim();
    await _repo.updatePreferences(
      city: city,
      localDisplayName: (trimmedName != null && trimmedName.length >= 2)
          ? trimmedName
          : null,
      onboardingCompleted: true,
    );
    _triggerBackgroundSync();
    if (ref.read(isOnlineProvider)) {
      final effectiveTier = ref.read(effectivePlanTierProvider);
      unawaited(
        recordCoreActivityIfNeeded(force: true, localityOverride: city),
      );
      unawaited(
        ref
            .read(adsCascadeServiceProvider)
            .refreshLocalAds(city, planTier: effectiveTier),
      );
    }
  }

  Future<void> setLocalDisplayName(String displayName) async {
    final trimmed = displayName.trim();
    if (trimmed.length < 2) return;
    await _repo.updatePreferences(localDisplayName: trimmed);
    _triggerBackgroundSync();
  }

  Future<void> reopenOnboarding() async {
    await _repo.updatePreferences(onboardingCompleted: false);
  }

  Future<void> setSoundEnabled(bool enabled) async {
    await _repo.updatePreferences(soundEnabled: enabled);
  }

  Future<void> setEnterKeySubmits(bool enabled) async {
    await _repo.updatePreferences(enterKeySubmits: enabled);
  }

  Future<void> setVibrationEnabled(bool enabled) async {
    await _repo.updatePreferences(vibrationEnabled: enabled);
  }

  /// Sincroniza el recordatorio local de productos pendientes con el estado
  /// real de la lista activa: programa un aviso a las 4 horas si quedan ítems
  /// sin marcar y lo cancela automáticamente cuando no queda ninguno o cuando
  /// el usuario desactiva los recordatorios.
  Future<void> syncPendingItemsReminder({
    Duration delay =
        FirebasePushNotificationService.defaultPendingReminderDelay,
  }) async {
    final pushService = ref.read(pushNotificationServiceProvider);
    final prefs = ref.read(preferencesProvider).value;
    if (prefs?.remindersEnabled != true) {
      await pushService.cancelPendingItemsReminder();
      return;
    }

    final activeList = ref.read(activeListProvider);
    final items =
        ref.read(activeListItemsProvider).value ?? const <ShoppingItemEntity>[];
    final unchecked = items.where((item) => !item.isChecked).toList();
    if (activeList == null || unchecked.isEmpty) {
      await pushService.cancelPendingItemsReminder();
      return;
    }

    await pushService.schedulePendingItemsReminder(
      pendingCount: unchecked.length,
      listTitle: activeList.title,
      sampleItemNames: FirebasePushNotificationService.buildSampleItemLabels(
        unchecked,
      ),
      delay: delay,
    );
  }

  /// Dispara una notificación local de prueba inmediata con los productos
  /// pendientes de la lista activa (o un ejemplo si está vacía).
  Future<bool> sendTestPendingReminder() async {
    final pushService = ref.read(pushNotificationServiceProvider);
    final activeList = ref.read(activeListProvider);
    final items =
        ref.read(activeListItemsProvider).value ?? const <ShoppingItemEntity>[];
    final unchecked = items.where((item) => !item.isChecked).toList();

    final sent = await pushService.sendTestPendingReminder(
      pendingCount: unchecked.length,
      listTitle: activeList?.title,
      sampleItemNames: FirebasePushNotificationService.buildSampleItemLabels(
        unchecked,
      ),
    );
    if (sent) {
      _emitFeedback(AppStrings.testReminderSentNotice);
    } else {
      _emitFeedback(AppStrings.remindersPermissionDeniedError, isError: true);
    }
    return sent;
  }

  Future<bool> setRemindersEnabled(bool enabled) async {
    final pushService = ref.read(pushNotificationServiceProvider);
    if (!enabled) {
      await _repo.updatePreferences(remindersEnabled: false);
      unawaited(pushService.cancelPendingItemsReminder());
      _emitFeedback(AppStrings.remindersDisabledNotice);
      return true;
    }

    final granted = await pushService.requestLocalNotificationPermission();
    if (!granted) {
      await _repo.updatePreferences(remindersEnabled: false);
      _emitFeedback(AppStrings.remindersPermissionDeniedError, isError: true);
      return false;
    }

    await _repo.updatePreferences(remindersEnabled: true);
    _emitFeedback(AppStrings.remindersEnabledNotice);
    final activeList = ref.read(activeListProvider);
    final items =
        ref.read(activeListItemsProvider).value ?? const <ShoppingItemEntity>[];
    final unchecked = items.where((item) => !item.isChecked).toList();
    if (activeList != null && unchecked.isNotEmpty) {
      unawaited(
        pushService.schedulePendingItemsReminder(
          pendingCount: unchecked.length,
          listTitle: activeList.title,
          sampleItemNames:
              FirebasePushNotificationService.buildSampleItemLabels(unchecked),
        ),
      );
    }
    return true;
  }

  Future<void> setAvatarChoice(String avatarChoice) async {
    await _repo.updatePreferences(avatarChoice: avatarChoice);
  }

  Future<void> setKeepScreenOn(bool enabled, {bool notify = false}) async {
    await _repo.updatePreferences(keepScreenOn: enabled);
    await ref.read(wakelockServiceProvider).setEnabled(enabled);
    if (notify) {
      _emitFeedback(
        enabled
            ? AppStrings.wakelockEnabledNotice
            : AppStrings.wakelockDisabledNotice,
      );
    }
  }

  Future<void> shareActiveListAsText() async {
    final activeList = ref.read(activeListProvider);
    if (activeList == null) return;
    final items = ref.read(activeListItemsProvider).value ?? const [];
    final aisleOrders = await _repo.getAisleOrderMap();

    final shared = await ShareService.shareShoppingList(
      listTitle: activeList.title,
      items: items,
      aisleOrders: aisleOrders,
    );
    if (!shared) {
      _emitFeedback(AppStrings.shareEmptyListError, isError: true);
    }
  }
}

final shoppingControllerProvider =
    NotifierProvider<ShoppingController, ShoppingUiState>(
      ShoppingController.new,
    );
