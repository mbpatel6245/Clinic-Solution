import 'package:clinic_solution/core/utils/validator.dart';
import 'package:flutter/material.dart';
import '../../../core/design/app_theme.dart';
import 'package:clinic_solution/l10n/generated/app_localizations.dart';
import 'package:provider/provider.dart';
import 'package:go_router/go_router.dart';

import '../../../core/auth/app_role.dart';
import '../../../core/auth/password_rule.dart';
import '../../../core/constants/locale_key.dart';
import '../../../l10n/ui_text.dart';
import '../../widgets/app_design.dart';
import '../../widgets/auth_layout.dart';
import 'register_viewmodel.dart';

class RegisterScreen extends StatelessWidget {
  RegisterScreen({super.key, this.kind});

  /// 'patient' or 'clinic', from the button the person pressed.
  final String? kind;

  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => RegisterViewModel(kind),
      child: AuthLayout(
        child: SafeArea(
          child: Center(
            child: Consumer<RegisterViewModel>(
              builder: (context, viewModel, child) {
                String t(String key) => context.tr('signup', key);
                if (viewModel.submitted) {
                  return _RequestSent(email: viewModel.emailController.text);
                }
                return Form(
                  key: _formKey,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 480),
                    child: ListView(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      padding: EdgeInsets.zero,
                      children: [
                        AppPageHeading(
                          title: t(
                            viewModel.isPatient
                                ? 'patientTitle'
                                : 'clinicTitle',
                          ),
                          introduction: t(
                            viewModel.isPatient ? 'patientHint' : 'clinicHint',
                          ),
                        ),
                        const SizedBox(height: 20),
                        Text(
                          t('iAm'),
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final role in RegisterViewModel.roles)
                              ChoiceChip(
                                label: Text(
                                  t(switch (role) {
                                    AppRole.patient => 'aPatient',
                                    AppRole.doctor => 'aDoctor',
                                    _ => 'aClinic',
                                  }),
                                ),
                                selected: viewModel.role == role,
                                onSelected: viewModel.busy
                                    ? null
                                    : (_) => viewModel.onRoleChanged(role),
                              ),
                          ],
                        ),
                        const SizedBox(height: 20),
                        AuthTextField(
                          controller: viewModel.nameController,
                          keyboardType: TextInputType.text,
                          labelText: AppLocalizations.of(context)!.name,
                          hintText: '',
                          prefixIcon: Icons.text_fields,
                          validator: Validator().validateName,
                        ),
                        const SizedBox(height: 16.0),

                        AuthTextField(
                          controller: viewModel.emailController,
                          keyboardType: TextInputType.emailAddress,
                          labelText: AppLocalizations.of(context)!.email,
                          hintText: '',
                          prefixIcon: Icons.email,
                          validator: Validator().validateEmail,
                        ),
                        const SizedBox(height: 16.0),

                        // Password Field
                        AuthTextField(
                          controller: viewModel.passwordController,
                          isPassword: true,
                          hintText: '',
                          labelText: AppLocalizations.of(context)!.password,
                          prefixIcon: Icons.lock,
                          validator: (value) =>
                              Validator().validatePassword(value) ??
                              (PasswordRule.accepts(
                                    value!,
                                    email: viewModel.emailController.text,
                                  )
                                  ? null
                                  : context.tr('account', 'passwordRule')),
                        ),
                        const SizedBox(height: 16.0),

                        // Phone Field
                        AuthTextField(
                          controller: viewModel.phoneController,
                          keyboardType: TextInputType.phone,
                          hintText: '',
                          labelText: AppLocalizations.of(context)!.phone,
                          prefixIcon: Icons.phone,
                          validator: Validator().validatePhone,
                        ),
                        const SizedBox(height: 16.0),
                        if (!viewModel.isPatient)
                          AuthTextField(
                            controller: viewModel.clinicNameController,
                            keyboardType: TextInputType.text,
                            labelText: t('clinicName'),
                            hintText: '',
                            prefixIcon: Icons.local_hospital_outlined,
                            validator: Validator().validateName,
                          ),
                        const SizedBox(height: 20.0),
                        if (viewModel.error != null) ...[
                          Semantics(
                            liveRegion: true,
                            child: AuthError(t(viewModel.error!)),
                          ),
                          const SizedBox(height: 16),
                        ],
                        AuthButton(
                          onPressed: () async {
                            if (viewModel.busy ||
                                !viewModel.validateForm(_formKey)) {
                              return;
                            }
                            final ready = await viewModel.register(
                              locale: Localizations.localeOf(
                                context,
                              ).languageCode,
                            );
                            if (ready && context.mounted) {
                              context.go('/${Constants.navHome}');
                            }
                          },
                          text: t(
                            viewModel.busy
                                ? 'sending'
                                : viewModel.isPatient
                                ? 'createAccount'
                                : 'sendRequest',
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextButton(
                          onPressed: () => context.go('/${Constants.navLogin}'),
                          child: Text(t('haveAccount')),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// The request is in; says what happens next, so nobody has to guess.
class _RequestSent extends StatelessWidget {
  const _RequestSent({required this.email});
  final String email;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 480),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Align(
          alignment: AlignmentDirectional.centerStart,
          child: Icon(
            Icons.mark_email_read_outlined,
            size: 48,
            color: AppColors.primary,
          ),
        ),
        const SizedBox(height: 16),
        AppPageHeading(
          title: context.tr('signup', 'sentTitle'),
          introduction: context.tr('signup', 'sentBody'),
        ),
        const SizedBox(height: 16),
        Text(email, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 24),
        AuthButton(
          text: context.tr('signup', 'backToSignIn'),
          onPressed: () => context.go('/${Constants.navLogin}'),
        ),
      ],
    ),
  );
}
