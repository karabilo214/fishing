import 'package:fishtactix/app/messenger.dart';
import 'package:fishtactix/app/router.dart';
import 'package:fishtactix/features/auth/data/auth_repository.dart';
import 'package:fishtactix/features/auth/presentation/failure_message.dart';
import 'package:fishtactix/features/auth/presentation/validators.dart';
import 'package:fishtactix/features/auth/presentation/widgets/auth_scaffold.dart';
import 'package:fishtactix/features/auth/presentation/widgets/password_field.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

class ResetPasswordScreen extends ConsumerStatefulWidget {
  const new({required this.email, super.key});

  final String email;

  @override
  ConsumerState<ResetPasswordScreen> createState() =>
      _ResetPasswordScreenState();
}

class _ResetPasswordScreenState extends ConsumerState<ResetPasswordScreen> {
  final _form = GlobalKey<FormState>();

  /// Off until the first submit, then errors follow the input and
  /// disappear as soon as a field is fixed.
  AutovalidateMode _autovalidate = AutovalidateMode.disabled;
  final _code = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _code.dispose();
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
      await ref
          .read(authRepositoryProvider)
          .resetPassword(
            email: widget.email,
            code: _code.text,
            password: _password.text,
          );
      showMessage(l10n.passwordChanged);
      if (mounted) {
        context.go(AppRoutes.login);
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
      title: l10n.resetPasswordTitle,
      subtitle: l10n.resetPasswordBody(widget.email),
      children: [
        Form(
          autovalidateMode: _autovalidate,
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              CodeField(
                controller: _code,
                label: l10n.codeLabel,
                validator: (v) => AuthValidators.code(l10n, v),
              ),
              const SizedBox(height: 16),
              PasswordField(
                controller: _password,
                label: l10n.newPasswordLabel,
                autofillHints: const [AutofillHints.newPassword],
                validator: (v) => AuthValidators.newPassword(l10n, v),
                onSubmitted: (_) => _submit(),
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        FormErrorText(_error),
        ProgressButton(
          label: l10n.savePasswordButton,
          busy: _busy,
          onPressed: _submit,
        ),
      ],
    );
  }
}
