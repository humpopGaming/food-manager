import 'package:firebase_core/firebase_core.dart';

/// Firebase's Android config for this build, baked in by the release pipeline
/// (`--dart-define=FIREBASE_*`, read from the same google-services.json the Android build uses).
/// Not secret — they identify the app to Firebase and ship in every APK's resources anyway.
/// Empty for local builds, which then keep relying on the Android resources alone.
FirebaseOptions? get bakedInFirebaseOptions => firebaseFallbackOptions(
      apiKey: const String.fromEnvironment('FIREBASE_API_KEY'),
      appId: const String.fromEnvironment('FIREBASE_APP_ID'),
      messagingSenderId: const String.fromEnvironment('FIREBASE_MESSAGING_SENDER_ID'),
      projectId: const String.fromEnvironment('FIREBASE_PROJECT_ID'),
    );

/// The fallback options, or null unless every value was supplied (half a config is worse than none).
FirebaseOptions? firebaseFallbackOptions({
  required String apiKey,
  required String appId,
  required String messagingSenderId,
  required String projectId,
}) {
  if (apiKey.isEmpty || appId.isEmpty || messagingSenderId.isEmpty || projectId.isEmpty) return null;
  return FirebaseOptions(apiKey: apiKey, appId: appId, messagingSenderId: messagingSenderId, projectId: projectId);
}

/// Initialises Firebase from the Android resources the google-services plugin generates; on devices
/// where that lookup fails ("Failed to load FirebaseOptions from resource" — seen on OnePlus and
/// Huawei devices running the same build that works on a Pixel), retries once with [fallback].
/// [onDefaultFailed] receives the first failure when a fallback is about to be tried, so it is still
/// reported even if the fallback rescues it. Throws the original failure when there is no fallback
/// (the caller reports that one), or the fallback's own when that also fails.
Future<void> initialiseFirebase({
  required Future<void> Function() initDefault,
  required Future<void> Function(FirebaseOptions options) initWithOptions,
  required FirebaseOptions? fallback,
  void Function(Object error, StackTrace stackTrace)? onDefaultFailed,
}) async {
  try {
    await initDefault();
  } catch (error, stackTrace) {
    if (fallback == null) rethrow;
    onDefaultFailed?.call(error, stackTrace);
    await initWithOptions(fallback);
  }
}
