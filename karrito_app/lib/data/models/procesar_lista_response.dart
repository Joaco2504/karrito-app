import '../../core/constants/store_hierarchy.dart';
import '../../domain/services/item_text_parser.dart';
import '../../domain/services/quantity_fraction_helper.dart';

class ProcessedAiItem {
  const ProcessedAiItem({
    required this.cleanName,
    required this.quantity,
    required this.unit,
    required this.storeCategory,
    required this.aisleName,
    this.quantityDisplay,
    this.brand,
    this.recipeNote,
  });

  final String cleanName;
  final double quantity;
  final String? quantityDisplay;
  final String unit;
  final String storeCategory;
  final String aisleName;
  final String? brand;
  final String? recipeNote;

  factory ProcessedAiItem.fromJson(Map<String, dynamic> json) {
    final storeCategory = StoreHierarchy.normalizeStore(
      json['store_category']?.toString(),
    );
    final aisleName = StoreHierarchy.normalizeAisle(
      storeCategory,
      json['aisle_name']?.toString(),
    );

    final rawBrand = json['brand']?.toString().trim();
    final isFreshCategory = StoreHierarchy.isFreshNoAutoBrand(
      storeCategory: storeCategory,
      aisleName: aisleName,
    );
    final brand = (!isFreshCategory && rawBrand != null && rawBrand.isNotEmpty)
        ? rawBrand
        : null;

    final rawName = (json['clean_name'] ?? '').toString().trim();
    final cleanedWithoutDupBrand = brand != null
        ? ItemTextParser.stripRedundantBrand(rawName, brand)
        : rawName;
    final cleanName = cleanedWithoutDupBrand.isEmpty
        ? 'Producto'
        : ItemTextParser.toSentenceCase(cleanedWithoutDupBrand);

    final rawQty = json['quantity'];
    final parsedQty = rawQty is num
        ? rawQty.toDouble()
        : double.tryParse(rawQty?.toString().replaceAll(',', '.') ?? '') ?? 1.0;
    final quantity = parsedQty > 0 ? parsedQty : 1.0;

    final quantityDisplay = QuantityFractionHelper.normalizeFractionDisplay(
      json['quantity_display']?.toString(),
      expectedQuantity: quantity,
    );

    final rawUnit = json['unit']?.toString();
    final unit = ItemTextParser.normalizeUnit(rawUnit);

    final rawNote = json['recipe_note']?.toString().trim();
    final recipeNote = (rawNote != null && rawNote.isNotEmpty) ? rawNote : null;

    return ProcessedAiItem(
      cleanName: cleanName,
      quantity: quantity,
      quantityDisplay: quantityDisplay,
      unit: unit,
      storeCategory: storeCategory,
      aisleName: aisleName,
      brand: brand,
      recipeNote: recipeNote,
    );
  }
}

class AiQuotaInfo {
  const AiQuotaInfo({
    required this.planTier,
    required this.dailyAiCount,
    this.dailyAiLimit,
    this.remaining,
  });

  final String planTier;
  final int dailyAiCount;
  final int? dailyAiLimit;
  final int? remaining;

  factory AiQuotaInfo.fromJson(Map<String, dynamic> json) {
    return AiQuotaInfo(
      planTier: (json['plan_tier'] ?? 'free').toString(),
      dailyAiCount: (json['daily_ai_count'] as num?)?.toInt() ?? 0,
      dailyAiLimit: (json['daily_ai_limit'] as num?)?.toInt(),
      remaining: (json['remaining'] as num?)?.toInt(),
    );
  }
}

class ProcesarListaResponse {
  const ProcesarListaResponse({required this.items, this.quota});

  final List<ProcessedAiItem> items;
  final AiQuotaInfo? quota;

  factory ProcesarListaResponse.fromJson(Map<String, dynamic> json) {
    final rawItems = json['items'];
    if (rawItems is! List) {
      throw const FormatException(
        'La respuesta del servidor no incluyó el arreglo items.',
      );
    }

    final parsedItems = rawItems
        .whereType<Map<dynamic, dynamic>>()
        .map(
          (item) => ProcessedAiItem.fromJson(Map<String, dynamic>.from(item)),
        )
        .where((item) => item.cleanName.isNotEmpty)
        .toList();

    final rawQuota = json['quota'];
    final quota = rawQuota is Map<dynamic, dynamic>
        ? AiQuotaInfo.fromJson(Map<String, dynamic>.from(rawQuota))
        : null;

    return ProcesarListaResponse(items: parsedItems, quota: quota);
  }
}
