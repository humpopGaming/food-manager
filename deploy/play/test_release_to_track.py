import unittest

from release_to_track import ReleaseError, plan, publish


class PlanTests(unittest.TestCase):
    def test_open_testing_updates_open_and_closed_testing_with_the_same_build(self):
        updates = plan('1541', 'open-testing', 'completed', '100', 'Notes')
        self.assertEqual([t for t, _ in updates], ['beta', 'alpha'])
        for _, release in updates:
            self.assertEqual(release['versionCodes'], ['1541'])
            self.assertEqual(release['status'], 'completed')
            self.assertEqual(release['releaseNotes'], [{'language': 'en-GB', 'text': 'Notes'}])

    def test_production_updates_only_production(self):
        updates = plan('1541', 'production', 'draft', '100', '')
        self.assertEqual(updates, [('production', {'versionCodes': ['1541'], 'status': 'draft'})])

    def test_production_can_be_a_staged_rollout(self):
        [(_, release)] = plan('1541', 'production', 'completed', '20', '')
        self.assertEqual(release['status'], 'inProgress')
        self.assertEqual(release['userFraction'], 0.2)

    def test_a_dev_build_can_never_be_released_to_the_public(self):
        for build in ('1540', '153'):
            with self.assertRaisesRegex(ReleaseError, 'ends in 1'):
                plan(build, 'open-testing', 'completed', '100', '')

    def test_bad_input_is_refused(self):
        for args in (('abc', 'production', 'completed', '100'),
                     ('1541', 'internal', 'completed', '100'),
                     ('1541', 'production', 'halted', '100'),
                     ('1541', 'production', 'completed', '0'),
                     ('1541', 'production', 'completed', '101'),
                     ('1541', 'production', 'draft', '50'),
                     ('1541', 'open-testing', 'completed', '50')):
            with self.subTest(args=args), self.assertRaises(ReleaseError):
                plan(*args, '')


class FakeCall:
    def __init__(self, result=None):
        self.result = result

    def execute(self):
        return self.result


class FakeEdits:
    def __init__(self, uploaded):
        self.uploaded = uploaded
        self.updated = []
        self.committed = False
        self.deleted = False

    def insert(self, **_):
        return FakeCall({'id': 'e1'})

    def bundles(self):
        outer = self

        class Bundles:
            def list(self, **_):
                return FakeCall({'bundles': [{'versionCode': c} for c in outer.uploaded]})

        return Bundles()

    def tracks(self):
        outer = self

        class Tracks:
            def update(self, track, body, **_):
                outer.updated.append((track, body))
                return FakeCall()

        return Tracks()

    def commit(self, **_):
        self.committed = True
        return FakeCall()

    def delete(self, **_):
        self.deleted = True
        return FakeCall()


class FakeService:
    def __init__(self, uploaded):
        self._edits = FakeEdits(uploaded)

    def edits(self):
        return self._edits


class PublishTests(unittest.TestCase):
    def test_commits_every_track_update_in_one_edit(self):
        service = FakeService([1540, 1541])
        publish(service, 'pkg', plan('1541', 'open-testing', 'completed', '100', ''))
        self.assertEqual([t for t, _ in service.edits().updated], ['beta', 'alpha'])
        self.assertTrue(service.edits().committed)

    def test_a_build_play_has_never_received_changes_nothing(self):
        service = FakeService([1540])
        with self.assertRaisesRegex(ReleaseError, 'not been uploaded'):
            publish(service, 'pkg', plan('1541', 'production', 'completed', '100', ''))
        self.assertEqual(service.edits().updated, [])
        self.assertFalse(service.edits().committed)
        self.assertTrue(service.edits().deleted)


if __name__ == '__main__':
    unittest.main()
