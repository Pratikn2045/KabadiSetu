/// Server-aligned RBAC roles for KabadiSetu accounts.
enum UserRole {
  household,
  kabadiwala,
  recycler,
  admin,
}

extension UserRoleExtension on UserRole {
  String get apiValue {
    switch (this) {
      case UserRole.household:
        return 'household';
      case UserRole.kabadiwala:
        return 'kabadiwala';
      case UserRole.recycler:
        return 'recycler';
      case UserRole.admin:
        return 'admin';
    }
  }

  String get displayLabel {
    switch (this) {
      case UserRole.household:
        return 'Household';
      case UserRole.kabadiwala:
        return 'Kabadiwala';
      case UserRole.recycler:
        return 'Recycler';
      case UserRole.admin:
        return 'Admin';
    }
  }

  String get roleTitle {
    switch (this) {
      case UserRole.household:
        return 'Citizen / Household';
      case UserRole.kabadiwala:
        return 'Kabadiwala Collector';
      case UserRole.recycler:
        return 'Recycling Facility';
      case UserRole.admin:
        return 'Platform Admin';
    }
  }

  static UserRole fromApi(String? raw) {
    switch ((raw ?? '').trim().toLowerCase()) {
      case 'kabadiwala':
        return UserRole.kabadiwala;
      case 'recycler':
        return UserRole.recycler;
      case 'admin':
        return UserRole.admin;
      case 'citizen':
      case 'household':
      default:
        return UserRole.household;
    }
  }
}

enum AuthSessionType {
  authenticated,
  guest,
}

/// Authenticated or guest session user model synchronized with backend UserOut.
class UserModel {
  final String id;
  final String name;
  final String? email;
  final String? phone;
  final String emailOrPhone;
  final UserRole role;
  final String? city;
  final String? area;
  final String? pickupAddress;
  final String? pickupPreferences;
  final String preferredLanguage;
  final bool notificationsEnabled;
  final String? collectorSubtype;
  final bool mfaEnabled;
  final bool isActive;
  final bool isVerified;
  final DateTime? onboardingCompletedAt;
  final AuthSessionType sessionType;

  const UserModel({
    required this.id,
    required this.name,
    this.email,
    this.phone,
    required this.emailOrPhone,
    this.role = UserRole.household,
    this.city,
    this.area,
    this.pickupAddress,
    this.pickupPreferences,
    this.preferredLanguage = 'en',
    this.notificationsEnabled = true,
    this.collectorSubtype,
    this.mfaEnabled = false,
    this.isActive = true,
    this.isVerified = false,
    this.onboardingCompletedAt,
    this.sessionType = AuthSessionType.authenticated,
  });

  bool get isGuest => sessionType == AuthSessionType.guest;
  bool get isAuthenticated =>
      sessionType == AuthSessionType.authenticated && id.isNotEmpty;

  factory UserModel.guest({UserRole role = UserRole.household}) {
    return UserModel(
      id: 'guest_session',
      name: role == UserRole.household ? 'Guest Explorer' : '${role.displayLabel} Guest',
      emailOrPhone: 'Not signed in',
      role: role,
      isActive: true,
      isVerified: false,
      sessionType: AuthSessionType.guest,
    );
  }

  factory UserModel.fromBackendJson(Map<String, dynamic> json) {
    final email = json['email'] as String?;
    final phone = json['phone'] as String?;
    return UserModel(
      id: (json['id'] ?? '').toString(),
      name: (json['full_name'] ?? json['name'] ?? 'KabadiSetu User').toString(),
      email: email,
      phone: phone,
      emailOrPhone: email ?? phone ?? '',
      role: UserRoleExtension.fromApi(json['role'] as String?),
      city: json['city'] as String?,
      area: json['area'] as String?,
      pickupAddress: json['pickup_address'] as String?,
      pickupPreferences: json['pickup_preferences'] as String?,
      preferredLanguage: (json['preferred_language'] as String?) ?? 'en',
      notificationsEnabled: (json['notifications_enabled'] as bool?) ?? true,
      collectorSubtype: json['collector_subtype'] as String?,
      mfaEnabled: (json['mfa_enabled'] as bool?) ?? false,
      isActive: (json['is_active'] as bool?) ?? true,
      isVerified: (json['is_verified'] as bool?) ?? false,
      onboardingCompletedAt: json['onboarding_completed_at'] != null
          ? DateTime.tryParse(json['onboarding_completed_at'].toString())
          : null,
      sessionType: AuthSessionType.authenticated,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'full_name': name,
      'email': email,
      'phone': phone,
      'role': role.apiValue,
      'city': city,
      'area': area,
      'pickup_address': pickupAddress,
      'pickup_preferences': pickupPreferences,
      'preferred_language': preferredLanguage,
      'notifications_enabled': notificationsEnabled,
      'collector_subtype': collectorSubtype,
      'mfa_enabled': mfaEnabled,
      'is_active': isActive,
      'is_verified': isVerified,
      if (onboardingCompletedAt != null)
        'onboarding_completed_at': onboardingCompletedAt!.toIso8601String(),
    };
  }
}
