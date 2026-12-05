/// User role enum
enum UserRole {
  citizen,
  kabadiwala,
}

/// Data model representing an authenticated or guest user.
class UserModel {
  final String id;
  final String name;
  final String emailOrPhone;
  final UserRole role;
  final int ecoPoints;
  final bool isGuest;

  const UserModel({
    required this.id,
    required this.name,
    required this.emailOrPhone,
    this.role = UserRole.citizen,
    this.ecoPoints = 120,
    this.isGuest = false,
  });

  factory UserModel.guest({UserRole role = UserRole.citizen}) {
    return UserModel(
      id: 'guest_user',
      name: role == UserRole.citizen ? 'Eco Citizen' : 'Partner Kabadiwala',
      emailOrPhone: 'guest@kabadisetu.app',
      role: role,
      ecoPoints: 50,
      isGuest: true,
    );
  }
}

