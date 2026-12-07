"""Release an already-uploaded prod build to Play open testing or production.

Used by .github/workflows/release-to-play.yml. Nothing is built or uploaded here: the build is the
one "Promote to Prod" put on Play, named by its version code. Dev and prod share one package, so the
code's last digit says which is which: dev ends in 0, prod ends in 1. Only prod can be released.

Env: SA_JSON, PLAY_PACKAGE, BUILD_NUMBER, TARGET, STATUS, ROLLOUT_PERCENT, NOTES_FILE.
"""
import json
import os
import sys

# Open testing also replaces the closed track, so closed testers move onto the public build.
TARGETS = {'open-testing': ['beta', 'alpha'], 'production': ['production']}
STATUSES = ('completed', 'draft')


class ReleaseError(Exception):
    pass


def plan(build_number, target, status, rollout_percent, notes):
    """Returns [(track, release)] for the Play edit, or raises ReleaseError."""
    if not build_number.isdigit() or not build_number.endswith('1'):
        raise ReleaseError(
            f"'{build_number}' is not a prod build number: a prod build ends in 1 (a dev build ends "
            "in 0). Use the number in the GitHub release that Promote to Prod created.")
    if target not in TARGETS:
        raise ReleaseError(f"Target must be one of {sorted(TARGETS)}, got '{target}'.")
    if status not in STATUSES:
        raise ReleaseError(f"Status must be one of {list(STATUSES)}, got '{status}'.")
    if not rollout_percent.isdigit() or not 1 <= int(rollout_percent) <= 100:
        raise ReleaseError(f"Rollout percent must be 1 to 100, got '{rollout_percent}'.")
    percent = int(rollout_percent)
    if percent < 100 and (target != 'production' or status != 'completed'):
        raise ReleaseError('A staged rollout is only for a production release with status completed.')

    release = {'versionCodes': [build_number], 'status': status}
    if percent < 100:
        release['status'] = 'inProgress'
        release['userFraction'] = percent / 100
    if notes:
        release['releaseNotes'] = [{'language': 'en-GB', 'text': notes}]
    return [(track, dict(release)) for track in TARGETS[target]]


def publish(service, package, updates):
    """Applies every track update in one Play edit, so it all happens or none of it does."""
    edits = service.edits()
    edit = edits.insert(packageName=package, body={}).execute()['id']
    try:
        build = updates[0][1]['versionCodes'][0]
        bundles = edits.bundles().list(packageName=package, editId=edit).execute().get('bundles', [])
        if int(build) not in {int(b['versionCode']) for b in bundles}:
            raise ReleaseError(f'Build {build} has not been uploaded to Play. Run Promote to Prod first.')
        for track, release in updates:
            edits.tracks().update(packageName=package, editId=edit, track=track,
                                  body={'track': track, 'releases': [release]}).execute()
        # This app auto-submits edits for review; the API rejects changesNotSentForReview here.
        edits.commit(packageName=package, editId=edit).execute()
    except Exception:
        edits.delete(packageName=package, editId=edit).execute()
        raise


def main():
    notes_file = os.environ.get('NOTES_FILE', '')
    notes = ''
    if notes_file and os.path.isfile(notes_file):
        with open(notes_file, encoding='utf-8') as f:
            notes = f.read().strip()
    try:
        updates = plan(os.environ['BUILD_NUMBER'], os.environ['TARGET'], os.environ['STATUS'],
                       os.environ.get('ROLLOUT_PERCENT') or '100', notes)

        from google.oauth2 import service_account
        from googleapiclient.discovery import build

        credentials = service_account.Credentials.from_service_account_info(
            json.loads(os.environ['SA_JSON']),
            scopes=['https://www.googleapis.com/auth/androidpublisher'])
        service = build('androidpublisher', 'v3', credentials=credentials, cache_discovery=False)
        publish(service, os.environ['PLAY_PACKAGE'], updates)
    except ReleaseError as e:
        print(f'::error::{e}')
        sys.exit(1)
    for track, release in updates:
        print(f"{track}: build {release['versionCodes'][0]} ({release['status']})")


if __name__ == '__main__':
    main()
