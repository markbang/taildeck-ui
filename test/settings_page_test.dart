import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart';
import 'package:taildeck_ui/src/app_info.dart';
import 'package:taildeck_ui/src/backend.dart';
import 'package:taildeck_ui/src/favicons.dart';
import 'package:taildeck_ui/src/l10n.dart';
import 'package:taildeck_ui/src/native/storage.dart';
import 'package:taildeck_ui/src/pages/settings.dart';
import 'package:taildeck_ui/src/services.dart';
import 'package:taildeck_ui/src/shell.dart';
import 'package:taildeck_ui/src/theme.dart';

import 'golden/fake_backend.dart';

Future<(TaildeckTheme, TaildeckBackend)> _pumpSettingsPage(
  WidgetTester tester, {
  Locale locale = const Locale('en'),
  Size size = const Size(414, 896),
  double textScale = 1.0,
}) async {
  tester.view.physicalSize = size * 2;
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);

  final bridge = FakeBridge()
    ..statusReply = {...FakeBridge.readyStatus, 'tailnet': 'markbang.github'};
  final backend = TaildeckBackend(
    bridge: bridge,
    storage: MemoryStorage()..config = const StoredConfig(signedIn: true),
  );
  await tester.runAsync(backend.init);
  final theme = TaildeckTheme();
  final services = ServiceStore.open();
  final favicons = FaviconsController(fetch: (_) async => null);

  await tester.pumpWidget(
    ListenableBuilder(
      listenable: theme,
      builder: (context, _) => PrismApp(
        theme: theme.light,
        darkTheme: theme.dark,
        themeMode: theme.mode,
        locale: locale,
        localizationsDelegates: const [AppLocalizations.delegate],
        supportedLocales: const [Locale('en'), Locale('zh')],
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: ViewScope(
            size: MediaQuery.sizeOf(context),
            isMobile: size.width < 700,
            child: BackendScope(
              backend: backend,
              child: ServicesScope(
                store: services,
                child: FaviconsScope(controller: favicons, child: child!),
              ),
            ),
          ),
        ),
        home: SettingsPage(
          theme: theme,
          floatingNavigation: true,
          onFloatingNavigationChanged: (_) {},
          tabAnimation: TabAnimation.slide,
          onTabAnimationChanged: (_) {},
          onSignOut: () {},
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return (theme, backend);
}

void main() {
  testWidgets(
    'Settings groups into Connection, Preferences, App and removes valueless metadata',
    (tester) async {
      final (theme, backend) = await _pumpSettingsPage(tester);

      expect(find.text('Connection'), findsOneWidget);
      expect(find.text('Preferences'), findsOneWidget);
      expect(find.text('App'), findsOneWidget);
      expect(find.text('Session'), findsNothing);

      // Necessary state remains visible.
      expect(find.text('markbang.github'), findsOneWidget);
      expect(find.text('Browser'), findsOneWidget);
      expect(find.text(AppInfo.version), findsOneWidget);

      // Redundant / valueless top-level subtitles are absent.
      expect(find.text('No entries'), findsNothing);
      expect(find.text('Unavailable'), findsNothing);

      // About omits internal prism_ui version.
      await tester.tap(find.text('About'));
      await tester.pumpAndSettle();
      expect(find.text('markbang/taildeck-ui'), findsOneWidget);
      expect(find.text('prism_ui'), findsNothing);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      // Theme switching still works.
      await tester.tap(find.text('Theme'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Light').last);
      await tester.pumpAndSettle();
      expect(theme.mode, ThemeMode.light);

      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      backend.dispose();
    },
  );

  testWidgets('Settings Chinese groups render cleanly across widths', (
    tester,
  ) async {
    for (final width in [320.0, 414.0, 1120.0]) {
      final (_, backend) = await _pumpSettingsPage(
        tester,
        locale: const Locale('zh'),
        size: Size(width, 840),
      );
      expect(find.text('连接'), findsOneWidget);
      expect(find.text('偏好'), findsOneWidget);
      expect(find.text('应用'), findsOneWidget);
      expect(find.text('会话'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      backend.dispose();
    }
  });

  testWidgets('Settings stacks value below title at 320px 1.3x scale', (
    tester,
  ) async {
    for (final (locale, title) in const [
      (Locale('zh'), 'Tailnet 与设备'),
      (Locale('en'), 'Tailnet & device'),
    ]) {
      final (_, backend) = await _pumpSettingsPage(
        tester,
        locale: locale,
        size: const Size(320, 640),
        textScale: 1.3,
      );
      final titleRect = tester.getRect(find.text(title));
      final valueRect = tester.getRect(find.text('markbang.github'));
      expect(valueRect.top, greaterThanOrEqualTo(titleRect.bottom - 2));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      backend.dispose();
    }
  });
}
