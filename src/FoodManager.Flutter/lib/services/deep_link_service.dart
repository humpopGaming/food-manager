import 'package:app_links/app_links.dart';

/// Thin seam over the `app_links` plugin so `main.dart` can react to the Android
/// App Link `https://{api-domain}/alexa/linked` (redirect-exchange path,
/// contracts/app-to-app-linking.md) without pulling a platform channel into
/// widget tests. Tests subclass this via [DeepLinkService.forTest] and override
/// [uriLinkStream] / [getInitialLink].
class DeepLinkService {
  DeepLinkService() : _appLinks = AppLinks();

  /// Test-only: builds an instance with no real plugin behind it. Subclasses
  /// must override both members.
  DeepLinkService.forTest() : _appLinks = null;

  final AppLinks? _appLinks;

  /// Links delivered while the app is already running.
  Stream<Uri> get uriLinkStream => _appLinks!.uriLinkStream;

  /// The link that cold-started the app, if any.
  Future<Uri?> getInitialLink() => _appLinks!.getInitialLink();
}
