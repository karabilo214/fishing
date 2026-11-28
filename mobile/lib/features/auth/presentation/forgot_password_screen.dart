import 'package:fishtactix/app/router.dart';
import 'package:fishtactix/features/auth/data/auth_repository.dart';
import 'package:fishtactix/features/auth/presentation/failure_message.dart';
import 'package:fishtactix/features/auth/presentation/validators.dart';
import 'package:fishtactix/features/auth/presentation/widgets/auth_scaffold.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

class ForgotPasswordScreen extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<ForgotPasswordScreen> createState() =>
      _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends ConsumerState<ForgotPasswordScreen> {
  final _form = GlobalKey<FormState>();

  /// Off until the first submit, then errors follow the input and
  /// disappear as soon as a field is fixed.
  AutovalidateMode _autovalidate = AutovalidateMode.disabled;
  final _email = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) {
      setState(() => _autovalidate = AutovalidateMode.onUserInteraction);
      return;
    }
    final l10n = AppLocalizations.of(context);
    final email = _email.text.trim();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(authRepositoryProvider).forgotPassword(email);
      if (mounted) {
        await context.push(
          Uri(
            path: AppRoutes.resetPassword,
            queryParameters: {'email': email},
          ).toString(),
        );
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
      title: l10n.forgotPasswordTitle,
      subtitle: l10n.forgotPasswordBody,
      children: [
        Form(
          autovalidateMode: _autovalidate,
          key: _form,
          child: TextFormField(
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.email],
            decoration: InputDecoration(labelText: l10n.emailLabel),
            validator: (v) => AuthValidators.email(l10n, v),
            onFieldSubmitted: (_) => _submit(),
          ),
        ),
        const SizedBox(height: 24),
        FormErrorText(_error),
        ProgressButton(
          label: l10n.sendCodeButton,
          busy: _busy,
          onPressed: _submit,
        ),
      ],
    );
  }
}
