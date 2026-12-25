import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:app/core/config/backend_config.dart';
import 'package:app/core/constants/api_constants.dart';
import 'package:app/models/user_model.dart';

class AuthException implements Exception {
  final String message;
  final int? statusCode;

  AuthException(this.message, {this.statusCode});

  @override
  String toString() => message;
}

class AuthResponseModel {
  final String accessToken;
  final String tokenType;
  final String role;
  final UserModel user;

  const AuthResponseModel({
    required this.accessToken,
    required this.tokenType,
    required this.role,
    required this.user,
  });

  factory AuthResponseModel.fromJson(Map<String, dynamic> json) {
    return AuthResponseModel(
      accessToken: json['access_token'] as String? ?? '',
      tokenType: json['token_type'] as String? ?? 'bearer',
      role: (json['role'] as String? ?? 'USER').toUpperCase(),
      user: UserModel.fromJson(json['user'] as Map<String, dynamic>? ?? {}),
    );
  }
}

class AuthRemoteDataSource {
  final http.Client client;

  AuthRemoteDataSource({http.Client? client}) : client = client ?? http.Client();

  String _parseErrorMessage(String responseBody, int statusCode) {
    try {
      final decoded = jsonDecode(responseBody);
      if (decoded is Map<String, dynamic>) {
        if (decoded['detail'] != null) {
          final detail = decoded['detail'];
          if (detail is String) return detail;
          if (detail is List && detail.isNotEmpty) {
            final first = detail.first;
            if (first is Map && first['msg'] != null) {
              return first['msg'].toString();
            }
          }
          return detail.toString();
        }
      }
    } catch (_) {}
    return 'Authentication request failed ($statusCode)';
  }

  Future<AuthResponseModel> login({
    required String email,
    required String password,
  }) async {
    final payload = {
      'email': email.trim(),
      'password': password,
    };

    final response = await BackendConfig.instance.executeWithFallback(
      (activeBaseUrl) => client.post(
        Uri.parse('$activeBaseUrl${ApiConstants.authLogin}'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode(payload),
      ),
    );

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return AuthResponseModel.fromJson(data);
    } else {
      throw AuthException(
        _parseErrorMessage(response.body, response.statusCode),
        statusCode: response.statusCode,
      );
    }
  }

  Future<UserModel> register({
    required String fullName,
    required String phoneNumber,
    required String email,
    required String dateOfBirth,
    required String password,
    required String confirmPassword,
  }) async {
    final payload = {
      'full_name': fullName.trim(),
      'phone_number': phoneNumber.trim(),
      'email': email.trim().toLowerCase(),
      'date_of_birth': dateOfBirth.trim(),
      'password': password,
      'confirm_password': confirmPassword,
    };

    final response = await BackendConfig.instance.executeWithFallback(
      (activeBaseUrl) => client.post(
        Uri.parse('$activeBaseUrl${ApiConstants.authRegister}'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode(payload),
      ),
    );

    if (response.statusCode == 201) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return UserModel.fromJson(data);
    } else {
      throw AuthException(
        _parseErrorMessage(response.body, response.statusCode),
        statusCode: response.statusCode,
      );
    }
  }

  Future<UserModel> getMe(String token) async {
    final response = await BackendConfig.instance.executeWithFallback(
      (activeBaseUrl) => client.get(
        Uri.parse('$activeBaseUrl${ApiConstants.authMe}'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
      ),
    );

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return UserModel.fromJson(data);
    } else {
      throw AuthException(
        _parseErrorMessage(response.body, response.statusCode),
        statusCode: response.statusCode,
      );
    }
  }

  Future<void> logout(String token) async {
    try {
      await BackendConfig.instance.executeWithFallback(
        (activeBaseUrl) => client.post(
          Uri.parse('$activeBaseUrl${ApiConstants.authLogout}'),
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $token',
          },
        ),
      );
    } catch (_) {
      // Best-effort logout; client should clear state regardless
    }
  }
}
