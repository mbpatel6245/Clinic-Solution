import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../core/design/app_theme.dart';
import '../../../core/utils/validator.dart';
import '../../../features/public_site/presentation/system_pages.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../widgets/app_design.dart';
import 'forgot_password_viewmodel.dart';

/// Figma 31 "Recover your account": request a link, then check email.
/// The link opens /auth-action, where the new password is chosen.
class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({super.key, this.viewModel});

  /// For tests.
  final ForgotPasswordViewModel? viewModel;

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  final _email = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  late final ForgotPasswordViewModel _viewModel =
      widget.viewModel ?? ForgotPasswordViewModel();

  @override
  void dispose() {
    _email.dispose();
    if (widget.viewModel == null) _viewModel.dispose();
    super.dispose();
  }

  void _send() {
    if (!_viewModel.validateForm(_formKey)) return;
    _viewModel.sendPasswordResetEmail(
      _email.text.trim(),
      locale: Localizations.localeOf(context).languageCode,
    );
  }

  @override
  Widget build(BuildContext context) {
    String t(String key) => systemText(context, key);
    final text = Theme.of(context).textTheme;
    BoxDecoration panel([Color color = AppColors.surface]) => BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(AppRadius.lg),
      border: Border.all(color: AppColors.line),
    );
    Widget title(String value) => AppHeading(
      level: 2,
      child: Text(
        value,
        style: text.titleMedium?.copyWith(fontWeight: FontWeight.w600),
      ),
    );
    return ChangeNotifierProvider.value(
      value: _viewModel,
      child: Consumer<ForgotPasswordViewModel>(
        builder: (context, vm, _) {
          final request = Container(
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: panel(),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  title(t('recoverStep1')),
                  const SizedBox(height: AppSpacing.md),
                  TextFormField(
                    controller: _email,
                    keyboardType: TextInputType.emailAddress,
                    autofillHints: const [AutofillHints.email],
                    decoration: InputDecoration(
                      labelText: AppLocalizations.of(context)!.email,
                    ),
                    validator: Validator().validateEmail,
                    onFieldSubmitted: (_) => _send(),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Text(t('recoverEmailHint'), style: text.bodySmall),
                  const SizedBox(height: AppSpacing.md),
                  Wrap(
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.sm,
                    children: [
                      OutlinedButton(
                        onPressed: () => context.go('/login'),
                        child: Text(t('backToSignIn')),
                      ),
                      FilledButton(
                        onPressed: vm.isLoading ? null : _send,
                        child: vm.isLoading
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : Text(
                                vm.sent ? t('recoverAgain') : t('recoverSend'),
                              ),
                      ),
                    ],
                  ),
                  if (vm.errorMessage != null) ...[
                    const SizedBox(height: AppSpacing.sm),
                    Text(
                      vm.errorMessage!,
                      style: text.bodySmall?.copyWith(color: AppColors.danger),
                    ),
                  ],
                ],
              ),
            ),
          );
          final check = Container(
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: panel(vm.sent ? AppColors.surface : AppColors.canvas),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                title(t('recoverStep2')),
                const SizedBox(height: AppSpacing.sm),
                if (vm.sent) ...[
                  AppStatusPill(
                    t('recoverReceived'),
                    tone: AppStatusTone.positive,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Text(t('recoverSentBody'), style: text.bodyMedium),
                  const SizedBox(height: AppSpacing.xs),
                ],
                Text(t('recoverCheckHint'), style: text.bodySmall),
              ],
            ),
          );
          final next = Container(
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: panel(AppColors.canvas),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                title(t('recoverStep3')),
                const SizedBox(height: AppSpacing.sm),
                Text(t('recoverStep3Body'), style: text.bodySmall),
              ],
            ),
          );
          final shared = Container(
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: panel(AppColors.soft),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  t('recoverSharedTitle'),
                  style: text.labelLarge?.copyWith(color: AppColors.primary),
                ),
                Text(t('recoverSharedBody'), style: text.bodySmall),
              ],
            ),
          );
          return PublicShell(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AppPageHeading(
                  title: t('recoverTitle'),
                  introduction: t('recoverIntro'),
                ),
                const SizedBox(height: AppSpacing.lg),
                LayoutBuilder(
                  builder: (context, c) {
                    Widget column(List<Widget> items) => Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final (i, w) in items.indexed) ...[
                          if (i > 0) const SizedBox(height: AppSpacing.md),
                          w,
                        ],
                      ],
                    );
                    if (c.maxWidth < 800) {
                      return column([request, check, next, shared]);
                    }
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: column([request, shared])),
                        const SizedBox(width: AppSpacing.md),
                        Expanded(child: column([check, next])),
                      ],
                    );
                  },
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
