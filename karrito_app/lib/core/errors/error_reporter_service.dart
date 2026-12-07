import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../config/supabase_config.dart';
import 'karrito_error_catalog.dart';

/// Entrada individual del historial circular local (últimos 5 errores técnicos).
@immutable
class RecordedErrorEntry {
  const RecordedErrorEntry({
    required this.code,
    required this.shortTitle,
    required this.module,
    required this.action,
    required this.technicalDetail,
    required this.timestampIso,
  });

  factory RecordedErrorEntry.fromResolved(KarritoResolvedError error) {
    return RecordedErrorEntry(
      code: error.code,
      shortTitle: error.shortTitle,
      module: error.module,
      action: error.action,
      technicalDetail: error.technicalDetail,
      timestampIso: error.timestamp.toUtc().toIso8601String(),
    );
  }

  factory RecordedErrorEntry.fromJson(Map<String, dynamic> json) {
    return RecordedErrorEntry(
      code: (json['code'] ?? KarritoErrorCatalog.sys99).toString(),
      shortTitle: (json['short_title'] ?? '').toString(),
      module: (json['module'] ?? 'Sistema').toString(),
      action: (json['action'] ?? '').toString(),
      technicalDetail: (json['technical_detail'] ?? '').toString(),
      timestampIso: (json['timestamp_iso'] ?? '').toString(),
    );
  }

  final String code;
  final String shortTitle;
  final String module;
  final String action;
  final String technicalDetail;
  final String timestampIso;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'code': code,
    'short_title': shortTitle,
    'module': module,
    'action': action,
    'technical_detail': technicalDetail,
    'timestamp_iso': timestampIso,
  };
}

/// Metadatos básicos del dispositivo y la versión instalada de Karrito.
@immutable
class KarritoDeviceMetadata {
  const KarritoDeviceMetadata({
    required this.appVersion,
    required this.deviceModel,
    required this.androidVersion,
  });

  final String appVersion;
  final String deviceModel;
  final String androidVersion;
}

typedef ErrorReportSender =
    Future<bool> Function(Map<String, dynamic> payload, String? accessToken);
typedef DeviceMetadataLoader = Future<KarritoDeviceMetadata> Function();
typedef HistoryDirectoryResolver = Future<Directory?> Function();

/// Servicio centralizado de manejo, almacenamiento circular (últimos 5 errores),
/// deduplicación (60 s por código `KRT-...`) y envío silencioso a la Edge
/// Function `reportar-error` en Supabase (que reenvía el embed a Discord).
class ErrorReporterService {
  ErrorReporterService({
    ErrorReportSender? sender,
    DeviceMetadataLoader? deviceInfoLoader,
    HistoryDirectoryResolver? historyDirResolver,
    DateTime Function()? clock,
    this.dedupWindow = const Duration(seconds: 60),
    this.maxHistoryEntries = 5,
  }) : _sender = sender ?? _defaultHttpSender,
       _deviceInfoLoader = deviceInfoLoader ?? _defaultDeviceInfoLoader,
       _historyDirResolver = historyDirResolver ?? _defaultHistoryDirResolver,
       _clock = clock ?? DateTime.now;

  /// Instancia compartida para hooks globales (`FlutterError.onError` y
  /// `PlatformDispatcher.instance.onError`) y el provider por defecto.
  static final ErrorReporterService instance = ErrorReporterService();

  static const String fallbackAppVersion = '1.0.0+13';
  static const String _historyFileName = 'karrito_error_history.json';
  static const MethodChannel _diagnosticsChannel = MethodChannel(
    'com.karrito.app/diagnostics',
  );

  /// Devuelve `true` cuando un error asíncrono en segundo plano corresponde a
  /// una falla de red o timeout al renovar tokens de Supabase
  /// (`/auth/v1/token` / `refresh_token`) por pérdida de señal. Estos eventos
  /// son esperables en modo offline-first y no deben disparar alertas
  /// `KRT-SYS-99` a Discord.
  static bool isIgnorableBackgroundAuthNetworkError(
    Object error, [
    StackTrace? stackTrace,
  ]) {
    final lowerError = error.toString().toLowerCase();
    final lowerType = error.runtimeType.toString().toLowerCase();
    final lowerStack = (stackTrace?.toString() ?? '').toLowerCase();

    final isNetworkOrTimeout =
        error is SocketException ||
        error is TimeoutException ||
        lowerType.contains('clientexception') ||
        lowerType.contains('socketexception') ||
        lowerType.contains('authretryablefetchexception') ||
        lowerError.contains('socketexception') ||
        lowerError.contains('clientexception') ||
        lowerError.contains('failed host lookup') ||
        lowerError.contains('connection timed out') ||
        lowerError.contains('timed out') ||
        lowerError.contains('timeoutexception') ||
        lowerError.contains('network is unreachable') ||
        lowerError.contains('connection closed') ||
        lowerError.contains('connection reset') ||
        lowerError.contains('connection refused') ||
        lowerError.contains('handshakeexception') ||
        lowerError.contains('software caused connection abort');

    if (!isNetworkOrTimeout) return false;

    final isAuthTokenRefresh =
        lowerError.contains('/auth/v1/token') ||
        lowerError.contains('refresh_token') ||
        lowerStack.contains('/auth/v1/token') ||
        lowerStack.contains('_callrefreshtoken') ||
        lowerStack.contains('_autorefreshtokentick') ||
        lowerStack.contains('_recoverandrefresh') ||
        lowerStack.contains('refreshsession') ||
        ((lowerType.contains('authexception') ||
                lowerType.contains('authretryablefetchexception')) &&
            (lowerError.contains('auth/v1/token') ||
                lowerError.contains('refresh') ||
                lowerStack.contains('gotrue') ||
                (lowerType.contains('authretryablefetchexception') &&
                    (lowerError.contains('socket') ||
                        lowerError.contains('clientexception') ||
                        lowerError.contains('timeout') ||
                        lowerError.contains('timed out') ||
                        lowerError.contains('connection') ||
                        lowerError.contains('host lookup') ||
                        lowerError.contains('network')))));

    return isAuthTokenRefresh;
  }

  /// Devuelve `true` cuando un error de sincronización corresponde a una falla
  /// transitoria de puerta de enlace (`PostgrestException` o respuesta HTTP
  /// `502`, `503` o `504` / `Gateway Timeout` / `Bad Gateway`). En estos casos
  /// no se dispara reporte automático a Discord, manteniendo el aviso local.
  static bool isTransientGatewayError(Object error) {
    final lower = error.toString().toLowerCase();
    if (lower.contains('gateway timeout') ||
        lower.contains('gateway time-out') ||
        lower.contains('504 gateway') ||
        lower.contains('502 bad gateway') ||
        lower.contains('bad gateway') ||
        lower.contains('503 service temporarily unavailable') ||
        lower.contains('503 service unavailable')) {
      return true;
    }

    // Revisa `code` en PostgrestException o estructuras equivalentes sin acoplar
    // directamente a un paquete externo desde `core/errors`.
    final codeMatch = RegExp(
      r'\bcode\s*[:=]\s*(502|503|504)\b',
      caseSensitive: false,
    ).hasMatch(lower);
    if (codeMatch) return true;

    try {
      final dynamic dyn = error;
      final dynamic rawCode = dyn.code;
      final trimmedCode = rawCode?.toString().trim();
      if (trimmedCode == '502' ||
          trimmedCode == '503' ||
          trimmedCode == '504') {
        return true;
      }
    } catch (_) {
      // Ignore objects without a `code` getter.
    }

    return false;
  }

  final ErrorReportSender _sender;
  final DeviceMetadataLoader _deviceInfoLoader;
  final HistoryDirectoryResolver _historyDirResolver;
  final DateTime Function() _clock;
  final Duration dedupWindow;
  final int maxHistoryEntries;

  final List<RecordedErrorEntry> _history = <RecordedErrorEntry>[];
  final Map<String, DateTime> _lastSentByCode = <String, DateTime>{};
  bool _historyLoaded = false;
  bool _isReportingInternal = false;
  KarritoDeviceMetadata? _cachedDeviceInfo;

  String? _activeUserId;
  String _activePlanName = 'Gratis';
  String? _activeAccessToken;

  /// Actualiza el contexto de sesión y plan activo que se adjunta en silencio
  /// tanto en errores automáticos como en reportes de Soporte.
  void updateSessionContext({
    String? userId,
    String? planTier,
    String? accessToken,
  }) {
    _activeUserId = userId;
    _activeAccessToken = accessToken;
    _activePlanName = _planShortLabel(planTier);
  }

  static String _planShortLabel(String? planTier) {
    final normalized = (planTier ?? '').trim().toLowerCase();
    if (normalized == 'pro_3usd' || normalized == 'pro_access') return 'Pro';
    if (normalized == 'basic_2usd' || normalized == 'basic_access') {
      return 'Básico';
    }
    return 'Gratis';
  }

  static String formatShortUserId(String? userId) {
    final trimmed = userId?.trim() ?? '';
    if (trimmed.isEmpty) return 'Sin sesión';
    return trimmed.length <= 8 ? trimmed : trimmed.substring(0, 8);
  }

  /// Devuelve el historial en memoria (hasta 5 errores recientes, del más nuevo
  /// al más antiguo).
  List<RecordedErrorEntry> get recentErrors =>
      List<RecordedErrorEntry>.unmodifiable(_history);

  /// Carga el historial persistido desde almacenamiento local si aún no se cargó.
  Future<List<RecordedErrorEntry>> loadRecentErrors() async {
    await _ensureHistoryLoaded();
    return recentErrors;
  }

  /// Clasifica un error, lo registra en el historial circular de los últimos 5
  /// errores y dispara en segundo plano (sin bloquear ni generar bucles) el
  /// envío a `reportar-error`, respetando una ventana de deduplicación de 60 s
  /// por código `KRT-...`.
  KarritoResolvedError recordAndReport(
    Object error, {
    KarritoErrorContext context = KarritoErrorContext.general,
    required String action,
    String? explicitCode,
    String? extraTechnicalDetail,
    String? customUserMessage,
    StackTrace? stackTrace,
    bool sendToServer = true,
  }) {
    final resolved = KarritoErrorCatalog.classify(
      error,
      context: context,
      action: action,
      explicitCode: explicitCode,
      extraTechnicalDetail: extraTechnicalDetail,
      customUserMessage: customUserMessage,
      stackTrace: stackTrace,
      timestamp: _clock(),
    );

    final entry = RecordedErrorEntry.fromResolved(resolved);
    _appendHistoryInMemory(entry);
    unawaited(_persistHistorySafely());

    final shouldSuppressBackgroundAuthNoise =
        action == 'PlatformDispatcher.onError' &&
        isIgnorableBackgroundAuthNetworkError(error, stackTrace);
    final shouldSuppressTransientSyncGateway =
        (context == KarritoErrorContext.sync ||
            action == 'syncNow' ||
            action == 'backgroundSync' ||
            action == 'refreshFromPull') &&
        isTransientGatewayError(error);

    if (sendToServer &&
        !shouldSuppressBackgroundAuthNoise &&
        !shouldSuppressTransientSyncGateway &&
        !_isReportingInternal &&
        _shouldSendNow(resolved.code)) {
      _lastSentByCode[resolved.code] = _clock();
      unawaited(_sendAutomaticErrorSafely(resolved));
    }

    return resolved;
  }

  /// Versión asíncrona útil para pruebas o puntos donde se quiera esperar la
  /// finalización del envío deduplicado.
  Future<bool> reportAutomaticErrorAsync(
    Object error, {
    KarritoErrorContext context = KarritoErrorContext.general,
    required String action,
    String? explicitCode,
    String? extraTechnicalDetail,
    StackTrace? stackTrace,
  }) async {
    final resolved = KarritoErrorCatalog.classify(
      error,
      context: context,
      action: action,
      explicitCode: explicitCode,
      extraTechnicalDetail: extraTechnicalDetail,
      stackTrace: stackTrace,
      timestamp: _clock(),
    );
    final entry = RecordedErrorEntry.fromResolved(resolved);
    _appendHistoryInMemory(entry);
    await _persistHistorySafely();

    final shouldSuppressTransientSyncGateway =
        (context == KarritoErrorContext.sync ||
            action == 'syncNow' ||
            action == 'backgroundSync' ||
            action == 'refreshFromPull') &&
        isTransientGatewayError(error);

    if (shouldSuppressTransientSyncGateway ||
        _isReportingInternal ||
        !_shouldSendNow(resolved.code)) {
      return false;
    }
    _lastSentByCode[resolved.code] = _clock();
    return _sendAutomaticErrorSafely(resolved);
  }

  /// Envía un ticket manual desde la pantalla de Soporte adjuntando en silencio
  /// versión, dispositivo, Android, plan activo y los últimos 5 errores locales.
  /// Devuelve `true` si el servidor confirmó la recepción.
  Future<bool> submitSupportTicket({
    required String reason,
    required String description,
    String? errorCode,
    String? userId,
    String? planTier,
    String? accessToken,
  }) async {
    await _ensureHistoryLoaded();
    final device = await getDeviceMetadata();
    final effectiveUserId = formatShortUserId(userId ?? _activeUserId);
    final effectivePlan = planTier != null
        ? _planShortLabel(planTier)
        : _activePlanName;
    final cleanCode = (errorCode ?? '').trim().toUpperCase();

    final payload = <String, dynamic>{
      'kind': 'support',
      'reason': reason.trim(),
      if (cleanCode.isNotEmpty) 'error_code': cleanCode,
      'summary': description.trim(),
      'technical_detail': _buildSupportTechnicalDetail(
        description: description.trim(),
        recent: _history,
      ),
      'module': 'Soporte',
      'app_version': device.appVersion,
      'device_model': device.deviceModel,
      'android_version': device.androidVersion,
      'user_id_short': effectiveUserId,
      'plan_name': effectivePlan,
      'recent_errors': _history.map((e) => e.toJson()).toList(),
    };

    try {
      return await _sender(payload, accessToken ?? _activeAccessToken);
    } catch (e) {
      debugPrint('Karrito support report fallback triggered: $e');
      return false;
    }
  }

  /// Genera el asunto y cuerpo precargados para el respaldo por correo hacia
  /// `jooako7@gmail.com` cuando no hay conexión o falla `reportar-error`.
  Future<({String subject, String body})> buildFallbackEmailContent({
    required String reason,
    required String description,
    String? errorCode,
    String? userId,
    String? planTier,
  }) async {
    await _ensureHistoryLoaded();
    final device = await getDeviceMetadata();
    final cleanCode = (errorCode ?? '').trim().toUpperCase();
    final effectiveUser = formatShortUserId(userId ?? _activeUserId);
    final effectivePlan = planTier != null
        ? _planShortLabel(planTier)
        : _activePlanName;

    final subject = cleanCode.isNotEmpty
        ? '[Karrito Soporte] $reason ($cleanCode)'
        : '[Karrito Soporte] $reason';

    final buffer = StringBuffer()
      ..writeln('Motivo: $reason')
      ..writeln(
        'Código de error: ${cleanCode.isEmpty ? 'No especificado' : cleanCode}',
      )
      ..writeln('')
      ..writeln('Descripción del usuario:')
      ..writeln(description.trim())
      ..writeln('')
      ..writeln('--- Datos técnicos de diagnóstico ---')
      ..writeln('Versión de Karrito: ${device.appVersion}')
      ..writeln('Dispositivo: ${device.deviceModel}')
      ..writeln('Sistema: ${device.androidVersion}')
      ..writeln('Plan activo: $effectivePlan')
      ..writeln('Usuario: $effectiveUser');

    if (_history.isNotEmpty) {
      buffer.writeln('');
      buffer.writeln('Últimos registros locales:');
      for (final item in _history) {
        final compactDetail = item.technicalDetail.replaceAll('\n', ' ');
        final clipped = compactDetail.length > 180
            ? '${compactDetail.substring(0, 180)}...'
            : compactDetail;
        buffer.writeln(
          '- [${item.code}] (${item.timestampIso}) ${item.action}: $clipped',
        );
      }
    }

    return (subject: subject, body: buffer.toString());
  }

  Future<KarritoDeviceMetadata> getDeviceMetadata() async {
    final cached = _cachedDeviceInfo;
    if (cached != null) return cached;
    try {
      final loaded = await _deviceInfoLoader();
      _cachedDeviceInfo = loaded;
      return loaded;
    } catch (_) {
      const fallback = KarritoDeviceMetadata(
        appVersion: fallbackAppVersion,
        deviceModel: 'Dispositivo Android',
        androidVersion: 'Android',
      );
      _cachedDeviceInfo = fallback;
      return fallback;
    }
  }

  bool _shouldSendNow(String code) {
    final lastSent = _lastSentByCode[code];
    if (lastSent == null) return true;
    return _clock().difference(lastSent) >= dedupWindow;
  }

  void _appendHistoryInMemory(RecordedErrorEntry entry) {
    _history.insert(0, entry);
    while (_history.length > maxHistoryEntries) {
      _history.removeLast();
    }
  }

  String _buildSupportTechnicalDetail({
    required String description,
    required List<RecordedErrorEntry> recent,
  }) {
    final buffer = StringBuffer()..writeln(description);
    if (recent.isNotEmpty) {
      buffer.writeln('');
      buffer.writeln('Últimos errores locales (${recent.length}):');
      for (final item in recent) {
        final oneLine = item.technicalDetail.replaceAll('\n', ' ');
        final clipped = oneLine.length > 140
            ? '${oneLine.substring(0, 140)}...'
            : oneLine;
        buffer.writeln('• [${item.code}] ${item.action}: $clipped');
      }
    }
    final result = buffer.toString().trim();
    return result.length > 1000 ? result.substring(0, 1000) : result;
  }

  Future<bool> _sendAutomaticErrorSafely(KarritoResolvedError resolved) async {
    if (_isReportingInternal) return false;
    _isReportingInternal = true;
    try {
      final device = await getDeviceMetadata();
      final payload = <String, dynamic>{
        'kind': 'error',
        'error_code': resolved.code,
        'short_title': resolved.shortTitle,
        'summary': resolved.userMessage,
        'module': resolved.module,
        'action': resolved.action,
        'technical_detail': resolved.technicalDetail,
        'app_version': device.appVersion,
        'device_model': device.deviceModel,
        'android_version': device.androidVersion,
        'user_id_short': formatShortUserId(_activeUserId),
        'plan_name': _activePlanName,
      };
      return await _sender(payload, _activeAccessToken);
    } catch (_) {
      // Never rethrow or trigger recursive error reporting.
      return false;
    } finally {
      _isReportingInternal = false;
    }
  }

  Future<void> _ensureHistoryLoaded() async {
    if (_historyLoaded) return;
    _historyLoaded = true;
    try {
      final dir = await _historyDirResolver();
      if (dir == null) return;
      final file = File(
        '${dir.path}${Platform.pathSeparator}$_historyFileName',
      );
      if (!await file.exists()) return;
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! List) return;
      final loaded = decoded
          .whereType<Map>()
          .map((m) => RecordedErrorEntry.fromJson(Map<String, dynamic>.from(m)))
          .take(maxHistoryEntries)
          .toList();
      if (_history.isEmpty) {
        _history.addAll(loaded);
      } else {
        for (final item in loaded) {
          if (_history.length >= maxHistoryEntries) break;
          _history.add(item);
        }
      }
    } catch (_) {
      // Ignore corrupt local history file safely.
    }
  }

  Future<void> _persistHistorySafely() async {
    try {
      final dir = await _historyDirResolver();
      if (dir == null) return;
      final file = File(
        '${dir.path}${Platform.pathSeparator}$_historyFileName',
      );
      final encoded = jsonEncode(_history.map((e) => e.toJson()).toList());
      await file.writeAsString(encoded, flush: true);
    } catch (_) {
      // Never block or throw if storage is unavailable.
    }
  }

  static Future<Directory?> _defaultHistoryDirResolver() async {
    if (Platform.environment.containsKey('FLUTTER_TEST')) {
      return null;
    }
    try {
      return await getApplicationSupportDirectory();
    } catch (_) {
      return null;
    }
  }

  static Future<KarritoDeviceMetadata> _defaultDeviceInfoLoader() async {
    if (!Platform.environment.containsKey('FLUTTER_TEST')) {
      try {
        final raw = await _diagnosticsChannel
            .invokeMethod<Map<dynamic, dynamic>>('getDeviceInfo')
            .timeout(const Duration(seconds: 2));
        if (raw != null) {
          final appVersion = raw['appVersion']?.toString().trim();
          final deviceModel = raw['deviceModel']?.toString().trim();
          final androidVersion = raw['androidVersion']?.toString().trim();
          return KarritoDeviceMetadata(
            appVersion: (appVersion != null && appVersion.isNotEmpty)
                ? appVersion
                : fallbackAppVersion,
            deviceModel: (deviceModel != null && deviceModel.isNotEmpty)
                ? deviceModel
                : 'Dispositivo Android',
            androidVersion:
                (androidVersion != null && androidVersion.isNotEmpty)
                ? androidVersion
                : 'Android',
          );
        }
      } catch (_) {
        // Non-Android or test environment.
      }
    }
    return const KarritoDeviceMetadata(
      appVersion: fallbackAppVersion,
      deviceModel: 'Dispositivo Android',
      androidVersion: 'Android',
    );
  }

  static Future<bool> _defaultHttpSender(
    Map<String, dynamic> payload,
    String? accessToken,
  ) async {
    if (Platform.environment.containsKey('FLUTTER_TEST')) {
      return false;
    }
    final uri = Uri.parse(
      '${SupabaseConfig.supabaseUrl}/functions/v1/reportar-error',
    );
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    try {
      final request = await client
          .postUrl(uri)
          .timeout(const Duration(seconds: 8));
      request.headers.set(
        HttpHeaders.contentTypeHeader,
        'application/json; charset=utf-8',
      );
      request.headers.set('apikey', SupabaseConfig.supabaseAnonKey);
      final effectiveBearer =
          (accessToken != null && accessToken.trim().isNotEmpty)
          ? accessToken.trim()
          : SupabaseConfig.supabaseAnonKey;
      request.headers.set(
        HttpHeaders.authorizationHeader,
        'Bearer $effectiveBearer',
      );
      request.add(utf8.encode(jsonEncode(payload)));
      final response = await request.close().timeout(
        const Duration(seconds: 8),
      );
      await response.drain<void>();
      return response.statusCode >= 200 && response.statusCode < 300;
    } catch (_) {
      return false;
    } finally {
      client.close(force: true);
    }
  }
}
