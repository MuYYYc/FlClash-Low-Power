import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class DashboardWash extends ConsumerStatefulWidget {
  const DashboardWash({super.key, required this.child});

  final Widget child;

  static Key? buttonKeyOf(BuildContext context) =>
      context.findAncestorStateOfType<_DashboardWashState>()?.button;

  static CustomPainter? painterOf(
    BuildContext context, {
    required RoundedSuperellipseBorder shape,
    required Color base,
    required bool status,
  }) {
    final wash = context.dependOnInheritedWidgetOfExactType<_WashScope>();
    if (wash == null) return null;
    return _WashPainter(context, wash, shape, base, status);
  }

  @override
  ConsumerState<DashboardWash> createState() => _DashboardWashState();
}

class _DashboardWashState extends ConsumerState<DashboardWash>
    with SingleTickerProviderStateMixin {
  final button = GlobalKey();
  late final _progress = AnimationController(vsync: this);
  bool? _running;

  @override
  void dispose() {
    _progress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final active = ref.watch(
      androidServiceViewProvider.select(
        (s) => s.last == null ? null : s.last!.run != null,
      ),
    );
    final bool running = active ?? ref.watch(isStartProvider);
    final paused = running && ref.watch(servicePausedProvider);
    final visible = ref.watch(appVisibleProvider) && isPageActiveOf(context);
    final duration = context.motionDuration(const Duration(milliseconds: 500));
    if (_running == null || !visible || duration == Duration.zero) {
      final target = running ? 1.0 : 0.0;
      if (_progress.isAnimating || _progress.value != target) {
        _progress.value = target;
      }
    } else if (_running != running) {
      _progress.duration = duration;
      running ? _progress.forward() : _progress.reverse();
    }
    _running = running;
    final scheme = context.colorScheme;
    return _WashScope(
      progress: _progress,
      button: button,
      tint: paused ? scheme.warningFill : scheme.primary,
      dark: scheme.brightness == Brightness.dark,
      child: widget.child,
    );
  }
}

class _WashScope extends InheritedWidget {
  const _WashScope({
    required this.progress,
    required this.button,
    required this.tint,
    required this.dark,
    required super.child,
  });

  final Animation<double> progress;
  final GlobalKey button;
  final Color tint;
  final bool dark;

  @override
  bool updateShouldNotify(_WashScope oldWidget) =>
      tint != oldWidget.tint ||
      dark != oldWidget.dark ||
      progress != oldWidget.progress;
}

class _WashPainter extends CustomPainter {
  _WashPainter(this.context, this.wash, this.shape, this.base, this.status)
    : super(repaint: wash.progress);

  final BuildContext context;
  final _WashScope wash;
  final RoundedSuperellipseBorder shape;
  final Color base;
  final bool status;
  double? _delay;

  double _start(Size size) {
    if (status) return 0;
    final source = wash.button.currentContext?.findRenderObject();
    final card = context.findRenderObject();
    if (source is! RenderBox || !source.hasSize || card is! RenderBox) return 0;
    final origin = source.localToGlobal(source.size.center(Offset.zero));
    final center = card.localToGlobal(size.center(Offset.zero));
    return ((origin - center).distance / 2100).clamp(0, 0.4);
  }

  @override
  void paint(Canvas canvas, Size size) {
    var t = wash.progress.value;
    if (t > 0 && t < 1) {
      final delay = _delay ??= _start(size);
      t = Curves.easeInOut.transform(((t - delay) / 0.6).clamp(0, 1));
    } else {
      _delay = null;
    }
    final strength = (status ? 0.13 : 0.065) * (wash.dark ? 1.25 : 1);
    final color = Color.lerp(
      base,
      wash.tint.withValues(alpha: base.a),
      strength * t,
    )!;
    shape.paintInterior(canvas, Offset.zero & size, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_WashPainter oldDelegate) =>
      wash.updateShouldNotify(oldDelegate.wash) ||
      shape != oldDelegate.shape ||
      base != oldDelegate.base ||
      status != oldDelegate.status;
}
