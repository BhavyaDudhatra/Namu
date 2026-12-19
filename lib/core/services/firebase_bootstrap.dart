import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';

import '../../firebase_options.dart';

/// Lazily initializes Firebase only when the user opts into live sharing.
///
/// NAMU is offline by default: nothing here runs at startup unless a book is
/// shared. When no Firebase project has been configured yet (the placeholder
/// `firebase_options.dart`, or a missing `google-services.json`), this
/// reports "not configured" instead of failing, so the rest of the app is
/// completely unaffected.
class FirebaseBootstrap {
  FirebaseBootstrap._();

  static bool _attempted = false;
  static bool _available = false;

  static bool get isAvailable => _available;

  /// True when real Firebase options are present in this build.
  static bool get hasBeenConfigured {
    try {
      DefaultFirebaseOptions.currentPlatform;
      return true;
    } catch (_) {
      return Firebase.apps.isNotEmpty;
    }
  }

  static Future<bool> ensureInitialized() async {
    if (_attempted) return _available;
    _attempted = true;
    try {
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      );
      _available = true;
    } catch (_) {
      // Fall back to native configuration (google-services.json) if present.
      try {
        if (Firebase.apps.isEmpty) {
          await Firebase.initializeApp();
        }
        _available = Firebase.apps.isNotEmpty;
      } catch (_) {
        _available = false;
      }
    }
    return _available;
  }

  /// Signs in anonymously (no account, no password prompt on the owner's
  /// phone). Firestore rules only allow signed-in (anonymous) app users, and
  /// the book password — not the Firebase identity — protects the data,
  /// because every payload is encrypted with it. Returns false when Firebase
  /// is unavailable.
  ///
  /// On a cold start the first Firestore request can race ahead of the Auth
  /// token and be evaluated as anonymous, producing `permission-denied` even
  /// though sign-in succeeded. Force the token to exist and wait for the auth
  /// state to settle before reporting ready.
  static Future<bool> ensureSignedInAnonymously() async {
    if (!await ensureInitialized()) return false;
    try {
      var user = FirebaseAuth.instance.currentUser;
      user ??= (await FirebaseAuth.instance.signInAnonymously()).user;
      if (user == null) return false;
      final uid = user.uid;
      await user.getIdToken();
      await FirebaseAuth.instance
          .authStateChanges()
          .timeout(const Duration(seconds: 10))
          .firstWhere((current) => current?.uid == uid);
      return FirebaseAuth.instance.currentUser?.uid == uid;
    } catch (_) {
      return false;
    }
  }

  /// Test/reset helper: forget the cached attempt so a later retry can run.
  static void resetForTesting() {
    _attempted = false;
    _available = false;
  }
}
