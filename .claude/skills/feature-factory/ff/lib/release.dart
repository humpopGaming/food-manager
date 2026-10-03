import 'changes.dart';
import 'config.dart';
import 'dev_runs.dart';
import 'git.dart';
import 'github.dart';

String _short(String sha) => sha.length > 7 ? sha.substring(0, 7) : sha;

class DevRunStatus {
  /// ready | watch | waiting | failed | nothing-to-release
  final String state;
  final String reason;
  final int? build;
  final String? sha;
  final String? runUrl;
  final int? runId;
  DevRunStatus(this.state, this.reason, {this.build, this.sha, this.runUrl, this.runId});

  Map<String, Object?> toJson() =>
      {'state': state, 'reason': reason, 'build': build, 'sha': sha, 'runUrl': runUrl, 'runId': runId};
}

/// Finds the dev build that contains [mergeSha] (research R12). Dev is
/// whatever the latest dev-workflow run on `main` deployed, so a later build
/// that includes the merge is the one to test.
Future<DevRunStatus> checkDevRun(
    {required GitHub gh, required Git git, required FactoryConfig config, required String mergeSha}) async {
  await git.fetch();
  final latest = (await gh.workflowRuns(config.devWorkflow, branch: 'main', limit: 1)).firstOrNull;
  if (latest != null && await git.isAncestor(mergeSha, latest.headSha)) {
    final build = config.buildNumberOffset + latest.number;
    if (latest.inProgress) {
      return DevRunStatus('watch', '${config.devWorkflow} is deploying build $build now',
          build: build, sha: latest.headSha, runUrl: latest.url, runId: latest.id);
    }
    if (!latest.succeeded) {
      return DevRunStatus('failed',
          'Deploy to Dev failed for build $build (${latest.conclusion}), so dev may be half-deployed',
          build: build, sha: latest.headSha, runUrl: latest.url, runId: latest.id);
    }
    return DevRunStatus('ready', 'dev runs build $build (commit ${_short(latest.headSha)})',
        build: build, sha: latest.headSha, runUrl: latest.url, runId: latest.id);
  }
  if (docsOnly(await git.filesInCommit(mergeSha), config.devIgnoredPaths)) {
    return DevRunStatus('nothing-to-release',
        'the merge only changed files the dev workflow ignores (${config.devIgnoredPaths.join(', ')}), so there is no dev build to test');
  }
  return DevRunStatus('waiting', '${config.devWorkflow} has not started for commit ${_short(mergeSha)} yet');
}

class HandoffPr {
  final int number;
  final String title;
  final String branch;
  HandoffPr(this.number, this.title, this.branch);
  Map<String, Object?> toJson() => {'number': number, 'title': title, 'branch': branch};
}

class Handoff {
  final bool ready;
  final String reason;
  final int build;
  final String sha;
  final List<HandoffPr> prs;
  final String? lastProdTag;
  final String? command;
  Handoff(this.ready, this.reason, this.build, this.sha, this.prs, this.lastProdTag, this.command);

  Map<String, Object?> toJson() => {
        'ready': ready, 'reason': reason, 'build': build, 'sha': sha,
        'prs': [...prs.map((p) => p.toJson())], 'lastProdTag': lastProdTag, 'command': command,
      };
}

final _prodTag = RegExp(r'\+(\d+)$');

/// Whether build [build] can be handed to the maintainer for Promote to Prod
/// (research R13): dev must still run it, it must have passed the full device
/// suite, and the handoff lists every PR it ships since the last prod release.
Future<Handoff> checkHandoff({required GitHub gh, required Git git, required FactoryConfig config,
    required DevRuns devRuns, required int build, required String sha}) async {
  final latest = (await gh.workflowRuns(config.devWorkflow, branch: 'main', limit: 1)).firstOrNull;
  final devBuild = latest == null ? null : config.buildNumberOffset + latest.number;

  final tags = [
    for (final r in await gh.releases())
      if (_prodTag.firstMatch(r.tag) case final m?) (tag: r.tag, build: int.parse(m.group(1)!)),
  ]..sort((a, b) => b.build.compareTo(a.build));
  final lastTag = tags.firstOrNull?.tag;
  final lastSha = lastTag == null ? null : await git.tagCommit(lastTag);

  final prs = <HandoffPr>[];
  for (final p in await gh.mergedPrs()) {
    final m = p.mergeSha;
    if (m == null || !await git.isAncestor(m, sha)) continue;
    if (lastSha != null && await git.isAncestor(m, lastSha)) continue;
    prs.add(HandoffPr(p.number, p.title, p.branch));
  }

  Handoff notReady(String why) => Handoff(false, why, build, sha, prs, lastTag, null);
  if (devBuild != build) {
    return notReady(devBuild == null
        ? 'no ${config.devWorkflow} run found on main'
        : 'dev is now on build $devBuild, not $build — test build $devBuild instead');
  }
  final result = devRuns.forBuild(build);
  if (result == null || result.sha != sha) return notReady('build $build has not been through the device suites yet');
  if (!result.passed) return notReady('build $build failed the device suites');
  return Handoff(true, 'build $build passed the full device suite on dev', build, sha, prs, lastTag,
      'gh workflow run ${config.prodWorkflow} -f build_number=$build -f emulator_suites_passed=true');
}
