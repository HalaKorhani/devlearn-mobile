/// Form rules. They repeat the server's rules so mistakes show up before sending.
const passwordMin = 8;

String? validateEmail(String? value) {
  final v = value?.trim() ?? '';
  if (v.isEmpty) return 'Enter your email';
  return RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(v) ? null : 'Enter a valid email address';
}

String? validateNewPassword(String? value) =>
    (value?.length ?? 0) < passwordMin ? 'Use at least $passwordMin characters' : null;

String? validateRequired(String? value, String message) => (value?.trim().isEmpty ?? true) ? message : null;

String? validateName(String? value, {required bool required}) {
  final v = value?.trim() ?? '';
  if (required && v.isEmpty) return 'Enter your first name';
  return v.length > 60 ? 'Keep it under 60 characters' : null;
}

/// The website's strength meter: 0 (empty) to 4.
int passwordScore(String value) {
  if (value.isEmpty) return 0;
  var score = 0;
  if (value.length >= 8) score++;
  if (value.length >= 12) score++;
  if (RegExp('[A-Z]').hasMatch(value) && RegExp('[a-z]').hasMatch(value)) score++;
  if (RegExp(r'\d').hasMatch(value)) score++;
  if (RegExp('[^A-Za-z0-9]').hasMatch(value)) score++;
  return score.clamp(1, 4);
}
