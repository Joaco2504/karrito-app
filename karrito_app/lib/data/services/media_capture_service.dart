import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import '../../core/config/monetization_config.dart';

class MediaGuardException implements Exception {
  const MediaGuardException(this.userMessage);
  final String userMessage;

  @override
  String toString() => userMessage;
}

/// Señala que el permiso nativo de cámara o galería fue denegado (o quedó
/// bloqueado de forma permanente en Android/iOS).
///
/// No extiende [MediaGuardException] y nunca debe disparar `KRT-LST-03` ni
/// enviarse a Discord.
class MediaPermissionDeniedException implements Exception {
  const MediaPermissionDeniedException({
    required this.source,
    required this.isPermanentlyDenied,
  });

  final ImageSource source;
  final bool isPermanentlyDenied;

  @override
  String toString() =>
      'MediaPermissionDeniedException(source: $source, isPermanentlyDenied: $isPermanentlyDenied)';
}

/// Señala que el permiso nativo de micrófono fue rechazado o quedó bloqueado
/// de forma permanente en Android/iOS.
///
/// No extiende [MediaGuardException] y nunca debe disparar `KRT-LST-02` ni
/// enviarse a Discord.
class MicrophonePermissionDeniedException implements Exception {
  const MicrophonePermissionDeniedException({
    required this.isPermanentlyDenied,
  });

  final bool isPermanentlyDenied;

  @override
  String toString() =>
      'MicrophonePermissionDeniedException(isPermanentlyDenied: $isPermanentlyDenied)';
}

class EncodedVoicePayload {
  const EncodedVoicePayload({
    required this.base64Data,
    required this.mimeType,
    required this.byteLength,
    required this.durationSeconds,
  });

  final String base64Data;
  final String mimeType;
  final int byteLength;
  final int durationSeconds;
}

class EncodedImagePayload {
  const EncodedImagePayload({
    required this.base64Data,
    required this.mimeType,
    required this.byteLength,
  });

  final String base64Data;
  final String mimeType;
  final int byteLength;
}

abstract interface class MediaCaptureService {
  Future<bool> startVoiceRecording();
  Future<EncodedVoicePayload?> stopVoiceRecording({
    required int durationSeconds,
  });
  Future<void> cancelVoiceRecording();
  Future<EncodedImagePayload?> pickAndCompressImage(ImageSource source);
  Future<void> dispose();
}

/// Enforces `.agents/skills/karrito-media-guard/SKILL.md`:
/// - Voice: M4A/AAC-LC at 48 kbps, rejected client-side if > 60 s or > 500 KB.
/// - Images: compressed to max 1440 px longest side, JPEG quality 82%, with an
///   adaptive second pass so dense phone screenshots stay compact (<= 400 KB)
///   and legible without triggering Edge Function timeouts.
class KarritoMediaCaptureService implements MediaCaptureService {
  KarritoMediaCaptureService({
    AudioRecorder? recorder,
    ImagePicker? picker,
    Future<bool> Function(ImageSource source)? checkPermanentlyDenied,
    Future<void> Function(ImageSource source)? clearDeniedFlag,
    Future<bool> Function()? checkMicrophonePermanentlyDenied,
    Future<void> Function()? clearMicrophoneDeniedFlag,
  }) : _injectedRecorder = recorder,
       _picker = picker ?? ImagePicker(),
       _checkPermanentlyDenied =
           checkPermanentlyDenied ?? _defaultCheckPermanentlyDenied,
       _clearDeniedFlag = clearDeniedFlag ?? _defaultClearDeniedFlag,
       _checkMicrophonePermanentlyDenied =
           checkMicrophonePermanentlyDenied ??
           _defaultCheckMicrophonePermanentlyDenied,
       _clearMicrophoneDeniedFlag =
           clearMicrophoneDeniedFlag ?? _defaultClearMicrophoneDeniedFlag;

  static const MethodChannel _diagnosticsChannel = MethodChannel(
    'com.karrito.app/diagnostics',
  );

  final AudioRecorder? _injectedRecorder;
  AudioRecorder? _createdRecorder;
  final ImagePicker _picker;
  final Future<bool> Function(ImageSource source) _checkPermanentlyDenied;
  final Future<void> Function(ImageSource source) _clearDeniedFlag;
  final Future<bool> Function() _checkMicrophonePermanentlyDenied;
  final Future<void> Function() _clearMicrophoneDeniedFlag;
  String? _currentRecordingPath;

  AudioRecorder get _audioRecorder =>
      _injectedRecorder ?? (_createdRecorder ??= AudioRecorder());

  AudioRecorder? get _activeRecorder => _injectedRecorder ?? _createdRecorder;

  static const Set<String> _permissionDeniedCodes = <String>{
    'camera_access_denied',
    'photo_access_denied',
    'camera_access_restricted',
    'photo_access_restricted',
  };

  /// Devuelve `true` si el error es un `PlatformException` de `image_picker`
  /// cuando el usuario rechaza o cancela el permiso de cámara o galería.
  static bool isPermissionDeniedPlatformException(Object error) {
    if (error is! PlatformException) return false;
    return _permissionDeniedCodes.contains(error.code.trim().toLowerCase());
  }

  /// Devuelve `true` si el código indica restricción permanente a nivel SO.
  static bool isPermissionRestrictedPlatformException(Object error) {
    if (error is! PlatformException) return false;
    final code = error.code.trim().toLowerCase();
    return code == 'camera_access_restricted' ||
        code == 'photo_access_restricted';
  }

  /// Devuelve `true` si el error es un `PlatformException` relacionado con el
  /// rechazo o cancelación del permiso de micrófono.
  static bool isMicrophonePermissionPlatformException(Object error) {
    if (error is! PlatformException) return false;
    final combined = '${error.code} ${error.message ?? ''}'.toLowerCase();
    return combined.contains('microphone') ||
        combined.contains('record_audio') ||
        combined.contains('audio_access_denied') ||
        combined.contains('permission_denied') ||
        combined.contains('permission');
  }

  static Future<bool> _defaultCheckPermanentlyDenied(ImageSource source) async {
    try {
      final result = await _diagnosticsChannel.invokeMethod<bool>(
        'checkMediaPermissionPermanentlyDenied',
        <String, String>{
          'source': source == ImageSource.gallery ? 'gallery' : 'camera',
        },
      );
      return result ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> _defaultClearDeniedFlag(ImageSource source) async {
    try {
      await _diagnosticsChannel.invokeMethod<bool>(
        'clearMediaPermissionDeniedFlag',
        <String, String>{
          'source': source == ImageSource.gallery ? 'gallery' : 'camera',
        },
      );
    } catch (_) {
      // Ignorar fuera de Android o en pruebas sin canal nativo.
    }
  }

  static Future<bool> _defaultCheckMicrophonePermanentlyDenied() async {
    try {
      final result = await _diagnosticsChannel.invokeMethod<bool>(
        'checkMediaPermissionPermanentlyDenied',
        const <String, String>{'source': 'microphone'},
      );
      return result ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> _defaultClearMicrophoneDeniedFlag() async {
    try {
      await _diagnosticsChannel.invokeMethod<bool>(
        'clearMediaPermissionDeniedFlag',
        const <String, String>{'source': 'microphone'},
      );
    } catch (_) {
      // Ignorar fuera de Android o en pruebas sin canal nativo.
    }
  }

  /// Abre la pantalla nativa de ajustes de la aplicación en Android para que
  /// el usuario habilite el permiso de cámara o galería si quedó bloqueado.
  static Future<bool> openAppPermissionSettings() async {
    try {
      final opened = await _diagnosticsChannel.invokeMethod<bool>(
        'openAppSettings',
      );
      return opened ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Adaptive compression steps applied after the initial 1440 px / 82% pass
  /// when a dense high-resolution screenshot still exceeds 400 KB.
  static const List<({int maxDimensionPx, int quality})>
  adaptiveImageFallbackSteps = <({int maxDimensionPx, int quality})>[
    (maxDimensionPx: 1200, quality: 72),
    (maxDimensionPx: 1024, quality: 64),
  ];

  /// Pure validation rule required by `karrito-media-guard`.
  static void validateVoiceLimits({
    required int durationSeconds,
    required int byteLength,
  }) {
    if (durationSeconds > MonetizationConfig.maxVoiceDurationSeconds) {
      throw const MediaGuardException(
        'El audio supera el máximo de 60 segundos. Grabá un dictado más corto e intentá de nuevo.',
      );
    }
    if (byteLength <= 0) {
      throw const MediaGuardException(
        'No escuchamos audio en la grabación. Acercate al micrófono y probá de nuevo.',
      );
    }
    if (byteLength > MonetizationConfig.maxVoiceBytes) {
      throw const MediaGuardException(
        'El audio pesa más de 500 KB. Grabá un dictado más corto para procesarlo.',
      );
    }
  }

  @override
  Future<bool> startVoiceRecording() async {
    final recorder = _audioRecorder;
    bool allowed;
    try {
      allowed = await recorder.hasPermission();
    } on PlatformException catch (e) {
      if (isMicrophonePermissionPlatformException(e)) {
        allowed = false;
      } else {
        rethrow;
      }
    }
    if (!allowed) {
      final permanentlyDenied = await _checkMicrophonePermanentlyDenied();
      if (permanentlyDenied) {
        throw const MicrophonePermissionDeniedException(
          isPermanentlyDenied: true,
        );
      }
      // El usuario presionó Atrás o rechazó una vez: cancelar en silencio sin KRT-LST-02.
      return false;
    }
    unawaited(_clearMicrophoneDeniedFlag());

    final tempDir = await getTemporaryDirectory();
    final path =
        '${tempDir.path}${Platform.pathSeparator}karrito_voice_${DateTime.now().millisecondsSinceEpoch}.m4a';
    _currentRecordingPath = path;

    try {
      await recorder.start(
        const RecordConfig(
          encoder: AudioEncoder.aacLc,
          bitRate: MonetizationConfig.voiceBitRateBps,
          sampleRate: MonetizationConfig.voiceSampleRateHz,
          numChannels: 1,
        ),
        path: path,
      );
    } on PlatformException catch (e) {
      _currentRecordingPath = null;
      if (isMicrophonePermissionPlatformException(e)) {
        final permanentlyDenied = await _checkMicrophonePermanentlyDenied();
        if (permanentlyDenied) {
          throw const MicrophonePermissionDeniedException(
            isPermanentlyDenied: true,
          );
        }
        return false;
      }
      rethrow;
    }
    return true;
  }

  @override
  Future<EncodedVoicePayload?> stopVoiceRecording({
    required int durationSeconds,
  }) async {
    final recorder = _activeRecorder;
    final recordedPath = (await recorder?.stop()) ?? _currentRecordingPath;
    _currentRecordingPath = null;
    if (recordedPath == null || recordedPath.isEmpty) {
      return null;
    }

    final file = File(recordedPath);
    try {
      if (!await file.exists()) {
        return null;
      }
      final bytes = await file.readAsBytes();
      validateVoiceLimits(
        durationSeconds: durationSeconds,
        byteLength: bytes.length,
      );
      return EncodedVoicePayload(
        base64Data: base64Encode(bytes),
        mimeType: 'audio/m4a',
        byteLength: bytes.length,
        durationSeconds: durationSeconds,
      );
    } finally {
      try {
        if (await file.exists()) {
          await file.delete();
        }
      } catch (e) {
        debugPrint('Karrito temp audio cleanup skipped: $e');
      }
    }
  }

  @override
  Future<void> cancelVoiceRecording() async {
    final path = _currentRecordingPath;
    _currentRecordingPath = null;
    try {
      await _activeRecorder?.cancel();
    } catch (_) {
      // Ignore cancel errors if already stopped.
    }
    if (path != null) {
      try {
        final file = File(path);
        if (await file.exists()) {
          await file.delete();
        }
      } catch (_) {
        // Ignore cleanup errors.
      }
    }
  }

  @override
  Future<EncodedImagePayload?> pickAndCompressImage(ImageSource source) async {
    XFile? picked;
    try {
      picked = await _picker.pickImage(
        source: source,
        maxWidth: MonetizationConfig.maxImageDimensionPx.toDouble(),
        maxHeight: MonetizationConfig.maxImageDimensionPx.toDouble(),
        imageQuality: MonetizationConfig.imageJpegQuality,
      );
    } on PlatformException catch (e) {
      if (isPermissionDeniedPlatformException(e)) {
        final permanentlyDenied =
            isPermissionRestrictedPlatformException(e) ||
            await _checkPermanentlyDenied(source);
        if (permanentlyDenied) {
          throw MediaPermissionDeniedException(
            source: source,
            isPermanentlyDenied: true,
          );
        }
        // El usuario volvió atrás o rechazó una vez: cancelar en silencio.
        return null;
      }
      rethrow;
    }
    if (picked == null) {
      return null;
    }
    unawaited(_clearDeniedFlag(source));

    Uint8List? compressed;
    try {
      compressed = await FlutterImageCompress.compressWithFile(
        picked.path,
        minWidth: MonetizationConfig.maxImageDimensionPx,
        minHeight: MonetizationConfig.maxImageDimensionPx,
        quality: MonetizationConfig.imageJpegQuality,
        format: CompressFormat.jpeg,
        keepExif: false,
      );
    } catch (e) {
      debugPrint('Karrito FlutterImageCompress fallback to picked bytes: $e');
      compressed = await picked.readAsBytes();
    }

    if (compressed == null || compressed.isEmpty) {
      throw const MediaGuardException(
        'No pudimos leer esa imagen. Probá sacar otra foto o elegir otra captura.',
      );
    }

    var finalBytes = compressed;

    // Second adaptive pass for dense high-res screenshots (> 400 KB) so upload
    // + vision analysis stays crisp and well inside the 70 s timeout window.
    if (finalBytes.length > MonetizationConfig.maxImageTargetBytes) {
      for (final step in adaptiveImageFallbackSteps) {
        try {
          final smaller = await FlutterImageCompress.compressWithList(
            finalBytes,
            minWidth: step.maxDimensionPx,
            minHeight: step.maxDimensionPx,
            quality: step.quality,
            format: CompressFormat.jpeg,
            keepExif: false,
          );
          if (smaller.isNotEmpty && smaller.length < finalBytes.length) {
            finalBytes = smaller;
          }
          if (finalBytes.length <= MonetizationConfig.maxImageTargetBytes) {
            break;
          }
        } catch (e) {
          debugPrint('Karrito adaptive image compression pass skipped: $e');
          break;
        }
      }
    }

    return EncodedImagePayload(
      base64Data: base64Encode(finalBytes),
      mimeType: 'image/jpeg',
      byteLength: finalBytes.length,
    );
  }

  @override
  Future<void> dispose() async {
    await cancelVoiceRecording();
    try {
      await _activeRecorder?.dispose();
    } catch (_) {
      // Ignore dispose errors.
    }
  }
}
