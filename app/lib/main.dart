import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:app/core/theme/app_theme.dart';
import 'package:app/core/theme/app_colors.dart';
import 'package:app/features/home/home_controller.dart';
import 'package:app/features/route/route_controller.dart';
import 'package:app/features/auth/auth_controller.dart';
import 'package:app/features/auth/login_screen.dart';
import 'package:app/core/config/backend_config.dart';
import 'package:app/features/navigation/main_navigation_shell.dart';
import 'package:app/features/profile/reviewer_portal_screen.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:sqflite/sqflite.dart' show databaseFactory;
import 'package:sqflite_common_ffi_web/sqflite_ffi_web.dart'
    show databaseFactoryFfiWeb;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Initialize SQLite for Chrome.
  if (kIsWeb) {
    databaseFactory = databaseFactoryFfiWeb;
  }

  // Select backend.
  BackendConfig.instance.resolveAndSelectBackend();

  runApp(const OptiRoadApp());
}

class OptiRoadApp extends StatelessWidget {
  final AuthController? authController;
  final Widget? home;

  const OptiRoadApp({
    Key? key,
    this.authController,
    this.home,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(
          create: (_) => authController ?? (AuthController()..checkSession()),
        ),
        ChangeNotifierProvider(create: (_) => HomeController()),
        ChangeNotifierProvider(create: (_) => RouteController()),
      ],
      child: MaterialApp(
        title: 'OptiRoad',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.lightTheme,
        home: home ?? const AuthGate(),
      ),
    );
  }
}

class AuthGate extends StatelessWidget {
  const AuthGate({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthController>();

    if (auth.status == AuthStatus.initial || auth.status == AuthStatus.loading) {
      return const Scaffold(
        backgroundColor: Colors.white,
        body: Center(
          child: CircularProgressIndicator(color: AppColors.primaryDark),
        ),
      );
    }

    if (auth.isAuthenticated) {
      if (auth.isAdmin) {
        return const ReviewerPortalScreen();
      }
      return const MainNavigationShell();
    }

    return const LoginScreen();
  }
}
