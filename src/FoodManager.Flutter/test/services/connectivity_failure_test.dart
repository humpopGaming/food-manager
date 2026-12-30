import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/pages/recipe_widgets.dart';
import 'package:food_manager/services/connectivity_failure.dart';
import 'package:food_manager/services/error_reporting_service.dart';

/// #149: every "is this just no connection?" check must give the same answer.
void main() {
  final Map<String, Object> connectivity = <String, Object>{
    'SocketException': const SocketException('no route'),
    'TimeoutException': TimeoutException('slow'),
    'HandshakeException': const HandshakeException('bad handshake'),
    'HttpException': const HttpException('Connection closed while receiving data'),
  };

  for (final MapEntry<String, Object> e in connectivity.entries) {
    test('${e.key} is a connectivity failure everywhere', () {
      expect(isConnectivityFailure(e.value), isTrue);
      expect(ErrorReportingService.isExpectedConnectivityFailure(e.value), isTrue);
      expect(isOfflineError(e.value), isTrue);
    });
  }

  test('anything else is not', () {
    expect(isConnectivityFailure(StateError('bug')), isFalse);
    expect(isOfflineError(const FormatException('bad')), isFalse);
  });
}
