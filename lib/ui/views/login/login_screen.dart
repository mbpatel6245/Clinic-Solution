import '../../../l10n/ui_text.dart';
import 'package:clinic_solution/core/utils/validator.dart';
import 'package:flutter/material.dart';
import '../../../core/design/app_theme.dart';
import 'package:clinic_solution/l10n/generated/app_localizations.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/locale_key.dart';
import '../../../core/utils/locale_provider.dart';
import '../../../l10n/app_languages.dart';
import '../../../services/local/secure_data_viewmodel.dart';
import '../../../core/design/app_typography.dart';
import '../../widgets/app_design.dart';
import '../../widgets/auth_layout.dart';
import 'login_viewmodel.dart';
import '../../../features/account/presentation/privacy_screen.dart';
import '../../../core/design/revamp_labels.dart';

class LoginScreen extends StatelessWidget {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();

  LoginScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final localeProvider = Provider.of<LocaleProvider>(context, listen: false);

    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => SecureDataViewModel()),
        ChangeNotifierProxyProvider<SecureDataViewModel, LoginViewModel>(
          create: (context) =>
              LoginViewModel(context.read<SecureDataViewModel>()),
          update: (context, secureDataViewModel, loginViewModel) =>
              loginViewModel ?? LoginViewModel(secureDataViewModel),
        ),
      ],
      child: AuthLayout(
        child: Center(
          child: Consumer<LoginViewModel>(
            builder: (context, viewModel, child) {
              void signIn() {
                if (viewModel.signingIn || !viewModel.validateForm(_formKey)) {
                  return;
                }
                viewModel.signIn(
                  (user) {
                    if (context.mounted) context.go('/${Constants.navHome}');
                  },
                  onInvited: () {
                    if (context.mounted) context.go('/invite');
                  },
                );
              }

              return Form(
                key: _formKey,
                child: SingleChildScrollView(
                  padding: EdgeInsets.zero,
                  child: Container(
                    constraints: const BoxConstraints(maxWidth: 450),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        AppPageHeading(
                          title: context.tr('signin', 'title'),
                          introduction: context.tr('signin', 'hint'),
                        ),
                        const SizedBox(height: 28),
                        AuthTextField(
                          controller: viewModel.emailController,
                          keyboardType: TextInputType.emailAddress,
                          labelText: AppLocalizations.of(context)!.email,
                          isPassword: false,
                          hintText: "",
                          prefixIcon: Icons.email,
                          validator: Validator().validateEmail,
                        ),
                        const SizedBox(height: 20),
                        AuthTextField(
                          controller: viewModel.passwordController,
                          labelText: AppLocalizations.of(context)!.password,
                          isPassword: true,
                          hintText: "",
                          prefixIcon: Icons.lock,
                          validator: Validator().validatePassword,
                          onSubmitted: signIn,
                        ),
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton(
                            onPressed: () =>
                                context.go('/${Constants.navForgot}'),
                            child: Text(
                              AppLocalizations.of(context)!.forgotPassword,
                            ),
                          ),
                        ),
                        if (viewModel.error != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Semantics(
                              liveRegion: true,
                              child: AuthError(viewModel.error!),
                            ),
                          ),
                        const SizedBox(height: 12),
                        AuthButton(
                          text: viewModel.signingIn
                              ? RevampLabels.of(context).text('signingIn')
                              : AppLocalizations.of(context)!.login,
                          onPressed: signIn,
                        ),
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 20),
                          child: Divider(),
                        ),
                        AppHeading(
                          level: 2,
                          child: Text(
                            context.tr('signin', 'newHere'),
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                        const SizedBox(height: 12),
                        OutlinedButton.icon(
                          onPressed: () => context.go(
                            '/${Constants.navRegister}?for=patient',
                          ),
                          icon: const Icon(Icons.person_add_alt_outlined),
                          label: Text(context.tr('signin', 'createPatient')),
                        ),
                        const SizedBox(height: 8),
                        OutlinedButton.icon(
                          onPressed: () => context.go(
                            '/${Constants.navRegister}?for=clinic',
                          ),
                          icon: const Icon(Icons.add_business_outlined),
                          label: Text(context.tr('signin', 'registerClinic')),
                        ),
                        const SizedBox(height: 8),
                        TextButton.icon(
                          onPressed: () => context.go('/invite'),
                          icon: const Icon(Icons.mark_email_unread_outlined),
                          label: Text(context.tr('signin', 'haveInvite')),
                        ),
                        TextButton.icon(
                          onPressed: () => context.go('/find'),
                          icon: const Icon(Icons.search),
                          label: Text(context.tr('signin', 'findOrBook')),
                        ),
                        TextButton.icon(
                          onPressed: () => context.push('/tour'),
                          icon: const Icon(Icons.help_outline),
                          label: Text(context.tr('tour', 'open')),
                        ),
                        const SizedBox(height: 24),
                        languageBar(localeProvider),
                        const LegalLinks(),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Center languageBar(LocaleProvider localeProvider) {
    return Center(
      child: Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 20,
        runSpacing: 8,
        children: [
          for (final language in AppLanguages.all)
            InkWell(
              borderRadius: BorderRadius.circular(AppRadius.sm),
              onTap: () => localeProvider.setLocale(Locale(language.code)),
              child: Semantics(
                button: true,
                selected: localeProvider.locale.languageCode == language.code,
                label: language.englishName,
                excludeSemantics: true,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                  child: Text(
                    language.nativeName,
                    style:
                        AppTypography.style(
                          Locale(language.code),
                          fontSize: AppFontSize.title,
                        ).copyWith(
                          color: AppColors.ink,
                          decoration: TextDecoration.underline,
                        ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
