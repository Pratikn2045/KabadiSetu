import 'package:flutter/material.dart';
import 'core/constants/app_strings.dart';
import 'core/theme/app_theme.dart';
import 'providers/notification_provider.dart';
import 'screens/splash/splash_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  NotificationProvider.instance.bindToAuthSession();
  runApp(const KabadiSetuApp());
}

/// Root Application Widget for KabadiSetu.
class KabadiSetuApp extends StatelessWidget {
  const KabadiSetuApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: AppStrings.appName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      builder: (context, child) {
        final adaptiveTheme = AppTheme.themeForContext(context);
        return Theme(
          data: adaptiveTheme,
          child: child ?? const SizedBox.shrink(),
        );
      },
      home: const SplashScreen(),
    );
  }
}
