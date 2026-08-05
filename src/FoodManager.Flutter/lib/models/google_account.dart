/// The cached signed-in Google identity (spec 007). The ID token itself is
/// never cached here — it's fetched fresh from the `google_sign_in` plugin's
/// own managed state whenever a server call needs one.
class GoogleAccount {
  const GoogleAccount({required this.email, required this.name});

  final String email;
  final String name;
}
