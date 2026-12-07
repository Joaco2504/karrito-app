import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../core/constants/store_hierarchy.dart';
import '../../domain/services/quantity_fraction_helper.dart';
import '../local/app_database.dart';

/// Modos de apertura directa desde los widgets nativos de pantalla de inicio.
enum KarritoWidgetActionType {
  openList,
  quickAddText,
  quickAddVoice,
  quickAddCamera,
}

@immutable
class KarritoWidgetLaunchAction {
  const KarritoWidgetLaunchAction({required this.type, this.listId});

  final KarritoWidgetActionType type;
  final String? listId;

  /// Parsea deep links `karrito://list?listId=...`, `karrito://quick-add?mode=text`,
  /// `karrito://quick-add?mode=voice` y `karrito://quick-add?mode=camera`.
  static KarritoWidgetLaunchAction? parseUri(String? rawUri) {
    final trimmed = rawUri?.trim() ?? '';
    if (trimmed.isEmpty) return null;
    final uri = Uri.tryParse(trimmed);
    if (uri == null || uri.scheme.toLowerCase() != 'karrito') return null;

    final host = uri.host.toLowerCase();
    if (host == 'quick-add') {
      final mode = uri.queryParameters['mode']?.trim().toLowerCase() ?? 'text';
      switch (mode) {
        case 'voice':
          return const KarritoWidgetLaunchAction(
            type: KarritoWidgetActionType.quickAddVoice,
          );
        case 'camera':
          return const KarritoWidgetLaunchAction(
            type: KarritoWidgetActionType.quickAddCamera,
          );
        default:
          return const KarritoWidgetLaunchAction(
            type: KarritoWidgetActionType.quickAddText,
          );
      }
    }

    if (host == 'list') {
      final listId = uri.queryParameters['listId']?.trim();
      return KarritoWidgetLaunchAction(
        type: KarritoWidgetActionType.openList,
        listId: (listId != null && listId.isNotEmpty) ? listId : null,
      );
    }

    return null;
  }
}

/// Representación serializable de un producto pendiente para los widgets
/// nativos de Android (alimentados offline desde SharedPreferences).
@immutable
class KarritoWidgetItemSnapshot {
  const KarritoWidgetItemSnapshot({
    required this.id,
    required this.cleanName,
    required this.quantity,
    required this.unit,
    required this.storeCategory,
    required this.aisleName,
    this.quantityDisplay,
    this.brand,
  });

  final String id;
  final String cleanName;
  final double quantity;
  final String? quantityDisplay;
  final String unit;
  final String? brand;
  final String storeCategory;
  final String aisleName;

  String get quantityLabel {
    final formatted = QuantityFractionHelper.formatDisplayQuantity(
      quantity,
      quantityDisplay: quantityDisplay,
    );
    return '$formatted $unit'.trim();
  }

  String get subtitle {
    final trimmedBrand = brand?.trim() ?? '';
    return trimmedBrand.isNotEmpty
        ? '$quantityLabel · $trimmedBrand'
        : quantityLabel;
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'name': cleanName,
    'quantity': quantity,
    'quantityDisplay': quantityDisplay,
    'unit': unit,
    'brand': brand,
    'quantityLabel': quantityLabel,
    'subtitle': subtitle,
    'storeCategory': storeCategory,
    'aisleName': aisleName,
  };
}

/// Snapshot JSON de la lista activa que consume `KarritoListWidgetProvider` y
/// `KarritoListWidgetService` sin necesidad de conexión ni motor Flutter activo.
@immutable
class KarritoWidgetSnapshot {
  const KarritoWidgetSnapshot({
    required this.listId,
    required this.listTitle,
    required this.pendingCount,
    required this.totalCount,
    required this.pendingItems,
    required this.updatedAtIso,
  });

  static const int maxSerializedItems = 60;

  final String listId;
  final String listTitle;
  final int pendingCount;
  final int totalCount;
  final List<KarritoWidgetItemSnapshot> pendingItems;
  final String updatedAtIso;

  factory KarritoWidgetSnapshot.fromListAndItems({
    required ShoppingListEntity? activeList,
    required List<ShoppingItemEntity> items,
    Map<(String, String), int> aisleOrderMap = const <(String, String), int>{},
    DateTime? now,
  }) {
    final unchecked = items.where((item) => !item.isChecked).toList()
      ..sort((a, b) {
        final idxA = StoreHierarchy.storeOrder.indexOf(a.storeCategory);
        final idxB = StoreHierarchy.storeOrder.indexOf(b.storeCategory);
        final rankA = idxA >= 0 ? idxA : 999;
        final rankB = idxB >= 0 ? idxB : 999;
        if (rankA != rankB) return rankA.compareTo(rankB);
        final aisleOrderA =
            aisleOrderMap[(a.storeCategory, a.aisleName)] ?? 500;
        final aisleOrderB =
            aisleOrderMap[(b.storeCategory, b.aisleName)] ?? 500;
        if (aisleOrderA != aisleOrderB) {
          return aisleOrderA.compareTo(aisleOrderB);
        }
        final aisleCmp = a.aisleName.compareTo(b.aisleName);
        if (aisleCmp != 0) return aisleCmp;
        return a.position.compareTo(b.position);
      });

    final serializedItems = unchecked
        .take(maxSerializedItems)
        .map(
          (item) => KarritoWidgetItemSnapshot(
            id: item.id,
            cleanName: item.cleanName,
            quantity: item.quantity,
            quantityDisplay: item.quantityDisplay,
            unit: item.unit,
            brand: item.brand,
            storeCategory: item.storeCategory,
            aisleName: item.aisleName,
          ),
        )
        .toList();

    return KarritoWidgetSnapshot(
      listId: activeList?.id ?? '',
      listTitle: activeList?.title ?? StoreHierarchy.defaultListName,
      pendingCount: unchecked.length,
      totalCount: items.length,
      pendingItems: serializedItems,
      updatedAtIso: (now ?? DateTime.now()).toUtc().toIso8601String(),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'listId': listId,
    'listTitle': listTitle,
    'pendingCount': pendingCount,
    'totalCount': totalCount,
    'updatedAt': updatedAtIso,
    'items': pendingItems.map((item) => item.toJson()).toList(),
  };

  /// Clave de comparación estable (sin timestamp) para evitar envíos duplicados
  /// por MethodChannel cuando el contenido visible no cambió.
  String contentSignature() => jsonEncode(<String, dynamic>{
    'listId': listId,
    'listTitle': listTitle,
    'pendingCount': pendingCount,
    'totalCount': totalCount,
    'items': pendingItems.map((item) => item.toJson()).toList(),
  });

  String toJsonString() => jsonEncode(toJson());
}

abstract interface class HomeWidgetService {
  Future<void> syncActiveListSnapshot(
    KarritoWidgetSnapshot snapshot, {
    bool force = false,
  });
  Future<KarritoWidgetLaunchAction?> consumeInitialDeepLink();
  Future<List<String>> consumePendingWidgetToggles();
  void setOnDeepLinkListener(
    void Function(KarritoWidgetLaunchAction action)? listener,
  );
}

class AndroidHomeWidgetService implements HomeWidgetService {
  AndroidHomeWidgetService({
    MethodChannel? channel,
    @visibleForTesting this.isAndroidOverride,
  }) : _channel = channel ?? const MethodChannel(channelName);

  static const String channelName = 'com.karrito.app/widgets';

  final MethodChannel _channel;

  @visibleForTesting
  final bool? isAndroidOverride;

  String? _lastContentSignature;
  bool _handlerInstalled = false;
  void Function(KarritoWidgetLaunchAction action)? _deepLinkListener;

  bool get _isAndroid =>
      isAndroidOverride ??
      (!kIsWeb && defaultTargetPlatform == TargetPlatform.android);

  @override
  Future<void> syncActiveListSnapshot(
    KarritoWidgetSnapshot snapshot, {
    bool force = false,
  }) async {
    if (!_isAndroid) return;
    final signature = snapshot.contentSignature();
    if (!force && signature == _lastContentSignature) return;
    _lastContentSignature = signature;

    try {
      await _channel.invokeMethod<bool>(
        'updateWidgetSnapshot',
        <String, dynamic>{'snapshotJson': snapshot.toJsonString()},
      );
    } catch (e) {
      debugPrint('Karrito home widget snapshot sync skipped: $e');
    }
  }

  @override
  Future<KarritoWidgetLaunchAction?> consumeInitialDeepLink() async {
    if (!_isAndroid) return null;
    try {
      final rawUri = await _channel.invokeMethod<String>(
        'consumeInitialDeepLink',
      );
      return KarritoWidgetLaunchAction.parseUri(rawUri);
    } catch (e) {
      debugPrint('Karrito widget initial deep link check skipped: $e');
      return null;
    }
  }

  @override
  Future<List<String>> consumePendingWidgetToggles() async {
    if (!_isAndroid) return const <String>[];
    try {
      final rawIds = await _channel.invokeListMethod<String>(
        'consumePendingWidgetToggles',
      );
      if (rawIds == null || rawIds.isEmpty) return const <String>[];
      return rawIds
          .map((id) => id.trim())
          .where((id) => id.isNotEmpty)
          .toSet()
          .toList(growable: false);
    } catch (e) {
      debugPrint('Karrito widget pending toggles read skipped: $e');
      return const <String>[];
    }
  }

  @override
  void setOnDeepLinkListener(
    void Function(KarritoWidgetLaunchAction action)? listener,
  ) {
    _deepLinkListener = listener;
    if (!_isAndroid) return;
    if (listener == null) {
      if (_handlerInstalled) {
        _channel.setMethodCallHandler(null);
        _handlerInstalled = false;
      }
      return;
    }
    if (_handlerInstalled) return;
    _handlerInstalled = true;
    _channel.setMethodCallHandler((MethodCall call) async {
      if (call.method == 'onDeepLink') {
        final rawUri = call.arguments?.toString();
        final action = KarritoWidgetLaunchAction.parseUri(rawUri);
        if (action != null) {
          _deepLinkListener?.call(action);
        }
      }
    });
  }
}
