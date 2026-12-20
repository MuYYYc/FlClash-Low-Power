import 'package:clock/clock.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod/riverpod.dart';

import '../helpers/test_profiles.dart';

class _Downloads extends ProfilesAction {
  int attempts = 0;
  bool succeed = true;

  @override
  Future<void> updateProfile(
    Profile profile, {
    bool ifMissing = false,
    bool automatic = false,
  }) async {
    if (automatic) attempts++;
    if (succeed) {
      ref
          .read(profilesProvider.notifier)
          .put(profile.copyWith(lastUpdateDate: clock.now()));
    }
  }
}

void main() {
  testWidgets(
    'deadlines follow edits, retry with a backoff and stop when disabled',
    (tester) => withClock(tester.binding.clock, () async {
      const interval = Duration(minutes: 5);
      final profile = Profile.normal(
        url: 'https://example.com/profile',
      ).copyWith(lastUpdateDate: clock.now(), autoUpdateDuration: interval);
      final downloads = _Downloads();
      final profiles = TestProfiles([profile]);
      final container = ProviderContainer(
        overrides: [
          profilesProvider.overrideWith(() => profiles),
          profilesActionProvider.overrideWith(() => downloads),
          patchClashConfigProvider.overrideWithBuild(
            (_, _) => const PatchClashConfig(geoAutoUpdate: false),
          ),
        ],
      );
      addTearDown(container.dispose);
      container.listen(patchClashConfigProvider, (_, _) {});
      final updates = container.read(resourcesActionProvider.notifier);
      container.listen(profilesProvider, (_, _) => updates.schedule());
      updates.startSchedule();
      await tester.pump(const Duration(minutes: 4, seconds: 59));
      expect(downloads.attempts, 0);
      await tester.pump(const Duration(seconds: 1));
      expect(clock.now(), profile.nextRefresh);
      expect(downloads.attempts, 1);
      downloads.succeed = false;
      await tester.pump(interval);
      expect(downloads.attempts, 2);
      await tester.pump(const Duration(minutes: 19));
      expect(downloads.attempts, 2);
      await tester.pump(const Duration(minutes: 1));
      expect(downloads.attempts, 3);
      profiles.put(profile.copyWith(autoUpdate: false));
      await tester.pump(const Duration(days: 1));
      expect(downloads.attempts, 3);
      downloads.succeed = true;
      profiles.put(profile.copyWith(lastUpdateDate: clock.now()));
      await tester.pump(interval);
      expect(downloads.attempts, 4);
      updates.stopSchedule();
      await tester.pump(interval);
      expect(downloads.attempts, 4);
    }),
  );
}
