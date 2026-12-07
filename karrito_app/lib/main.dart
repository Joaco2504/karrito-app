import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/constants/app_strings.dart';
import 'core/errors/error_reporter_service.dart';
import 'core/errors/karrito_error_catalog.dart';
import 'core/theme/app_theme.dart';
import 'data/local/app_database.dart';
import 'data/services/ads_cascade_service.dart';
import 'data/services/app_update_service.dart';
import 'data/services/core_lifecycle_service.dart';
import 'data/services/home_widget_service.dart';
import 'data/services/push_notification_service.dart';
import 'data/services/sync_service.dart';
import 'providers/core_providers.dart';
import 'providers/shopping_providers.dart';
import 'ui/screens/core_gate_screen.dart';
import 'ui/screens/onboarding_screen.dart';
import 'ui/screens/plans_screen.dart';
import 'ui/screens/shopping_list_screen.dart';
import 'ui/screens/support_screen.dart';
import 'ui/widgets/karrito_asset_icon.dart';
import 'ui/widgets/karrito_toast.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  // Never let an uncaught background SDK or framework error kill the UI loop,
  // and silently register + report unexpected crashes under KRT-SYS-99.
  FlutterError.onError = (FlutterErrorDetails details) {
    FlutterError.presentError(details);
    debugPrint('Karrito FlutterError: ${details.exceptionAsString()}');
    try {
      ErrorReporterService.instance.recordAndReport(
        details.exception,
        context: KarritoErrorContext.general,
        action: 'FlutterError.onError',
        explicitCode: KarritoErrorCatalog.sys99,
        extraTechnicalDetail: details.context?.toDescription(),
        stackTrace: details.stack,
      );
    } catch (_) {
      // Never allow error reporting to recurse.
    }
  };
  PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
    if (ErrorReporterService.isIgnorableBackgroundAuthNetworkError(
      error,
      stack,
    )) {
      debugPrint(
        'Karrito ignored background auth refresh network error: $error',
      );
      return true;
    }
    debugPrint('Karrito unhandled async error: $error');
    try {
      ErrorReporterService.instance.recordAndReport(
        error,
        context: KarritoErrorContext.general,
        action: 'PlatformDispatcher.onError',
        explicitCode: KarritoErrorCatalog.sys99,
        stackTrace: stack,
      );
    } catch (_) {
      // Never allow error reporting to recurse.
    }
    return true;
  };

  // Start rendering local Drift UI + Electric Mercado theme immediately without
  // blocking the first frame on Firebase, AdMob, RevenueCat, or Supabase.
  runApp(const ProviderScope(child: KarritoApp()));
}

class KarritoApp extends ConsumerStatefulWidget {
  const KarritoApp({super.key});

  @override
  ConsumerState<KarritoApp> createState() => _KarritoAppState();
}

class _KarritoAppState extends ConsumerState<KarritoApp>
    with WidgetsBindingObserver {
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  bool? _lastOnline;
  bool? _lastKeepScreenOn;
  RealtimeChannel? _realtimeChannel;
  String? _realtimeListId;
  SyncService? _syncService;
  HomeWidgetService? _homeWidgetService;
  bool _updateDialogShown = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(KarritoAssetRegistry.warmUp());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(_initializeDeferredServices());
    });
  }

  /// Initializes external SDKs asynchronously after the first local Drift frame
  /// renders, isolating every SDK in its own `try / catch` block so no external
  /// service can ever block or crash app startup.
  Future<void> _initializeDeferredServices() async {
    // 0. Native Android home widget deep links, pending widget toggles & initial snapshot (offline-safe)
    unawaited(() async {
      try {
        if (!mounted) return;
        final widgetService = ref.read(homeWidgetServiceProvider);
        _homeWidgetService = widgetService;
        widgetService.setOnDeepLinkListener(_handleWidgetDeepLinkAction);
        await ref
            .read(shoppingControllerProvider.notifier)
            .syncPendingWidgetToggles();
        final initialAction = await widgetService.consumeInitialDeepLink();
        if (initialAction != null && mounted) {
          _handleWidgetDeepLinkAction(initialAction);
        }
        _syncHomeWidgetSnapshot();
      } catch (e) {
        debugPrint('Karrito deferred home widget init skipped: $e');
      }
    }());

    // 1. Firebase / FCM + local notifications (independent)
    unawaited(() async {
      try {
        if (!mounted) return;
        final pushService = ref.read(pushNotificationServiceProvider);
        await pushService.initializeSafely();
        await pushService.cancelPendingItemsReminder();
      } catch (e) {
        debugPrint('Karrito deferred Firebase/notifications init skipped: $e');
      }
    }());

    // 2. Google Mobile Ads (independent)
    unawaited(() async {
      try {
        if (!mounted) return;
        await ref.read(adsCascadeServiceProvider).initializeMobileAdsSafely();
      } catch (e) {
        debugPrint('Karrito deferred MobileAds init skipped: $e');
      }
    }());

    // 2.5. Google Play In-App Update check (independent, silent offline/no-GMS)
    unawaited(() async {
      try {
        if (!mounted) return;
        final updateInfo = await ref
            .read(appUpdateServiceProvider)
            .checkForUpdateSafely();
        if (!mounted || !updateInfo.updateAvailable || _updateDialogShown) {
          return;
        }
        if (ref.read(coreAppGateProvider).isBlocked) return;
        _updateDialogShown = true;
        await _showAppUpdateAvailableDialog(updateInfo);
      } catch (e) {
        debugPrint('Karrito deferred app update check skipped: $e');
      }
    }());

    // 3. Supabase (independent, unlocks sync/auth/ads refresh)
    try {
      final ready = await ref.read(supabaseInitializerProvider)();
      if (!mounted) return;
      if (ready && ref.read(supabaseClientProvider) == null) {
        ref.invalidate(supabaseClientProvider);
      }
    } catch (e) {
      debugPrint('Karrito deferred Supabase init skipped: $e');
    }

    if (!mounted) return;
    _syncService = ref.read(syncServiceProvider);
    _handleOnlineState(ref.read(isOnlineProvider));
    _updateRealtimeSubscription(
      isOnline: ref.read(isOnlineProvider),
      activeList: ref.read(activeListProvider),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!mounted) return;
    final pushService = ref.read(pushNotificationServiceProvider);
    if (state == AppLifecycleState.resumed) {
      unawaited(pushService.cancelPendingItemsReminder());
      unawaited(
        ref
            .read(shoppingControllerProvider.notifier)
            .syncPendingWidgetToggles(),
      );
      if (ref.read(isOnlineProvider)) {
        unawaited(
          ref
              .read(shoppingControllerProvider.notifier)
              .recordCoreActivityIfNeeded(force: false),
        );
      }
      return;
    }

    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _syncHomeWidgetSnapshot();
      final prefs = ref.read(preferencesProvider).value;
      if (prefs?.remindersEnabled != true) {
        unawaited(pushService.cancelPendingItemsReminder());
        return;
      }

      final activeList = ref.read(activeListProvider);
      final items =
          ref.read(activeListItemsProvider).value ??
          const <ShoppingItemEntity>[];
      final unchecked = items.where((item) => !item.isChecked).toList();
      if (activeList != null && unchecked.isNotEmpty) {
        unawaited(
          pushService.schedulePendingItemsReminder(
            pendingCount: unchecked.length,
            listTitle: activeList.title,
            sampleItemNames:
                FirebasePushNotificationService.buildSampleItemLabels(
                  unchecked,
                ),
          ),
        );
      } else {
        unawaited(pushService.cancelPendingItemsReminder());
      }
    }
  }

  void _handleWidgetDeepLinkAction(KarritoWidgetLaunchAction action) {
    if (!mounted) return;
    if (action.type == KarritoWidgetActionType.openList &&
        action.listId != null) {
      ref.read(activeListIdProvider.notifier).select(action.listId!);
    }
    ref.read(pendingWidgetActionProvider.notifier).dispatch(action);
    _navigatorKey.currentState?.popUntil((route) => route.isFirst);
  }

  void _syncHomeWidgetSnapshot() {
    if (!mounted) return;
    final activeList = ref.read(activeListProvider);
    final items =
        ref.read(activeListItemsProvider).value ?? const <ShoppingItemEntity>[];
    final aisleOrderMap =
        ref.read(aisleOrderMapProvider).value ??
        const <(String, String), int>{};
    final snapshot = KarritoWidgetSnapshot.fromListAndItems(
      activeList: activeList,
      items: items,
      aisleOrderMap: aisleOrderMap,
    );
    unawaited(
      ref.read(homeWidgetServiceProvider).syncActiveListSnapshot(snapshot),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _homeWidgetService?.setOnDeepLinkListener(null);
    KarritoToast.dismissCurrent();
    final channel = _realtimeChannel;
    final sync = _syncService;
    _realtimeChannel = null;
    if (channel != null && sync != null) {
      unawaited(sync.unsubscribeChannel(channel));
    }
    super.dispose();
  }

  void _handleOnlineState(bool isOnline) {
    final wasOnline = _lastOnline;
    _lastOnline = isOnline;
    if (!isOnline) {
      _updateRealtimeSubscription(
        isOnline: false,
        activeList: ref.read(activeListProvider),
      );
      return;
    }

    if (wasOnline != true) {
      unawaited(_bootstrapOnlineSync());
    }
  }

  Future<void> _bootstrapOnlineSync() async {
    String? currentUserId;
    try {
      final auth = ref.read(authServiceProvider);
      await auth.ensureSignedInSilently();
      if (!mounted) return;
      currentUserId = auth.currentUserId;
      ref.read(accountStatusProvider.notifier).refresh();
      final photoUrl = auth.currentPhotoUrl;
      final currentPrefs = ref.read(preferencesProvider).value;
      if (!auth.isAnonymous &&
          photoUrl != null &&
          photoUrl.isNotEmpty &&
          currentPrefs != null &&
          currentPrefs.googlePhotoUrl != photoUrl) {
        unawaited(
          ref
              .read(shoppingRepositoryProvider)
              .updatePreferences(
                googlePhotoUrl: photoUrl,
                avatarChoice: currentPrefs.avatarChoice == 'avatar_1'
                    ? 'google'
                    : null,
              ),
        );
      }
    } catch (e) {
      debugPrint('Karrito silent auth bootstrap skipped: $e');
    }

    if (!mounted) return;
    if (currentUserId != null && currentUserId.isNotEmpty) {
      unawaited(
        ref
            .read(pushNotificationServiceProvider)
            .syncDeviceTokenForActiveSession(currentUserId),
      );
    }

    if (!mounted) return;
    try {
      await ref
          .read(shoppingControllerProvider.notifier)
          .recordCoreActivityIfNeeded(force: false);
    } catch (e) {
      debugPrint('Karrito core record_activity skipped: $e');
    }

    if (!mounted) return;
    try {
      await ref
          .read(subscriptionServiceProvider)
          .configure(appUserId: currentUserId);
    } catch (e) {
      debugPrint('Karrito RevenueCat deferred configure skipped: $e');
    }

    if (!mounted) return;
    try {
      await ref
          .read(shoppingControllerProvider.notifier)
          .reprocessPendingAi(userTriggered: false);
    } catch (e) {
      debugPrint('Karrito pending AI reprocess skipped: $e');
    }

    if (!mounted) return;
    try {
      await ref
          .read(shoppingControllerProvider.notifier)
          .syncNow(userTriggered: false);
    } catch (e) {
      debugPrint('Karrito startup syncNow skipped: $e');
    }

    if (!mounted) return;
    try {
      await ref.read(shoppingControllerProvider.notifier).refreshPlanAndAds();
    } catch (e) {
      debugPrint('Karrito refreshPlanAndAds skipped: $e');
    }

    if (!mounted) return;
    try {
      if (AdsCascadeSelector.shouldShowAds(
        ref.read(effectivePlanTierProvider),
      )) {
        unawaited(
          ref.read(adsCascadeServiceProvider).preloadAdMobInterstitial(),
        );
      }
    } catch (e) {
      debugPrint('Karrito AdMob interstitial preload skipped: $e');
    }

    if (!mounted) return;
    try {
      _updateRealtimeSubscription(
        isOnline: ref.read(isOnlineProvider),
        activeList: ref.read(activeListProvider),
      );
    } catch (e) {
      debugPrint('Karrito realtime subscription skipped: $e');
    }
  }

  void _updateRealtimeSubscription({
    required bool isOnline,
    required ShoppingListEntity? activeList,
  }) {
    final targetId = (isOnline && activeList != null && activeList.isShared)
        ? activeList.id
        : null;

    if (targetId == _realtimeListId) {
      return;
    }

    final sync = ref.read(syncServiceProvider);
    final oldChannel = _realtimeChannel;
    _realtimeChannel = null;
    _realtimeListId = targetId;

    if (oldChannel != null) {
      unawaited(sync.unsubscribeChannel(oldChannel));
    }

    if (targetId != null) {
      _realtimeChannel = sync.subscribeToSharedList(targetId);
    }
  }

  ThemeMode _resolveThemeMode(String? rawMode) {
    switch (rawMode) {
      case 'light':
        return ThemeMode.light;
      case 'dark':
        return ThemeMode.dark;
      default:
        return ThemeMode.system;
    }
  }

  KarritoToastType _resolveToastType(ShoppingUiState state) {
    if (state.isError) return KarritoToastType.error;
    final msg = state.feedbackMessage ?? '';
    if (msg == AppStrings.savedOfflineNotice ||
        msg == AppStrings.wakelockEnabledNotice ||
        msg == AppStrings.wakelockDisabledNotice ||
        msg == AppStrings.googleLinkedSyncPendingNotice ||
        msg == AppStrings.signedOutNotice ||
        msg == AppStrings.accountDeletedNotice ||
        msg == AppStrings.remindersDisabledNotice) {
      return KarritoToastType.info;
    }
    return KarritoToastType.success;
  }

  Future<void> _showErrorCodeDialog({
    required String code,
    required String title,
    required String message,
  }) async {
    final navContext = _navigatorKey.currentContext;
    if (navContext == null || !mounted) return;

    final openSupport = await showDialog<bool>(
      context: navContext,
      builder: (dialogContext) {
        final theme = Theme.of(dialogContext);
        final karritoColors = theme.extension<KarritoColors>()!;
        return AlertDialog(
          icon: Icon(
            Icons.error_outline_rounded,
            size: 28,
            color: theme.colorScheme.error,
          ),
          title: Text(title),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(message, style: theme.textTheme.bodyMedium),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 9,
                  ),
                  decoration: BoxDecoration(
                    color: karritoColors.fieldSurface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: karritoColors.border),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.tag_rounded,
                        size: 16,
                        color: karritoColors.textSecondary,
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          'Código: $code',
                          style: theme.textTheme.labelLarge?.copyWith(
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.4,
                            color: karritoColors.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text(AppStrings.closeDialogButton),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              style: FilledButton.styleFrom(
                backgroundColor: karritoColors.accent,
                foregroundColor: karritoColors.onAccent,
              ),
              child: const Text(AppStrings.contactSupportButton),
            ),
          ],
        );
      },
    );

    if (openSupport == true && mounted) {
      final latestContext = _navigatorKey.currentContext;
      if (latestContext != null && latestContext.mounted) {
        await SupportScreen.open(latestContext, initialErrorCode: code);
      }
    }
  }

  Future<void> _showAiLimitDialog({
    required String title,
    required String message,
    required bool showPlansButton,
  }) async {
    final navContext = _navigatorKey.currentContext;
    if (navContext == null || !mounted) return;

    final openPlans = await showDialog<bool>(
      context: navContext,
      builder: (dialogContext) {
        final theme = Theme.of(dialogContext);
        final karritoColors = theme.extension<KarritoColors>()!;
        return AlertDialog(
          icon: Icon(
            Icons.info_outline_rounded,
            size: 28,
            color: karritoColors.accentSoft,
          ),
          title: Text(title),
          content: Text(message, style: theme.textTheme.bodyMedium),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text(AppStrings.closeDialogButton),
            ),
            if (showPlansButton)
              FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(true),
                style: FilledButton.styleFrom(
                  backgroundColor: karritoColors.cta,
                  foregroundColor: karritoColors.onCta,
                ),
                child: const Text(AppStrings.viewPlansButton),
              ),
          ],
        );
      },
    );

    if (openPlans == true && mounted) {
      final latestContext = _navigatorKey.currentContext;
      if (latestContext != null && latestContext.mounted) {
        await PlansScreen.open(latestContext);
      }
    }
  }

  Future<void> _showAppUpdateAvailableDialog(
    AppUpdateAvailabilityInfo updateInfo,
  ) async {
    final navContext = _navigatorKey.currentContext;
    if (navContext == null || !mounted) return;

    final startUpdate = await showDialog<bool>(
      context: navContext,
      builder: (dialogContext) {
        final theme = Theme.of(dialogContext);
        final karritoColors = theme.extension<KarritoColors>()!;
        return AlertDialog(
          key: const ValueKey<String>('app_update_available_dialog'),
          icon: Icon(
            Icons.system_update_rounded,
            size: 28,
            color: karritoColors.cta,
          ),
          title: const Text(AppStrings.appUpdateAvailableTitle),
          content: Text(
            AppStrings.appUpdateAvailableBody,
            style: theme.textTheme.bodyMedium,
          ),
          actions: [
            TextButton(
              key: const ValueKey<String>('app_update_later_button'),
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text(AppStrings.appUpdateLaterButton),
            ),
            FilledButton(
              key: const ValueKey<String>('app_update_now_button'),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              style: FilledButton.styleFrom(
                backgroundColor: karritoColors.cta,
                foregroundColor: karritoColors.onCta,
              ),
              child: const Text(AppStrings.coreUpdateButton),
            ),
          ],
        );
      },
    );

    if (startUpdate == true && mounted) {
      await ref
          .read(appUpdateServiceProvider)
          .startUpdateOrOpenStore(
            immediateAllowed: updateInfo.immediateAllowed,
            flexibleAllowed: updateInfo.flexibleAllowed,
          );
    }
  }

  void _syncErrorReporterSession() {
    final account = ref.read(accountStatusProvider);
    final planTier = ref.read(effectivePlanTierProvider);
    final client = ref.read(supabaseClientProvider);
    ref
        .read(errorReporterServiceProvider)
        .updateSessionContext(
          userId: account.userId,
          planTier: planTier,
          accessToken: client?.auth.currentSession?.accessToken,
        );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<ShoppingUiState>(shoppingControllerProvider, (previous, next) {
      if (next.messageVersion != previous?.messageVersion &&
          next.feedbackMessage != null &&
          mounted) {
        final overlay = _navigatorKey.currentState?.overlay;
        if (overlay != null) {
          KarritoToast.showInOverlay(
            overlay,
            message: next.feedbackMessage!,
            type: _resolveToastType(next),
          );
        }
      }
      if (next.errorDialogVersion != previous?.errorDialogVersion &&
          next.errorDialogCode != null &&
          mounted) {
        unawaited(
          _showErrorCodeDialog(
            code: next.errorDialogCode!,
            title:
                next.errorDialogTitle ??
                KarritoErrorCatalog.byCode(next.errorDialogCode!).userTitle,
            message:
                next.errorDialogMessage ??
                KarritoErrorCatalog.byCode(next.errorDialogCode!).userMessage,
          ),
        );
      }
      if (next.aiLimitDialogVersion != previous?.aiLimitDialogVersion &&
          next.aiLimitDialogMessage != null &&
          mounted) {
        unawaited(
          _showAiLimitDialog(
            title: next.aiLimitDialogTitle ?? AppStrings.aiLimitDialogTitle,
            message: next.aiLimitDialogMessage!,
            showPlansButton: next.aiLimitDialogShowPlansButton,
          ),
        );
      }
    });

    ref.listen<AccountStatus>(accountStatusProvider, (_, _) {
      _syncErrorReporterSession();
    });

    ref.listen<String>(effectivePlanTierProvider, (_, _) {
      _syncErrorReporterSession();
    });

    ref.listen<bool>(isOnlineProvider, (_, next) {
      _handleOnlineState(next);
      _updateRealtimeSubscription(
        isOnline: next,
        activeList: ref.read(activeListProvider),
      );
    });

    ref.listen<ShoppingListEntity?>(activeListProvider, (_, next) {
      _updateRealtimeSubscription(
        isOnline: ref.read(isOnlineProvider),
        activeList: next,
      );
      _syncHomeWidgetSnapshot();
      unawaited(
        ref
            .read(shoppingControllerProvider.notifier)
            .syncPendingItemsReminder(),
      );
    });

    ref.listen<AsyncValue<List<ShoppingItemEntity>>>(activeListItemsProvider, (
      _,
      next,
    ) {
      if (next.hasValue) {
        _syncHomeWidgetSnapshot();
        unawaited(
          ref
              .read(shoppingControllerProvider.notifier)
              .syncPendingItemsReminder(),
        );
      }
    });

    ref.listen<AsyncValue<Map<(String, String), int>>>(aisleOrderMapProvider, (
      _,
      next,
    ) {
      if (next.hasValue) {
        _syncHomeWidgetSnapshot();
      }
    });

    ref.listen<AsyncValue<UserPreferencesEntity>>(preferencesProvider, (
      _,
      next,
    ) {
      final keepOn = next.value?.keepScreenOn;
      if (keepOn != null && keepOn != _lastKeepScreenOn) {
        _lastKeepScreenOn = keepOn;
        unawaited(ref.read(wakelockServiceProvider).setEnabled(keepOn));
      }
    });

    final prefsAsync = ref.watch(preferencesProvider);
    final prefs = prefsAsync.value;
    final coreGate = ref.watch(coreAppGateProvider);

    Widget buildRootScreen() {
      if (coreGate.isBlocked) {
        return CoreGateScreen(
          gateState: coreGate,
          onRetry: () => ref
              .read(shoppingControllerProvider.notifier)
              .recordCoreActivityIfNeeded(force: true),
          onSignOut: () async {
            await ref
                .read(shoppingControllerProvider.notifier)
                .signOutToGuest();
            if (!mounted) return;
            ref
                .read(coreAppGateProvider.notifier)
                .update(const CoreAppGateState.allowed());
            await ref
                .read(shoppingControllerProvider.notifier)
                .recordCoreActivityIfNeeded(force: true);
          },
        );
      }
      if (prefs == null) {
        return const _StartupPlaceholder();
      }
      return prefs.onboardingCompleted
          ? const ShoppingListScreen()
          : const OnboardingScreen();
    }

    Route<dynamic> resolveSafeRoute(RouteSettings settings) {
      final rawName = settings.name?.trim() ?? '';
      final widgetAction = KarritoWidgetLaunchAction.parseUri(rawName);
      if (widgetAction != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            _handleWidgetDeepLinkAction(widgetAction);
          }
        });
      }
      return MaterialPageRoute<void>(
        settings: const RouteSettings(name: Navigator.defaultRouteName),
        builder: (_) => buildRootScreen(),
      );
    }

    return MaterialApp(
      navigatorKey: _navigatorKey,
      title: AppStrings.appName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: _resolveThemeMode(prefs?.themeMode),
      themeAnimationDuration: const Duration(milliseconds: 280),
      themeAnimationCurve: Curves.easeInOutCubic,
      locale: const Locale('es', 'AR'),
      supportedLocales: const <Locale>[Locale('es', 'AR'), Locale('es')],
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: buildRootScreen(),
      onGenerateRoute: resolveSafeRoute,
      onUnknownRoute: resolveSafeRoute,
    );
  }
}

class _StartupPlaceholder extends StatelessWidget {
  const _StartupPlaceholder();

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            KarritoBrandLogo(height: 44, alignment: Alignment.center),
            SizedBox(height: 22),
            CircularProgressIndicator(),
          ],
        ),
      ),
    );
  }
}
