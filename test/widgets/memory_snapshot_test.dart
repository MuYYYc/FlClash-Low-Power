import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/views/dashboard/widgets/memory_info.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('MemorySnapshot.resolve', () {
    const core = CoreMemoryStats(
      rss: 4096,
      captureBytes: (used: 1000, limit: 2000),
      mainTableBytes: 500,
      sharedIdleBytes: 200,
      goBytes: 100,
      bodyBytes: (used: 300, limit: 500),
      quickJsBytes: (used: 600, limit: 700),
      jqTreeBytes: (used: 500, limit: 700),
    );

    test('adds a separate Core process on top of the app', () {
      final snapshot = MemorySnapshot.resolve(
        rss: 10000,
        core: core,
        coreInProcess: false,
      );
      expect(snapshot.app, 10000);
      expect(snapshot.coreTotal, 4096);
      expect(snapshot.total, 14096);
    });

    test('shared RSS ignores component estimates and retains diagnostics', () {
      for (final program in [null, 0, 800, 0x7fffffffffffffff]) {
        final sample = core.copyWith(
          programEstimatedBytes: program,
          providerEstimatedBytes: 1000,
          rssAnonBytes: 9000,
          recordEstimatedBytes: 300,
          cacheStorageEstimatedBytes: 400,
          cachedLeafDerBytes: 200,
          siteEstimatedBytes: 700,
          fakeIpV4: (used: 8, limit: 16),
        );
        final shared = MemorySnapshot.resolve(
          rss: 10000,
          core: sample,
          coreInProcess: true,
        );
        expect(shared.coreTotal, isNull);
        expect(shared.core, same(sample));
        expect(shared.app, 10000);
        expect(shared.total, 10000);
        final desktop = MemorySnapshot.resolve(
          rss: 10000,
          core: sample,
          coreInProcess: false,
        );
        expect(desktop.coreTotal, 4096);
        expect(desktop.total, 14096);
      }
    });

    test('a stopped Core leaves only the app', () {
      final snapshot = MemorySnapshot.resolve(
        rss: 10000,
        core: null,
        coreInProcess: false,
      );
      expect(snapshot.core, isNull);
      expect(snapshot.coreTotal, isNull);
      expect(snapshot.total, 10000);
    });

    test('a stopped in-process Core leaves RSS intact', () {
      final snapshot = MemorySnapshot.resolve(
        rss: 10000,
        core: null,
        coreInProcess: true,
      );
      expect(snapshot.coreTotal, isNull);
      expect(snapshot.app, 10000);
    });
  });
}
