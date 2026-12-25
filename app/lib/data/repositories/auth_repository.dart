import 'dart:convert';
import 'package:app/data/datasources/auth_remote_datasource.dart';
import 'package:app/data/cache/database_helper.dart';
import 'package:app/models/user_model.dart';

class AuthRepository {
  final AuthRemoteDataSource remoteDataSource;
  final DatabaseHelper databaseHelper;

  String? _cachedToken;
  UserModel? _cachedUser;

  AuthRepository({
    AuthRemoteDataSource? remoteDataSource,
    DatabaseHelper? databaseHelper,
  })  : remoteDataSource = remoteDataSource ?? AuthRemoteDataSource(),
        databaseHelper = databaseHelper ?? DatabaseHelper.instance;

  String? get currentToken => _cachedToken;
  UserModel? get currentUser => _cachedUser;
  bool get isAuthenticated => _cachedToken != null && _cachedUser != null;
  bool get isAdmin => _cachedUser?.isAdmin ?? false;

  void setSessionForTesting({String? token, UserModel? user}) {
    _cachedToken = token;
    _cachedUser = user;
  }

  Future<UserModel> login({
    required String email,
    required String password,
  }) async {
    final res = await remoteDataSource.login(email: email, password: password);
    _cachedToken = res.accessToken;
    _cachedUser = res.user;

    try {
      await databaseHelper.saveSessionValue('access_token', res.accessToken);
      await databaseHelper.saveSessionValue('user_data', jsonEncode(res.user.toJson()));
    } catch (_) {}

    return res.user;
  }

  Future<UserModel> register({
    required String fullName,
    required String phoneNumber,
    required String email,
    required String dateOfBirth,
    required String password,
    required String confirmPassword,
  }) async {
    return await remoteDataSource.register(
      fullName: fullName,
      phoneNumber: phoneNumber,
      email: email,
      dateOfBirth: dateOfBirth,
      password: password,
      confirmPassword: confirmPassword,
    );
  }

  Future<UserModel?> restoreSession() async {
    try {
      final token = await databaseHelper.getSessionValue('access_token');
      if (token == null || token.isEmpty) {
        _cachedToken = null;
        _cachedUser = null;
        return null;
      }

      // Verify token with backend
      try {
        final user = await remoteDataSource.getMe(token);
        _cachedToken = token;
        _cachedUser = user;
        await databaseHelper.saveSessionValue('user_data', jsonEncode(user.toJson()));
        return user;
      } catch (e) {
        // Expired or revoked session
        await logout();
        return null;
      }
    } catch (_) {
      return null;
    }
  }

  Future<void> logout() async {
    final token = _cachedToken;
    _cachedToken = null;
    _cachedUser = null;

    try {
      await databaseHelper.deleteSessionValue('access_token');
      await databaseHelper.deleteSessionValue('user_data');
    } catch (_) {}

    if (token != null && token.isNotEmpty) {
      try {
        await remoteDataSource.logout(token);
      } catch (_) {}
    }
  }
}
