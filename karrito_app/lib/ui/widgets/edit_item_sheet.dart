import 'package:flutter/material.dart';

import '../../core/constants/app_strings.dart';
import '../../core/constants/store_hierarchy.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/store_visuals.dart';
import '../../data/local/app_database.dart';
import '../../data/services/share_service.dart';
import '../../domain/services/currency_formatter.dart';
import '../../domain/services/quantity_fraction_helper.dart';
import 'karrito_asset_icon.dart';
import 'karrito_bounce_button.dart';
import 'karrito_selector_field.dart';

/// Familias de medida usadas en el editor de producto para agrupar chips
/// rápidos y secciones del modal «Elegí la unidad».
enum KarritoUnitFamily { weight, volume, presentation }

class KarritoUnitGroupSection {
  const KarritoUnitGroupSection({
    required this.family,
    required this.title,
    required this.units,
  });

  final KarritoUnitFamily family;
  final String title;
  final List<String> units;
}

class KarritoUnitGroups {
  KarritoUnitGroups._();

  static const List<String> weightUnits = <String>['kg', 'g'];
  static const List<String> volumeUnits = <String>['l', 'ml'];
  static const List<String> presentationUnits = <String>[
    'u',
    'paquete',
    'caja',
    'lata',
    'botella',
  ];

  static KarritoUnitFamily familyFor(String rawUnit) {
    final normalized = rawUnit.trim().toLowerCase();
    switch (normalized) {
      case 'kg':
      case 'kgs':
      case 'kilo':
      case 'kilos':
      case 'g':
      case 'gr':
      case 'grs':
      case 'gramo':
      case 'gramos':
        return KarritoUnitFamily.weight;
      case 'l':
      case 'lt':
      case 'lts':
      case 'litro':
      case 'litros':
      case 'ml':
      case 'cc':
        return KarritoUnitFamily.volume;
      default:
        return KarritoUnitFamily.presentation;
    }
  }

  static List<String> _unitsForFamily(
    KarritoUnitFamily family,
    String currentUnit,
  ) {
    final base = switch (family) {
      KarritoUnitFamily.weight => weightUnits,
      KarritoUnitFamily.volume => volumeUnits,
      KarritoUnitFamily.presentation => presentationUnits,
    };
    final result = List<String>.from(base);
    final trimmed = currentUnit.trim();
    if (trimmed.isNotEmpty &&
        familyFor(trimmed) == family &&
        !result.contains(trimmed)) {
      result.add(trimmed);
    }
    return result;
  }

  /// Devuelve únicamente las unidades de la misma familia que [currentUnit]
  /// para mostrar en la fila de chips rápidos debajo de Cantidad y Unidad.
  static List<String> quickUnitsFor(String currentUnit) {
    return _unitsForFamily(familyFor(currentUnit), currentUnit);
  }

  static String _canonicalMetricUnit(String rawUnit) {
    final normalized = rawUnit.trim().toLowerCase();
    switch (normalized) {
      case 'kg':
      case 'kgs':
      case 'kilo':
      case 'kilos':
      case 'kilogramo':
      case 'kilogramos':
        return 'kg';
      case 'g':
      case 'gr':
      case 'grs':
      case 'gramo':
      case 'gramos':
        return 'g';
      case 'l':
      case 'lt':
      case 'lts':
      case 'litro':
      case 'litros':
        return 'l';
      case 'ml':
      case 'cc':
      case 'mililitro':
      case 'mililitros':
        return 'ml';
      default:
        return normalized;
    }
  }

  /// Convierte automáticamente la cantidad cuando se cambia de unidad dentro
  /// de la misma familia métrica (`kg <-> g` y `l <-> ml`). Si se cambia a otra
  /// familia (por ejemplo, de `kg` a `paquete`) conserva el valor original.
  static double convertQuantity({
    required double quantity,
    required String fromUnit,
    required String toUnit,
  }) {
    if (!quantity.isFinite || quantity <= 0) return quantity;
    final from = _canonicalMetricUnit(fromUnit);
    final to = _canonicalMetricUnit(toUnit);
    if (from == to) return quantity;

    if (from == 'kg' && to == 'g') return quantity * 1000.0;
    if (from == 'g' && to == 'kg') return quantity / 1000.0;
    if (from == 'l' && to == 'ml') return quantity * 1000.0;
    if (from == 'ml' && to == 'l') return quantity / 1000.0;
    return quantity;
  }

  /// Formatea cantidades numéricas eliminando ceros decimales innecesarios
  /// (`200.0` -> `'200'`, `0.2` -> `'0.2'`, `1.5` -> `'1.5'`).
  static String formatQuantity(double value) {
    if (!value.isFinite) return '1';
    if ((value - value.roundToDouble()).abs() < 1e-6) {
      return value.round().toString();
    }
    return value
        .toStringAsFixed(4)
        .replaceFirst(RegExp(r'0+$'), '')
        .replaceFirst(RegExp(r'\.$'), '');
  }

  /// Devuelve las 3 secciones (`Peso`, `Volumen`, `Presentación`) priorizando
  /// arriba la familia de [currentUnit].
  static List<KarritoUnitGroupSection> orderedSectionsFor(String currentUnit) {
    final currentFamily = familyFor(currentUnit);
    final canonicalOrder = <KarritoUnitFamily>[
      KarritoUnitFamily.weight,
      KarritoUnitFamily.volume,
      KarritoUnitFamily.presentation,
    ];
    final prioritized = <KarritoUnitFamily>[
      currentFamily,
      ...canonicalOrder.where((f) => f != currentFamily),
    ];

    return prioritized.map((family) {
      final title = switch (family) {
        KarritoUnitFamily.weight => AppStrings.unitGroupWeight,
        KarritoUnitFamily.volume => AppStrings.unitGroupVolume,
        KarritoUnitFamily.presentation => AppStrings.unitGroupPresentation,
      };
      return KarritoUnitGroupSection(
        family: family,
        title: title,
        units: _unitsForFamily(family, currentUnit),
      );
    }).toList();
  }
}

class EditItemResult {
  const EditItemResult.save({
    required this.cleanName,
    required this.quantity,
    required this.unit,
    required this.storeCategory,
    required this.aisleName,
    this.quantityDisplay,
    this.brand,
    this.price,
    this.updatePrice = false,
  }) : isDelete = false;

  const EditItemResult.delete()
    : cleanName = '',
      quantity = 0,
      quantityDisplay = null,
      unit = '',
      storeCategory = '',
      aisleName = '',
      brand = null,
      price = null,
      updatePrice = false,
      isDelete = true;

  final bool isDelete;
  final String cleanName;
  final double quantity;
  final String? quantityDisplay;
  final String unit;
  final String storeCategory;
  final String aisleName;
  final String? brand;
  final double? price;
  final bool updatePrice;
}

class EditItemBottomSheet extends StatefulWidget {
  const EditItemBottomSheet({
    required this.item,
    this.showPriceField = false,
    super.key,
  });

  final ShoppingItemEntity item;
  final bool showPriceField;

  static Future<EditItemResult?> show(
    BuildContext context,
    ShoppingItemEntity item, {
    bool showPriceField = false,
  }) {
    return showModalBottomSheet<EditItemResult>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) =>
          EditItemBottomSheet(item: item, showPriceField: showPriceField),
    );
  }

  @override
  State<EditItemBottomSheet> createState() => _EditItemBottomSheetState();
}

class _EditItemBottomSheetState extends State<EditItemBottomSheet> {
  late final TextEditingController _nameController;
  late final TextEditingController _brandController;
  late final TextEditingController _qtyController;
  late final TextEditingController _priceController;
  late String _selectedUnit;
  late String _selectedStore;
  late String _selectedAisle;
  String? _quantityDisplay;
  String? _nameError;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.item.cleanName);
    _brandController = TextEditingController(text: widget.item.brand ?? '');
    _quantityDisplay = QuantityFractionHelper.normalizeFractionDisplay(
      widget.item.quantityDisplay,
      expectedQuantity: widget.item.quantity,
    );
    _qtyController = TextEditingController(
      text: ShareService.formatQuantity(
        widget.item.quantity,
        quantityDisplay: _quantityDisplay,
      ),
    );
    _priceController = TextEditingController(
      text: widget.item.price != null
          ? CurrencyFormatter.formatArs(
              widget.item.price!,
              includeSymbol: false,
            )
          : '',
    );
    _selectedUnit = widget.item.unit;
    _selectedStore = StoreHierarchy.normalizeStore(widget.item.storeCategory);
    _selectedAisle = widget.item.aisleName;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _brandController.dispose();
    _qtyController.dispose();
    _priceController.dispose();
    super.dispose();
  }

  Future<void> _openGroupedUnitPicker() async {
    final sections = KarritoUnitGroups.orderedSectionsFor(_selectedUnit);
    final selected = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheetContext) {
        final theme = Theme.of(sheetContext);
        final colorScheme = theme.colorScheme;
        final karritoColors = theme.extension<KarritoColors>()!;
        final maxHeight = MediaQuery.sizeOf(sheetContext).height * 0.76;
        final bottomInset = karritoBottomSafeInset(sheetContext);

        return ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: Padding(
            padding: EdgeInsets.fromLTRB(16, 4, 16, 22 + bottomInset),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
                  child: Text(
                    AppStrings.selectUnitTitle,
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (var s = 0; s < sections.length; s++) ...[
                        Padding(
                          padding: EdgeInsets.fromLTRB(
                            4,
                            s == 0 ? 0 : 14,
                            4,
                            8,
                          ),
                          child: Row(
                            children: [
                              Icon(
                                switch (sections[s].family) {
                                  KarritoUnitFamily.weight =>
                                    Icons.scale_rounded,
                                  KarritoUnitFamily.volume =>
                                    Icons.water_drop_outlined,
                                  KarritoUnitFamily.presentation =>
                                    Icons.inventory_2_outlined,
                                },
                                size: 15,
                                color: karritoColors.accentSoft,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                sections[s].title,
                                key: ValueKey<String>(
                                  'unit_section_header::${sections[s].title}',
                                ),
                                style: theme.textTheme.labelLarge?.copyWith(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w800,
                                  color: karritoColors.textSecondary,
                                  letterSpacing: 0.2,
                                ),
                              ),
                            ],
                          ),
                        ),
                        for (final unit in sections[s].units) ...[
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Material(
                              color: unit == _selectedUnit
                                  ? karritoColors.completedContainer
                                  : karritoColors.fieldSurface,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                                side: BorderSide(
                                  color: unit == _selectedUnit
                                      ? karritoColors.completed.withValues(
                                          alpha: 0.6,
                                        )
                                      : karritoColors.border,
                                  width: unit == _selectedUnit ? 1.4 : 1,
                                ),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: InkWell(
                                onTap: () =>
                                    Navigator.of(sheetContext).pop(unit),
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    minHeight: 50,
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 16,
                                      vertical: 12,
                                    ),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            unit,
                                            style: theme.textTheme.bodyLarge
                                                ?.copyWith(
                                                  fontWeight:
                                                      unit == _selectedUnit
                                                      ? FontWeight.w700
                                                      : FontWeight.w500,
                                                  color: unit == _selectedUnit
                                                      ? karritoColors
                                                            .onCompletedContainer
                                                      : colorScheme.onSurface,
                                                ),
                                          ),
                                        ),
                                        if (unit == _selectedUnit) ...[
                                          const SizedBox(width: 10),
                                          Container(
                                            width: 26,
                                            height: 26,
                                            decoration: BoxDecoration(
                                              color: karritoColors.lime,
                                              shape: BoxShape.circle,
                                            ),
                                            child: Icon(
                                              Icons.check_rounded,
                                              color: karritoColors.onLime,
                                              size: 16,
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );

    if (selected != null && selected != _selectedUnit && mounted) {
      _selectUnit(selected);
    }
  }

  void _selectUnit(String nextUnit) {
    if (nextUnit == _selectedUnit) return;
    final parsed = QuantityFractionHelper.parseQuantityInput(
      _qtyController.text,
    );
    final currentQty = parsed?.value;
    var nextQuantityDisplay = _quantityDisplay;

    if (currentQty != null && currentQty > 0) {
      final converted = KarritoUnitGroups.convertQuantity(
        quantity: currentQty,
        fromUnit: _selectedUnit,
        toUnit: nextUnit,
      );
      if (converted != currentQty) {
        final formatted = KarritoUnitGroups.formatQuantity(converted);
        _qtyController.value = TextEditingValue(
          text: formatted,
          selection: TextSelection.collapsed(offset: formatted.length),
        );
        // Al pasar de kg -> g, l -> ml o viceversa, limpiamos la fracción
        // anterior para mostrar el entero o decimal resultante limpio.
        nextQuantityDisplay = null;
      }
    }
    setState(() {
      _selectedUnit = nextUnit;
      _quantityDisplay = nextQuantityDisplay;
    });
  }

  void _toggleFractionDecimal() {
    final parsed = QuantityFractionHelper.parseQuantityInput(
      _qtyController.text,
    );
    if (parsed == null) return;
    final standardFraction = QuantityFractionHelper.standardFractionFor(
      parsed.value,
    );
    if (standardFraction == null) return;

    final currentlyFraction = _quantityDisplay != null;
    final nextDisplay = currentlyFraction ? null : standardFraction;
    final nextText =
        nextDisplay ?? KarritoUnitGroups.formatQuantity(parsed.value);

    _qtyController.value = TextEditingValue(
      text: nextText,
      selection: TextSelection.collapsed(offset: nextText.length),
    );
    setState(() {
      _quantityDisplay = nextDisplay;
    });
  }

  List<String> _aisleOptions(String store) {
    final defaults = StoreHierarchy.storeAisles[store] ?? const <String>[];
    final set = <String>{...defaults};
    if (defaults.contains(_selectedAisle) || _selectedAisle.isNotEmpty) {
      if (_selectedStore == store) {
        set.add(_selectedAisle);
      }
    }
    return set.toList();
  }

  void _stepQuantity(double delta) {
    final parsed = QuantityFractionHelper.parseQuantityInput(
      _qtyController.text,
    );
    final current = parsed?.value ?? 1.0;
    final next = (current + delta).clamp(0.25, 99999.0);
    final keepFractionMode = _quantityDisplay != null;
    final nextFraction = keepFractionMode
        ? QuantityFractionHelper.standardFractionFor(next)
        : null;
    final nextText = nextFraction ?? KarritoUnitGroups.formatQuantity(next);

    _qtyController.value = TextEditingValue(
      text: nextText,
      selection: TextSelection.collapsed(offset: nextText.length),
    );
    setState(() {
      _quantityDisplay = nextFraction;
    });
  }

  void _submitSave() {
    final trimmedName = _nameController.text.trim();
    if (trimmedName.isEmpty) {
      setState(() {
        _nameError = AppStrings.invalidItemNameError;
      });
      return;
    }

    final parsed = QuantityFractionHelper.parseQuantityInput(
      _qtyController.text,
    );
    final safeQty = (parsed != null && parsed.value > 0) ? parsed.value : 1.0;
    final resolvedQuantityDisplay =
        QuantityFractionHelper.normalizeFractionDisplay(
          parsed?.quantityDisplay ?? _quantityDisplay,
          expectedQuantity: safeQty,
        );
    final showBrandField = StoreHierarchy.supportsManualBrandField(
      storeCategory: _selectedStore,
      aisleName: _selectedAisle,
    );
    final trimmedBrand = showBrandField ? _brandController.text.trim() : '';
    final resolvedBrand = trimmedBrand.isEmpty ? null : trimmedBrand;
    final parsedPrice = widget.showPriceField
        ? CurrencyFormatter.parseArs(_priceController.text)
        : null;

    Navigator.of(context).pop(
      EditItemResult.save(
        cleanName: trimmedName,
        quantity: safeQty,
        quantityDisplay: resolvedQuantityDisplay,
        unit: _selectedUnit,
        storeCategory: _selectedStore,
        aisleName: _selectedAisle,
        brand: resolvedBrand,
        price: parsedPrice,
        updatePrice: widget.showPriceField,
      ),
    );
  }

  Future<void> _confirmDelete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text(AppStrings.deleteItemButton),
          content: Text(
            AppStrings.deleteItemConfirmBody(widget.item.cleanName),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text(AppStrings.cancelButton),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(dialogContext).colorScheme.error,
                foregroundColor: Theme.of(dialogContext).colorScheme.onError,
              ),
              child: const Text(AppStrings.deleteButton),
            ),
          ],
        );
      },
    );

    if (confirmed == true && mounted) {
      Navigator.of(context).pop(const EditItemResult.delete());
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final karritoColors = theme.extension<KarritoColors>()!;
    final isDark = theme.brightness == Brightness.dark;
    final bottomInset = karritoBottomSafeInset(context);

    final aisleOptions = _aisleOptions(_selectedStore);
    if (!aisleOptions.contains(_selectedAisle) && aisleOptions.isNotEmpty) {
      _selectedAisle = aisleOptions.first;
    }

    final storeVisual = StoreVisuals.forStore(_selectedStore);
    final aisleVisual = StoreVisuals.forAisle(_selectedAisle);
    final maxHeight = MediaQuery.sizeOf(context).height * 0.88;

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 2, 20, 18 + bottomInset),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: karritoColors.accentContainer,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.edit_note_rounded,
                    size: 21,
                    color: karritoColors.accentSoft,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        AppStrings.editItemTitle,
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        AppStrings.editItemSubtitle,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: karritoColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: AppStrings.cancelButton,
                  style: IconButton.styleFrom(
                    backgroundColor: karritoColors.fieldSurface,
                  ),
                  icon: Icon(
                    Icons.close_rounded,
                    size: 20,
                    color: karritoColors.textSecondary,
                  ),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const KarritoFieldLabel(AppStrings.itemNameLabel),
                    const SizedBox(height: 6),
                    TextField(
                      controller: _nameController,
                      textCapitalization: TextCapitalization.sentences,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        color: colorScheme.onSurface,
                      ),
                      decoration: InputDecoration(
                        hintText: AppStrings.itemNameHint,
                        errorText: _nameError,
                        suffixIcon: _nameController.text.isNotEmpty
                            ? IconButton(
                                tooltip: 'Limpiar',
                                icon: Icon(
                                  Icons.close_rounded,
                                  size: 18,
                                  color: karritoColors.textSecondary,
                                ),
                                onPressed: () {
                                  _nameController.clear();
                                  setState(() => _nameError = null);
                                },
                              )
                            : null,
                      ),
                      onChanged: (_) {
                        setState(() {
                          if (_nameError != null) _nameError = null;
                        });
                      },
                    ),
                    const SizedBox(height: 12),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          flex: 3,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              const KarritoFieldLabel(
                                AppStrings.itemQuantityLabel,
                              ),
                              const SizedBox(height: 6),
                              Container(
                                height: 48,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: karritoColors.fieldSurface,
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(
                                    color: karritoColors.border,
                                    width: 1,
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    SizedBox(
                                      width: 38,
                                      height: 38,
                                      child: IconButton(
                                        padding: EdgeInsets.zero,
                                        tooltip: 'Restar cantidad',
                                        style: IconButton.styleFrom(
                                          backgroundColor: colorScheme.surface,
                                          foregroundColor:
                                              colorScheme.onSurface,
                                        ),
                                        icon: const Icon(
                                          Icons.remove_rounded,
                                          size: 20,
                                        ),
                                        onPressed: () => _stepQuantity(-1),
                                      ),
                                    ),
                                    Expanded(
                                      child: TextField(
                                        controller: _qtyController,
                                        textAlign: TextAlign.center,
                                        keyboardType:
                                            const TextInputType.numberWithOptions(
                                              decimal: true,
                                            ),
                                        onChanged: (raw) {
                                          final parsed =
                                              QuantityFractionHelper.parseQuantityInput(
                                                raw,
                                              );
                                          setState(() {
                                            _quantityDisplay =
                                                parsed?.quantityDisplay;
                                          });
                                        },
                                        style: theme.textTheme.bodyLarge
                                            ?.copyWith(
                                              fontSize: 16,
                                              fontWeight: FontWeight.w800,
                                              fontFeatures: const [
                                                FontFeature.tabularFigures(),
                                              ],
                                              color: colorScheme.onSurface,
                                            ),
                                        decoration: const InputDecoration(
                                          filled: false,
                                          isDense: true,
                                          constraints: BoxConstraints(
                                            minHeight: 44,
                                          ),
                                          border: InputBorder.none,
                                          enabledBorder: InputBorder.none,
                                          focusedBorder: InputBorder.none,
                                          contentPadding: EdgeInsets.symmetric(
                                            horizontal: 2,
                                            vertical: 10,
                                          ),
                                        ),
                                      ),
                                    ),
                                    SizedBox(
                                      width: 38,
                                      height: 38,
                                      child: IconButton(
                                        padding: EdgeInsets.zero,
                                        tooltip: 'Sumar cantidad',
                                        style: IconButton.styleFrom(
                                          backgroundColor: karritoColors.accent,
                                          foregroundColor:
                                              karritoColors.onAccent,
                                        ),
                                        icon: const Icon(
                                          Icons.add_rounded,
                                          size: 20,
                                        ),
                                        onPressed: () => _stepQuantity(1),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          flex: 2,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              const KarritoFieldLabel(AppStrings.itemUnitLabel),
                              const SizedBox(height: 6),
                              Semantics(
                                button: true,
                                label: AppStrings.itemUnitLabel,
                                value: _selectedUnit,
                                child: Material(
                                  key: const ValueKey<String>(
                                    'edit_item_unit_selector',
                                  ),
                                  color: karritoColors.fieldSurface,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(16),
                                    side: BorderSide(
                                      color: karritoColors.border,
                                      width: 1,
                                    ),
                                  ),
                                  clipBehavior: Clip.antiAlias,
                                  child: InkWell(
                                    onTap: _openGroupedUnitPicker,
                                    child: ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        minHeight: 48,
                                      ),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 14,
                                          vertical: 11,
                                        ),
                                        child: Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                _selectedUnit,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: theme.textTheme.bodyLarge
                                                    ?.copyWith(
                                                      fontSize: 15,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      color:
                                                          colorScheme.onSurface,
                                                    ),
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            Icon(
                                              Icons.keyboard_arrow_down_rounded,
                                              size: 22,
                                              color: karritoColors.accentSoft,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    () {
                      final parsedQty =
                          QuantityFractionHelper.parseQuantityInput(
                            _qtyController.text,
                          );
                      final standardFraction = parsedQty != null
                          ? QuantityFractionHelper.standardFractionFor(
                              parsedQty.value,
                            )
                          : null;
                      final showFractionToggle =
                          parsedQty != null && standardFraction != null;
                      final targetLabel = showFractionToggle
                          ? (_quantityDisplay != null
                                ? KarritoUnitGroups.formatQuantity(
                                    parsedQty.value,
                                  )
                                : standardFraction)
                          : '';

                      return Wrap(
                        key: const ValueKey<String>(
                          'edit_item_quick_units_wrap',
                        ),
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          if (showFractionToggle)
                            ActionChip(
                              key: const ValueKey<String>(
                                'edit_item_fraction_toggle_chip',
                              ),
                              avatar: Icon(
                                Icons.swap_horiz_rounded,
                                size: 15,
                                color: karritoColors.onAccentContainer,
                              ),
                              label: Text(
                                AppStrings.switchQuantityFormatChip(
                                  targetLabel,
                                  _selectedUnit,
                                ),
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: karritoColors.onAccentContainer,
                                ),
                              ),
                              visualDensity: VisualDensity.compact,
                              backgroundColor: karritoColors.accentContainer,
                              shape: const StadiumBorder(),
                              side: BorderSide(
                                color: karritoColors.accentSoft.withValues(
                                  alpha: 0.45,
                                ),
                                width: 1,
                              ),
                              onPressed: _toggleFractionDecimal,
                            ),
                          for (final unit in KarritoUnitGroups.quickUnitsFor(
                            _selectedUnit,
                          ))
                            ChoiceChip(
                              key: ValueKey<String>('quick_unit_chip::$unit'),
                              avatar: _selectedUnit == unit
                                  ? Icon(
                                      switch (KarritoUnitGroups.familyFor(
                                        unit,
                                      )) {
                                        KarritoUnitFamily.weight =>
                                          Icons.scale_rounded,
                                        KarritoUnitFamily.volume =>
                                          Icons.water_drop_outlined,
                                        KarritoUnitFamily.presentation =>
                                          Icons.inventory_2_outlined,
                                      },
                                      size: 14,
                                      color: karritoColors.onAccent,
                                    )
                                  : null,
                              label: Text(
                                unit,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: _selectedUnit == unit
                                      ? karritoColors.onAccent
                                      : karritoColors.textSecondary,
                                ),
                              ),
                              selected: _selectedUnit == unit,
                              showCheckmark: false,
                              visualDensity: VisualDensity.compact,
                              backgroundColor: karritoColors.fieldSurface,
                              selectedColor: karritoColors.accent,
                              shape: const StadiumBorder(),
                              side: BorderSide(
                                color: _selectedUnit == unit
                                    ? karritoColors.accent
                                    : karritoColors.border,
                              ),
                              onSelected: (_) => _selectUnit(unit),
                            ),
                          ActionChip(
                            key: const ValueKey<String>(
                              'other_presentation_chip',
                            ),
                            avatar: Icon(
                              Icons.tune_rounded,
                              size: 14,
                              color: karritoColors.accentSoft,
                            ),
                            label: Text(
                              AppStrings.otherPresentationChip,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: karritoColors.accentSoft,
                              ),
                            ),
                            visualDensity: VisualDensity.compact,
                            backgroundColor: Colors.transparent,
                            shape: const StadiumBorder(),
                            side: BorderSide(
                              color: karritoColors.border,
                              width: 1,
                            ),
                            onPressed: _openGroupedUnitPicker,
                          ),
                        ],
                      );
                    }(),
                    const SizedBox(height: 12),
                    KarritoSelectorField<String>(
                      label: AppStrings.itemStoreLabel,
                      sheetTitle: AppStrings.selectStoreTitle,
                      leadingWidget: Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          color: storeVisual.color.withValues(
                            alpha: isDark ? 0.22 : 0.16,
                          ),
                          shape: BoxShape.circle,
                        ),
                        child: Center(
                          child: KarritoAssetIcon.store(
                            _selectedStore,
                            size: 16,
                            color: storeVisual.color,
                          ),
                        ),
                      ),
                      value: _selectedStore,
                      options: StoreHierarchy.storeOrder,
                      onChanged: (value) {
                        final newAisles =
                            StoreHierarchy.storeAisles[value] ??
                            const <String>[];
                        setState(() {
                          _selectedStore = value;
                          _selectedAisle = newAisles.isNotEmpty
                              ? newAisles.first
                              : 'Varios';
                        });
                      },
                    ),
                    const SizedBox(height: 12),
                    KarritoSelectorField<String>(
                      label: AppStrings.itemAisleLabel,
                      sheetTitle: AppStrings.selectAisleTitle,
                      leadingWidget: Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          color: aisleVisual.color.withValues(
                            alpha: isDark ? 0.22 : 0.16,
                          ),
                          shape: BoxShape.circle,
                        ),
                        child: Center(
                          child: KarritoAssetIcon.aisle(
                            _selectedAisle,
                            size: 16,
                            color: aisleVisual.color,
                          ),
                        ),
                      ),
                      value: aisleOptions.contains(_selectedAisle)
                          ? _selectedAisle
                          : (aisleOptions.isNotEmpty
                                ? aisleOptions.first
                                : 'Varios'),
                      options: aisleOptions,
                      onChanged: (value) {
                        setState(() => _selectedAisle = value);
                      },
                    ),
                    if (StoreHierarchy.supportsManualBrandField(
                      storeCategory: _selectedStore,
                      aisleName: _selectedAisle,
                    )) ...[
                      const SizedBox(height: 12),
                      const KarritoFieldLabel(AppStrings.itemBrandLabel),
                      const SizedBox(height: 6),
                      TextField(
                        key: const ValueKey<String>('edit_item_brand_field'),
                        controller: _brandController,
                        textCapitalization: TextCapitalization.words,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: colorScheme.onSurface,
                        ),
                        decoration: InputDecoration(
                          hintText: AppStrings.itemBrandHint,
                          suffixIcon: _brandController.text.isNotEmpty
                              ? IconButton(
                                  tooltip: 'Limpiar marca',
                                  icon: Icon(
                                    Icons.close_rounded,
                                    size: 18,
                                    color: karritoColors.textSecondary,
                                  ),
                                  onPressed: () {
                                    _brandController.clear();
                                    setState(() {});
                                  },
                                )
                              : null,
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                    ],
                    if (widget.showPriceField) ...[
                      const SizedBox(height: 12),
                      const KarritoFieldLabel(AppStrings.cartPriceLabel),
                      const SizedBox(height: 6),
                      TextField(
                        controller: _priceController,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        style: theme.textTheme.bodyLarge?.copyWith(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w800,
                          fontFeatures: const [FontFeature.tabularFigures()],
                          color: colorScheme.onSurface,
                        ),
                        decoration: InputDecoration(
                          prefixText: '\$ ',
                          hintText: AppStrings.cartPriceHint,
                          suffixIcon: _priceController.text.isNotEmpty
                              ? IconButton(
                                  tooltip: AppStrings.cartClearPriceButton,
                                  icon: Icon(
                                    Icons.close_rounded,
                                    size: 18,
                                    color: karritoColors.textSecondary,
                                  ),
                                  onPressed: () {
                                    _priceController.clear();
                                    setState(() {});
                                  },
                                )
                              : null,
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                    ],
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 9,
                      ),
                      decoration: BoxDecoration(
                        color: karritoColors.ctaContainer.withValues(
                          alpha: isDark ? 0.75 : 0.85,
                        ),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                          color: karritoColors.cta.withValues(alpha: 0.28),
                        ),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 28,
                            height: 28,
                            decoration: BoxDecoration(
                              color: karritoColors.cta,
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.lightbulb_outline_rounded,
                              size: 16,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              AppStrings.editItemLearnTip,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: karritoColors.onCtaContainer,
                                fontWeight: FontWeight.w600,
                                height: 1.3,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  flex: 4,
                  child: KarritoBounceButton(
                    child: OutlinedButton.icon(
                      onPressed: _confirmDelete,
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(50),
                        backgroundColor: colorScheme.errorContainer.withValues(
                          alpha: isDark ? 0.65 : 0.55,
                        ),
                        side: BorderSide(
                          color: karritoColors.softDestructive.withValues(
                            alpha: 0.4,
                          ),
                          width: 1,
                        ),
                        foregroundColor: karritoColors.softDestructive,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                      ),
                      icon: const Icon(Icons.delete_outline_rounded, size: 18),
                      label: const Text(
                        AppStrings.removeShortButton,
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 7,
                  child: KarritoBounceButton(
                    child: FilledButton.icon(
                      onPressed: _submitSave,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(50),
                      ),
                      icon: const Icon(Icons.check_circle_outline, size: 19),
                      label: const Text(
                        AppStrings.saveShortButton,
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
