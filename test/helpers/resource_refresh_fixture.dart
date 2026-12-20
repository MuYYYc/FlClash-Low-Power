import 'dart:async';
import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/database/database.dart' as db;
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:riverpod/riverpod.dart';

import 'app_paths.dart';
import 'core_mocks.dart';
import 'test_profiles.dart';

class RecordingRefreshSetup extends SetupAction {
  int applies = 0;

  @override
  void applyProfileDebounce({bool silence = false, bool force = false}) {
    applies++;
  }
}

abstract class ResourceRefreshFixture {
  late Directory home;
  late File sqlite;
  late db.Database store;
  late ProviderContainer container;
  late RecordingRefreshSetup setup;
  late CoreMocks mocks;
  late HttpServer server;
  final holds =
      <String, ({Completer<void> arrived, Completer<void> release})>{};
  ({Completer<void> arrived, Completer<void> release}) hold(String key) =>
      holds[key] = (arrived: Completer(), release: Completer());
  final requests = <String>[];
  final bodies = <String, String>{};
  final old = DateTime.utc(2000);
  String url(String key) => 'http://127.0.0.1:${server.port}/$key';
  late String blocked;

  void initialize() {
    loadAppLocalizations(const Locale('en'));
    globalState.packageInfo = PackageInfo(
      appName: 'FlClash',
      packageName: 'com.follow.clash',
      version: '1.0.0',
      buildNumber: '1',
    );
  }

  Future<void> prepare() async {
    final overrides = HttpOverrides.current;
    HttpOverrides.global = null;
    addTearDown(() => HttpOverrides.global = overrides);
    home = await Directory.systemTemp.createTemp('resources');
    addTearDown(() => home.delete(recursive: true));
    await useAppPaths(home);
    final previous = db.database;
    sqlite = File('${home.path}/resources.sqlite');
    store = db.database = db.Database.onFile(sqlite);
    addTearDown(() async {
      db.database = previous;
      await store.close();
    });
    setup = RecordingRefreshSetup();
    mocks = coreMocks();
    final profile = Profile.normal().copyWith(scriptId: 2);
    container = ProviderContainer(
      overrides: [
        currentProfileIdProvider.overrideWithBuild((_, _) => profile.id),
        profilesProvider.overrideWith(
          () => TestProfiles([profile, Profile.normal().copyWith(scriptId: 2)]),
        ),
        coreHandlerProvider.overrideWith((_) => mocks.controller),
        setupActionProvider.overrideWith(() => setup),
      ],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    container.listen(patchClashConfigProvider, (_, _) {});
    requests.clear();
    bodies
      ..clear()
      ..addAll({'a': 'first', 'u': 'stale', 'v': 'new'});
    blocked = 'a';
    holds.clear();
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() async {
      for (final gate in holds.values) {
        if (!gate.release.isCompleted) gate.release.complete();
      }
      await server.close(force: true);
    });
    server.listen((request) async {
      final key = request.uri.pathSegments.single;
      requests.add(key);
      final gate = holds[key];
      if (gate != null && !gate.arrived.isCompleted) {
        gate.arrived.complete();
        await gate.release.future;
      }
      if (!bodies.containsKey(key)) {
        request.response.statusCode = HttpStatus.notFound;
      }
      if (key == 'u') {
        request.response.headers.set(
          'subscription-userinfo',
          'download=8; total=32',
        );
      }
      request.response.write(bodies[key]);
      await request.response.close();
    });
  }

  Future<void> during(Future<void> work, Future<void> Function() edit) async {
    final (:arrived, :release) = hold(blocked);
    try {
      await Future.any([arrived.future, work]);
      expect(arrived.isCompleted, isTrue, reason: 'no request for $blocked');
      await edit();
    } finally {
      release.complete();
      await work;
    }
  }

  Future<void> reopen() async {
    await store.close();
    store = db.database = db.Database.onFile(sqlite);
    requests.clear();
  }

  Future<void> batch() =>
      container.read(resourcesActionProvider.notifier).autoUpdate();
}
