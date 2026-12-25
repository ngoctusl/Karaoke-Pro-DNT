import 'package:flutter/material.dart';
import 'models/models.dart';
import 'screens/home_screen.dart';
import 'screens/login_screen.dart';
import 'services/auth_service.dart';
import 'services/database_service.dart';
import 'services/drive_sync_service.dart';
import 'services/settings_service.dart';
import 'services/update_service.dart';
import 'services/vip_service.dart';
import 'widgets/force_update_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SettingsService.instance.load();
  try {
    await UpdateService.instance.init();
  } catch (_) {}
  final restoredUser = await AuthService.instance.restoreSession();
  await DatabaseService.instance.switchAccount(restoredUser?.email);
  await VipService.instance.init();
  runApp(KaraokeProApp(initialUser: restoredUser));
}

class KaraokeProApp extends StatefulWidget {
  final AppUser? initialUser;

  const KaraokeProApp({super.key, this.initialUser});

  @override
  State<KaraokeProApp> createState() => _KaraokeProAppState();
}

class _KaraokeProAppState extends State<KaraokeProApp> with WidgetsBindingObserver {
  AppUser? _user;

  @override
  void initState() {
    super.initState();
    _user = widget.initialUser;
    WidgetsBinding.instance.addObserver(this);
    UpdateService.instance.startBackgroundPolling();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    UpdateService.instance.stopBackgroundPolling();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      UpdateService.instance.syncBackgroundDownloadOnResume().then((_) {
        UpdateService.instance.checkForUpdates(silent: true);
      });
      DriveSyncService.instance.syncWithDrive(silent: true);
      VipService.instance.refreshStatus(silent: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF4F46E5),
      brightness: Brightness.light,
      surface: Colors.white,
    );

    return MaterialApp(
      title: 'Karaoke Pro - DNT',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: scheme,
        scaffoldBackgroundColor: const Color(0xFFF5F7FB),
        appBarTheme: const AppBarTheme(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          scrolledUnderElevation: 0.5,
          foregroundColor: Color(0xFF111827),
        ),
        navigationBarTheme: NavigationBarThemeData(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          indicatorColor: const Color(0xFF4F46E5).withAlpha(28),
          height: 66,
          labelTextStyle: WidgetStateProperty.resolveWith((states) {
            final selected = states.contains(WidgetState.selected);
            return TextStyle(
              fontSize: 11,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected ? const Color(0xFF4F46E5) : const Color(0xFF6B7280),
            );
          }),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: const Color(0xFFF9FAFB),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: Color(0xFFD1D5DB)),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: Color(0xFFE5E7EB)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: Color(0xFF4F46E5), width: 1.5),
          ),
          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            side: const BorderSide(color: Color(0xFFD1D5DB)),
          ),
        ),
      ),
      home: ValueListenableBuilder<bool>(
        valueListenable: UpdateService.instance.isLocked,
        builder: (context, locked, _) {
          if (locked) {
            return const ForceUpdateScreen();
          }
          if (_user == null) {
            return LoginScreen(
              onLoggedIn: (u) async {
                await DriveSyncService.instance.resetForAccountSwitch();
                await DatabaseService.instance.switchAccount(u.email);
                await VipService.instance.init();
                if (!mounted) return;
                setState(() => _user = u);
              },
            );
          }
          return HomeScreen(
            key: ValueKey(_user!.email.toLowerCase()),
            onSignedOut: () async {
              await DriveSyncService.instance.resetForAccountSwitch();
              await DatabaseService.instance.closeDatabase();
              await VipService.instance.clearOnSignOut();
              if (!mounted) return;
              setState(() => _user = null);
            },
          );
        },
      ),
    );
  }
}
