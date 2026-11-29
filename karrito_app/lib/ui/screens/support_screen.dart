import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/constants/app_strings.dart';
import '../../core/theme/app_theme.dart';
import '../../providers/core_providers.dart';
import '../../providers/shopping_providers.dart';
import '../widgets/karrito_bounce_button.dart';
import '../widgets/karrito_selector_field.dart';
import '../widgets/karrito_toast.dart';

typedef SupportEmailLauncher = Future<bool> Function(Uri mailtoUri);

/// Pantalla de Soporte de Karrito: permite reportar errores, consultas o
/// sugerencias a `reportar-error` adjuntando silenciosamente los datos del
/// equipo y el historial circular local de los últimos 5 errores, con respaldo
/// automático por correo electrónico hacia `jooako7@gmail.com`.
class SupportScreen extends ConsumerStatefulWidget {
  const SupportScreen({
    super.key,
    this.initialErrorCode,
    this.initialReason,
    this.emailLauncher,
  });

  final String? initialErrorCode;
  final String? initialReason;
  final SupportEmailLauncher? emailLauncher;

  static Future<void> open(
    BuildContext context, {
    String? initialErrorCode,
    String? initialReason,
  }) {
    return Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => SupportScreen(
          initialErrorCode: initialErrorCode,
          initialReason: initialReason,
        ),
      ),
    );
  }

  @override
  ConsumerState<SupportScreen> createState() => _SupportScreenState();
}

class _SupportScreenState extends ConsumerState<SupportScreen> {
  late String _selectedReason;
  late final TextEditingController _errorCodeController;
  final TextEditingController _descriptionController = TextEditingController();

  bool _isSending = false;
  bool _showEmailFallback = false;
  String? _validationError;

  @override
  void initState() {
    super.initState();
    final initialReason = widget.initialReason;
    if (initialReason != null &&
        AppStrings.supportReasons.contains(initialReason)) {
      _selectedReason = initialReason;
    } else {
      _selectedReason = AppStrings.supportReasons.first;
    }
    _errorCodeController = TextEditingController(
      text: (widget.initialErrorCode ?? '').trim().toUpperCase(),
    );
  }

  @override
  void dispose() {
    _errorCodeController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  Future<void> _submitReport() async {
    if (_isSending) return;
    final description = _descriptionController.text.trim();
    if (description.isEmpty) {
      setState(
        () => _validationError = AppStrings.supportDescriptionRequiredError,
      );
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() {
      _validationError = null;
      _isSending = true;
      _showEmailFallback = false;
    });

    final isOnline = ref.read(isOnlineProvider);
    if (!isOnline) {
      if (!mounted) return;
      setState(() {
        _isSending = false;
        _showEmailFallback = true;
      });
      return;
    }

    final reporter = ref.read(errorReporterServiceProvider);
    final auth = ref.read(authServiceProvider);
    final planTier = ref.read(effectivePlanTierProvider);

    final sent = await reporter.submitSupportTicket(
      reason: _selectedReason,
      description: description,
      errorCode: _errorCodeController.text.trim(),
      userId: auth.currentUserId,
      planTier: planTier,
      accessToken: auth.currentSession?.accessToken,
    );

    if (!mounted) return;
    setState(() => _isSending = false);

    if (sent) {
      KarritoToast.show(
        context,
        message: AppStrings.supportSentSuccessNotice,
        type: KarritoToastType.success,
      );
      Navigator.of(context).pop();
    } else {
      setState(() => _showEmailFallback = true);
    }
  }

  Future<void> _openEmailFallback() async {
    final description = _descriptionController.text.trim();
    final reporter = ref.read(errorReporterServiceProvider);
    final auth = ref.read(authServiceProvider);
    final planTier = ref.read(effectivePlanTierProvider);

    final email = await reporter.buildFallbackEmailContent(
      reason: _selectedReason,
      description: description.isEmpty
          ? 'Consulta enviada desde la app Karrito.'
          : description,
      errorCode: _errorCodeController.text.trim(),
      userId: auth.currentUserId,
      planTier: planTier,
    );

    final uri = Uri(
      scheme: 'mailto',
      path: AppStrings.supportEmailAddress,
      query:
          'subject=${Uri.encodeComponent(email.subject)}'
          '&body=${Uri.encodeComponent(email.body)}',
    );

    var launched = false;
    try {
      final launcher = widget.emailLauncher;
      if (launcher != null) {
        launched = await launcher(uri);
      } else {
        launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
      }
    } catch (_) {
      launched = false;
    }

    if (!mounted) return;
    if (!launched) {
      KarritoToast.show(
        context,
        message: AppStrings.supportEmailLaunchError,
        type: KarritoToastType.info,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final karritoColors = theme.extension<KarritoColors>()!;
    final isDark = theme.brightness == Brightness.dark;
    final isOnline = ref.watch(isOnlineProvider);

    return Scaffold(
      appBar: AppBar(title: const Text(AppStrings.supportScreenTitle)),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: [
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: isDark
                        ? karritoColors.aisleCardSurface
                        : colorScheme.surface,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: karritoColors.border),
                    boxShadow: [
                      BoxShadow(
                        color: karritoColors.shadowTint,
                        blurRadius: 14,
                        offset: const Offset(0, 5),
                      ),
                    ],
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          color: karritoColors.accentContainer,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.support_agent_rounded,
                          size: 22,
                          color: karritoColors.accentSoft,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          AppStrings.supportIntro,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: karritoColors.textSecondary,
                            height: 1.42,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        KarritoSelectorField<String>(
                          label: AppStrings.supportReasonLabel,
                          sheetTitle: AppStrings.supportReasonSheetTitle,
                          leadingIcon: Icons.category_outlined,
                          value: _selectedReason,
                          options: AppStrings.supportReasons,
                          onChanged: (value) {
                            setState(() => _selectedReason = value);
                          },
                        ),
                        const SizedBox(height: 14),
                        const KarritoFieldLabel(
                          AppStrings.supportErrorCodeLabel,
                        ),
                        const SizedBox(height: 6),
                        TextField(
                          key: const ValueKey<String>(
                            'support_error_code_field',
                          ),
                          controller: _errorCodeController,
                          enabled: !_isSending,
                          textCapitalization: TextCapitalization.characters,
                          decoration: const InputDecoration(
                            hintText: AppStrings.supportErrorCodeHint,
                            prefixIcon: Icon(Icons.tag_rounded, size: 19),
                          ),
                        ),
                        const SizedBox(height: 14),
                        const KarritoFieldLabel(
                          AppStrings.supportDescriptionLabel,
                        ),
                        const SizedBox(height: 6),
                        TextField(
                          key: const ValueKey<String>(
                            'support_description_field',
                          ),
                          controller: _descriptionController,
                          enabled: !_isSending,
                          minLines: 4,
                          maxLines: 7,
                          maxLength: 800,
                          textCapitalization: TextCapitalization.sentences,
                          decoration: InputDecoration(
                            hintText: AppStrings.supportDescriptionHint,
                            errorText: _validationError,
                          ),
                          onChanged: (_) {
                            if (_validationError != null) {
                              setState(() => _validationError = null);
                            }
                          },
                        ),
                        const SizedBox(height: 14),
                        KarritoBounceButton(
                          enabled: !_isSending,
                          child: FilledButton.icon(
                            key: const ValueKey<String>(
                              'support_submit_button',
                            ),
                            onPressed: _isSending ? null : _submitReport,
                            style: FilledButton.styleFrom(
                              backgroundColor: karritoColors.cta,
                              foregroundColor: karritoColors.onCta,
                              minimumSize: const Size.fromHeight(50),
                            ),
                            icon: _isSending
                                ? SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: karritoColors.onCta,
                                    ),
                                  )
                                : const Icon(Icons.send_rounded, size: 18),
                            label: Text(
                              _isSending
                                  ? AppStrings.supportSendingLabel
                                  : AppStrings.supportSubmitButton,
                            ),
                          ),
                        ),
                        if (_showEmailFallback || !isOnline) ...[
                          const SizedBox(height: 14),
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: karritoColors.warningSurface,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: karritoColors.cta.withValues(alpha: 0.3),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Text(
                                  AppStrings.supportFallbackNotice,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: karritoColors.warningText,
                                    height: 1.38,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                OutlinedButton.icon(
                                  key: const ValueKey<String>(
                                    'support_email_fallback_button',
                                  ),
                                  onPressed: _openEmailFallback,
                                  style: OutlinedButton.styleFrom(
                                    minimumSize: const Size.fromHeight(46),
                                  ),
                                  icon: const Icon(
                                    Icons.mail_outline_rounded,
                                    size: 18,
                                  ),
                                  label: const Text(
                                    AppStrings.supportSendEmailButton,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
