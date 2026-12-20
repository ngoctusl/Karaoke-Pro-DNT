import 'package:google_sign_in/google_sign_in.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/models.dart';

class AuthService {
  static final AuthService instance = AuthService._();
  AuthService._();

  static const String kDriveAppDataScope =
      'https://www.googleapis.com/auth/drive.appdata';

  final GoogleSignIn _googleSignIn = GoogleSignIn(
    scopes: const ['email', 'profile', kDriveAppDataScope],
  );

  AppUser? _currentUser;
  AppUser? get currentUser => _currentUser;

  GoogleSignInAccount? get googleAccount => _googleSignIn.currentUser;

  Future<Map<String, String>?> getGoogleAuthHeaders() async {
    try {
      var account = _googleSignIn.currentUser;
      account ??= await _googleSignIn.signInSilently();
      if (account == null) return null;
      return await account.authHeaders;
    } catch (_) {
      return null;
    }
  }

  Future<AppUser?> restoreSession() async {
    try {
      final account = await _googleSignIn.signInSilently();
      if (account != null) {
        _currentUser = AppUser(
          displayName: account.displayName ?? account.email,
          email: account.email,
          photoUrl: account.photoUrl,
          isGoogleAccount: true,
        );
        return _currentUser;
      }
    } catch (_) {
      // Ignore silent sign-in failure if Google OAuth SHA-1 is not yet registered.
    }

    final prefs = await SharedPreferences.getInstance();
    final localEmail = prefs.getString('local_user_email');
    final localName = prefs.getString('local_user_name');
    if (localEmail != null && localEmail.isNotEmpty) {
      _currentUser = AppUser(
        displayName: localName ?? 'Quản lý Karaoke',
        email: localEmail,
        isGoogleAccount: false,
      );
      return _currentUser;
    }
    return null;
  }

  Future<AppUser?> signInWithGoogle() async {
    final account = await _googleSignIn.signIn();
    if (account == null) return null; // User cancelled

    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('local_user_email');
    await prefs.remove('local_user_name');

    _currentUser = AppUser(
      displayName: account.displayName ?? account.email,
      email: account.email,
      photoUrl: account.photoUrl,
      isGoogleAccount: true,
    );
    return _currentUser;
  }

  Future<AppUser> signInOfflineLocal({
    String displayName = 'Quản lý quán',
    String email = 'local@karaoke-dnt.vn',
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('local_user_name', displayName);
    await prefs.setString('local_user_email', email);
    _currentUser = AppUser(
      displayName: displayName,
      email: email,
      isGoogleAccount: false,
    );
    return _currentUser!;
  }

  Future<void> signOut() async {
    try {
      await _googleSignIn.signOut();
    } catch (_) {}
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('local_user_email');
    await prefs.remove('local_user_name');
    _currentUser = null;
  }
}
