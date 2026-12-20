import 'package:google_sign_in/google_sign_in.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/models.dart';

class AuthService {
  static final AuthService instance = AuthService._();
  AuthService._();

  static const String kDriveAppDataScope =
      'https://www.googleapis.com/auth/drive.appdata';

  static const String _prefEmail = 'cached_google_email';
  static const String _prefName = 'cached_google_name';
  static const String _prefPhoto = 'cached_google_photo';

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

  Future<void> _cacheGoogleUser(AppUser user) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefEmail, user.email);
    await prefs.setString(_prefName, user.displayName);
    if (user.photoUrl != null && user.photoUrl!.isNotEmpty) {
      await prefs.setString(_prefPhoto, user.photoUrl!);
    } else {
      await prefs.remove(_prefPhoto);
    }
  }

  /// Restores an authenticated Google session.
  /// If the device is temporarily offline, falls back to the last signed-in
  /// Google account profile cached on disk so the bar keeps operating offline.
  Future<AppUser?> restoreSession() async {
    try {
      final account = await _googleSignIn.signInSilently();
      if (account != null) {
        final user = AppUser(
          displayName: account.displayName ?? account.email,
          email: account.email,
          photoUrl: account.photoUrl,
          isGoogleAccount: true,
        );
        _currentUser = user;
        await _cacheGoogleUser(user);
        return user;
      }
    } catch (_) {
      // Device may be offline; fall through to cached Google profile below.
    }

    final prefs = await SharedPreferences.getInstance();
    // Clean up any legacy offline-mode keys from older versions
    await prefs.remove('local_user_email');
    await prefs.remove('local_user_name');

    final cachedEmail = prefs.getString(_prefEmail);
    if (cachedEmail != null && cachedEmail.isNotEmpty) {
      _currentUser = AppUser(
        displayName: prefs.getString(_prefName) ?? cachedEmail,
        email: cachedEmail,
        photoUrl: prefs.getString(_prefPhoto),
        isGoogleAccount: true,
      );
      return _currentUser;
    }
    return null;
  }

  Future<AppUser?> signInWithGoogle() async {
    final account = await _googleSignIn.signIn();
    if (account == null) return null; // User cancelled

    final user = AppUser(
      displayName: account.displayName ?? account.email,
      email: account.email,
      photoUrl: account.photoUrl,
      isGoogleAccount: true,
    );
    _currentUser = user;
    await _cacheGoogleUser(user);
    return user;
  }

  Future<void> signOut() async {
    try {
      await _googleSignIn.signOut();
    } catch (_) {}
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_prefEmail);
    await prefs.remove(_prefName);
    await prefs.remove(_prefPhoto);
    await prefs.remove('local_user_email');
    await prefs.remove('local_user_name');
    _currentUser = null;
  }
}
