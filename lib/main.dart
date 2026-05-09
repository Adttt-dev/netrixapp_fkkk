// lib/main.dart
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'models.dart';
import 'api_service.dart';
import 'ws_service.dart';
import 'main_screen.dart';
import 'login_screen.dart';

const String BASE_URL = 'http://43.134.191.180:8000';

// ── App Color Constants ──────────────────────────────────
class AppColors {
  static const Color primary = Color(0xFFF5A623);        // Professional golden yellow
  static const Color primaryDark = Color(0xFFD48E0A);    // Deeper amber/gold
  static const Color primaryLight = Color(0xFFFFF8E7);   // Very light warm cream
  static const Color accent = Color(0xFF2D3436);         // Dark charcoal accent
  static const Color background = Color(0xFFFAFAFA);     // Clean light gray
  static const Color surface = Colors.white;
  static const Color cardBg = Colors.white;
  static const Color textPrimary = Color(0xFF2D3436);
  static const Color textSecondary = Color(0xFF636E72);
  static const Color border = Color(0xFFE8E8E8);
  static const Color divider = Color(0xFFF5F5F5);
  static const Color inputBg = Color(0xFFFAFAFA);
  static const Color success = Color(0xFF27AE60);
  static const Color error = Color(0xFFE74C3C);
  static const Color warning = Color(0xFFF39C12);
  static const Color info = Color(0xFF2980B9);
  static const Color adminBadge = Color(0xFFD48E0A);
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Firebase.initializeApp(
    options: const FirebaseOptions(
      apiKey: 'AIzaSyAKCKNyzphyQLsGD9_Yhz0awQeQC1ZmmTo',
      appId: '1:862177709543:android:a72eae4264b19231f7c142',
      messagingSenderId: '862177709543',
      projectId: 'netrix-pkl1212',
      storageBucket: 'netrix-pkl1212.firebasestorage.app',
    ),
  );

  final prefs = await SharedPreferences.getInstance();
  final savedUrl = prefs.getString('base_url') ?? BASE_URL;
  final savedToken = prefs.getString('access_token');

  final state = AppState();
  final api = ApiService(savedUrl);
  final ws = WsService(state);

  try {
    ws.init(savedUrl);
  } catch (e) {
    debugPrint('[main] WS init error: $e');
  }

  if (savedToken != null) {
    try {
      final user = await api.getMe(savedToken);
      state.currentUser = user;
      state.accessToken = savedToken;
      state.mqttOk = true;
    } catch (e) {
      debugPrint('[main] Token invalid: $e');
      await prefs.remove('access_token');
    }
  }

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: state),
        Provider.value(value: api),
        Provider.value(value: ws),
      ],
      child: const SmartCaneApp(),
    ),
  );
}

class SmartCaneApp extends StatelessWidget {
  const SmartCaneApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Smart Cane',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: AppColors.primary,
          primary: AppColors.primary,
          secondary: AppColors.accent,
          surface: AppColors.surface,
          brightness: Brightness.light,
        ),
        useMaterial3: true,
        fontFamily: 'Roboto',
        scaffoldBackgroundColor: AppColors.background,
        appBarTheme: const AppBarTheme(
          backgroundColor: Colors.white,
          foregroundColor: AppColors.textPrimary,
          elevation: 0,
          shadowColor: Colors.transparent,
          surfaceTintColor: Colors.transparent,
        ),
        tabBarTheme: const TabBarThemeData(
          indicator: UnderlineTabIndicator(
            borderSide: BorderSide(color: AppColors.primary, width: 2.5),
          ),
        ),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.primary,
            foregroundColor: Colors.white,
            elevation: 0,
            shadowColor: Colors.transparent,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 18),
          ),
        ),
        cardTheme: CardThemeData(
          elevation: 0,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          color: Colors.white,
        ),
        drawerTheme: const DrawerThemeData(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
        ),
      ),
      initialRoute: '/',
      routes: {
        '/': (context) => Consumer<AppState>(
              builder: (context, state, _) =>
                  state.currentUser != null ? const MainScreen() : const LoginScreen(),
            ),
        '/main': (context) => const MainScreen(),
        '/login': (context) => const LoginScreen(),
      },
    );
  }
}
