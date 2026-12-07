/// Utilidades puras compartidas para el esquema `core` de Supabase:
/// - Normalización de `p_locality_id` (slug en minúsculas, sin tildes ni
///   diacríticos, con espacios convertidos a guion bajo y `null` si está vacío).
/// - Comparación semántica de versiones (`major.minor.patch`) para `min_version`.
class CoreLocalityHelper {
  CoreLocalityHelper._();

  static const String _accented =
      'áàâäãåéèêëíìîïóòôöõúùûüñçýÿÁÀÂÄÃÅÉÈÊËÍÌÎÏÓÒÔÖÕÚÙÛÜÑÇÝŸ';
  static const String _plain =
      'aaaaaaeeeeiiiiooooouuuuncyyAAAAAAEEEEIIIIOOOOOUUUUNCYY';

  /// Normaliza una localidad humana a su slug oficial para `p_locality_id`:
  /// - `'Andalgalá'` -> `'andalgala'`
  /// - `'Belén'` -> `'belen'`
  /// - `'Santa María'` -> `'santa_maria'`
  /// - `null` / `''` / `'   '` -> `null`
  static String? normalizeLocalityId(String? rawLocality) {
    if (rawLocality == null) return null;
    final trimmed = rawLocality.trim();
    if (trimmed.isEmpty) return null;

    final buffer = StringBuffer();
    for (final rune in trimmed.runes) {
      // Omit combining diacritical marks (e.g. NFD-decomposed accents).
      if (rune >= 0x0300 && rune <= 0x036F) continue;
      final ch = String.fromCharCode(rune);
      final idx = _accented.indexOf(ch);
      buffer.write(idx >= 0 ? _plain[idx] : ch);
    }

    final normalized = buffer
        .toString()
        .toLowerCase()
        .replaceAll(RegExp(r'\s+'), '_')
        .replaceAll(RegExp(r'_+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    return normalized.isEmpty ? null : normalized;
  }
}

class CoreVersionHelper {
  CoreVersionHelper._();

  /// Extrae únicamente la parte `major.minor.patch` de una versión como
  /// `'1.0.0+13'` -> `'1.0.0'`.
  static String extractSemanticVersion(String rawVersion) {
    final trimmed = rawVersion.trim();
    if (trimmed.isEmpty) return '1.0.0';
    final withoutBuild = trimmed.split('+').first.split('-').first.trim();
    return withoutBuild.isEmpty ? '1.0.0' : withoutBuild;
  }

  static List<int>? _parseParts(String? rawVersion) {
    if (rawVersion == null) return null;
    final clean = rawVersion.trim().split('+').first.split('-').first.trim();
    if (clean.isEmpty) return null;
    final segments = clean.split('.');
    if (segments.isEmpty || segments.length > 4) return null;
    final parsed = <int>[];
    for (final segment in segments) {
      final n = int.tryParse(segment.trim());
      if (n == null || n < 0) return null;
      parsed.add(n);
    }
    while (parsed.length < 3) {
      parsed.add(0);
    }
    return parsed;
  }

  /// Devuelve `true` únicamente si [currentVersion] es estrictamente menor que
  /// [minVersion] comparando `major.minor.patch` en forma numérica.
  static bool isVersionBelowMinimum({
    required String currentVersion,
    required String? minVersion,
  }) {
    final current = _parseParts(currentVersion);
    final minimum = _parseParts(minVersion);
    if (current == null || minimum == null) return false;

    for (var i = 0; i < 3; i++) {
      if (current[i] != minimum[i]) {
        return current[i] < minimum[i];
      }
    }
    return false;
  }
}
