class Profile {
  const Profile({
    required this.email,
    required this.firstName,
    required this.lastName,
    required this.timezone,
    required this.language,
    this.gender,
    this.country,
    this.avatarUrl,
    this.showInRankings = true,
  });

  factory Profile.fromJson(Map<String, dynamic> json) => Profile(
        email: json['email'] as String,
        firstName: json['firstName'] as String? ?? '',
        lastName: json['lastName'] as String? ?? '',
        timezone: json['timezone'] as String? ?? 'UTC',
        language: json['language'] as String? ?? 'en',
        gender: json['gender'] as String?,
        country: json['country'] as String?,
        avatarUrl: json['avatarUrl'] as String?,
        showInRankings: json['showInRankings'] != false,
      );

  final String email;
  final String firstName;
  final String lastName;
  final String timezone;
  final String language;
  final String? gender;
  final String? country;
  final String? avatarUrl;
  final bool showInRankings;

  /// What PATCH /profile accepts. An empty gender or country clears it.
  Map<String, dynamic> toUpdate() => {
        'firstName': firstName,
        'lastName': lastName,
        'timezone': timezone,
        'language': language,
        'gender': gender ?? '',
        'country': country ?? '',
        'showInRankings': showInRankings,
      };
}

// The same choices as the website's account settings.
const timezones = ['Asia/Beirut', 'Europe/Paris', 'Europe/London', 'Asia/Dubai', 'America/New_York'];
const languages = {'en': 'English', 'ar': 'Arabic', 'fr': 'French'};
const genders = {'female': 'Female', 'male': 'Male', 'other': 'Other', 'prefer_not_to_say': 'Prefer not to say'};
