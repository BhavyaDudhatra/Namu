import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;

/// Placeholder in the shape `flutterfire configure` generates.
///
/// NAMU deliberately does not ship anyone's Firebase keys. To make live
/// shared books work, run `flutterfire configure` once with your own Firebase
/// project — it replaces this file with real options — or the app simply
/// keeps running fully offline and the share UI explains the setup steps.
class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    throw UnsupportedError(
      'Firebase has not been configured for this build yet. '
      'Run `flutterfire configure` with your Firebase project, then rebuild.',
    );
  }
}
