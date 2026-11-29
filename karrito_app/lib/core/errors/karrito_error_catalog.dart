import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Contexto funcional donde ocurrió un fallo para elegir el código `KRT-...`
/// más preciso cuando varias excepciones comparten el mismo tipo base.
enum KarritoErrorContext {
  general,
  googleAuth,
  profile,
  signOut,
  textList,
  voice,
  photo,
  recipe,
  sync,
  liveShare,
  localDb,
  localMigration,
  plansFetch,
  purchase,
  restorePurchases,
  planVerification,
}

/// Definición estática de cada código oficial `KRT-...` de Karrito.
@immutable
class KarritoErrorDefinition {
  const KarritoErrorDefinition({
    required this.code,
    required this.shortTitle,
    required this.module,
    required this.userTitle,
    required this.userMessage,
  });

  final String code;
  final String shortTitle;
  final String module;
  final String userTitle;
  final String userMessage;
}

/// Resultado listo para mostrar al usuario (solo texto claro en español y código
/// corto) manteniendo el detalle técnico aislado para reportes silenciosos.
@immutable
class KarritoResolvedError {
  const KarritoResolvedError({
    required this.definition,
    required this.technicalDetail,
    required this.action,
    required this.timestamp,
    this.customUserMessage,
  });

  final KarritoErrorDefinition definition;
  final String technicalDetail;
  final String action;
  final DateTime timestamp;
  final String? customUserMessage;

  String get code => definition.code;
  String get shortTitle => definition.shortTitle;
  String get module => definition.module;
  String get userTitle => definition.userTitle;
  String get userMessage =>
      (customUserMessage != null && customUserMessage!.trim().isNotEmpty)
      ? customUserMessage!.trim()
      : definition.userMessage;
}

/// Catálogo centralizado de todos los códigos `KRT-...` de Karrito.
/// Garantiza que nunca se muestren excepciones técnicas en pantalla.
abstract final class KarritoErrorCatalog {
  // Autenticación y cuenta
  static const String auth01 = 'KRT-AUTH-01';
  static const String auth02 = 'KRT-AUTH-02';
  static const String auth03 = 'KRT-AUTH-03';
  static const String auth04 = 'KRT-AUTH-04';
  static const String auth05 = 'KRT-AUTH-05';

  // Listas, voz, cámara y recetas
  static const String lst01 = 'KRT-LST-01';
  static const String lst02 = 'KRT-LST-02';
  static const String lst03 = 'KRT-LST-03';
  static const String lst04 = 'KRT-LST-04';
  static const String lst05 = 'KRT-LST-05';
  static const String lst06 = 'KRT-LST-06';

  // Sincronización y base local
  static const String sync01 = 'KRT-SYNC-01';
  static const String sync02 = 'KRT-SYNC-02';
  static const String sync03 = 'KRT-SYNC-03';
  static const String sync04 = 'KRT-SYNC-04';

  // Suscripciones y pagos
  static const String pay01 = 'KRT-PAY-01';
  static const String pay02 = 'KRT-PAY-02';
  static const String pay03 = 'KRT-PAY-03';
  static const String pay04 = 'KRT-PAY-04';

  // Red y sistema
  static const String net01 = 'KRT-NET-01';
  static const String net02 = 'KRT-NET-02';
  static const String net03 = 'KRT-NET-03';
  static const String sys99 = 'KRT-SYS-99';

  static const Map<String, KarritoErrorDefinition>
  definitions = <String, KarritoErrorDefinition>{
    // Autenticación y cuenta
    auth01: KarritoErrorDefinition(
      code: auth01,
      shortTitle: 'Error al iniciar sesión con Google',
      module: 'Autenticación',
      userTitle: 'No pudimos conectar con Google',
      userMessage:
          'No pudimos completar el ingreso o la vinculación con tu cuenta de Google. Revisá tu conexión y los servicios de Google Play e intentá de nuevo.',
    ),
    auth02: KarritoErrorDefinition(
      code: auth02,
      shortTitle: 'Sesión vencida o token rechazado',
      module: 'Autenticación',
      userTitle: 'Tu sesión necesita renovarse',
      userMessage:
          'Tu sesión venció o no pudimos validarla en el servidor. Volvé a iniciar sesión para continuar sincronizando tus listas.',
    ),
    auth03: KarritoErrorDefinition(
      code: auth03,
      shortTitle: 'Fallo al leer o guardar el perfil remoto',
      module: 'Autenticación',
      userTitle: 'No pudimos actualizar tu perfil',
      userMessage:
          'No pudimos leer o guardar tu perfil en la nube en este momento. Tus datos siguen seguros en este teléfono.',
    ),
    auth04: KarritoErrorDefinition(
      code: auth04,
      shortTitle: 'Cuenta de Google ya vinculada a otro perfil',
      module: 'Autenticación',
      userTitle: 'Cuenta ya vinculada',
      userMessage:
          'Esa cuenta de Google ya está asociada a otro perfil de Karrito. Probá ingresar directamente con esa cuenta o elegí otra.',
    ),
    auth05: KarritoErrorDefinition(
      code: auth05,
      shortTitle: 'Error al cerrar sesión o limpiar credenciales',
      module: 'Autenticación',
      userTitle: 'Problema al cerrar sesión',
      userMessage:
          'No pudimos cerrar por completo tus credenciales locales. Tus listas siguen guardadas y podés intentarlo otra vez.',
    ),

    // Listas, voz, cámara y recetas
    lst01: KarritoErrorDefinition(
      code: lst01,
      shortTitle: 'Error al procesar lista de texto',
      module: 'Listas',
      userTitle: 'No pudimos ordenar tu lista',
      userMessage:
          'No pudimos ordenar ese texto ahora. Probá separar los productos por comas o intentá de nuevo en unos segundos.',
    ),
    lst02: KarritoErrorDefinition(
      code: lst02,
      shortTitle: 'Fallo en dictado por voz o micrófono',
      module: 'Voz',
      userTitle: 'No pudimos procesar tu dictado',
      userMessage:
          'Hubo un inconveniente al grabar o procesar el audio. Verificá el permiso de micrófono e intentá dictar de nuevo.',
    ),
    lst03: KarritoErrorDefinition(
      code: lst03,
      shortTitle: 'Error al capturar o procesar foto de lista',
      module: 'Cámara y fotos',
      userTitle: 'No pudimos leer la imagen',
      userMessage:
          'No pudimos abrir o procesar la foto seleccionada. Verificá los permisos de cámara o galería y probá con otra imagen.',
    ),
    lst04: KarritoErrorDefinition(
      code: lst04,
      shortTitle: 'Fallo al convertir receta en compras',
      module: 'Recetas',
      userTitle: 'No pudimos convertir esa receta',
      userMessage:
          'No pudimos extraer los ingredientes de esa receta en este momento. Probá escribir el nombre del plato o intentá de nuevo.',
    ),
    lst05: KarritoErrorDefinition(
      code: lst05,
      shortTitle: 'Respuesta incompleta o inválida del clasificador',
      module: 'Listas',
      userTitle: 'Respuesta incompleta del servidor',
      userMessage:
          'Recibimos una respuesta incompleta al ordenar tu pedido. Volvé a intentarlo en unos segundos.',
    ),
    lst06: KarritoErrorDefinition(
      code: lst06,
      shortTitle: 'Tiempo de espera agotado al procesar solicitud',
      module: 'Listas',
      userTitle: 'La consulta tardó demasiado',
      userMessage:
          'El servidor tardó más de lo habitual en responder. Revisá tu señal e intentá de nuevo.',
    ),

    // Sincronización y base local
    sync01: KarritoErrorDefinition(
      code: sync01,
      shortTitle: 'Error de sincronización remota',
      module: 'Sincronización',
      userTitle: 'No pudimos sincronizar ahora',
      userMessage:
          'Tus listas y cambios siguen guardados en este teléfono. Cuando mejore la conexión podés tocar "Sincronizar ahora".',
    ),
    sync02: KarritoErrorDefinition(
      code: sync02,
      shortTitle: 'Fallo en lista compartida en vivo',
      module: 'Sincronización',
      userTitle: 'No pudimos compartir o abrir la lista en vivo',
      userMessage:
          'Hubo un problema al activar o conectarte a la lista compartida. Revisá el código y tu señal e intentá de nuevo.',
    ),
    sync03: KarritoErrorDefinition(
      code: sync03,
      shortTitle: 'Error en la base de datos local',
      module: 'Base local',
      userTitle: 'Problema al guardar en el teléfono',
      userMessage:
          'No pudimos leer o guardar un cambio en el almacenamiento interno del teléfono. Reiniciá la app e intentá otra vez.',
    ),
    sync04: KarritoErrorDefinition(
      code: sync04,
      shortTitle: 'Fallo durante la migración de esquema local',
      module: 'Base local',
      userTitle: 'Error al actualizar datos locales',
      userMessage:
          'Hubo un problema al actualizar la estructura interna de tus datos locales. Si persiste, escribinos desde Soporte.',
    ),

    // Suscripciones y pagos
    pay01: KarritoErrorDefinition(
      code: pay01,
      shortTitle: 'Error al obtener planes y precios locales',
      module: 'Suscripciones',
      userTitle: 'No pudimos cargar los precios',
      userMessage:
          'No pudimos consultar los precios actualizados desde Google Play en este momento. Probá de nuevo en unos segundos.',
    ),
    pay02: KarritoErrorDefinition(
      code: pay02,
      shortTitle: 'Fallo al completar el pago de suscripción',
      module: 'Suscripciones',
      userTitle: 'No pudimos completar la suscripción',
      userMessage:
          'Google Play no pudo confirmar tu suscripción. Revisá tu medio de pago e intentá de nuevo.',
    ),
    pay03: KarritoErrorDefinition(
      code: pay03,
      shortTitle: 'Error al restaurar compras anteriores',
      module: 'Suscripciones',
      userTitle: 'No pudimos restaurar tus compras',
      userMessage:
          'No logramos consultar tus suscripciones anteriores en Google Play. Revisá tu cuenta de Play Store y probá otra vez.',
    ),
    pay04: KarritoErrorDefinition(
      code: pay04,
      shortTitle: 'No se pudo verificar el estado activo del plan',
      module: 'Suscripciones',
      userTitle: 'No pudimos validar tu plan activo',
      userMessage:
          'No pudimos comprobar el estado de tu suscripción en este momento. Probá nuevamente en unos minutos.',
    ),

    // Red y fallos generales
    net01: KarritoErrorDefinition(
      code: net01,
      shortTitle: 'Sin conexión a internet o corte de red',
      module: 'Red',
      userTitle: 'Sin conexión a internet',
      userMessage:
          'No detectamos señal estable para completar esta acción. Tus listas locales siguen disponibles y podés reintentar cuando vuelva internet.',
    ),
    net02: KarritoErrorDefinition(
      code: net02,
      shortTitle: 'Error interno del servidor (HTTP 500-504)',
      module: 'Red',
      userTitle: 'El servidor no está disponible ahora',
      userMessage:
          'Nuestro servidor tuvo un inconveniente temporal. Probá de nuevo en unos momentos.',
    ),
    net03: KarritoErrorDefinition(
      code: net03,
      shortTitle: 'Límite de solicitudes por minuto excedido (HTTP 429)',
      module: 'Red',
      userTitle: 'Demasiadas consultas seguidas',
      userMessage:
          'Hiciste varias consultas muy rápido. Esperá unos segundos y volvé a intentarlo.',
    ),
    sys99: KarritoErrorDefinition(
      code: sys99,
      shortTitle: 'Error inesperado no catalogado',
      module: 'Sistema',
      userTitle: 'Ocurrió un inconveniente inesperado',
      userMessage:
          'Algo no salió como esperábamos. Ya registramos el código para revisarlo; podés reintentar o escribirnos desde Soporte.',
    ),
  };

  static KarritoErrorDefinition byCode(String code) {
    return definitions[code] ?? definitions[sys99]!;
  }

  /// Verifica que una cadena tenga el formato oficial `KRT-XXXX-00`.
  static bool isValidCode(String raw) {
    return RegExp(r'^KRT-[A-Z]{3,4}-\d{2}$').hasMatch(raw.trim().toUpperCase());
  }

  /// Extrae un detalle técnico completo exclusivamente para logs internos y
  /// reportes silenciosos a Discord (nunca se muestra al usuario final).
  static String formatTechnicalDetail(
    Object error, {
    StackTrace? stackTrace,
    String? extraDetail,
  }) {
    final buffer = StringBuffer();
    if (error is GoogleSignInException) {
      final parts = <String>[
        'code=${error.code.name}',
        if (error.description != null && error.description!.trim().isNotEmpty)
          'description=${error.description!.trim()}',
        if (error.details != null) 'details=${error.details}',
      ];
      buffer.write('GoogleSignInException(${parts.join(', ')})');
    } else if (error is PlatformException) {
      final parts = <String>[
        'code=${error.code}',
        if (error.message != null && error.message!.trim().isNotEmpty)
          'message=${error.message!.trim()}',
        if (error.details != null) 'details=${error.details}',
      ];
      buffer.write('PlatformException(${parts.join(', ')})');
    } else if (error is AuthException) {
      final parts = <String>[
        if (error.code != null && error.code!.trim().isNotEmpty)
          'code=${error.code!.trim()}',
        if (error.statusCode != null && error.statusCode!.trim().isNotEmpty)
          'status=${error.statusCode!.trim()}',
        if (error.message.trim().isNotEmpty) 'message=${error.message.trim()}',
      ];
      buffer.write('AuthException(${parts.join(', ')})');
    } else if (error is PostgrestException) {
      final parts = <String>[
        if (error.code != null && error.code!.trim().isNotEmpty)
          'code=${error.code!.trim()}',
        if (error.message.trim().isNotEmpty) 'message=${error.message.trim()}',
        if (error.details != null) 'details=${error.details}',
        if (error.hint != null) 'hint=${error.hint}',
      ];
      buffer.write('PostgrestException(${parts.join(', ')})');
    } else if (error is FunctionException) {
      buffer.write(
        'FunctionException(status=${error.status}, reason=${error.reasonPhrase}, details=${error.details})',
      );
    } else {
      buffer.write('${error.runtimeType}: $error');
    }

    if (extraDetail != null && extraDetail.trim().isNotEmpty) {
      buffer.write('\n${extraDetail.trim()}');
    }
    if (stackTrace != null) {
      final stackLines = stackTrace
          .toString()
          .split('\n')
          .map((l) => l.trim())
          .where((l) => l.isNotEmpty)
          .take(6)
          .join('\n');
      if (stackLines.isNotEmpty) {
        buffer.write('\n$stackLines');
      }
    }
    final raw = buffer.toString().trim();
    return raw.length > 1000 ? raw.substring(0, 1000) : raw;
  }

  /// Clasifica cualquier excepción lanzada por Flutter, plugins nativos,
  /// Drift, RevenueCat o Supabase en un [KarritoResolvedError] seguro.
  static KarritoResolvedError classify(
    Object error, {
    KarritoErrorContext context = KarritoErrorContext.general,
    String action = 'unknown_action',
    String? explicitCode,
    String? extraTechnicalDetail,
    String? customUserMessage,
    StackTrace? stackTrace,
    DateTime? timestamp,
  }) {
    final code = _resolveCode(
      error,
      context: context,
      explicitCode: explicitCode,
    );
    final def = byCode(code);
    return KarritoResolvedError(
      definition: def,
      technicalDetail: formatTechnicalDetail(
        error,
        stackTrace: stackTrace,
        extraDetail: extraTechnicalDetail,
      ),
      action: action,
      timestamp: timestamp ?? DateTime.now(),
      customUserMessage: customUserMessage,
    );
  }

  static String _resolveCode(
    Object error, {
    required KarritoErrorContext context,
    String? explicitCode,
  }) {
    if (explicitCode != null && definitions.containsKey(explicitCode)) {
      return explicitCode;
    }

    if (error is TimeoutException) {
      return lst06;
    }

    if (error is SocketException) {
      return net01;
    }

    if (error is FormatException) {
      return lst05;
    }

    if (error is GoogleSignInException) {
      return auth01;
    }

    if (error is AuthException) {
      final lowerCode = (error.code ?? '').trim().toLowerCase();
      final lowerMsg = error.message.toLowerCase();
      if (lowerCode == 'identity_already_exists' ||
          lowerCode == 'provider_already_linked' ||
          lowerCode == 'email_exists' ||
          lowerMsg.contains('already linked') ||
          lowerMsg.contains('already exists')) {
        return auth04;
      }
      if (context == KarritoErrorContext.signOut) {
        return auth05;
      }
      return auth02;
    }

    if (error is FunctionException) {
      if (error.status == 0) return net01;
      if (error.status == 429) return net03;
      if (error.status >= 500 && error.status <= 504) return net02;
      if (error.status == 401) return auth02;
      switch (context) {
        case KarritoErrorContext.voice:
          return lst02;
        case KarritoErrorContext.photo:
          return lst03;
        case KarritoErrorContext.recipe:
          return lst04;
        default:
          return lst01;
      }
    }

    if (error is PostgrestException) {
      final lowerMsg = error.message.toLowerCase();
      if (context == KarritoErrorContext.profile ||
          lowerMsg.contains('users_profile')) {
        return auth03;
      }
      if (context == KarritoErrorContext.liveShare ||
          lowerMsg.contains('join_shared_list') ||
          lowerMsg.contains('share_code')) {
        return sync02;
      }
      return sync01;
    }

    if (error is PlatformException) {
      switch (context) {
        case KarritoErrorContext.googleAuth:
          return auth01;
        case KarritoErrorContext.signOut:
          return auth05;
        case KarritoErrorContext.voice:
          return lst02;
        case KarritoErrorContext.photo:
          return lst03;
        case KarritoErrorContext.plansFetch:
          return pay01;
        case KarritoErrorContext.purchase:
          return pay02;
        case KarritoErrorContext.restorePurchases:
          return pay03;
        case KarritoErrorContext.planVerification:
          return pay04;
        default:
          break;
      }
    }

    final lowerText = '${error.runtimeType} $error'.toLowerCase();
    if (lowerText.contains('sqlite') || lowerText.contains('drift')) {
      if (context == KarritoErrorContext.localMigration ||
          lowerText.contains('migration') ||
          lowerText.contains('no such column') ||
          lowerText.contains('schema')) {
        return sync04;
      }
      return sync03;
    }

    if (lowerText.contains('socketexception') ||
        lowerText.contains('failed host lookup') ||
        lowerText.contains('network is unreachable') ||
        lowerText.contains('connection refused') ||
        lowerText.contains('connection closed') ||
        lowerText.contains('clientexception')) {
      return net01;
    }

    if (lowerText.contains('429') || lowerText.contains('too many requests')) {
      return net03;
    }
    if (RegExp(r'\b50[0-4]\b').hasMatch(lowerText)) {
      return net02;
    }
    if (lowerText.contains('timeout')) {
      return lst06;
    }

    switch (context) {
      case KarritoErrorContext.googleAuth:
        return auth01;
      case KarritoErrorContext.profile:
        return auth03;
      case KarritoErrorContext.signOut:
        return auth05;
      case KarritoErrorContext.textList:
        return lst01;
      case KarritoErrorContext.voice:
        return lst02;
      case KarritoErrorContext.photo:
        return lst03;
      case KarritoErrorContext.recipe:
        return lst04;
      case KarritoErrorContext.sync:
        return sync01;
      case KarritoErrorContext.liveShare:
        return sync02;
      case KarritoErrorContext.localDb:
        return sync03;
      case KarritoErrorContext.localMigration:
        return sync04;
      case KarritoErrorContext.plansFetch:
        return pay01;
      case KarritoErrorContext.purchase:
        return pay02;
      case KarritoErrorContext.restorePurchases:
        return pay03;
      case KarritoErrorContext.planVerification:
        return pay04;
      case KarritoErrorContext.general:
        return sys99;
    }
  }
}
