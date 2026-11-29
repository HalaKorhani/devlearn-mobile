import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/countries.dart';
import '../../../core/utils/validators.dart';
import '../../../core/widgets/form_widgets.dart';
import '../../auth/presentation/auth_controller.dart';
import '../data/profile_repository.dart';
import '../domain/profile.dart';

class EditProfileScreen extends ConsumerStatefulWidget {
  const EditProfileScreen({super.key, required this.profile});

  final Profile profile;

  @override
  ConsumerState<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends ConsumerState<EditProfileScreen> with SubmitState {
  final _form = GlobalKey<FormState>();
  late final _first = TextEditingController(text: widget.profile.firstName);
  late final _last = TextEditingController(text: widget.profile.lastName);
  late String _country = widget.profile.country ?? '';
  late String _gender = widget.profile.gender ?? '';
  late String _timezone = widget.profile.timezone;
  late String _language = widget.profile.language;
  late bool _ranked = widget.profile.showInRankings;

  @override
  void dispose() {
    _first.dispose();
    _last.dispose();
    super.dispose();
  }

  void _save() {
    if (!_form.currentState!.validate()) return;
    submit(() async {
      final (saved, message) = await ref.read(profileRepositoryProvider).save(Profile(
            email: widget.profile.email,
            firstName: _first.text.trim(),
            lastName: _last.text.trim(),
            timezone: _timezone,
            language: _language,
            gender: _gender,
            country: _country,
            showInRankings: _ranked,
          ));
      if (!mounted) return;
      final auth = ref.read(authControllerProvider);
      if (auth is AuthSignedIn) {
        ref
            .read(authControllerProvider.notifier)
            .accountChanged(auth.account.copyWith(firstName: saved.firstName, lastName: saved.lastName));
      }
      ref.invalidate(profileProvider);
      setState(() => success = message ?? 'Profile saved.');
    });
  }

  Widget _select(String label, String value, Map<String, String> options, ValueChanged<String> onChanged) => Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: DropdownButtonFormField<String>(
          initialValue: value,
          isExpanded: true,
          decoration: InputDecoration(labelText: label),
          items: [
            for (final e in options.entries)
              DropdownMenuItem(value: e.key, child: Text(e.value, overflow: TextOverflow.ellipsis)),
          ],
          onChanged: (v) => onChanged(v ?? value),
        ),
      );

  @override
  Widget build(BuildContext context) {
    // a value saved earlier that is not in the short list stays selectable instead of silently changing
    String zone(String z) => z.replaceAll('_', ' ');
    final zones = {for (final z in {_timezone, ...timezones}) z: zone(z)};
    return FormPage(
      appBarTitle: 'Edit profile',
      children: [
        Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                controller: _first,
                textCapitalization: TextCapitalization.words,
                validator: (v) => validateName(v, required: true),
                decoration: const InputDecoration(labelText: 'First name'),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _last,
                textCapitalization: TextCapitalization.words,
                validator: (v) => validateName(v, required: false),
                decoration: const InputDecoration(labelText: 'Last name'),
              ),
              const SizedBox(height: 16),
              _select('Country', _country, {'': 'Not set', ...countries}, (v) => _country = v),
              _select('Gender', _gender, {'': 'Not set', ...genders}, (v) => _gender = v),
              _select('Time zone', _timezone, zones, (v) => _timezone = v),
              _select('Language', _language, languages, (v) => _language = v),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Show me in quiz rankings'),
                subtitle: const Text('Your name appears as your first name and initial.'),
                value: _ranked,
                onChanged: (v) => setState(() => _ranked = v),
              ),
            ],
          ),
        ),
        Messages(error: error, success: success),
        SubmitButton(label: 'Save', busy: busy, onPressed: _save),
      ],
    );
  }
}

class ChangePasswordScreen extends ConsumerStatefulWidget {
  const ChangePasswordScreen({super.key});

  @override
  ConsumerState<ChangePasswordScreen> createState() => _ChangePasswordScreenState();
}

class _ChangePasswordScreenState extends ConsumerState<ChangePasswordScreen> with SubmitState {
  final _form = GlobalKey<FormState>();
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _confirm = TextEditingController();

  @override
  void dispose() {
    for (final c in [_current, _next, _confirm]) {
      c.dispose();
    }
    super.dispose();
  }

  void _save() {
    if (!_form.currentState!.validate()) return;
    submit(() async {
      final message = await ref.read(authControllerProvider.notifier).changePassword(_current.text, _next.text);
      if (!mounted) return;
      _form.currentState!.reset();
      for (final c in [_current, _next, _confirm]) {
        c.clear();
      }
      setState(() => success = message ?? 'Password updated.');
    });
  }

  @override
  Widget build(BuildContext context) => FormPage(
        appBarTitle: 'Change password',
        subtitle: 'Use at least $passwordMin characters. Changing it signs you out of your other devices.',
        children: [
          Form(
            key: _form,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PasswordField(
                  controller: _current,
                  label: 'Current password',
                  validator: (v) => (v?.isEmpty ?? true) ? 'Enter your current password' : null,
                ),
                const SizedBox(height: 16),
                PasswordField(
                  controller: _next,
                  label: 'New password',
                  newPassword: true,
                  showStrength: true,
                  validator: (v) =>
                      validateNewPassword(v) ??
                      (v == _current.text ? 'Choose a password different from the current one' : null),
                ),
                const SizedBox(height: 16),
                PasswordField(
                  controller: _confirm,
                  label: 'Confirm new password',
                  newPassword: true,
                  validator: (v) => v != _next.text ? 'Passwords do not match' : null,
                  onSubmitted: _save,
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Messages(error: error, success: success),
          SubmitButton(label: 'Update password', busy: busy, onPressed: _save),
        ],
      );
}
