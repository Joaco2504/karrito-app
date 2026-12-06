import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../ui/screens/guide_faq_screen.dart';
import '../../ui/screens/monthly_expenses_screen.dart';
import '../../ui/screens/plans_screen.dart';
import '../../ui/screens/settings_screen.dart';
import '../../ui/screens/support_screen.dart';
import 'safe_url_validator.dart';

enum CoreDeepLinkTarget { plans, settings, guide, support, expenses }

/// Resuelve y ejecuta las acciones de los anuncios devueltos por
/// `core.get_active_banner` (`whatsapp`, `url`, `deep_link`, `none`).
class CoreAdActionHandler {
  CoreAdActionHandler._();

  static const String typeWhatsApp = 'whatsapp';
  static const String typeUrl = 'url';
  static const String typeDeepLink = 'deep_link';
  static const String typeNone = 'none';

  static String normalizeActionType(String? raw) {
    switch (raw?.trim().toLowerCase()) {
      case typeWhatsApp:
        return typeWhatsApp;
      case typeUrl:
        return typeUrl;
      case typeDeepLink:
        return typeDeepLink;
      case typeNone:
      case null:
      case '':
        return typeNone;
      default:
        return typeNone;
    }
  }

  /// Resuelve el `Uri` externo seguro para `whatsapp` o `url`.
  /// Devuelve `null` si el destino no es válido o seguro.
  static Uri? resolveExternalUri({
    required String actionType,
    required String actionValue,
  }) {
    final type = normalizeActionType(actionType);
    final value = actionValue.trim();
    if (value.isEmpty) return null;

    if (type == typeWhatsApp) {
      final lower = value.toLowerCase();
      if (lower.startsWith('https://')) {
        return SafeUrlValidator.parseSafeAdUri(value);
      }
      if (lower.startsWith('wa.me/') || lower.startsWith('api.whatsapp.com/')) {
        return SafeUrlValidator.parseSafeAdUri('https://$value');
      }
      if (lower.startsWith('whatsapp://')) {
        if (RegExp(r'[\u0000-\u001F\u007F\s]').hasMatch(value)) {
          return null;
        }
        return Uri.tryParse(value);
      }
      // Teléfono directo (ej: "+54 9 3835 123456" -> https://wa.me/5493835123456).
      final digits = value.replaceAll(RegExp(r'\D'), '');
      if (digits.length >= 8 && digits.length <= 15) {
        return Uri.parse('https://wa.me/$digits');
      }
      return null;
    }

    if (type == typeUrl) {
      return SafeUrlValidator.parseSafeAdUri(value);
    }

    return null;
  }

  /// Resuelve una ruta interna de Karrito para `action_type == 'deep_link'`.
  static CoreDeepLinkTarget? resolveDeepLink(String actionValue) {
    final trimmed = actionValue.trim().toLowerCase();
    if (trimmed.isEmpty) return null;

    var route = trimmed;
    final parsed = Uri.tryParse(trimmed);
    if (parsed != null && parsed.scheme == 'karrito') {
      route = parsed.host.isNotEmpty
          ? parsed.host
          : parsed.path.replaceFirst(RegExp(r'^/+'), '');
    } else {
      route = route.replaceFirst(RegExp(r'^/+'), '');
    }

    switch (route) {
      case 'plans':
      case 'planes':
      case 'pro':
      case 'premium':
      case 'suscripcion':
      case 'subscription':
      case 'upgrade':
        return CoreDeepLinkTarget.plans;
      case 'settings':
      case 'ajustes':
      case 'preferencias':
        return CoreDeepLinkTarget.settings;
      case 'guide':
      case 'guia':
      case 'faq':
      case 'ayuda':
        return CoreDeepLinkTarget.guide;
      case 'support':
      case 'soporte':
        return CoreDeepLinkTarget.support;
      case 'expenses':
      case 'gastos':
        return CoreDeepLinkTarget.expenses;
      default:
        return null;
    }
  }

  /// Devuelve `true` si la acción puede ejecutarse (no es `none` y tiene valor válido).
  static bool hasExecutableAction({
    required String actionType,
    required String actionValue,
  }) {
    final type = normalizeActionType(actionType);
    if (type == typeNone) return false;
    if (type == typeDeepLink) {
      return resolveDeepLink(actionValue) != null;
    }
    return resolveExternalUri(actionType: type, actionValue: actionValue) !=
        null;
  }

  /// Ejecuta la acción correspondiente al tocar un banner o intersticial.
  static Future<bool> execute(
    BuildContext context, {
    required String actionType,
    required String actionValue,
    Future<bool> Function(Uri uri)? urlLauncherOverride,
  }) async {
    final type = normalizeActionType(actionType);
    if (type == typeNone) return false;

    if (type == typeDeepLink) {
      final target = resolveDeepLink(actionValue);
      if (target == null) {
        final fallbackUri = SafeUrlValidator.parseSafeAdUri(actionValue);
        if (fallbackUri == null) return false;
        try {
          if (urlLauncherOverride != null) {
            return await urlLauncherOverride(fallbackUri);
          }
          return await launchUrl(
            fallbackUri,
            mode: LaunchMode.externalApplication,
          );
        } catch (e) {
          debugPrint('Karrito could not open core deep_link fallback: $e');
          return false;
        }
      }
      if (!context.mounted) return false;
      switch (target) {
        case CoreDeepLinkTarget.plans:
          await PlansScreen.open(context);
          return true;
        case CoreDeepLinkTarget.settings:
          await Navigator.of(context).push<void>(
            MaterialPageRoute<void>(builder: (_) => const SettingsScreen()),
          );
          return true;
        case CoreDeepLinkTarget.guide:
          await Navigator.of(context).push<void>(
            MaterialPageRoute<void>(builder: (_) => const GuideFaqScreen()),
          );
          return true;
        case CoreDeepLinkTarget.support:
          await SupportScreen.open(context);
          return true;
        case CoreDeepLinkTarget.expenses:
          await MonthlyExpensesScreen.open(context);
          return true;
      }
    }

    final uri = resolveExternalUri(actionType: type, actionValue: actionValue);
    if (uri == null) {
      debugPrint('Karrito blocked unsafe or invalid core ad action.');
      return false;
    }

    try {
      if (urlLauncherOverride != null) {
        return await urlLauncherOverride(uri);
      }
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (e) {
      debugPrint('Karrito could not open core ad destination: $e');
      return false;
    }
  }
}
