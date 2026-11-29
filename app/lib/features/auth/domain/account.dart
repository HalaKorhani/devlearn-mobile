/// The logged-in learner, as /auth/login and /auth/me describe them.
class Account {
  const Account({
    required this.id,
    required this.email,
    required this.firstName,
    required this.lastName,
    required this.onboardingDone,
    this.avatarUrl,
  });

  factory Account.fromJson(Map<String, dynamic> json) => Account(
        id: json['id'] as String,
        email: json['email'] as String,
        firstName: json['firstName'] as String? ?? '',
        lastName: json['lastName'] as String? ?? '',
        avatarUrl: json['avatarUrl'] as String?,
        onboardingDone: json['onboardingDone'] as bool? ?? false,
      );

  final String id;
  final String email;
  final String firstName;
  final String lastName;
  final String? avatarUrl;
  final bool onboardingDone;

  Map<String, dynamic> toJson() => {
        'id': id,
        'email': email,
        'firstName': firstName,
        'lastName': lastName,
        'avatarUrl': avatarUrl,
        'onboardingDone': onboardingDone,
      };

  Account copyWith({String? firstName, String? lastName, bool? onboardingDone}) => Account(
        id: id,
        email: email,
        firstName: firstName ?? this.firstName,
        lastName: lastName ?? this.lastName,
        avatarUrl: avatarUrl,
        onboardingDone: onboardingDone ?? this.onboardingDone,
      );
}
