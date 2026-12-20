import 'dart:async';
import 'dart:ui';

import 'package:fl_clash/common/app_ports.dart';
import 'package:fl_clash/models/config.dart';

typedef _BlurRequest = ({bool enabled, Brightness brightness, Color tint});

class RecordingWindowPort implements WindowPort {
  Rect bounds = const Rect.fromLTWH(0, 0, 1000, 800);
  int shows = 0;
  Completer<void>? geometryGate;
  bool isNormal = true;
  bool supportsPosition = true;
  bool supportsBlur = true;
  final blurRequests = <_BlurRequest>[];

  @override
  Future<double?> setBlur({
    required bool enabled,
    required Brightness brightness,
    required Color tint,
  }) async {
    blurRequests.add((enabled: enabled, brightness: brightness, tint: tint));
    return enabled && supportsBlur ? 0 : null;
  }

  @override
  Future<WindowProps?> captureNormalGeometry(WindowProps current) async {
    final capturedBounds = bounds;
    final capturedGate = geometryGate;
    final capturedIsNormal = isNormal;
    await capturedGate?.future;
    if (!capturedIsNormal) {
      return null;
    }
    return current.copyWith(
      width: capturedBounds.width,
      height: capturedBounds.height,
      left: supportsPosition ? capturedBounds.left : current.left,
      top: supportsPosition ? capturedBounds.top : current.top,
    );
  }

  @override
  Future<void> close() async {}

  @override
  void forceExit() {}

  @override
  Future<void> hide() async {}

  @override
  Future<void> toggle() async {}

  @override
  Future<void> show() async {
    shows++;
  }
}
