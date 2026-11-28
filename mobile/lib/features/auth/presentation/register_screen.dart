import 'package:fishtactix/app/router.dart';
import 'package:fishtactix/core/locale/locale_controller.dart';
import 'package:fishtactix/core/network/app_failure.dart';
import 'package:fishtactix/core/session/session_controller.dart';
import 'package:fishtactix/features/auth/data/auth_repository.dart';
import 'package:fishtactix/features/auth/presentation/failure_message.dart';
import 'package:fishtactix/features/auth/presentation/google_button.dart';
import 'package:fishtactix/features/auth/presentation/validators.dart';
import 'package:fishtactix/features/auth/presentation/widgets/auth_scaffold.dart';
import 'package:fishtactix/features/auth/presentation/widgets/password_field.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

class RegisterScreen extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends ConsumerState<RegisterScreen> {
  final _form = GlobalKey<FormState>();

  /// Off until the first submit, then errors follow the input and
  /// disappear as soon as a field is fixed.
  AutovalidateMode _autovalidate = AutovalidateMode.disabled;
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _busy = false;
  String? _error;
  String? _emailError;
  String? _passwordError;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _emailError = null;
      _passwordError = null;
      _error = null;
    });
    if (!_form.currentState!.validate()) {
      setState(() => _autovalidate = AutovalidateMode.onUserInteraction);
      return;
    }
    final l10n = AppLocalizations.of(context);
    final locale =
        ref.read(localeControllerProvider)?.languageCode ??
        Localizations.localeOf(context).languageCode;

    setState(() => _busy = true);
    try {
      final result = await ref
          .read(authRepositoryProvider)
          .register(
            email: _email.text.trim(),
            password: _password.text,
            locale: locale,
          );
      await ref.read(sessionControllerProvider.notifier).signedIn(result);
    } on ApiFailure catch (e) {
      if (!e.isValidation) {
        setState(() => _error = failureMessage(l10n, e));
        return;
      }
      // Format and length are checked on the device, so a server-side email
      // error means "taken" and a password error means "found in a leak".
      setState(() {
        _emailError = e.errors.containsKey('email') ? l10n.emailTaken : null;
        _passwordError = e.errors.containsKey('password')
            ? l10n.passwordBreached
            : null;
        if (_emailError == null && _passwordError == null) {
          _error = l10n.errorUnknown;
        }
      });
      _autovalidate = AutovalidateMode.onUserInteraction;
      _form.currentState!.validate();
    } on Object catch (e) {
      setState(() => _error = failureMessage(l10n, e));
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    return AuthScaffold(
      title: l10n.registerTitle,
      children: [
        const GoogleButton(),
        OrDivider(label: l10n.orDivider),
        Form(
          autovalidateMode: _autovalidate,
          key: _form,
          child: AutofillGroup(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  autofillHints: const [AutofillHints.email],
                  textInputAction: TextInputAction.next,
                  decoration: InputDecoration(labelText: l10n.emailLabel),
                  // A server answer ("taken") is stale once the email changes.
                  onChanged: (_) => _emailError = null,
                  validator: (v) =>
                      AuthValidators.email(l10n, v) ?? _emailError,
                ),
                const SizedBox(height: 16),
                PasswordField(
                  controller: _password,
                  label: l10n.passwordLabel,
                  autofillHints: const [AutofillHints.newPassword],
                  textInputAction: TextInputAction.next,
                  onChanged: (_) => _passwordError = null,
                  validator: (v) =>
                      AuthValidators.newPassword(l10n, v) ?? _passwordError,
                ),
                const SizedBox(height: 16),
                PasswordField(
                  controller: _confirm,
                  label: l10n.passwordConfirmLabel,
                  autofillHints: const [AutofillHints.newPassword],
                  validator: (v) =>
                      v == _password.text ? null : l10n.passwordsDoNotMatch,
                  onSubmitted: (_) => _submit(),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 24),
        FormErrorText(_error),
        ProgressButton(
          label: l10n.createAccount,
          busy: _busy,
          onPressed: _submit,
        ),
        const SizedBox(height: 16),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(l10n.haveAccount),
            TextButton(
              onPressed: () => context.pushReplacement(AppRoutes.login),
              child: Text(l10n.signInLink),
            ),
          ],
        ),
      ],
    );
  }
}
