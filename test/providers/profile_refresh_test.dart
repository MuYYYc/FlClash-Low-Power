import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/database/database.dart' as db;
import 'package:fl_clash/providers/providers.dart';
import 'package:flutter/widgets.dart' show debugPrint;
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../helpers/core_mocks.dart';
import '../helpers/resource_refresh_fixture.dart';
import '../helpers/test_profiles.dart';

void main() => _ProfileRefreshTests().register();

class _ProfileRefreshTests extends ResourceRefreshFixture {
  void register() {
    setUpAll(initialize);
    setUp(prepare);
    group('profiles', () {
      late Profile remote;
      late File file;
      late ProfilesAction action;
      late TestProfiles profiles;

      setUp(() async {
        when(
          () => mocks.api.checkFile(),
        ).thenAnswer((_) async => const ProfilePreview());
        remote = Profile.normal(url: url('u')).copyWith(lastUpdateDate: old);
        profiles = container.read(profilesProvider.notifier) as TestProfiles;
        profiles.put(remote);
        file = await (await remote.file).create(recursive: true);
        await file.writeAsString('old');
        action = container.read(profilesActionProvider.notifier);
        blocked = 'u';
      });

      Profile? saved() =>
          container.read(profilesProvider).getProfile(remote.id);

      test(
        'identical bytes only advance the check and quota, not the file or Core',
        () async {
          container.listen(currentProfileIdProvider, (_, _) {});
          container.read(currentProfileIdProvider.notifier).value = remote.id;
          bodies['u'] = 'old';
          await file.setLastModified(old);
          await batch();
          await batch();
          expect(requests, ['u']);
          expect(saved()!.lastUpdateDate, old);
          expect((await file.lastModified()).toUtc(), old);
          final info = saved()!.subscriptionInfo!;
          expect(info.usage, 0.25);
          expect(info.checkedAt, isNotNull);
          final restored = Profile.fromJson(jsonDecode(jsonEncode(saved()!)));
          expect(
            restored.nextRefresh,
            info.checkedAt!.add(remote.autoUpdateDuration),
          );
          expect(setup.applies, 0);
          verifyNever(() => mocks.api.checkFile());

          await action.updateProfile(saved()!);
          verify(() => mocks.api.checkFile()).called(1);
          expect(setup.applies, 1);
          expect(saved()!.subscriptionInfo!.checkedAt, isNull);
        },
      );

      test(
        'a same-length change still validates and replaces the file',
        () async {
          bodies['u'] = 'new';
          await batch();
          verify(() => mocks.api.checkFile()).called(1);
          expect(await file.readAsString(), 'new');
          expect(saved()!.lastUpdateDate!.isAfter(old), isTrue);
        },
      );

      test(
        'a referenced subscription only forces a reload after content changes',
        () async {
          final custom = Profile.custom();
          container.listen(currentProfileIdProvider, (_, _) {});
          await store.profiles.put(custom.toCompanion());
          profiles.put(custom);
          container.read(currentProfileIdProvider.notifier).value = custom.id;
          await store.proxyGroups.put(
            ProxyGroup(
              id: 1,
              name: 'Auto',
              type: GroupType.URLTest,
              use: [remote.realLabel],
              order: 'a',
            ).toCompanion(custom.id),
          );
          bodies['u'] = 'old';
          await batch();
          await pumpEventQueue();
          expect(setup.applies, 0);
          profiles.put(remote);
          bodies['u'] = 'new';
          await batch();
          await pumpEventQueue();
          expect(setup.applies, 1);
        },
      );

      test('a pending download validates with the current Core', () async {
        final previous = mocks;
        await during(batch(), () async {
          mocks = coreMocks();
          when(
            () => mocks.api.checkFile(),
          ).thenAnswer((_) async => const ProfilePreview());
          container.invalidate(coreHandlerProvider);
        });
        verifyNever(() => previous.api.checkFile());
        verify(() => mocks.api.checkFile()).called(1);
        expect(await file.readAsString(), 'stale');
      });

      test('a download lands on the profile it was started for', () async {
        await batch();
        expect(requests, ['u']);
        expect(await file.readAsString(), 'stale');
        expect(saved()!.lastUpdateDate!.isAfter(old), isTrue);
      });

      test(
        'a download from a replaced URL changes neither file nor row',
        () async {
          final moved = remote.copyWith(url: url('v'));
          await during(batch(), () async => profiles.put(moved));
          expect(await file.readAsString(), 'old');
          expect(saved(), moved);
          expect(setup.applies, 0);
        },
      );

      for (final edit in ['saved', 'refused']) {
        test('F2207 a download that outlasts a $edit edit '
            '${edit == 'saved' ? 'leaves it' : 'still lands'}', () async {
          when(() => mocks.api.checkFile()).thenAnswer((call) async {
            if (File(
                  (call.positionalArguments.single as Recipe).source,
                ).readAsStringSync() ==
                'bad') {
              throw const CoreMethodException(code: 'rejected', message: 'bad');
            }
            return const ProfilePreview();
          });
          when(
            () => mocks.api.convertSubscription(any()),
          ).thenThrow(Exception());
          final edited = remote.copyWith(autoUpdate: false);
          await during(batch(), () async {
            final saving = action.saveContent(
              edited,
              utf8.encode(edit == 'saved' ? 'mine' : 'bad'),
            );
            edit == 'saved'
                ? await saving
                : await expectLater(saving, throwsA(isA<MessageException>()));
          });

          expect(saved()!.autoUpdate, edit != 'saved');
          expect(await file.readAsString(), edit == 'saved' ? 'mine' : 'stale');
          expect(container.read(isUpdatingProvider(remote.updatingKey)), false);
        });
      }

      group('F2224 updating every subscription by hand', () {
        late Profile later;
        late File laterFile;

        setUp(() async {
          TestWidgetsFlutterBinding.ensureInitialized();
          HttpOverrides.global = null;
          later = Profile.normal(url: url('v'));
          profiles.put(later);
          laterFile = await (await later.file).create(recursive: true);
          await laterFile.writeAsString('old');
        });

        test('leaves a config saved while an earlier one downloads', () async {
          final gate = hold('v');
          final edited = later.copyWith(autoUpdate: false);
          await during(action.updateProfiles(), () async {
            await action.saveContent(edited, utf8.encode('mine'));
            gate.release.complete();
          });

          expect(await laterFile.readAsString(), 'mine');
          expect(container.read(profileProvider(later.id))!.autoUpdate, false);
          expect(container.read(updatingKeysProvider), isEmpty);
        });

        test('refreshes one whose automatic updates are off', () async {
          profiles.put(remote.copyWith(autoUpdate: false));
          await action.updateProfiles();
          expect(await file.readAsString(), 'stale');
          expect(await laterFile.readAsString(), 'new');
        });

        test('goes on past one that fails and reports it once', () async {
          bodies.remove('u');
          final logs = <String>[];
          final previous = debugPrint;
          addTearDown(() => debugPrint = previous);
          debugPrint = (message, {wrapWidth}) => logs.add(message ?? '');

          await action.updateProfiles();

          expect(await file.readAsString(), 'old');
          expect(await laterFile.readAsString(), 'new');
          expect(
            logs.where((line) => line.contains('banner: ')).single,
            contains(remote.realLabel),
          );
        });
      });

      test('a subscription saved while it waits its turn is not fetched by the '
          'automatic update', () async {
        final later = Profile.normal(
          url: url('v'),
        ).copyWith(lastUpdateDate: old);
        profiles.put(later);
        final laterFile = await (await later.file).create(recursive: true);
        await during(
          batch(),
          () => action.saveContent(later, utf8.encode('mine')),
        );
        expect(requests, ['u']);
        expect(await laterFile.readAsString(), 'mine');
      });

      test('a download for a deleted profile writes no file', () async {
        await during(
          action.updateProfile(remote),
          () => profiles.del(remote.id),
        );
        expect(await file.exists(), isFalse);
        expect(saved(), isNull);
      });
    });
  }
}
