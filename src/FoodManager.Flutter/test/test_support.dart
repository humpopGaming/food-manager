import 'dart:io';

import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

/// Redirects `path_provider` to a fresh temp directory for the duration of a
/// test, so repository tests don't touch the real app documents directory.
class FakePathProviderPlatform extends PathProviderPlatform {
  FakePathProviderPlatform(this.directory);

  final Directory directory;

  @override
  Future<String?> getApplicationDocumentsPath() async => directory.path;
}

Future<Directory> createTempDocumentsDir() async {
  final Directory dir = await Directory.systemTemp.createTemp('food_manager_test_');
  PathProviderPlatform.instance = FakePathProviderPlatform(dir);
  return dir;
}
