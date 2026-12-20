import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/app.dart';

class AccessSystemAction extends SystemAction {
  bool installedAppsPermissionGranted = true;
  bool grantOnRequest = true;
  int requestCount = 0;
  int loadCount = 0;
  int openAppSettingsCount = 0;
  List<Package> grantedPackages = const [];
  Error? chinaPackagesError;
  List<String> chinaPackages = const [];

  @override
  Future<List<String>> getChinaPackageNames() async {
    if (chinaPackagesError case final error?) {
      throw error;
    }
    return chinaPackages;
  }

  @override
  Future<List<Package>> getPackages() async {
    loadCount++;
    if (installedAppsPermissionGranted && grantedPackages.isNotEmpty) {
      ref.read(packagesProvider.notifier).value = grantedPackages;
    }
    return ref.read(packagesProvider);
  }

  @override
  Future<bool> isInstalledAppsPermissionGranted() async =>
      installedAppsPermissionGranted;

  @override
  Future<bool> requestInstalledAppsPermission() async {
    requestCount++;
    installedAppsPermissionGranted = grantOnRequest;
    return grantOnRequest;
  }

  @override
  Future<bool?> openAppSettings() async {
    openAppSettingsCount++;
    return true;
  }
}
