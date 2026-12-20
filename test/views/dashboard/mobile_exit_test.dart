import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/views/dashboard/layout.dart';
import 'package:fl_clash/views/dashboard/widgets/current_outbound_exit.dart';
import 'package:fl_clash/views/dashboard/widgets/status_metrics.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/host_scaffold.dart';
import '../../helpers/test_app.dart';

void main() {
  for (final active in [false, true]) {
    testWidgets('mobile IPv4 above flag and both labels (active=$active)', (
      tester,
    ) async {
      const ip = '203.123.113.255';
      const density = DashboardDensity.mobile;
      final metrics = statusMetricsOf(density);
      var refreshes = 0;
      await tester.pumpWidget(
        TestApp(
          locale: const Locale('en'),
          wrapInProviderScope: true,
          child: HostScaffold(
            body: SizedBox(
              width: 160,
              child: DashboardDensityScope(
                density: density,
                scale: 1,
                child: OutboundExitRow(
                  info: const IpInfo(ip: ip, countryCode: 'GB'),
                  flag: CountryFlag('GB'),
                  failed: false,
                  loading: false,
                  checking: false,
                  onRefresh: () => refreshes++,
                  quality: const IpQuality(
                    ip: ip,
                    type: IpType.residential,
                    reports: [
                      IpSourceReport(
                        source: IpQualitySource.ipLocate,
                        vpn: false,
                        proxy: false,
                        tor: false,
                        abuser: false,
                      ),
                    ],
                  ),
                  active: active,
                  badgeSize: metrics.badgeSize,
                  ipStyle: metrics.ip,
                  large: true,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final flag = find.byTooltip('Retry');
      final address = find.text(ip);
      final box = tester.renderObject<RenderBox>(address);
      final right = box.localToGlobal(box.size.topRight(Offset.zero)).dx;
      final row = tester.getRect(find.byType(OutboundExitRow));
      expect(right, lessThanOrEqualTo(row.right + 0.01));
      expect(
        tester.widget<Text>(address).overflow,
        isNot(TextOverflow.ellipsis),
      );
      expect(tester.getTopLeft(address).dx, closeTo(row.left, 0.1));
      final center = tester.getCenter(flag);
      expect(center.dy, greaterThan(tester.getCenter(address).dy));
      expect(tester.getCenter(find.text('Home')).dy, closeTo(center.dy, 1));
      expect(tester.getCenter(find.text('Good')).dy, closeTo(center.dy, 1));
      expect(tester.getSize(flag).width, lessThan(metrics.badgeSize));
      await tester.tap(flag);
      await tester.pumpAndSettle();
      expect(refreshes, 1);
    });
  }
}
