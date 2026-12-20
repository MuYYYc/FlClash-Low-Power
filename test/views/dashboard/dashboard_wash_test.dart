import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/dashboard/layout.dart';
import 'package:fl_clash/views/dashboard/widgets/card.dart';
import 'package:fl_clash/views/dashboard/widgets/dashboard_wash.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/host_scaffold.dart';
import '../../helpers/test_app.dart';

void main() {
  testWidgets(
    'the dashboard tints once in the theme color and restores its resting fill',
    (tester) async {
      const cardBounds = Key('card bounds');
      final container = ProviderContainer(
        overrides: [runTimeProvider.overrideWithBuild((_, _) => null)],
      );
      addTearDown(container.dispose);
      globalState.container = container;
      var builds = 0;
      final bounds = find.byKey(cardBounds);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: TestApp(
            locale: const Locale('en'),
            child: HostScaffold(
              body: DashboardDensityScope(
                density: DashboardDensity.standard,
                scale: 1,
                child: DashboardWash(
                  child: RepaintBoundary(
                    key: cardBounds,
                    child: Row(
                      children: [
                        SizedBox.square(
                          dimension: 100,
                          child: DashboardCard(
                            status: true,
                            child: Builder(
                              builder: (context) => SizedBox(
                                key: DashboardWash.buttonKeyOf(context),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 300),
                        SizedBox.square(
                          dimension: 100,
                          child: DashboardCard(
                            child: Builder(
                              builder: (_) {
                                builds++;
                                return const SizedBox();
                              },
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final boundary = tester.renderObject<RenderRepaintBoundary>(bounds);
      Future<(int, int)> pixels() async => (await tester.runAsync(() async {
        final image = await boundary.toImage();
        final data = (await image.toByteData())!;
        final offset = image.width * (image.height ~/ 2);
        image.dispose();
        return (
          data.getUint32((offset + 50) * 4),
          data.getUint32((offset + 450) * 4),
        );
      }))!;
      final off = await pixels();
      expect(off.$1, off.$2);
      final initialBuilds = builds;
      final runtime = container.read(runTimeProvider.notifier);
      runtime.value = 1;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      final start = await pixels();
      expect(start.$1, isNot(off.$1));
      expect(start.$2, off.$2);
      await tester.pumpAndSettle();
      final on = await pixels();
      expect(on.$2, isNot(off.$2));
      expect(on.$1, isNot(on.$2));
      expect(builds, initialBuilds);
      runtime.value = null;
      await tester.pumpAndSettle();
      expect(await pixels(), off);
      expect(tester.binding.transientCallbackCount, 0);
    },
  );
}
