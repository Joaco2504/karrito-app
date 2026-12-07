/// Utilidades compartidas para detectar, normalizar, validar y alternar
/// cantidades expresadas como fracciones simples o mixtas (`1/2`, `1/4`,
/// `3/4`, `1/3`, `2/3`, `1 1/2`, `1 1/4`, `1 3/4`, `2 1/2`, etc.) sin perder
/// el valor numérico `double` usado en totales y precios.
class QuantityFractionHelper {
  QuantityFractionHelper._();

  static const Map<String, String> _unicodeFractionMap = <String, String>{
    '½': '1/2',
    '¼': '1/4',
    '¾': '3/4',
    '⅓': '1/3',
    '⅔': '2/3',
    '⅛': '1/8',
    '⅜': '3/8',
    '⅝': '5/8',
    '⅞': '7/8',
  };

  /// Fracciones estándar que habilitan el chip de conversión rápida entre
  /// fracción y decimal dentro de `EditItemBottomSheet`.
  static const List<({double value, String label, double tolerance})>
  _standardFractions = <({double value, String label, double tolerance})>[
    (value: 0.25, label: '1/4', tolerance: 1e-4),
    (value: 1 / 3, label: '1/3', tolerance: 0.004),
    (value: 0.5, label: '1/2', tolerance: 1e-4),
    (value: 2 / 3, label: '2/3', tolerance: 0.004),
    (value: 0.75, label: '3/4', tolerance: 1e-4),
    (value: 1.25, label: '1 1/4', tolerance: 1e-4),
    (value: 1.5, label: '1 1/2', tolerance: 1e-4),
    (value: 1.75, label: '1 3/4', tolerance: 1e-4),
    (value: 2.25, label: '2 1/4', tolerance: 1e-4),
    (value: 2.5, label: '2 1/2', tolerance: 1e-4),
    (value: 2.75, label: '2 3/4', tolerance: 1e-4),
  ];

  static final RegExp _mixedExactPattern = RegExp(
    r'^(\d+)\s+(?:y\s+)?(\d+)\s*/\s*(\d+)$',
    caseSensitive: false,
  );
  static final RegExp _simpleExactPattern = RegExp(r'^(\d+)\s*/\s*(\d+)$');

  /// Reemplaza caracteres Unicode (`½`, `1½`, `1 ¼`) por fracciones ASCII
  /// equivalentes (`1/2`, `1 1/2`, `1 1/4`) para unificar el parseo.
  static String normalizeUnicodeFractions(String input) {
    if (input.isEmpty) return input;
    var out = input;
    for (final entry in _unicodeFractionMap.entries) {
      if (!out.contains(entry.key)) continue;
      // "1½" -> "1 1/2"
      out = out.replaceAllMapped(
        RegExp('(\\d)${RegExp.escape(entry.key)}'),
        (m) => '${m.group(1)} ${entry.value}',
      );
      out = out.replaceAll(entry.key, entry.value);
    }
    return out;
  }

  /// Devuelve la etiqueta fraccionaria estándar correspondiente a [value]
  /// (`0.25` -> `'1/4'`, `0.5` -> `'1/2'`, `1.5` -> `'1 1/2'`, etc.), o `null`
  /// si [value] no corresponde a una fracción estándar.
  static String? standardFractionFor(double value) {
    if (!value.isFinite || value <= 0) return null;
    for (final entry in _standardFractions) {
      if ((value - entry.value).abs() <= entry.tolerance) {
        return entry.label;
      }
    }
    return null;
  }

  /// Parsea una cadena que representa una fracción simple (`1/2`, `3/4`, `2/3`)
  /// o mixta (`1 1/2`, `2 1/4`, `1 y 1/2`, `1½`) y devuelve su valor numérico
  /// más su representación canónica (`'1/2'`, `'1 1/2'`).
  static ({double value, String display})? parseFractionLiteral(String raw) {
    final normalized = normalizeUnicodeFractions(
      raw,
    ).trim().replaceAll(RegExp(r'\s+'), ' ');
    if (normalized.isEmpty) return null;

    final mixed = _mixedExactPattern.firstMatch(normalized);
    if (mixed != null) {
      final whole = int.tryParse(mixed.group(1)!);
      final numPart = int.tryParse(mixed.group(2)!);
      final denPart = int.tryParse(mixed.group(3)!);
      if (whole != null &&
          numPart != null &&
          denPart != null &&
          whole > 0 &&
          numPart > 0 &&
          denPart > 1 &&
          denPart <= 16 &&
          numPart < denPart) {
        final value = whole + (numPart / denPart);
        return (value: value, display: '$whole $numPart/$denPart');
      }
      return null;
    }

    final simple = _simpleExactPattern.firstMatch(normalized);
    if (simple != null) {
      final numPart = int.tryParse(simple.group(1)!);
      final denPart = int.tryParse(simple.group(2)!);
      if (numPart != null &&
          denPart != null &&
          numPart > 0 &&
          denPart > 1 &&
          denPart <= 16) {
        final value = numPart / denPart;
        return (value: value, display: '$numPart/$denPart');
      }
    }

    return null;
  }

  /// Parsea una entrada de cantidad que puede ser fracción (`1/2`, `1 1/2`) o
  /// decimal/entero (`0.5`, `1,5`, `200`).
  static ({double value, String? quantityDisplay})? parseQuantityInput(
    String raw,
  ) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;

    final fraction = parseFractionLiteral(trimmed);
    if (fraction != null) {
      return (value: fraction.value, quantityDisplay: fraction.display);
    }

    final parsedDouble = double.tryParse(trimmed.replaceAll(',', '.'));
    if (parsedDouble != null && parsedDouble.isFinite && parsedDouble > 0) {
      return (value: parsedDouble, quantityDisplay: null);
    }
    return null;
  }

  /// Valida y canonicaliza un `quantity_display` recibido desde IA o edición.
  /// Devuelve `null` si no es una fracción válida o si no coincide con
  /// [expectedQuantity].
  static String? normalizeFractionDisplay(
    String? raw, {
    double? expectedQuantity,
  }) {
    if (raw == null || raw.trim().isEmpty) return null;
    final parsed = parseFractionLiteral(raw);
    if (parsed == null) return null;
    if (expectedQuantity != null && expectedQuantity.isFinite) {
      if ((parsed.value - expectedQuantity).abs() > 0.02) {
        return null;
      }
    }
    return parsed.display;
  }

  /// Formatea un número `double` sin ceros decimales innecesarios (`0.5`,
  /// `1.5`, `200`, `0.33`).
  static String formatDecimal(double value, {int maxDecimals = 3}) {
    if (!value.isFinite) return '1';
    if ((value - value.roundToDouble()).abs() < 1e-6) {
      return value.round().toString();
    }
    return value
        .toStringAsFixed(maxDecimals)
        .replaceFirst(RegExp(r'0+$'), '')
        .replaceFirst(RegExp(r'\.$'), '');
  }

  /// Devuelve el texto visible de cantidad: prioriza [quantityDisplay] si
  /// existe una fracción guardada, y si no formatea [quantity] como decimal.
  static String formatDisplayQuantity(
    double quantity, {
    String? quantityDisplay,
  }) {
    final trimmed = quantityDisplay?.trim() ?? '';
    if (trimmed.isNotEmpty) return trimmed;
    return formatDecimal(quantity);
  }

  static final RegExp _rawFractionMentionPattern = RegExp(
    r'(?:^|[^\d/])(?:(\d+)\s+(?:y\s+)?)?(\d+)\s*/\s*(\d+)(?:\s*(kg|kgs|kilos?|k|grs?|gramos?|g|lts?|litros?|l|ml|cc|u|un|uds?|unidades?|paquetes?|paq|atados?|cajas?|latas?|botellas?|bot|docenas?|doc|metros?|mts?|m|bl[ií]ster|tiras?)\b\.?)?',
    caseSensitive: false,
  );

  /// Extrae menciones fraccionarias explícitas (`1/2`, `1 1/2`, `3/4`, etc.)
  /// presentes en [rawText] para respaldar su preservación cuando la IA solo
  /// devuelve el valor decimal (`0.5`, `1.5`, `0.75`).
  static List<({double value, String display, String? rawUnit})>
  extractExplicitFractions(String rawText) {
    final normalized = normalizeUnicodeFractions(rawText);
    final results = <({double value, String display, String? rawUnit})>[];
    for (final match in _rawFractionMentionPattern.allMatches(normalized)) {
      final wholeStr = match.group(1);
      final numStr = match.group(2)!;
      final denStr = match.group(3)!;
      final literal = wholeStr != null
          ? '$wholeStr $numStr/$denStr'
          : '$numStr/$denStr';
      final parsed = parseFractionLiteral(literal);
      if (parsed != null) {
        results.add((
          value: parsed.value,
          display: parsed.display,
          rawUnit: match.group(4),
        ));
      }
    }
    return results;
  }
}
