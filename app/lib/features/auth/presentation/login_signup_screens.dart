import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/routing/routes.dart';
import '../../../core/utils/validators.dart';
import '../../../core/widgets/form_widgets.dart';
import 'auth_controller.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> with SubmitState {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  void _login() {
    if (!_form.currentState!.validate()) return;
    submit(() => ref.read(authControllerProvider.notifier).login(_email.text.trim(), _password.text));
  }

  @override
  Widget build(BuildContext context) {
    return FormPage(
      title: 'Welcome back',
      subtitle: 'Log in with the same account you use on the website.',
      children: [
        Form(
          key: _form,
          child: AutofillGroup(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  autofillHints: const [AutofillHints.email],
                  autocorrect: false,
                  textInputAction: TextInputAction.next,
                  validator: validateEmail,
                  decoration: const InputDecoration(labelText: 'Email'),
                ),
                const SizedBox(height: 16),
                PasswordField(
                  controller: _password,
                  label: 'Password',
                  validator: (v) => (v?.isEmpty ?? true) ? 'Enter your password' : null,
                  onSubmitted: _login,
                ),
              ],
            ),
          ),
        ),
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: TextButton(onPressed: () => context.push(Routes.forgot), child: const Text('Forgot password?')),
        ),
        Messages(error: error),
        SubmitButton(label: 'Log in', busy: busy, onPressed: _login),
        TextButton(
          onPressed: () => context.pushReplacement(Routes.signup),
          child: const Text('New to DevLearn? Create an account'),
        ),
      ],
    );
  }
}

class SignupScreen extends ConsumerStatefulWidget {
  const SignupScreen({super.key});

  @override
  ConsumerState<SignupScreen> createState() => _SignupScreenState();
}

class _SignupScreenState extends ConsumerState<SignupScreen> with SubmitState {
  final _form = GlobalKey<FormState>();
  final _first = TextEditingController();
  final _last = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _agreed = false;

  @override
  void dispose() {
    for (final c in [_first, _last, _email, _password]) {
      c.dispose();
    }
    super.dispose();
  }

  void _create() {
    if (!_form.currentState!.validate()) return;
    if (!_agreed) {
      setState(() => error = 'Please accept the Terms and Privacy Policy.');
      return;
    }
    submit(() async {
      final needsCode = await ref.read(authControllerProvider.notifier).register(
            email: _email.text.trim(),
            password: _password.text,
            firstName: _first.text.trim(),
            lastName: _last.text.trim(),
          );
      if (needsCode && mounted) context.push(Routes.code);
    });
  }

  @override
  Widget build(BuildContext context) {
    return FormPage(
      title: 'Create your account',
      children: [
        Form(
          key: _form,
          child: AutofillGroup(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                  controller: _first,
                  autofillHints: const [AutofillHints.givenName],
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.next,
                  validator: (v) => validateName(v, required: true),
                  decoration: const InputDecoration(labelText: 'First name'),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _last,
                  autofillHints: const [AutofillHints.familyName],
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.next,
                  validator: (v) => validateName(v, required: false),
                  decoration: const InputDecoration(labelText: 'Last name'),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  autofillHints: const [AutofillHints.email],
                  autocorrect: false,
                  textInputAction: TextInputAction.next,
                  validator: validateEmail,
                  decoration: const InputDecoration(labelText: 'Email'),
                ),
                const SizedBox(height: 16),
                PasswordField(
                  controller: _password,
                  label: 'Password',
                  newPassword: true,
                  showStrength: true,
                  validator: validateNewPassword,
                  onSubmitted: _create,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        CheckboxListTile(
          value: _agreed,
          onChanged: (v) => setState(() => _agreed = v ?? false),
          controlAffinity: ListTileControlAffinity.leading,
          contentPadding: EdgeInsets.zero,
          title: const Text('I agree to the Terms and Privacy Policy'),
        ),
        Wrap(
          alignment: WrapAlignment.center,
          children: [
            TextButton(onPressed: () => context.push(Routes.legal('terms')), child: const Text('Read the Terms')),
            TextButton(
              onPressed: () => context.push(Routes.legal('privacy')),
              child: const Text('Read the Privacy Policy'),
            ),
          ],
        ),
        Messages(error: error),
        SubmitButton(label: 'Create account', busy: busy, onPressed: _create),
        TextButton(
          onPressed: () => context.pushReplacement(Routes.login),
          child: const Text('Already have an account? Log in'),
        ),
      ],
    );
  }
}
