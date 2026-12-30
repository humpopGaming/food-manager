import 'dart:async';
import 'dart:io';

/// True for a failure that only means "no usable connection": normal on a phone, so it gets the
/// offline message and is never reported. The one definition; callers add their own types (e.g.
/// `MembershipOfflineException`) on top.
///
/// `dart:io` throws [HttpException] when a connection drops part-way through a response (#144, #149);
/// HTTP status codes arrive as the app's own `*RequestException` types, which are not connectivity.
bool isConnectivityFailure(Object error) =>
    error is SocketException || error is TimeoutException || error is HandshakeException || error is HttpException;
