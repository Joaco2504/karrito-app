import 'package:flutter/foundation.dart';

import 'quantity_fraction_helper.dart';

/// Top-level isolate entry point used by [ItemTextParser.parseInputAsync].
TextParseResult _parseInputIsolateEntry(String input) {
  return ItemTextParser.parseInput(input);
}

/// Result of splitting a free-text user input before checking `local_learned_items`
/// or invoking the `procesar-lista` Edge Function.
class TextParseResult {
  const TextParseResult({
    required this.isComplex,
    required this.candidates,
    required this.originalText,
  });

  /// True when the input appears conversational, is a recipe/request sentence,
  /// or uses connectors like " y " / " para " that benefit from full AI context.
  final bool isComplex;
  final List<ParsedCandidate> candidates;
  final String originalText;
}

class ParsedCandidate {
  const ParsedCandidate({
    required this.rawText,
    required this.cleanName,
    required this.normalizedName,
    required this.quantity,
    required this.unit,
    this.quantityDisplay,
    this.brand,
    this.isComplex = false,
  });

  final String rawText;
  final String cleanName;
  final String normalizedName;
  final double quantity;
  final String? quantityDisplay;
  final String unit;
  final String? brand;

  /// True when this individual segment looks conversational or contains
  /// multi-product conjunctions (e.g. "papa y cebolla") that benefit from AI.
  final bool isComplex;
}

class ItemTextParser {
  ItemTextParser._();

  /// Inputs longer than this character count are parsed off the UI thread via
  /// [compute] so pasted WhatsApp blocks never drop frames.
  static const int isolateParseThreshold = 300;

  static final RegExp _splitPattern = RegExp(r'(?:\r?\n|;|(?<!\d),(?!\d))+');
  static final RegExp _leadingBulletPattern = RegExp(r'^(?:[-*•]+|\d+[.)])\s+');
  static final RegExp _complexHintPattern = RegExp(
    r'\b(?:necesito|quiero|falta|faltan|comprame|decime|hacer|preparar|armar|algo\s+para|sin\s+que|para\s+(?:hacer|preparar|armar|destapar|arreglar|limpiar|pintar|el|la|los|las|un|una))\b',
    caseSensitive: false,
  );
  static final RegExp _conjunctionPattern = RegExp(
    r'\s+(?:y|e|o|u)\s+',
    caseSensitive: false,
  );

  static final RegExp _verbalHalfKilo = RegExp(
    r'^medi[oa]\s+(?:kilo|kg)(?:\s+de)?\s+(.+)$',
    caseSensitive: false,
  );
  static final RegExp _verbalQuarterKilo = RegExp(
    r'^(?:un\s+)?cuarto(?:\s+(?:de\s+)?(?:kilo|kg))?(?:\s+de)?\s+(.+)$',
    caseSensitive: false,
  );
  static final RegExp _verbalHalfDozen = RegExp(
    r'^medi[oa]\s+docena(?:\s+de)?\s+(.+)$',
    caseSensitive: false,
  );
  static const String _unitPatternGroup =
      r'kg|kgs|kilos?|k|grs?|gramos?|g|lts?|litros?|l|ml|cc|u|un|uds?|unidades?|paquetes?|paq|atados?|cajas?|latas?|botellas?|bot|docenas?|doc|metros?|mts?|m|bl[ií]ster|tiras?';

  static final RegExp _mixedFractionQtyPattern = RegExp(
    '^(\\d+)\\s+(?:y\\s+)?(\\d+)\\s*/\\s*(\\d+)(?:\\s*($_unitPatternGroup)\\b\\.?)?(?:\\s+de)?\\s+(.+)\$',
    caseSensitive: false,
  );
  static final RegExp _fractionQtyPattern = RegExp(
    '^(\\d+)\\s*/\\s*(\\d+)(?:\\s*($_unitPatternGroup)\\b\\.?)?(?:\\s+de)?\\s+(.+)\$',
    caseSensitive: false,
  );
  static final RegExp _trailingMixedFractionPattern = RegExp(
    '^(.+?)\\s+(\\d+)\\s+(?:y\\s+)?(\\d+)\\s*/\\s*(\\d+)\\s*($_unitPatternGroup)\\b\\.?\$',
    caseSensitive: false,
  );
  static final RegExp _trailingFractionPattern = RegExp(
    '^(.+?)\\s+(\\d+)\\s*/\\s*(\\d+)\\s*($_unitPatternGroup)\\b\\.?\$',
    caseSensitive: false,
  );
  static final RegExp _numericQtyUnitPattern = RegExp(
    '^(\\d+(?:[.,]\\d+)?)\\s*(?:x\\s+)?(?:($_unitPatternGroup)\\b\\.?)?(?:\\s+de)?\\s+(.+)\$',
    caseSensitive: false,
  );
  static final RegExp _trailingWeightUnitPattern = RegExp(
    r'^(.+?)\s+(\d+(?:[.,]\d+)?)\s*(kg|kgs|kilos?|grs?|gramos?|g|lts?|litros?|l|ml|cc)\b\.?$',
    caseSensitive: false,
  );
  static final RegExp _explicitBrandPattern = RegExp(
    r'\bmarca\s+([A-Za-zÁÉÍÓÚÜÑáéíóúüñ0-9&\.\-\x27]+(?:\s+[A-Za-zÁÉÍÓÚÜÑáéíóúüñ0-9&\.\-\x27]+){0,2})\s*$',
    caseSensitive: false,
  );

  /// Catálogo curado de marcas comerciales frecuentes en Argentina (ordenadas
  /// de más larga a más corta para priorizar nombres compuestos sin chocar con
  /// adjetivos ni términos genéricos de ferretería o alimentos frescos).
  static const Map<String, String> _knownArgentineBrands = <String, String>{
    'eco de los andes': 'Eco de los Andes',
    'paso de los toros': 'Paso de los Toros',
    'head & shoulders': 'Head & Shoulders',
    'granja del sol': 'Granja del Sol',
    'cruz de malta': 'Cruz de Malta',
    'la serenisima': 'La Serenísima',
    'villa del sur': 'Villa del Sur',
    'la campagnola': 'La Campagnola',
    'campo austral': 'Campo Austral',
    'faber-castell': 'Faber-Castell',
    'fernet branca': 'Fernet Branca',
    'stella artois': 'Stella Artois',
    'dos hermanos': 'Dos Hermanos',
    'scotch-brite': 'Scotch-Brite',
    'sancor bebe': 'Sancor Bebé',
    'la virginia': 'La Virginia',
    'don vicente': 'Don Vicente',
    'mr. musculo': 'Mr. Músculo',
    'la saltena': 'La Salteña',
    'la paulina': 'La Paulina',
    'mr musculo': 'Mr. Músculo',
    'dos anclas': 'Dos Anclas',
    'villavicencio': 'Villavicencio',
    'la gotita': 'La Gotita',
    'don satur': 'Don Satur',
    'coca-cola': 'Coca-Cola',
    'coca cola': 'Coca-Cola',
    'hellmanns': "Hellmann's",
    "hellmann's": "Hellmann's",
    'blancaflor': 'Blancaflor',
    'chocolinas': 'Chocolinas',
    'criollitas': 'Criollitas',
    'casancrem': 'Casancrem',
    'mendicrim': 'Mendicrim',
    'finlandia': 'Finlandia',
    'magistral': 'Magistral',
    'matarazzo': 'Matarazzo',
    'lucchetti': 'Lucchetti',
    'playadito': 'Playadito',
    'rosamonte': 'Rosamonte',
    'plusbelle': 'Plusbelle',
    'sensodyne': 'Sensodyne',
    'listerine': 'Listerine',
    'sabrositos': 'Sabrositos',
    'schneider': 'Schneider',
    'schweppes': 'Schweppes',
    'exquisita': 'Exquisita',
    'rivadavia': 'Rivadavia',
    'suprabond': 'Suprabond',
    'energizer': 'Energizer',
    'terrabusi': 'Terrabusi',
    'bayaspirina': 'Bayaspirina',
    'campanita': 'Campanita',
    'dog chow': 'Dog Chow',
    'cat chow': 'Cat Chow',
    'cocinero': 'Cocinero',
    'canuelas': 'Cañuelas',
    'mananita': 'Mañanita',
    'arlistan': 'Arlistán',
    'cabrales': 'Cabrales',
    'bonafide': 'Bonafide',
    'traviata': 'Traviata',
    'paladini': 'Paladini',
    'procenex': 'Procénex',
    'lysoform': 'Lysoform',
    'higienol': 'Higienol',
    'ibupirac': 'Ibupirac',
    'pedigree': 'Pedigree',
    'duracell': 'Duracell',
    'aquarius': 'Aquarius',
    'powerade': 'Powerade',
    'gatorade': 'Gatorade',
    'alicante': 'Alicante',
    'nutrilon': 'Nutrilon',
    'virulana': 'Virulana',
    'mortimer': 'Mortimer',
    'voligoma': 'Voligoma',
    'danonino': 'Danonino',
    'veronica': 'Verónica',
    'ladysoft': 'Ladysoft',
    'nosotras': 'Nosotras',
    'excellent': 'Excellent',
    'marolio': 'Marolio',
    'ledesma': 'Ledesma',
    'taragui': 'Taragüi',
    'nescafe': 'Nescafé',
    'nesquik': 'Nesquik',
    'pepitos': 'Pepitos',
    'bocatti': 'Bocatti',
    'activia': 'Activia',
    'milkaut': 'Milkaut',
    'comfort': 'Comfort',
    'felpita': 'Felpita',
    'pantene': 'Pantene',
    'colgate': 'Colgate',
    'pampers': 'Pampers',
    'huggies': 'Huggies',
    'babysec': 'Babysec',
    'tafirol': 'Tafirol',
    'whiskas': 'Whiskas',
    'quilmes': 'Quilmes',
    'celusal': 'Celusal',
    'poxipol': 'Poxipol',
    'natura': 'Natura',
    'granix': 'Granix',
    'pureza': 'Pureza',
    'sancor': 'Sancor',
    'ilolay': 'Ilolay',
    'tregar': 'Tregar',
    'cindor': 'Cindor',
    'bagley': 'Bagley',
    'lactal': 'Lactal',
    'mccain': 'McCain',
    'savora': 'Savora',
    'danica': 'Dánica',
    'vivere': 'Vívere',
    'ayudin': 'Ayudín',
    'sussex': 'Sussex',
    'rexona': 'Rexona',
    'elvive': 'Elvive',
    'oral-b': 'Oral-B',
    'always': 'Always',
    'actron': 'Actron',
    'geniol': 'Geniol',
    'purina': 'Purina',
    'brahma': 'Brahma',
    'branca': 'Branca',
    'gancia': 'Gancia',
    'sprite': 'Sprite',
    'cepita': 'Cepita',
    'baggio': 'Baggio',
    'levite': 'Levité',
    'manaos': 'Manaos',
    'aguila': 'Águila',
    'tholem': 'Tholem',
    'ziploc': 'Ziploc',
    'vileda': 'Vileda',
    'amanda': 'Amanda',
    'arcor': 'Arcor',
    'molto': 'Molto',
    'gallo': 'Gallo',
    'dolca': 'Dolca',
    'bimbo': 'Bimbo',
    'fargo': 'Fargo',
    'swift': 'Swift',
    'ariel': 'Ariel',
    'downy': 'Downy',
    'poett': 'Poett',
    'elite': 'Elite',
    'nivea': 'Nivea',
    'sedal': 'Sedal',
    'kotex': 'Kotex',
    'pepsi': 'Pepsi',
    'fanta': 'Fanta',
    'knorr': 'Knorr',
    'maggi': 'Maggi',
    'adler': 'Adler',
    'cbse': 'CBSé',
    'noel': 'Noel',
    'oreo': 'Oreo',
    'paty': 'Paty',
    'skip': 'Skip',
    'blem': 'Blem',
    'raid': 'Raid',
    'fuyi': 'Fuyi',
    'dove': 'Dove',
    'qura': 'Qura',
    'ades': 'Ades',
    'nido': 'Nido',
    'ala': 'Ala',
    'cif': 'Cif',
    'axe': 'Axe',
    'bic': 'Bic',
    '7up': '7Up',
  };

  static final List<MapEntry<String, String>> _orderedKnownBrands = () {
    final entries = _knownArgentineBrands.entries.toList()
      ..sort((a, b) => b.key.length.compareTo(a.key.length));
    return entries;
  }();

  static String _foldForBrandMatch(String input) {
    const accents = 'áéíóúüñÁÉÍÓÚÜÑàèìòùÀÈÌÒÙâêîôûÂÊÎÔÛ';
    const plain = 'aeiouunAEIOUUNaeiouAEIOUaeiouAEIOU';
    final buffer = StringBuffer();
    for (final rune in input.runes) {
      final ch = String.fromCharCode(rune);
      final idx = accents.indexOf(ch);
      buffer.write(idx >= 0 ? plain[idx] : ch);
    }
    return buffer.toString().toLowerCase();
  }

  static String _cleanResidualProductName(String raw) {
    return raw
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceFirst(RegExp(r'^(?:de|del|marca)\s+', caseSensitive: false), '')
        .replaceFirst(RegExp(r'\s+(?:de|del|marca)$', caseSensitive: false), '')
        .replaceAll(RegExp(r'^[,.;:\-\s]+|[,.;:\-\s]+$'), '')
        .trim();
  }

  /// Extrae una marca comercial opcional desde [rawName] (ej: `"leche La Serenísima"`
  /// -> `cleanName: "Leche", brand: "La Serenísima"`, `"fideos Matarazzo"` ->
  /// `cleanName: "Fideos", brand: "Matarazzo"`), conservando [rawName] intacto
  /// si quitar la marca dejaría el nombre del producto vacío.
  static ({String cleanName, String? brand}) extractBrand(String rawName) {
    final trimmed = rawName.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (trimmed.isEmpty) return (cleanName: '', brand: null);

    // 1. Sintaxis explícita: "... marca <Marca>"
    final explicitMatch = _explicitBrandPattern.firstMatch(trimmed);
    if (explicitMatch != null) {
      final rawBrand = explicitMatch.group(1)!.trim();
      final withoutBrand = _cleanResidualProductName(
        trimmed.substring(0, explicitMatch.start),
      );
      if (withoutBrand.isNotEmpty && rawBrand.isNotEmpty) {
        final folded = _foldForBrandMatch(rawBrand);
        final canonical =
            _knownArgentineBrands[folded] ?? toSentenceCase(rawBrand);
        return (cleanName: withoutBrand, brand: canonical);
      }
    }

    // 2. Coincidencia exacta por límites de palabra contra marcas conocidas.
    final foldedInput = _foldForBrandMatch(trimmed);
    for (final entry in _orderedKnownBrands) {
      final escaped = RegExp.escape(entry.key);
      final pattern = RegExp('(^|\\s)$escaped(?=\\s|\$)');
      final match = pattern.firstMatch(foldedInput);
      if (match == null) continue;

      final matchStart = match.start + (match.group(1)?.length ?? 0);
      final matchEnd = match.end;
      if (matchEnd > trimmed.length) continue;

      final before = trimmed.substring(0, matchStart);
      final after = trimmed.substring(matchEnd);
      final residual = _cleanResidualProductName('$before $after');
      if (residual.isNotEmpty) {
        return (cleanName: residual, brand: entry.value);
      }
      // Si el texto es únicamente el nombre de la marca (ej. "Coca-Cola"),
      // no vaciar `cleanName`.
      return (cleanName: trimmed, brand: null);
    }

    return (cleanName: trimmed, brand: null);
  }

  /// Elimina una marca repetida dentro de [cleanName] cuando [brand] ya vino
  /// separada (por ejemplo desde IA), siempre que quede un nombre válido.
  static String stripRedundantBrand(String cleanName, String? brand) {
    final cleanBrand = brand?.trim() ?? '';
    final cleanProduct = cleanName.trim();
    if (cleanBrand.isEmpty || cleanProduct.isEmpty) return cleanProduct;

    final foldedProduct = _foldForBrandMatch(cleanProduct);
    final foldedBrand = _foldForBrandMatch(cleanBrand);
    if (foldedBrand.isEmpty || foldedProduct == foldedBrand) {
      return cleanProduct;
    }

    final pattern = RegExp('(^|\\s)${RegExp.escape(foldedBrand)}(?=\\s|\$)');
    final match = pattern.firstMatch(foldedProduct);
    if (match == null) return cleanProduct;

    final start = match.start + (match.group(1)?.length ?? 0);
    final end = match.end;
    if (end > cleanProduct.length) return cleanProduct;

    final residual = _cleanResidualProductName(
      '${cleanProduct.substring(0, start)} ${cleanProduct.substring(end)}',
    );
    return residual.isEmpty ? cleanProduct : toSentenceCase(residual);
  }

  static final RegExp _trailingXQtyPattern = RegExp(
    r'^(.+?)\s*[x×]\s*(\d+(?:[.,]\d+)?)$',
    caseSensitive: false,
  );
  static final RegExp _explicitGramMentionPattern = RegExp(
    r'(?:^|[^\d.,])(\d+(?:[.,]\d+)?)\s*(?:grs?|gramos?|g)\b\.?',
    caseSensitive: false,
  );

  /// Extrae cantidades escritas explícitamente en gramos (`100 grs`, `200 g`,
  /// `500 gr`, `250 gramos`) dentro de [rawText] para evitar conversiones
  /// indeseadas a kilos decimales.
  static List<double> extractExplicitGramQuantities(String rawText) {
    final values = <double>[];
    for (final match in _explicitGramMentionPattern.allMatches(rawText)) {
      final parsed = double.tryParse(match.group(1)!.replaceAll(',', '.'));
      if (parsed != null && parsed > 0) {
        values.add(parsed);
      }
    }
    return values;
  }

  /// Lowercase key without Spanish vowel accents (`áéíóúü` -> `aeiouu`) and
  /// collapsed spaces. Matches `local_learned_items.normalizedName`.
  static String normalizeProductName(String input) {
    const accents = 'áéíóúüÁÉÍÓÚÜàèìòùÀÈÌÒÙâêîôûÂÊÎÔÛ';
    const plain = 'aeiouuAEIOUUaeiouAEIOUaeiouAEIOU';
    final buffer = StringBuffer();
    for (final rune in input.trim().runes) {
      final ch = String.fromCharCode(rune);
      final idx = accents.indexOf(ch);
      buffer.write(idx >= 0 ? plain[idx] : ch);
    }
    return buffer
        .toString()
        .toLowerCase()
        .replaceAll(RegExp(r'^[,.;:\-_]+|[,.;:\-_]+$'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static String normalizeUnit(String? rawUnit) {
    if (rawUnit == null || rawUnit.trim().isEmpty) {
      return 'u';
    }
    final folded = normalizeProductName(rawUnit);
    switch (folded) {
      case 'k':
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
      case 'u':
      case 'un':
      case 'ud':
      case 'uds':
      case 'unidad':
      case 'unidades':
        return 'u';
      case 'paq':
      case 'paquete':
      case 'paquetes':
      case 'atado':
      case 'atados':
        return 'paquete';
      case 'caja':
      case 'cajas':
        return 'caja';
      case 'lata':
      case 'latas':
        return 'lata';
      case 'bot':
      case 'botella':
      case 'botellas':
        return 'botella';
      case 'doc':
      case 'docena':
      case 'docenas':
        return 'docena';
      case 'm':
      case 'mt':
      case 'mts':
      case 'metro':
      case 'metros':
        return 'metro';
      case 'blister':
      case 'tira':
      case 'tiras':
        return 'blíster';
      default:
        return folded;
    }
  }

  /// Devuelve las claves candidatas en orden de prioridad (exacta, luego
  /// singular en español `-s` / `-es`) para maximizar aciertos contra
  /// `local_learned_items` sin falsos positivos.
  static List<String> lookupKeysForNormalizedName(String normalizedName) {
    final key = normalizedName.trim();
    if (key.isEmpty) return const <String>[];
    final keys = <String>[key];
    if (key.length >= 4 &&
        key.endsWith('s') &&
        !key.endsWith('ss') &&
        !key.endsWith('is')) {
      keys.add(key.substring(0, key.length - 1));
    }
    if (key.length >= 5 && key.endsWith('es') && !key.endsWith('ies')) {
      final stem = key.substring(0, key.length - 2);
      if (stem.length >= 3 && !keys.contains(stem)) {
        keys.add(stem);
      }
    }
    return keys;
  }

  /// Parses [input] synchronously for short strings and offloads long pasted
  /// blocks (> [isolateParseThreshold] chars) to a background isolate.
  static Future<TextParseResult> parseInputAsync(String input) async {
    if (input.length > isolateParseThreshold) {
      return compute(_parseInputIsolateEntry, input);
    }
    return parseInput(input);
  }

  /// Splits input by newlines/commas into candidates and indicates whether
  /// full-text AI parsing should be preferred (`isComplex`).
  static TextParseResult parseInput(String input) {
    final trimmed = input.trim();
    if (trimmed.isEmpty) {
      return const TextParseResult(
        isComplex: false,
        candidates: <ParsedCandidate>[],
        originalText: '',
      );
    }

    final rawSegments = trimmed
        .split(_splitPattern)
        .map((s) => s.replaceFirst(_leadingBulletPattern, '').trim())
        .where((s) => s.isNotEmpty)
        .toList();

    if (rawSegments.isEmpty) {
      return TextParseResult(
        isComplex: true,
        candidates: const <ParsedCandidate>[],
        originalText: trimmed,
      );
    }

    var isComplex = false;
    final candidates = <ParsedCandidate>[];

    for (final segment in rawSegments) {
      final wordCount = segment.split(RegExp(r'\s+')).length;
      final segmentIsComplex =
          wordCount > 6 ||
          _complexHintPattern.hasMatch(segment) ||
          _conjunctionPattern.hasMatch(segment) ||
          segment.contains('?') ||
          segment.contains('!');
      if (segmentIsComplex) {
        isComplex = true;
      }
      candidates.add(parseSingleSegment(segment, isComplex: segmentIsComplex));
    }

    return TextParseResult(
      isComplex: isComplex,
      candidates: candidates,
      originalText: trimmed,
    );
  }

  static ParsedCandidate parseSingleSegment(
    String segment, {
    bool isComplex = false,
  }) {
    final cleanedRaw = segment.trim();
    final normalizedRaw = QuantityFractionHelper.normalizeUnicodeFractions(
      cleanedRaw,
    );
    var qty = 1.0;
    String? quantityDisplay;
    var unit = 'u';
    var namePart = normalizedRaw;

    final halfKiloMatch = _verbalHalfKilo.firstMatch(normalizedRaw);
    final quarterKiloMatch = _verbalQuarterKilo.firstMatch(normalizedRaw);
    final halfDozenMatch = _verbalHalfDozen.firstMatch(normalizedRaw);
    final mixedFractionMatch = _mixedFractionQtyPattern.firstMatch(
      normalizedRaw,
    );
    final fractionMatch = _fractionQtyPattern.firstMatch(normalizedRaw);
    final trailingMixedFractionMatch = _trailingMixedFractionPattern.firstMatch(
      normalizedRaw,
    );
    final trailingFractionMatch = _trailingFractionPattern.firstMatch(
      normalizedRaw,
    );
    final numericMatch = _numericQtyUnitPattern.firstMatch(normalizedRaw);
    final trailingWeightMatch = _trailingWeightUnitPattern.firstMatch(
      normalizedRaw,
    );
    final trailingMatch = _trailingXQtyPattern.firstMatch(normalizedRaw);

    if (halfKiloMatch != null) {
      qty = 0.5;
      unit = 'kg';
      namePart = halfKiloMatch.group(1)!.trim();
    } else if (quarterKiloMatch != null) {
      qty = 0.25;
      unit = 'kg';
      namePart = quarterKiloMatch.group(1)!.trim();
    } else if (halfDozenMatch != null) {
      qty = 0.5;
      unit = 'docena';
      namePart = halfDozenMatch.group(1)!.trim();
    } else if (mixedFractionMatch != null) {
      final literal =
          '${mixedFractionMatch.group(1)!} ${mixedFractionMatch.group(2)!}/${mixedFractionMatch.group(3)!}';
      final parsed = QuantityFractionHelper.parseFractionLiteral(literal);
      if (parsed != null) {
        qty = parsed.value;
        quantityDisplay = parsed.display;
      } else {
        final whole = double.tryParse(mixedFractionMatch.group(1)!) ?? 1;
        final numPart = double.tryParse(mixedFractionMatch.group(2)!) ?? 1;
        final denPart = double.tryParse(mixedFractionMatch.group(3)!) ?? 1;
        qty = denPart == 0 ? whole : whole + (numPart / denPart);
      }
      unit = normalizeUnit(mixedFractionMatch.group(4));
      namePart = mixedFractionMatch.group(5)!.trim();
    } else if (fractionMatch != null) {
      final literal = '${fractionMatch.group(1)!}/${fractionMatch.group(2)!}';
      final parsed = QuantityFractionHelper.parseFractionLiteral(literal);
      if (parsed != null) {
        qty = parsed.value;
        quantityDisplay = parsed.display;
      } else {
        final numPart = double.tryParse(fractionMatch.group(1)!) ?? 1;
        final denPart = double.tryParse(fractionMatch.group(2)!) ?? 1;
        qty = denPart == 0 ? 1.0 : numPart / denPart;
      }
      unit = normalizeUnit(fractionMatch.group(3));
      namePart = fractionMatch.group(4)!.trim();
    } else if (trailingMixedFractionMatch != null) {
      final literal =
          '${trailingMixedFractionMatch.group(2)!} ${trailingMixedFractionMatch.group(3)!}/${trailingMixedFractionMatch.group(4)!}';
      final parsed = QuantityFractionHelper.parseFractionLiteral(literal);
      if (parsed != null) {
        qty = parsed.value;
        quantityDisplay = parsed.display;
      }
      unit = normalizeUnit(trailingMixedFractionMatch.group(5));
      namePart = trailingMixedFractionMatch.group(1)!.trim();
    } else if (trailingFractionMatch != null) {
      final literal =
          '${trailingFractionMatch.group(2)!}/${trailingFractionMatch.group(3)!}';
      final parsed = QuantityFractionHelper.parseFractionLiteral(literal);
      if (parsed != null) {
        qty = parsed.value;
        quantityDisplay = parsed.display;
      }
      unit = normalizeUnit(trailingFractionMatch.group(4));
      namePart = trailingFractionMatch.group(1)!.trim();
    } else if (numericMatch != null) {
      final rawNumber = numericMatch.group(1)!.replaceAll(',', '.');
      qty = double.tryParse(rawNumber) ?? 1.0;
      if (qty <= 0) qty = 1.0;
      unit = normalizeUnit(numericMatch.group(2));
      namePart = numericMatch.group(3)!.trim();
    } else if (trailingWeightMatch != null) {
      final rawNumber = trailingWeightMatch.group(2)!.replaceAll(',', '.');
      qty = double.tryParse(rawNumber) ?? 1.0;
      if (qty <= 0) qty = 1.0;
      unit = normalizeUnit(trailingWeightMatch.group(3));
      namePart = trailingWeightMatch.group(1)!.trim();
    } else if (trailingMatch != null) {
      final rawNumber = trailingMatch.group(2)!.replaceAll(',', '.');
      qty = double.tryParse(rawNumber) ?? 1.0;
      if (qty <= 0) qty = 1.0;
      namePart = trailingMatch.group(1)!.trim();
    }

    // Strip leftover leading "de " if quantity didn't have a unit (e.g. "medio de ...")
    namePart = namePart.replaceFirst(
      RegExp(r'^de\s+', caseSensitive: false),
      '',
    );

    final extracted = extractBrand(namePart.isEmpty ? cleanedRaw : namePart);
    final formattedName = toSentenceCase(
      extracted.cleanName.isEmpty ? cleanedRaw : extracted.cleanName,
    );
    return ParsedCandidate(
      rawText: cleanedRaw,
      cleanName: formattedName,
      normalizedName: normalizeProductName(formattedName),
      quantity: qty,
      quantityDisplay: quantityDisplay,
      unit: unit,
      brand: extracted.brand,
      isComplex: isComplex,
    );
  }

  static String toSentenceCase(String value) {
    final trimmed = value.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (trimmed.isEmpty) return '';
    return '${trimmed[0].toUpperCase()}${trimmed.substring(1)}';
  }
}
