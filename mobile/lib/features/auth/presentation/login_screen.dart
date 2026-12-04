import 'package:fishtactix/app/messenger.dart';
import 'package:fishtactix/app/router.dart';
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

class LoginScreen extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _form = GlobalKey<FormState>();

  /// Off until the first submit, then errors follow the input and
  /// disappear as soon as a field is fixed.
  AutovalidateMode _autovalidate = AutovalidateMode.disabled;
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) {
      setState(() => _autovalidate = AutovalidateMode.onUserInteraction);
      return;
    }
    final l10n = AppLocalizations.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await ref
          .read(authRepositoryProvider)
          .login(email: _email.text.trim(), password: _password.text);
      await ref.read(sessionControllerProvider.notifier).signedIn(result);
      if (result.deletionCancelled) {
        showMessage(l10n.deletionCancelled);
      }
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
      title: l10n.signInTitle,
      onBack: () {
        if (context.canPop()) {
          context.pop();
        } else {
          context.go(AppRoutes.home);
        }
      },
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
                  validator: (v) => AuthValidators.email(l10n, v),
                ),
                const SizedBox(height: 16),
                PasswordField(
                  controller: _password,
                  label: l10n.passwordLabel,
                  validator: (v) =>
                      (v ?? '').isEmpty ? l10n.passwordTooShort : null,
                  onSubmitted: (_) => _submit(),
                ),
              ],
            ),
          ),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            onPressed: () => context.push(AppRoutes.forgotPassword),
            child: Text(l10n.forgotPassword),
          ),
        ),
        const SizedBox(height: 8),
        FormErrorText(_error),
        ProgressButton(
          label: l10n.signInButton,
          busy: _busy,
          onPressed: _submit,
        ),
        const SizedBox(height: 16),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(l10n.noAccount),
            TextButton(
              onPressed: () => context.pushReplacement(AppRoutes.register),
              child: Text(l10n.registerLink),
            ),
          ],
        ),
      ],
    );
  }
}
