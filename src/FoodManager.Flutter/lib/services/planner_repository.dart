import 'dart:async';
import 'dart:io';

import '../models/meal_plan.dart';
import 'error_reporting_service.dart';
import 'recipe_api_client.dart';

/// The planner as last read from the account, and the revision it was at.
class PlannerSnapshot {
  const PlannerSnapshot(this.document, this.revision);

  final PlannerDocument document;
  final int revision;
}

/// Another device saved the planner first, so this save was refused and changed nothing.
class PlannerConflict implements Exception {
  const PlannerConflict(this.currentRevision);

  final int currentRevision;

  @override
  String toString() => 'PlannerConflict($currentRevision)';
}

/// The planner needs a signed-in account (the session was missing or has ended).
class PlannerSignInRequired implements Exception {
  const PlannerSignInRequired();

  @override
  String toString() => 'PlannerSignInRequired';
}

/// The planner cannot be reached right now (no connection, a timeout, a server error). Premium features
/// are online features: the UI answers this with a plain message and Retry, never a broken screen.
class PlannerUnavailable implements Exception {
  const PlannerUnavailable();

  @override
  String toString() => 'PlannerUnavailable';
}

/// Where the meal planner is kept: on the user's account.
abstract class PlannerRepository {
  /// The saved planner (an empty one at revision 0 when nothing is saved yet). Throws
  /// [PlannerSignInRequired] or [PlannerUnavailable].
  Future<PlannerSnapshot> load();

  /// Saves [document], which was edited from revision [baseRevision]; returns the new revision. Throws
  /// [PlannerConflict], [PlannerSignInRequired] or [PlannerUnavailable], and then changes nothing.
  Future<int> save(PlannerDocument document, int baseRevision);
}

/// The planner on the server (`GET`/`PUT /users/me/planner`).
class HttpPlannerRepository implements PlannerRepository {
  HttpPlannerRepository({
    required RecipeApiClient client,
    required Future<String?> Function() sessionToken,
    ErrorReporter? onError,
  })  : _client = client,
        _sessionToken = sessionToken,
        _onError = onError;

  final RecipeApiClient _client;
  final Future<String?> Function() _sessionToken;
  final ErrorReporter? _onError;

  @override
  Future<PlannerSnapshot> load() async {
    final Object? json = await _send('GET', '/users/me/planner', 'planner.load');
    try {
      final Map<Object?, Object?> map = (json as Map<Object?, Object?>?) ?? const <Object?, Object?>{};
      return PlannerSnapshot(PlannerDocument.fromJson(map['document']), (map['revision'] as num?)?.toInt() ?? 0);
    } catch (error, stack) {
      _onError?.call(error, stack, 'planner.load.parse');
      throw const PlannerUnavailable();
    }
  }

  @override
  Future<int> save(PlannerDocument document, int baseRevision) async {
    final Object? json = await _send(
      'PUT',
      '/users/me/planner',
      'planner.save',
      body: <String, Object?>{'document': document.toJson(), 'baseRevision': baseRevision},
    );
    return ((json as Map<Object?, Object?>?)?['revision'] as num?)?.toInt() ?? baseRevision + 1;
  }

  Future<Object?> _send(String method, String path, String area, {Object? body}) async {
    final String? token = await _sessionToken();
    if (token == null || token.isEmpty) throw const PlannerSignInRequired();
    try {
      return await _client.send(method, path, body: body, bearer: token);
    } on RecipeApiException catch (e) {
      if (e.statusCode == 401) throw const PlannerSignInRequired();
      if (e.statusCode == 409) {
        throw PlannerConflict(await _currentRevision());
      }
      _onError?.call(e, StackTrace.current, area);
      throw const PlannerUnavailable();
    } on SocketException {
      throw const PlannerUnavailable();
    } on TimeoutException {
      throw const PlannerUnavailable();
    } on HttpException {
      throw const PlannerUnavailable();
    } on HandshakeException catch (e, st) {
      _onError?.call(e, st, area);
      throw const PlannerUnavailable();
    } on FormatException catch (e, st) {
      _onError?.call(e, st, '$area.parse');
      throw const PlannerUnavailable();
    }
  }

  /// After a refused save: where the planner is now, so the caller can read it again. Falls back to 0
  /// if that cannot be read; the caller reloads anyway.
  Future<int> _currentRevision() async {
    try {
      return (await load()).revision;
    } catch (_) {
      return 0;
    }
  }
}

/// Keeps the planner in memory only. The test double for pages and `AppServices`; it behaves like the
/// server, including refusing a stale save.
class InMemoryPlannerRepository implements PlannerRepository {
  PlannerDocument _document = const PlannerDocument();
  int _revision = 0;

  /// While set, [load] and [save] throw it (use [PlannerUnavailable] or [PlannerSignInRequired]).
  Object? failWith;

  int loads = 0;
  int saves = 0;

  /// Pretends another device saved: the next save is refused with a conflict.
  void saveElsewhere(PlannerDocument document) {
    _document = document;
    _revision++;
  }

  @override
  Future<PlannerSnapshot> load() async {
    loads++;
    if (failWith != null) throw failWith!;
    return PlannerSnapshot(PlannerDocument.fromJson(_document.toJson()), _revision);
  }

  @override
  Future<int> save(PlannerDocument document, int baseRevision) async {
    if (failWith != null) throw failWith!;
    if (baseRevision != _revision) throw PlannerConflict(_revision);
    saves++;
    _document = PlannerDocument.fromJson(document.toJson());
    return ++_revision;
  }
}
