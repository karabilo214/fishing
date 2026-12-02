import 'dart:async';

import 'package:fishtactix/app/messenger.dart';
import 'package:fishtactix/core/session/session_controller.dart';
import 'package:fishtactix/core/session/session_sign_out.dart';
import 'package:fishtactix/core/session/session_state.dart';
import 'package:fishtactix/features/auth/data/auth_repository.dart';
import 'package:fishtactix/features/auth/presentation/failure_message.dart';
import 'package:fishtactix/features/auth/presentation/validators.dart';
import 'package:fishtactix/features/auth/presentation/widgets/auth_scaffold.dart';
import 'package:fishtactix/features/auth/presentation/widgets/password_field.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Email confirmation with the six-digit code (required right after
/// registration, ADR-0004).
class VerifyEmailScreen extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<VerifyEmailScreen> createState() => _VerifyEmailScreenState();
}

class _VerifyEmailScreenState extends ConsumerState<VerifyEmailScreen> {
  static const _resendDelay = 60;

  final _form = GlobalKey<FormState>();

  /// Off until the first submit, then errors follow the input and
  /// disappear as soon as a field is fixed.
  AutovalidateMode _autovalidate = AutovalidateMode.disabled;
  final _code = TextEditingController();
  bool _busy = false;
  String? _error;
  int _resendIn = _resendDelay;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _startCountdown();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _code.dispose();
    super.dispose();
  }

  void _startCountdown() {
    _timer?.cancel();
    setState(() => _resendIn = _resendDelay);
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_resendIn <= 1) {
        timer.cancel();
      }
      setState(() => _resendIn--);
    });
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
      final account = await ref
          .read(authRepositoryProvider)
          .verifyEmail(_code.text);
      await ref.read(sessionControllerProvider.notifier).verified(account);
    } on Object catch (e) {
      setState(() => _error = failureMessage(l10n, e));
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _resend() async {
    final l10n = AppLocalizations.of(context);
    try {
      await ref.read(authRepositoryProvider).resendCode();
      showMessage(l10n.codeSent);
      _startCountdown();
    } on Object catch (e) {
      setState(() => _error = failureMessage(l10n, e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final session = ref.watch(sessionControllerProvider);
    final email = session is AwaitingVerification ? session.account.email : '';

    return AuthScaffold(
      title: l10n.verifyEmailTitle,
      subtitle: l10n.verifyEmailBody(email),
      children: [
        Form(
          autovalidateMode: _autovalidate,
          key: _form,
          child: CodeField(
            controller: _code,
            label: l10n.codeLabel,
            validator: (v) => AuthValidators.code(l10n, v),
            onSubmitted: (_) => _submit(),
          ),
        ),
        const SizedBox(height: 24),
        FormErrorText(_error),
        ProgressButton(
          label: l10n.confirmButton,
          busy: _busy,
          onPressed: _submit,
        ),
        const SizedBox(height: 16),
        TextButton(
          onPressed: _resendIn > 0 ? null : _resend,
          child: Text(
            _resendIn > 0 ? l10n.resendCodeIn(_resendIn) : l10n.resendCode,
          ),
        ),
        TextButton(
          onPressed: ref.watch(signOutPromptProvider)
              ? null
              : () => requestSignOut(context, ref),
          child: Text(l10n.useAnotherAccount),
        ),
      ],
    );
  }
}
