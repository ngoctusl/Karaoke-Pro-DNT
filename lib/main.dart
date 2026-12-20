import 'package:flutter/material.dart';
import 'models/models.dart';
import 'screens/home_screen.dart';
import 'screens/login_screen.dart';
import 'services/auth_service.dart';
import 'services/database_service.dart';
import 'services/settings_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SettingsService.instance.load();
  await DatabaseService.instance.database;
  final restoredUser = await AuthService.instance.restoreSession();
  runApp(KaraokeProApp(initialUser: restoredUser));
}

class KaraokeProApp extends StatefulWidget {
  final AppUser? initialUser;

  const KaraokeProApp({super.key, this.initialUser});

  @override
  State<KaraokeProApp> createState() => _KaraokeProAppState();
}

class _KaraokeProAppState extends State<KaraokeProApp> {
  AppUser? _user;

  @override
  void initState() {
    super.initState();
    _user = widget.initialUser;
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Karaoke Pro - DNT',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF5E35B1),
          brightness: Brightness.light,
        ),
      ),
      home: _user == null
          ? LoginScreen(
              onLoggedIn: (u) => setState(() => _user = u),
            )
          : HomeScreen(
              onSignedOut: () => setState(() => _user = null),
            ),
    );
  }
}
