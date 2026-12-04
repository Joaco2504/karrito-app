import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/config/supabase_config.dart';
import '../../core/constants/app_strings.dart';
import '../../core/theme/app_theme.dart';
import '../../data/services/core_lifecycle_service.dart';
import '../widgets/karrito_asset_icon.dart';
import '../widgets/karrito_bounce_button.dart';
import 'support_screen.dart';

/// Pantalla bloqueante de plataforma para los estados críticos devueltos por
/// `core.record_activity`: mantenimiento / app deshabilitada, actualización
/// obligatoria (`min_version`) y cuenta suspendida o bloqueada.
class CoreGateScreen extends StatefulWidget {
  const CoreGateScreen({
    required this.gateState,
    required this.onRetry,
    this.onOpenStoreOverride,
    super.key,
  });

  final CoreAppGateState gateState;
  final Future<void> Function() onRetry;
  final Future<void> Function(Uri storeUri)? onOpenStoreOverride;

  @override
  State<CoreGateScreen> createState() => _CoreGateScreenState();
}

class _CoreGateScreenState extends State<CoreGateScreen> {
  bool _retrying = false;

  Future<void> _handleRetry() async {
    if (_retrying) return;
    setState(() => _retrying = true);
    try {
      await widget.onRetry();
    } finally {
      if (mounted) {
        setState(() => _retrying = false);
      }
    }
  }

  Future<void> _openPlayStore() async {
    final uri = Uri.parse(SupabaseConfig.playStoreUrl);
    if (widget.onOpenStoreOverride != null) {
      await widget.onOpenStoreOverride!(uri);
      return;
    }
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (e) {
      debugPrint('Karrito could not open Google Play Store URL: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final karritoColors = theme.extension<KarritoColors>()!;

    final IconData icon;
    final Color iconBg;
    final Color iconColor;
    final String title;
    final String body;
    final String primaryLabel;
    final VoidCallback primaryAction;
    final bool showSecondaryRetry;

    switch (widget.gateState.reason) {
      case CoreGateReason.maintenance:
        icon = widget.gateState.isDisabled
            ? Icons.pause_circle_outline_rounded
            : Icons.build_circle_outlined;
        iconBg = karritoColors.accentContainer;
        iconColor = karritoColors.accentSoft;
        title = widget.gateState.isDisabled
            ? AppStrings.coreDisabledTitle
            : AppStrings.coreMaintenanceTitle;
        final customMsg = widget.gateState.message?.trim();
        body = (customMsg != null && customMsg.isNotEmpty)
            ? customMsg
            : (widget.gateState.isDisabled
                  ? AppStrings.coreDisabledDefaultBody
                  : AppStrings.coreMaintenanceDefaultBody);
        primaryLabel = AppStrings.coreRetryButton;
        primaryAction = _handleRetry;
        showSecondaryRetry = false;
      case CoreGateReason.updateRequired:
        icon = Icons.system_update_rounded;
        iconBg = karritoColors.ctaContainer;
        iconColor = karritoColors.cta;
        title = AppStrings.coreUpdateRequiredTitle;
        body = AppStrings.coreUpdateRequiredBody(
          minVersion: widget.gateState.minVersion,
        );
        primaryLabel = AppStrings.coreUpdateButton;
        primaryAction = _openPlayStore;
        showSecondaryRetry = true;
      case CoreGateReason.accountBlocked:
        icon = Icons.block_rounded;
        iconBg = colorScheme.errorContainer;
        iconColor = colorScheme.error;
        title = AppStrings.coreAccountBlockedTitle;
        body = AppStrings.coreAccountBlockedBody;
        primaryLabel = AppStrings.contactSupportButton;
        primaryAction = () {
          SupportScreen.open(context);
        };
        showSecondaryRetry = true;
      case CoreGateReason.allowed:
        return const SizedBox.shrink();
    }

    return PopScope(
      canPop: false,
      child: Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Center(
                      child: KarritoBrandLogo(
                        height: 40,
                        alignment: Alignment.center,
                      ),
                    ),
                    const SizedBox(height: 28),
                    Container(
                      padding: const EdgeInsets.all(24),
                      decoration: BoxDecoration(
                        color: colorScheme.surface,
                        borderRadius: BorderRadius.circular(28),
                        border: Border.all(color: karritoColors.border),
                        boxShadow: [
                          BoxShadow(
                            color: karritoColors.shadowTint,
                            blurRadius: 20,
                            offset: const Offset(0, 8),
                          ),
                        ],
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Center(
                            child: Container(
                              width: 68,
                              height: 68,
                              decoration: BoxDecoration(
                                color: iconBg,
                                shape: BoxShape.circle,
                              ),
                              child: Icon(icon, size: 34, color: iconColor),
                            ),
                          ),
                          const SizedBox(height: 20),
                          Text(
                            title,
                            textAlign: TextAlign.center,
                            style: theme.textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            body,
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: karritoColors.textSecondary,
                              height: 1.45,
                            ),
                          ),
                          const SizedBox(height: 24),
                          KarritoBounceButton(
                            enabled: !_retrying,
                            child: FilledButton(
                              key: const ValueKey<String>(
                                'core_gate_primary_button',
                              ),
                              onPressed: _retrying ? null : primaryAction,
                              style: FilledButton.styleFrom(
                                backgroundColor:
                                    widget.gateState.reason ==
                                        CoreGateReason.updateRequired
                                    ? karritoColors.cta
                                    : karritoColors.accent,
                                foregroundColor:
                                    widget.gateState.reason ==
                                        CoreGateReason.updateRequired
                                    ? karritoColors.onCta
                                    : karritoColors.onAccent,
                                minimumSize: const Size.fromHeight(50),
                              ),
                              child: _retrying && !showSecondaryRetry
                                  ? SizedBox(
                                      width: 20,
                                      height: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: karritoColors.onAccent,
                                      ),
                                    )
                                  : Text(primaryLabel),
                            ),
                          ),
                          if (showSecondaryRetry) ...[
                            const SizedBox(height: 10),
                            OutlinedButton(
                              key: const ValueKey<String>(
                                'core_gate_retry_button',
                              ),
                              onPressed: _retrying ? null : _handleRetry,
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size.fromHeight(46),
                              ),
                              child: _retrying
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Text(AppStrings.coreRetryButton),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
