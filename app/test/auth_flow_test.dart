import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';
import 'package:app/data/datasources/auth_remote_datasource.dart';
import 'package:app/data/repositories/auth_repository.dart';
import 'package:app/features/auth/auth_controller.dart';
import 'package:app/features/auth/login_screen.dart';
import 'package:app/features/auth/register_screen.dart';
import 'package:app/features/home/home_controller.dart';
import 'package:app/features/route/route_controller.dart';
import 'package:app/features/navigation/main_navigation_shell.dart';
import 'package:app/features/profile/reviewer_portal_screen.dart';
import 'package:app/features/profile/profile_screen.dart';
import 'package:app/models/user_model.dart';

class MockHttpClient extends http.BaseClient {
  final Future<http.Response> Function(http.Request request) handler;

  MockHttpClient(this.handler);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final httpRequest = request as http.Request;
    final response = await handler(httpRequest);
    return http.StreamedResponse(
      Stream.value(response.bodyBytes),
      response.statusCode,
      headers: response.headers,
    );
  }
}

Widget createTestApp({
  required Widget child,
  AuthController? authController,
}) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<AuthController>(
        create: (_) => authController ?? AuthController(),
      ),
      ChangeNotifierProvider<HomeController>(
        create: (_) => HomeController(),
      ),
      ChangeNotifierProvider<RouteController>(
        create: (_) => RouteController(),
      ),
    ],
    child: MaterialApp(
      home: child,
    ),
  );
}

void main() {
  group('OptiRoad Authentication & Flutter Activities Tests', () {
    testWidgets('AUTH-02: Shared login screen renders email and password fields only',
        (WidgetTester tester) async {
      await tester.pumpWidget(createTestApp(child: const LoginScreen()));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('login_email_input')), findsOneWidget);
      expect(find.byKey(const Key('login_password_input')), findsOneWidget);
      expect(find.byKey(const Key('login_password_visibility_btn')), findsOneWidget);
      expect(find.byKey(const Key('login_submit_btn')), findsOneWidget);
      expect(find.byKey(const Key('login_register_link')), findsOneWidget);

      // Verify no extraneous fields exist on the login form
      expect(find.byKey(const Key('register_name_input')), findsNothing);
      expect(find.byKey(const Key('register_phone_input')), findsNothing);
      expect(find.byKey(const Key('register_dob_input')), findsNothing);
    });

    testWidgets('AUTH-03: Login validation rejects missing or invalid inputs',
        (WidgetTester tester) async {
      await tester.pumpWidget(createTestApp(child: const LoginScreen()));
      await tester.pumpAndSettle();

      // Submit empty form
      await tester.tap(find.byKey(const Key('login_submit_btn')));
      await tester.pumpAndSettle();

      expect(find.text('Email address is required'), findsOneWidget);
      expect(find.text('Password is required'), findsOneWidget);

      // Enter invalid email
      await tester.enterText(find.byKey(const Key('login_email_input')), 'not-an-email');
      await tester.tap(find.byKey(const Key('login_submit_btn')));
      await tester.pumpAndSettle();

      expect(find.text('Enter a valid email address'), findsOneWidget);
    });

    testWidgets('AUTH-04 & AUTH-05: Normal user login navigates to MainNavigationShell',
        (WidgetTester tester) async {
      final mockClient = MockHttpClient((request) async {
        if (request.url.path.endsWith('/auth/login')) {
          final body = jsonDecode(request.body);
          if (body['email'] == 'citizen@example.com' && body['password'] == 'secret123') {
            return http.Response(
              jsonEncode({
                'access_token': 'session_token_citizen_123',
                'token_type': 'bearer',
                'role': 'USER',
                'user': {
                  'id': 'user-uuid-1',
                  'full_name': 'Citizen Jane',
                  'phone_number': '+919876543210',
                  'email': 'citizen@example.com',
                  'date_of_birth': '1995-05-15',
                  'role': 'USER',
                  'is_active': true,
                }
              }),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
        }
        return http.Response('{"detail": "Not found"}', 404);
      });

      final authRepo = AuthRepository(
        remoteDataSource: AuthRemoteDataSource(client: mockClient),
      );
      final authController = AuthController(repository: authRepo);

      await tester.pumpWidget(createTestApp(
        child: const LoginScreen(),
        authController: authController,
      ));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const Key('login_email_input')), 'citizen@example.com');
      await tester.enterText(find.byKey(const Key('login_password_input')), 'secret123');
      await tester.tap(find.byKey(const Key('login_submit_btn')));
      await tester.pumpAndSettle();

      // Successfully navigated to normal user application shell
      expect(find.byType(MainNavigationShell), findsOneWidget);
      expect(authController.isAuthenticated, isTrue);
      expect(authController.isAdmin, isFalse);
    });

    testWidgets('AUTH-06: Administrator login navigates to ReviewerPortalScreen',
        (WidgetTester tester) async {
      final mockClient = MockHttpClient((request) async {
        if (request.url.path.endsWith('/auth/login')) {
          final body = jsonDecode(request.body);
          if (body['email'] == 'person1.admin@optiroad.com' && body['password'] == 'pass1234') {
            return http.Response(
              jsonEncode({
                'access_token': 'session_token_admin_999',
                'token_type': 'bearer',
                'role': 'ADMIN',
                'user': {
                  'id': 'admin-uuid-1',
                  'full_name': 'Administrator Person 1',
                  'phone_number': '+919876543210',
                  'email': 'person1.admin@optiroad.com',
                  'date_of_birth': '1990-01-01',
                  'role': 'ADMIN',
                  'is_active': true,
                }
              }),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
        }
        return http.Response('{"detail": "Not found"}', 404);
      });

      final authRepo = AuthRepository(
        remoteDataSource: AuthRemoteDataSource(client: mockClient),
      );
      final authController = AuthController(repository: authRepo);

      await tester.pumpWidget(createTestApp(
        child: const LoginScreen(),
        authController: authController,
      ));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const Key('login_email_input')), 'person1.admin@optiroad.com');
      await tester.enterText(find.byKey(const Key('login_password_input')), 'pass1234');
      await tester.tap(find.byKey(const Key('login_submit_btn')));
      await tester.pumpAndSettle();

      // Successfully navigated to reviewer portal
      expect(find.byType(ReviewerPortalScreen), findsOneWidget);
      expect(authController.isAuthenticated, isTrue);
      expect(authController.isAdmin, isTrue);
    });

    testWidgets('AUTH-07: Invalid credentials displays error banner',
        (WidgetTester tester) async {
      final mockClient = MockHttpClient((request) async {
        return http.Response(
          jsonEncode({'detail': 'Invalid email or password'}),
          401,
          headers: {'content-type': 'application/json'},
        );
      });

      final authRepo = AuthRepository(
        remoteDataSource: AuthRemoteDataSource(client: mockClient),
      );
      final authController = AuthController(repository: authRepo);

      await tester.pumpWidget(createTestApp(
        child: const LoginScreen(),
        authController: authController,
      ));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const Key('login_email_input')), 'wrong@example.com');
      await tester.enterText(find.byKey(const Key('login_password_input')), 'wrongpass');
      await tester.tap(find.byKey(const Key('login_submit_btn')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('login_error_banner')), findsOneWidget);
      expect(find.text('Invalid email or password'), findsOneWidget);
    });

    testWidgets('AUTH-11: Dedicated registration page displays all 6 required fields',
        (WidgetTester tester) async {
      await tester.pumpWidget(createTestApp(child: const RegisterScreen()));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('register_name_input')), findsOneWidget);
      expect(find.byKey(const Key('register_phone_input')), findsOneWidget);
      expect(find.byKey(const Key('register_email_input')), findsOneWidget);
      expect(find.byKey(const Key('register_dob_input')), findsOneWidget);
      expect(find.byKey(const Key('register_password_input')), findsOneWidget);
      expect(find.byKey(const Key('register_confirm_password_input')), findsOneWidget);
      expect(find.byKey(const Key('register_submit_btn')), findsOneWidget);
    });

    testWidgets('AUTH-12: Registration validation rejects empty or mismatched inputs',
        (WidgetTester tester) async {
      await tester.pumpWidget(createTestApp(child: const RegisterScreen()));
      await tester.pumpAndSettle();

      // Submit empty
      await tester.ensureVisible(find.byKey(const Key('register_submit_btn')));
      await tester.tap(find.byKey(const Key('register_submit_btn')));
      await tester.pumpAndSettle();

      expect(find.text('Full name is required'), findsOneWidget);
      expect(find.text('Phone number is required'), findsOneWidget);
      expect(find.text('Email address is required'), findsOneWidget);
      expect(find.text('Date of birth is required'), findsOneWidget);
      expect(find.text('Password is required'), findsOneWidget);

      // Enter mismatched passwords
      await tester.enterText(find.byKey(const Key('register_name_input')), 'Valid User');
      await tester.enterText(find.byKey(const Key('register_phone_input')), '+919876543210');
      await tester.enterText(find.byKey(const Key('register_email_input')), 'user@example.com');
      await tester.enterText(find.byKey(const Key('register_dob_input')), '1996-04-12');
      await tester.enterText(find.byKey(const Key('register_password_input')), 'password123');
      await tester.enterText(find.byKey(const Key('register_confirm_password_input')), 'differentpass');

      await tester.ensureVisible(find.byKey(const Key('register_submit_btn')));
      await tester.tap(find.byKey(const Key('register_submit_btn')));
      await tester.pumpAndSettle();

      expect(find.text('Passwords do not match'), findsOneWidget);
    });

    testWidgets('AUTH-13 & AUTH-15: Registration submits to backend and pops on success',
        (WidgetTester tester) async {
      final mockClient = MockHttpClient((request) async {
        if (request.url.path.endsWith('/auth/register')) {
          final body = jsonDecode(request.body);
          expect(body['full_name'], 'Shravani Jangale');
          expect(body['email'], 'shravani@optiroad.com');
          return http.Response(
            jsonEncode({
              'id': 'user-uuid-reg',
              'full_name': body['full_name'],
              'phone_number': body['phone_number'],
              'email': body['email'],
              'date_of_birth': body['date_of_birth'],
              'role': 'USER',
              'is_active': true,
            }),
            201,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('{"detail": "Not found"}', 404);
      });

      final authRepo = AuthRepository(
        remoteDataSource: AuthRemoteDataSource(client: mockClient),
      );
      final authController = AuthController(repository: authRepo);

      await tester.pumpWidget(createTestApp(
        child: const RegisterScreen(),
        authController: authController,
      ));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const Key('register_name_input')), 'Shravani Jangale');
      await tester.enterText(find.byKey(const Key('register_phone_input')), '+919876543210');
      await tester.enterText(find.byKey(const Key('register_email_input')), 'shravani@optiroad.com');
      await tester.enterText(find.byKey(const Key('register_dob_input')), '1998-10-28');
      await tester.enterText(find.byKey(const Key('register_password_input')), 'securepass123');
      await tester.enterText(find.byKey(const Key('register_confirm_password_input')), 'securepass123');

      await tester.ensureVisible(find.byKey(const Key('register_submit_btn')));
      await tester.tap(find.byKey(const Key('register_submit_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Account created successfully! Please sign in.'), findsOneWidget);
    });

    testWidgets('AUTH-09: ProfileScreen displays authenticated user and functional sign out',
        (WidgetTester tester) async {
      final authRepo = AuthRepository();
      authRepo.setSessionForTesting(
        token: 'test_token_123',
        user: const UserModel(
          id: 'test-user-id',
          fullName: 'Test Citizen',
          phoneNumber: '+919876543210',
          email: 'citizen@optiroad.com',
          dateOfBirth: '1994-06-12',
          role: 'USER',
        ),
      );
      final authController = AuthController(repository: authRepo);

      await tester.pumpWidget(createTestApp(
        child: const ProfileScreen(),
        authController: authController,
      ));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('profile_user_card')), findsOneWidget);
      expect(find.text('Test Citizen'), findsOneWidget);
      expect(find.text('citizen@optiroad.com'), findsOneWidget);
      expect(find.byKey(const Key('profile_logout_btn')), findsOneWidget);

      // Tap Sign Out
      await tester.tap(find.byKey(const Key('profile_logout_btn')));
      await tester.pumpAndSettle();

      expect(authController.isAuthenticated, isFalse);
    });

    testWidgets('UI-01 & UI-12: Small screen (320px) layout renders without overflow',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());
      addTearDown(() => tester.view.resetDevicePixelRatio());

      // 1. Verify Login screen on 320px screen
      await tester.pumpWidget(createTestApp(child: const LoginScreen()));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('login_submit_btn')), findsOneWidget);

      // 2. Verify Register screen on 320px screen
      await tester.pumpWidget(createTestApp(child: const RegisterScreen()));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('register_submit_btn')), findsOneWidget);
    });
  });
}
