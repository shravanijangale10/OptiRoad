class UserModel {
  final String id;
  final String fullName;
  final String phoneNumber;
  final String email;
  final String dateOfBirth;
  final String role;
  final bool isActive;
  final String? createdAt;

  const UserModel({
    required this.id,
    required this.fullName,
    required this.phoneNumber,
    required this.email,
    required this.dateOfBirth,
    required this.role,
    this.isActive = true,
    this.createdAt,
  });

  bool get isAdmin => role.toUpperCase() == 'ADMIN';
  bool get isUser => role.toUpperCase() == 'USER';

  factory UserModel.fromJson(Map<String, dynamic> json) {
    return UserModel(
      id: json['id'] as String? ?? '',
      fullName: json['full_name'] as String? ?? '',
      phoneNumber: json['phone_number'] as String? ?? '',
      email: json['email'] as String? ?? '',
      dateOfBirth: json['date_of_birth'] as String? ?? '',
      role: (json['role'] as String? ?? 'USER').toUpperCase(),
      isActive: json['is_active'] as bool? ?? true,
      createdAt: json['created_at'] as String?,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'full_name': fullName,
      'phone_number': phoneNumber,
      'email': email,
      'date_of_birth': dateOfBirth,
      'role': role,
      'is_active': isActive,
      'created_at': createdAt,
    };
  }
}
