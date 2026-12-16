import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart';
import 'package:taildeck_ui/src/widgets/net_loading.dart';
import 'package:taildeck_ui/src/widgets/pull_to_refresh.dart';

import 'golden/golden_harness.dart';

void main() {
  testWidgets('first load uses the page relay, saved rows use a compact arc', (
    tester,
  ) async {
    usePhone(tester);
    for (final compact in [false, true]) {
      await tester.pumpWidget(
        goldenApp(
          home: Center(
            child: NetLoading(title: 'Connecting', compact: compact),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Connecting'), findsOneWidget);
      final indicator = find.byType(ActivityIndicator);
      expect(indicator, findsOneWidget);
      expect(tester.getSize(indicator).width, compact ? 18 : greaterThan(80));
      expect(find.byType(SkeletonPill), findsNothing);
    }
  });

  testWidgets('pull shows one arc until the refresh completes', (tester) async {
    usePhone(tester);
    final request = Completer<void>();
    var calls = 0;
    await tester.pumpWidget(
      goldenApp(
        home: PullToRefresh(
          onRefresh: () {
            calls++;
            return request.future;
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            children: const [Text('Saved service')],
          ),
        ),
      ),
    );
    final list = find.byType(ListView);
    await tester.drag(list, const Offset(0, 80));
    await tester.pumpAndSettle();
    expect(calls, 0);
    for (var i = 0; i < 2; i++) {
      await tester.drag(list, const Offset(0, 260));
      await tester.pump(const Duration(seconds: 1));
      expect(calls, 1);
      expect(find.byType(ActivityIndicator), findsOneWidget);
      expect(find.text('Saved service'), findsOneWidget);
    }
    request.complete();
    await tester.pumpAndSettle();
    expect(find.byType(ActivityIndicator), findsNothing);
  });

  testWidgets('reduce motion stops the loading ticker', (tester) async {
    await tester.pumpWidget(
      goldenApp(
        home: const MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: Center(child: ActivityIndicator(size: 24)),
        ),
      ),
    );
    await tester.pumpAndSettle(
      const Duration(milliseconds: 100),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 2),
    );
    expect(tester.binding.hasScheduledFrame, isFalse);
  });
}
