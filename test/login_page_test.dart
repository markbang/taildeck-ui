import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart';
import 'package:taildeck_ui/src/backend.dart';
import 'package:taildeck_ui/src/l10n.dart';
import 'package:taildeck_ui/src/native/bridge.dart';
import 'package:taildeck_ui/src/pages/login.dart';
import 'package:taildeck_ui/src/theme.dart';
import 'package:taildeck_ui/src/widgets/controls.dart';

import 'golden/fake_backend.dart';

class _RecordingBridge extends FakeBridge {
  String? lastControlUrl;
  String? lastAuthKey;
  String? startError;

  @override
  Future<Map<String, dynamic>> start({
    required String dir,
    String hostname = 'taildeck',
    String controlURL = '',
    String authKey = '',
    int gatewayPort = 0,
    String platform = 'go',
  }) async {
    lastControlUrl = controlURL;
    lastAuthKey = authKey;
    if (startError != null) throw BridgeException(startError!);
    return {'gatewayPort': 19000};
  }
}

Future<TaildeckBackend> _pumpLogin(
  WidgetTester tester, {
  Locale locale = const Locale('en'),
  Size size = const Size(414, 896),
  _RecordingBridge? bridge,
}) async {
  tester.view.physicalSize = size * 2;
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);

  final effectiveBridge = bridge ?? _RecordingBridge();
  final backend = TaildeckBackend(
    bridge: effectiveBridge,
    storage: MemoryStorage(),
  );
  await tester.runAsync(backend.init);
  final theme = TaildeckTheme();

  await tester.pumpWidget(
    PrismApp(
      theme: theme.light,
      darkTheme: theme.dark,
      themeMode: ThemeMode.dark,
      locale: locale,
      localizationsDelegates: const [AppLocalizations.delegate],
      supportedLocales: const [Locale('en'), Locale('zh')],
      builder: (context, child) => ViewScope(
        size: MediaQuery.sizeOf(context),
        isMobile: size.width < 700,
        child: BackendScope(backend: backend, child: child!),
      ),
      home: LoginPage(onSignedIn: () {}),
    ),
  );
  await tester.pumpAndSettle();
  return backend;
}

void main() {
  testWidgets(
    'Login shows single primary CTA, updates for custom control server, and preserves automation locators',
    (tester) async {
      final semantics = tester.ensureSemantics();

      final bridge = _RecordingBridge();
      final backend = await _pumpLogin(tester, bridge: bridge);

      // Default primary button and clean copy (no redundant tagline or footer).
      expect(find.text('Sign in to Tailscale'), findsOneWidget);
      expect(find.text('Use an auth key'), findsOneWidget);
      expect(find.text('Control server'), findsOneWidget);
      expect(find.text('Your tailnet, without the VPN slot.'), findsNothing);
      expect(
        find.text('Works with Tailscale and Headscale control servers.'),
        findsNothing,
      );

      // Primary button keeps the "Continue in browser" semantics hint for
      // screen readers and Android automation scripts.
      final primaryNode = tester.getSemantics(
        find.text('Sign in to Tailscale'),
      );
      expect(primaryNode.label, 'Sign in to Tailscale');
      expect(primaryNode.hint, 'Continue in browser');

      // Touch targets >= 44 dp.
      expect(
        tester.getSize(find.byType(FilledButton).first).height,
        greaterThanOrEqualTo(44),
      );
      expect(
        tester.getSize(find.text('Control server').first).height,
        greaterThan(0),
      );
      expect(
        tester.getSize(find.byType(TextButton).first).height,
        greaterThanOrEqualTo(44),
      );

      // Expand control server and enter a custom URL: primary label switches.
      await tester.tap(find.text('Control server'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextField).first,
        'https://hs.example.com',
      );
      await tester.pump();
      expect(find.text('Sign in to control server'), findsOneWidget);
      expect(find.text('Sign in to Tailscale'), findsNothing);

      // Expand auth key: its field sits above the control server field so
      // Android UIAutomator edit index 0 targets the auth key input.
      await tester.tap(find.text('Use an auth key'));
      await tester.pumpAndSettle();
      final fields = find.byType(TextField);
      expect(fields, findsNWidgets(2));
      final firstFieldTop = tester.getTopLeft(fields.at(0)).dy;
      final secondFieldTop = tester.getTopLeft(fields.at(1)).dy;
      expect(firstFieldTop, lessThan(secondFieldTop));

      // Submit with auth key + custom control server.
      await tester.enterText(fields.at(0), 'tskey-auth-123');
      await tester.pump();
      await tester.tap(find.text('Connect'));
      await tester.pumpAndSettle();
      expect(bridge.lastAuthKey, 'tskey-auth-123');
      expect(bridge.lastControlUrl, 'https://hs.example.com');

      // Collapsing custom control server restores default primary label.
      await tester.tap(find.text('Control server').first);
      await tester.pumpAndSettle();
      expect(find.text('Sign in to Tailscale'), findsOneWidget);

      expect(tester.takeException(), isNull);
      semantics.dispose();
      await tester.pumpWidget(const SizedBox());
      backend.dispose();
    },
  );

  testWidgets('Login Chinese copy renders cleanly across widths', (
    tester,
  ) async {
    for (final width in [320.0, 414.0, 1120.0]) {
      final backend = await _pumpLogin(
        tester,
        locale: const Locale('zh'),
        size: Size(width, 840),
      );
      expect(find.text('登录 Tailscale'), findsOneWidget);
      expect(find.text('使用 Auth Key'), findsOneWidget);
      expect(find.text('控制服务器'), findsOneWidget);
      expect(find.text('你的 tailnet，不占 VPN 通道。'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      backend.dispose();
    }
  });

  testWidgets('Login shows error notice when sign-in fails', (tester) async {
    final bridge = _RecordingBridge()..startError = 'unreachable';
    final backend = await _pumpLogin(tester, bridge: bridge);

    await tester.tap(find.text('Sign in to Tailscale'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Sign-in failed'), findsOneWidget);
    expect(find.textContaining('unreachable'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    backend.dispose();
  });

  testWidgets(
    'Login disables empty auth key connect and exposes expanded semantics',
    (tester) async {
      final semantics = tester.ensureSemantics();
      final backend = await _pumpLogin(tester);

      expect(
        tester.getSemantics(find.text('Use an auth key')),
        matchesSemantics(
          label: 'Use an auth key',
          isButton: true,
          isEnabled: true,
          hasEnabledState: true,
          hasExpandedState: true,
          isExpanded: false,
          hasTapAction: true,
        ),
      );

      await tester.tap(find.text('Use an auth key'));
      await tester.pumpAndSettle();
      expect(
        tester.getSemantics(find.text('Use an auth key')),
        matchesSemantics(
          label: 'Use an auth key',
          isButton: true,
          isEnabled: true,
          hasEnabledState: true,
          hasExpandedState: true,
          isExpanded: true,
          hasTapAction: true,
        ),
      );

      expect(
        tester.widget<LoadingButton>(find.byType(LoadingButton)).onPressed,
        isNull,
      );
      await tester.enterText(find.byType(TextField).first, 'tskey-auth-1');
      await tester.pump();
      expect(
        tester.widget<LoadingButton>(find.byType(LoadingButton)).onPressed,
        isNotNull,
      );

      expect(tester.takeException(), isNull);
      semantics.dispose();
      await tester.pumpWidget(const SizedBox());
      backend.dispose();
    },
  );
}
