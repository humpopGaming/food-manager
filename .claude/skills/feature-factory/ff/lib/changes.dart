import 'config.dart';

/// What a diff touches, for choosing unit commands and the Gate 3 callouts.
/// It never decides which device suites run: every suite always runs.
class Changes {
  final List<String> files;
  final bool backendChanged;
  final bool infraChanged;
  final List<String> affectedAreas;
  final List<CommandSpec> unitCommands;
  Changes(this.files, this.backendChanged, this.infraChanged, this.affectedAreas, this.unitCommands);

  Map<String, Object?> toJson() => {
        'files': files.length,
        'backendChanged': backendChanged,
        'infraChanged': infraChanged,
        'affectedAreas': affectedAreas,
        'unitCommands': [for (final u in unitCommands) {'run': u.run, 'cwd': u.cwd}],
      };
}

/// A config path entry matches the file itself, or everything under it when
/// it ends with `/`.
bool pathMatches(String entry, String file) => entry.endsWith('/') ? file.startsWith(entry) : file == entry;

bool _matchesAny(Iterable<String> entries, String file, String flutterDir) => entries.any(
    (e) => pathMatches(e, file) || pathMatches('$flutterDir/$e', file));

Changes computeChanges(FactoryConfig c, List<String> files) {
  bool touches(List<String> entries) => files.any((f) => _matchesAny(entries, f, c.flutterDir));
  return Changes(
    files,
    touches(c.backendPaths),
    touches(c.infraPaths),
    [for (final e in c.deviceRequiredWhenChanged) if (files.any((f) => _matchesAny([e], f, c.flutterDir))) e],
    [for (final u in c.unitTests) if (u.whenChanged.isEmpty || touches(u.whenChanged)) u],
  );
}

/// GitHub Actions path glob: `**` crosses folders, `*` and `?` do not.
RegExp _glob(String pattern) {
  final b = StringBuffer('^');
  for (var i = 0; i < pattern.length; i++) {
    final ch = pattern[i];
    if (ch == '*' && i + 1 < pattern.length && pattern[i + 1] == '*') {
      b.write('.*');
      i++;
    } else if (ch == '*') {
      b.write('[^/]*');
    } else if (ch == '?') {
      b.write('[^/]');
    } else {
      b.write(RegExp.escape(ch));
    }
  }
  return RegExp('${b.toString()}\$');
}

/// True when every file is ignored by the dev workflow, so a merge of them
/// produces no dev build.
bool docsOnly(List<String> files, List<String> ignoredPatterns) {
  if (files.isEmpty) return false;
  final globs = ignoredPatterns.map(_glob).toList();
  return files.every((f) => globs.any((g) => g.hasMatch(f)));
}
