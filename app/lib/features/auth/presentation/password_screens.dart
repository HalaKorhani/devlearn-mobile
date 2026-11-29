import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/routing/routes.dart';
import '../../../core/utils/validators.dart';
import '../../../core/widgets/form_widgets.dart';
import '../data/auth_repository.dart';
import 'auth_controller.dart';

class ForgotScreen extends ConsumerStatefulWidget {
  const ForgotScreen({super.key});

  @override
  ConsumerState<ForgotScreen> createState() => _ForgotScreenState();
}

class _ForgotScreenState extends ConsumerState<ForgotScreen> with SubmitState {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  void _send() {
    if (!_form.currentState!.validate()) return;
    submit(() async {
      await ref.read(authControllerProvider.notifier).forgotPassword(_email.text.trim());
      if (mounted) context.push(Routes.code);
    });
  }

  @override
  Widget build(BuildContext context) => FormPage(
        title: 'Forgot your password?',
        subtitle: 'Enter your email and we will send you a code.',
        children: [
          Form(
            key: _form,
            child: TextFormField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.email],
              autocorrect: false,
              validator: validateEmail,
              onFieldSubmitted: (_) => _send(),
              decoration: const InputDecoration(labelText: 'Email'),
            ),
          ),
          const SizedBox(height: 16),
          Messages(error: error),
          SubmitButton(label: 'Send code', busy: busy, onPressed: _send),
        ],
      );
}

const _resendSeconds = 30;

/// Enter the emailed code, for sign up and for password reset.
class CodeScreen extends ConsumerStatefulWidget {
  const CodeScreen({super.key});

  @override
  ConsumerState<CodeScreen> createState() => _CodeScreenState();
}

class _CodeScreenState extends ConsumerState<CodeScreen> with SubmitState {
  final _code = TextEditingController();
  Timer? _timer;
  int _left = _resendSeconds;

  @override
  void initState() {
    super.initState();
    _countDown();
  }

  void _countDown() {
    _timer?.cancel();
    _left = _resendSeconds;
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      setState(() => _left--);
      if (_left <= 0) t.cancel();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _code.dispose();
    super.dispose();
  }

  void _verify() {
    if (_code.text.length < 6) {
      setState(() => error = 'Enter the code from your email');
      return;
    }
    submit(() async {
      final recovery = ref.read(codeFlowProvider)?.type == CodeType.recovery;
      try {
        await ref.read(authControllerProvider.notifier).verifyCode(_code.text);
      } catch (_) {
        _code.clear();
        rethrow;
      }
      // after a sign-up code the router opens the app by itself
      if (recovery && mounted) context.pushReplacement(Routes.reset);
    });
  }

  void _resend() {
    final flow = ref.read(codeFlowProvider);
    if (flow == null) return;
    setState(_countDown);
    submit(() async {
      await ref.read(authRepositoryProvider).resend(flow.email, flow.type);
      if (mounted) setState(() => success = 'We sent a new code.');
    });
  }

  @override
  Widget build(BuildContext context) {
    final email = ref.watch(codeFlowProvider)?.email ?? 'your email';
    return FormPage(
      title: 'Enter your code',
      subtitle: 'We sent a code to $email. Check your spam folder if you do not see it.',
      children: [
        TextField(
          controller: _code,
          keyboardType: TextInputType.number,
          autofillHints: const [AutofillHints.oneTimeCode],
          inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(10)],
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 24, letterSpacing: 8),
          onSubmitted: (_) => _verify(),
          decoration: const InputDecoration(labelText: 'Verification code'),
        ),
        const SizedBox(height: 16),
        Messages(error: error, success: success),
        SubmitButton(label: 'Verify code', busy: busy, onPressed: _verify),
        TextButton(
          onPressed: _left > 0 || busy ? null : _resend,
          child: Text(_left > 0 ? 'Resend available in ${_left}s' : 'Resend code'),
        ),
      ],
    );
  }
}

class ResetScreen extends ConsumerStatefulWidget {
  const ResetScreen({super.key});

  @override
  ConsumerState<ResetScreen> createState() => _ResetScreenState();
}

class _ResetScreenState extends ConsumerState<ResetScreen> with SubmitState {
  final _form = GlobalKey<FormState>();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _done = false;

  @override
  void dispose() {
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  void _save() {
    if (!_form.currentState!.validate()) return;
    submit(() async {
      await ref.read(authControllerProvider.notifier).resetPassword(_password.text);
      if (mounted) setState(() => _done = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_done) {
      return FormPage(
        title: 'Password updated',
        subtitle: 'You can now log in with your new password.',
        children: [FilledButton(onPressed: () => context.go(Routes.login), child: const Text('Go to log in'))],
      );
    }
    return FormPage(
      title: 'Choose a new password',
      children: [
        Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PasswordField(
                controller: _password,
                label: 'New password',
                newPassword: true,
                showStrength: true,
                validator: validateNewPassword,
              ),
              const SizedBox(height: 16),
              PasswordField(
                controller: _confirm,
                label: 'Confirm password',
                newPassword: true,
                validator: (v) => v != _password.text ? 'Passwords do not match' : null,
                onSubmitted: _save,
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Messages(error: error),
        SubmitButton(label: 'Update password', busy: busy, onPressed: _save),
      ],
    );
  }
}
