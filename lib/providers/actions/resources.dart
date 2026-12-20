part of '../action.dart';

@Riverpod(keepAlive: true)
class ResourcesAction extends _$ResourcesAction {
  var _autoUpdating = false;
  static const _resourcePeriod = Duration(minutes: 20);
  DateTime? _resourcesAt;
  DateTime? _wakeAt;
  Timer? _timer;
  final _retries = <int, ({DateTime due, DateTime after})>{};

  @override
  void build() {
    ref.onDispose(stopSchedule);
  }

  void startSchedule({bool deferOverdue = false}) {
    _resourcesAt = clock.now().add(_resourcePeriod);
    if (deferOverdue) {
      for (final profile in ref.read(profilesProvider)) {
        final due = profile.nextRefresh;
        if (due != null && !due.isAfter(clock.now())) {
          _retries[profile.id] = (due: due, after: _resourcesAt!);
        }
      }
    }
    schedule();
  }

  void stopSchedule() {
    _resourcesAt = null;
    _timer?.cancel();
    _wakeAt = null;
    _retries.clear();
  }

  DateTime? _dueAt(Profile profile) {
    final due = profile.nextRefresh;
    final retry = _retries[profile.id];
    if (retry == null) return due;
    if (retry.due == due) return retry.after;
    _retries.remove(profile.id);
    return due;
  }

  void schedule() {
    if (_autoUpdating || _resourcesAt == null) return;
    final config = ref.read(patchClashConfigProvider);
    DateTime? next = config.geoAutoUpdate || config.mitm.enable
        ? _resourcesAt
        : null;
    final profiles = ref.read(profilesProvider);
    if (_retries.isNotEmpty) {
      final ids = {for (final profile in profiles) profile.id};
      _retries.removeWhere((id, _) => !ids.contains(id));
    }
    for (final profile in profiles) {
      final due = _dueAt(profile);
      if (due != null && (next == null || due.isBefore(next))) next = due;
    }
    if (_wakeAt == next) return;
    _timer?.cancel();
    _wakeAt = next;
    if (next == null) return;
    final delay = next.difference(clock.now());
    _timer = Timer(
      delay.inMilliseconds == 0 && delay > Duration.zero
          ? const Duration(milliseconds: 1)
          : delay,
      () {
        _wakeAt = null;
        final resources = !_resourcesAt!.isAfter(clock.now());
        unawaited(_autoUpdate(_due(resources: resources)));
      },
    );
  }

  Future<void> updateIconSet(IconSet iconSet) {
    return _track(
      iconSet.updatingKey,
      () => ref.read(iconSetsActionProvider.notifier).sync(iconSet),
    );
  }

  Future<void> updateRuleProvider(ClashProvider provider) {
    return _track(
      provider.updatingKey,
      () => ref
          .read(clashProvidersActionProvider.notifier)
          .refreshProvider(provider),
    );
  }

  Future<void> _track(String key, Future<Object?> Function() task) async {
    final updatingKeys = ref.read(updatingKeysProvider.notifier);
    final operation = updatingKeys.start(key);
    try {
      await task();
    } finally {
      updatingKeys.stop(key, operation);
    }
  }

  /// A geo file fails here only when the Core turns the request down; a
  /// download that fails later reaches the user from [GeoResourceAction].
  Future<List<UpdatingMessage>> updateAll() async {
    final appLocalizations = currentAppLocalizations;
    final geoResourceAction = ref.read(geoResourceActionProvider.notifier);
    final failures = <UpdatingMessage>[];
    Future<void> update(
      String key,
      String label,
      Future<void> Function() task,
    ) async {
      if (ref.read(updatingKeysProvider).contains(key)) {
        return;
      }
      try {
        await task();
      } catch (e) {
        failures.add(
          UpdatingMessage(
            label: label,
            message: userFacingErrorMessage(e, appLocalizations),
          ),
        );
      }
    }

    final (iconSets, scripts, providers, modules) = await (
      database.iconSetsDao.query().get(),
      database.scriptsDao.query().get(),
      database.clashProvidersDao.query().get(),
      database.mitmModulesDao.query().get(),
    ).wait;
    await Future.wait([
      for (final geoResource in GeoResource.values)
        update(
          geoResource.updatingKey,
          geoResource.name,
          () => geoResourceAction.updateGeoResource(
            geoResource,
            announceSuccess: false,
          ),
        ),
      for (final iconSet in iconSets)
        if (iconSet.isRemote)
          update(
            iconSet.updatingKey,
            iconSet.name,
            () => updateIconSet(iconSet),
          ),
      for (final provider in providers)
        if (provider.isRemote)
          update(
            provider.updatingKey,
            provider.label,
            () => updateRuleProvider(provider),
          ),
      for (final script in scripts)
        if (script.url != null)
          update(
            script.updatingKey,
            script.label,
            () => ref.read(scriptsActionProvider.notifier).updateScript(script),
          ),
      for (final module in modules)
        if (module.isRemote)
          update(
            module.updatingKey,
            module.name,
            () => ref
                .read(mitmModulesActionProvider.notifier)
                .updateModule(module),
          ),
    ]);
    return failures;
  }

  /// Geo files are left to the Core, which reads the same two settings.
  Future<void> autoUpdate() => _autoUpdate(_due(resources: true));

  /// Fetches the module files a restore or a disabled MITM left missing.
  Future<void> autoUpdateModules() => _autoUpdate(_dueModules());

  Future<void> _autoUpdate(
    Stream<(String, Future<void> Function())> due,
  ) async {
    if (_autoUpdating) {
      return;
    }
    _autoUpdating = true;
    try {
      await for (final (label, update) in due) {
        try {
          await update();
        } catch (e) {
          commonPrint.log(
            'auto update $label: ${compactError(e)}',
            logLevel: LogLevel.warning,
          );
        }
      }
    } finally {
      _autoUpdating = false;
      if (ref.mounted) schedule();
    }
  }

  /// A resource is read when its turn comes, after the ones before it have
  /// downloaded, so one deleted or refreshed meanwhile is not fetched again.
  Stream<(String, Future<void> Function())> _due({
    required bool resources,
  }) async* {
    final profiles = ref.read(profilesActionProvider.notifier);
    final now = clock.now();
    for (final id in [
      for (final profile in ref.read(profilesProvider))
        if (_dueAt(profile)?.isAfter(now) == false) profile.id,
    ]) {
      final profile = ref.read(profilesProvider).getProfile(id);
      if (profile == null || _dueAt(profile)?.isAfter(clock.now()) != false) {
        continue;
      }
      yield (
        profile.realLabel,
        () async {
          try {
            await profiles.updateProfile(profile, automatic: true);
          } finally {
            if (ref.mounted) {
              final current = ref.read(profilesProvider).getProfile(id);
              final now = clock.now();
              final due = current?.nextRefresh;
              if (current?.url == profile.url &&
                  due != null &&
                  !due.isAfter(now)) {
                _retries[id] = (due: due, after: now.add(_resourcePeriod));
              } else {
                _retries.remove(id);
              }
            }
          }
        },
      );
    }
    if (!resources) return;
    if (_resourcesAt != null) _resourcesAt = clock.now().add(_resourcePeriod);
    if (ref.read(patchClashConfigProvider).geoAutoUpdate) {
      for (final iconSet in await database.iconSetsDao.query().get()) {
        if (iconSet.isRemote && _isDue(iconSet.lastUpdateTime)) {
          yield (iconSet.name, () => updateIconSet(iconSet));
        }
      }
      final scripts = ref.read(scriptsActionProvider.notifier);
      for (final id
          in await database.scriptsDao.query().map((s) => s.id).get()) {
        final script = await database.scriptsDao.get(id).getSingleOrNull();
        if (script?.url != null && _isDue(script!.lastUpdateTime)) {
          yield (script.label, () => scripts.updateScript(script));
        }
      }
      for (final provider in await database.clashProvidersDao.query().get()) {
        if (ref.read(coreStatusProvider) != CoreStatus.connected) {
          break;
        }
        if (provider.isRemote &&
            _isDue((await provider.fileInfo)?.lastModified)) {
          yield (provider.label, () => updateRuleProvider(provider));
        }
      }
    }
    yield* _dueModules();
  }

  bool _isDue(DateTime? lastUpdateTime) {
    final setting = ref.read(patchClashConfigProvider);
    final interval = Duration(hours: setting.geoUpdateInterval);
    return setting.geoAutoUpdate &&
        (lastUpdateTime?.add(interval).isBeforeNow ?? true);
  }

  Stream<(String, Future<void> Function())> _dueModules() async* {
    if (!ref.read(patchClashConfigProvider).mitm.enable) {
      return;
    }
    final modules = ref.read(mitmModulesActionProvider.notifier);
    for (final id
        in await database.mitmModulesDao.query().map((m) => m.id).get()) {
      if (!ref.mounted) return;
      final module = await database.mitmModulesDao.get(id).getSingleOrNull();
      if (module == null || !module.isRemote) continue;
      // A remote module whose file is gone is fetched again whatever its age.
      final due = _isDue(module.lastUpdateTime);
      if (!due && await File(await modules._pathOf(module)).exists()) continue;
      yield (
        module.name,
        () async {
          final updated = await modules.updateModule(module);
          if (due && updated != null && updated.enabled) {
            await modules.fetchResources(updated);
          }
        },
      );
    }
  }
}
