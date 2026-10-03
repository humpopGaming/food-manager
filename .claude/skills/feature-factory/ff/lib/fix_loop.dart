import 'run_state.dart';

const triageCategories = {'fix-now', 'out-of-scope', 'false-positive'};

class FindingsError implements Exception {
  final String message;
  FindingsError(this.message);
  @override
  String toString() => message;
}

String _normalise(String summary) => summary
    .toLowerCase()
    .replaceAll(RegExp(r'\blines?\s+\d+(\s*[-–]\s*\d+)?'), '')
    .replaceAll(RegExp(r':\d+(:\d+)?'), '')
    .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
    .trim();

/// FNV-1a 64-bit over (source, rule, file, normalised summary). Line numbers
/// are left out because fixes move them (research R7).
String fingerprint(String source, String? rule, String? file, String summary) {
  var h = 0xcbf29ce484222325;
  for (final unit in '$source|${rule ?? ''}|${file ?? ''}|${_normalise(summary)}'.codeUnits) {
    h ^= unit;
    h *= 0x100000001b3;
  }
  return h.toUnsigned(64).toRadixString(16).padLeft(16, '0');
}

class FindingsOutcome {
  final int round;
  final List<Finding> fixNow;
  final List<Finding> stalled;
  final bool capped;
  FindingsOutcome(this.round, this.fixNow, this.stalled, this.capped);

  Map<String, Object?> toJson() => {
        'round': round,
        'fixNow': [...fixNow.map((f) => f.toJson())],
        'stalled': [...stalled.map((f) => f.toJson())],
        'capped': capped,
      };
}

/// Merges one round's triaged findings into [loop] and applies the stall rule
/// and the cap (FR-010). Validates everything before changing anything.
FindingsOutcome addFindings(FixLoop loop, List<Map<String, Object?>> items,
    {required int cap, required int stallRounds}) {
  final round = loop.round;
  if (round < 1) throw FindingsError('no fix round started — run ff round first');
  final known = {for (final f in loop.findings) f.fingerprint};

  final parsed = <(String, Map<String, Object?>)>[];
  for (final (i, it) in items.indexed) {
    String need(String k) {
      final v = it[k];
      if (v is! String || v.trim().isEmpty) throw FindingsError('finding $i: $k is required');
      return v;
    }

    final source = need('source');
    need('severity');
    final summary = need('summary');
    final triage = need('triage');
    if (!triageCategories.contains(triage)) {
      throw FindingsError('finding $i: triage must be one of ${triageCategories.join(', ')}, not "$triage"');
    }
    if (source == 'tests' && triage != 'fix-now') {
      throw FindingsError('finding $i: a failing test is always fix-now — it is never out of scope or a false positive');
    }
    if (triage == 'out-of-scope' && (it['followUp'] as String?)?.trim().isEmpty != false) {
      throw FindingsError('finding $i: out-of-scope needs followUp (an issue URL or the release checklist)');
    }
    if (triage == 'false-positive' && (it['triageReason'] as String?)?.trim().isEmpty != false) {
      throw FindingsError('finding $i: false-positive needs triageReason');
    }
    final sameAs = it['sameAs'] as String?;
    if (sameAs != null && !known.contains(sameAs)) {
      throw FindingsError('finding $i: sameAs "$sameAs" is not a known finding');
    }
    parsed.add((sameAs ?? fingerprint(source, it['rule'] as String?, it['file'] as String?, summary), it));
  }

  for (final (fp, it) in parsed) {
    final existing = loop.findings.where((f) => f.fingerprint == fp).firstOrNull;
    if (existing == null) {
      loop.findings.add(Finding(
        fingerprint: fp,
        source: it['source'] as String,
        severity: it['severity'] as String,
        summary: it['summary'] as String,
        file: it['file'] as String?,
        triage: it['triage'] as String,
        triageReason: it['triageReason'] as String?,
        followUp: it['followUp'] as String?,
        seenInRounds: [round],
      ));
    } else {
      if (!existing.seenInRounds.contains(round)) existing.seenInRounds.add(round);
      existing
        ..summary = it['summary'] as String
        ..severity = it['severity'] as String
        ..triage = it['triage'] as String
        ..triageReason = it['triageReason'] as String? ?? existing.triageReason
        ..followUp = it['followUp'] as String? ?? existing.followUp;
    }
  }
  return outcomeOf(loop, cap: cap, stallRounds: stallRounds);
}

/// The fix-now findings seen this round, which of them stalled, and whether the cap is hit.
FindingsOutcome outcomeOf(FixLoop loop, {required int cap, required int stallRounds}) {
  final current = [
    for (final f in loop.findings)
      if (f.triage == 'fix-now' && f.seenInRounds.contains(loop.round)) f,
  ];
  return FindingsOutcome(
    loop.round,
    current,
    [for (final f in current) if (f.seenInRounds.length >= stallRounds) f],
    loop.round >= cap && current.isNotEmpty,
  );
}
