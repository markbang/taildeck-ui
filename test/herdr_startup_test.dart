import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' show PrismApp;
import 'package:flutter_test/flutter_test.dart';
import 'package:taildeck_ui/src/agents_phase.dart';
import 'package:taildeck_ui/src/backend.dart';
import 'package:taildeck_ui/src/herdr.dart';
import 'package:taildeck_ui/src/l10n.dart';
import 'package:taildeck_ui/src/native/bridge.dart';
import 'package:taildeck_ui/src/native/storage.dart';
import 'package:taildeck_ui/src/pages/agents.dart';
import 'package:taildeck_ui/src/pages/nodes.dart';

class _FakeBridge implements NativeBridge {
  /// A status from a cold start before the first netmap: the OS hostname, no
  /// address and no peer table (what the node reports while it is coming up).
  static const preNetmapStatus = {
    'state': 'Running',
    'netmap': false,
    'self': {'name': 'localhost', 'ips': <String>[], 'os': 'android'},
    'peers': <Object>[],
  };

  static const readyStatus = {
    'state': 'Running',
    'netmap': true,
    'self': {
      'name': 'taildeck',
      'ips': ['100.64.0.1'],
      'online': true,
      'os': 'linux',
    },
    'peers': [
      {
        'name': 'bangwu',
        'ips': ['100.64.0.2'],
        'online': true,
        'os': 'linux',
      },
    ],
  };

  static Map<String, dynamic> route({bool direct = false}) => {
    ...readyStatus,
    'peers': [
      {
        'name': 'bangwu',
        'ips': ['100.64.0.2'],
        'online': true,
        'active': true,
        'relay': 'tok',
        if (direct) 'curAddr': '192.0.2.1:41641',
      },
    ],
  };

  Map<String, dynamic> statusReply = readyStatus;
  final _events = StreamController<BridgeEvent>.broadcast();
  int herdrDials = 0;
  String herdrError = '';

  /// Holds a dial open so a test can see the loading state.
  Completer<void>? herdrGate;

  @override
  Stream<BridgeEvent> get events => _events.stream;

  @override
  Future<Map<String, dynamic>> start({
    required String dir,
    String hostname = 'taildeck',
    String controlURL = '',
    String authKey = '',
    int gatewayPort = 0,
    String platform = 'go',
  }) async => {'gatewayPort': 19000};

  @override
  Future<Map<String, dynamic>> status() async => statusReply;

  @override
  Future<Map<String, dynamic>> herdrConnect({
    required String host,
    int port = 22,
    String user = 'root',
    String password = '',
    String keyPath = '',
    String passphrase = '',
    String certPath = '',
  }) async {
    herdrDials++;
    await herdrGate?.future;
    if (herdrError.isNotEmpty) throw BridgeException(herdrError);
    return {'id': 1};
  }

  @override
  Future<String> herdrCall(String method, [String paramsJSON = '{}']) async {
    if (method == 'agent.list') {
      return '{"agents":[{"pane_id":"w1:p1","agent":"claude","name":"one",'
          '"agent_status":"idle","workspace_id":"w1"}]}';
    }
    return '{"workspaces":[{"workspace_id":"w1","label":"deck"}]}';
  }

  @override
  Future<void> herdrClose() async {}

  @override
  Future<void> stop() async {}
  @override
  Future<void> logout() async {}
  @override
  void networkChanged() {}
  @override
  String logs() => '';
  @override
  int gatewayPort() => 0;
  final pings = <String>[];
  Completer<Map<String, dynamic>>? pingGate;

  @override
  Future<Map<String, dynamic>> ping(String ip) async {
    pings.add(ip);
    return await pingGate?.future ?? const {'derp': 'tok'};
  }

  @override
  void pingCancel(String ip) {}
  @override
  Future<List<int>> probe(String host, String ports) async => const [];
  @override
  Future<Map<String, dynamic>> favicon({
    required String host,
    required int port,
    required String scheme,
  }) async => const {};
  @override
  void dispose() {}
  @override
  Future<Map<String, dynamic>> sshDial({
    required String host,
    int port = 22,
    String user = 'root',
    String password = '',
    String keyPath = '',
    String passphrase = '',
    String certPath = '',
    int cols = 80,
    int rows = 24,
  }) async => const {};
  @override
  void sshWrite(int id, Uint8List data) {}
  @override
  void sshResize(int id, int cols, int rows) {}
  @override
  void sshClose(int id) {}
  @override
  Stream<SshOutput> sshOutput(int id) => const Stream.empty();
  @override
  String ensureKey(String path, {String comment = 'taildeck'}) => '';
  @override
  void forgetHostKeys(String dir) {}
  @override
  Future<String> herdrTranscript(String pane) async => '{}';
  @override
  Future<bool> herdrTranscriptMore(String pane) async => false;
  @override
  Future<String> herdrRestart(String pane, {String thenPrompt = ''}) async =>
      '';
  @override
  Future<String> herdrModels(String kind, String pane) async => '{}';
  @override
  Future<String> herdrCommands(String kind, String cwd) async => '[]';
  @override
  Future<Uint8List> herdrImage(String ref) async => Uint8List(0);
  @override
  Future<String> herdrUpload(String name, Uint8List data) async => '';
  @override
  Future<String> herdrSubagent(String pane, String callId) async => '{}';
}

class _MemoryStorage implements BackendStorage {
  StoredConfig config = const StoredConfig();
  final Map<String, String> keys = {};

  @override
  Future<String> stateDir() async => '/tmp/state';
  @override
  Future<String> sshDir() async => '/tmp/ssh';
  @override
  Future<bool> hasSavedLogin() async => false;
  @override
  Future<StoredConfig> readConfig() async => config;
  @override
  Future<void> writeConfig(StoredConfig value) async => config = value;
  @override
  Future<String?> readServicesJson() async => null;
  @override
  Future<void> writeServicesJson(String json) async {}
  @override
  Future<String?> readIdentitiesJson() async => null;
  @override
  Future<void> writeIdentitiesJson(String json) async {}
  @override
  Future<String> sshKeyPath(String name) async => '/tmp/ssh/$name.key';
  @override
  Future<void> writeSshKey(String name, String contents) async =>
      keys[name] = contents;
  @override
  Future<void> deleteSshKey(String name) async => keys.remove(name);
}

Widget _nodesApp(TaildeckBackend backend) => MediaQuery(
  data: const MediaQueryData(size: Size(414, 896)),
  child: PrismApp(
    locale: const Locale('en'),
    localizationsDelegates: const [AppLocalizations.delegate],
    supportedLocales: const [Locale('en'), Locale('zh')],
    home: BackendScope(
      backend: backend,
      child: NodesPage(onOpenNode: (_) {}, onToggleTheme: () {}),
    ),
  ),
);

/// The Agents page as the shell shows it: `TabSwitcher` keeps it alive but
/// only ticks the tab on screen, which is how the page knows it was opened.
Widget _app(TaildeckBackend backend, {bool live = true}) => MediaQuery(
  data: const MediaQueryData(size: Size(414, 896)),
  child: PrismApp(
    locale: const Locale('en'),
    localizationsDelegates: const [AppLocalizations.delegate],
    supportedLocales: const [Locale('en'), Locale('zh')],
    home: BackendScope(
      backend: backend,
      child: TickerMode(enabled: live, child: const AgentsPage()),
    ),
  ),
);

const _humanError = "Can't find node bangwu — is it online and is MagicDNS on?";

void main() {
  group('agentsPhaseOf', () {
    AgentsPhase phase({
      bool ready = false,
      bool waking = false,
      HerdrLink link = HerdrLink.idle,
      bool tailnet = false,
      bool target = false,
      bool stale = false,
    }) => agentsPhaseOf(
      herdrReady: ready,
      waking: waking,
      link: link,
      tailnetReady: tailnet,
      hasTarget: target,
      staleFailure: stale,
    );

    test('waits for the tailnet before any herdr state matters', () {
      expect(phase(), AgentsPhase.tailnet);
      expect(phase(link: HerdrLink.failed, target: true), AgentsPhase.tailnet);
      // A wake cannot start before the tailnet is up; if one is running, say so.
      expect(phase(waking: true), AgentsPhase.connecting);
    });

    test('a saved target connects instead of showing the form', () {
      expect(phase(tailnet: true, target: true), AgentsPhase.idle);
      expect(
        phase(tailnet: true, target: true, waking: true),
        AgentsPhase.connecting,
      );
      expect(
        phase(tailnet: true, ready: true, target: true),
        AgentsPhase.ready,
      );
    });

    test('no target is first setup, not an error', () {
      expect(phase(tailnet: true), AgentsPhase.setup);
    });

    test('only a finished dial shows a failure', () {
      expect(
        phase(tailnet: true, target: true, link: HerdrLink.failed),
        AgentsPhase.failed,
      );
      expect(
        phase(tailnet: true, target: true, link: HerdrLink.notInstalled),
        AgentsPhase.failed,
      );
    });

    test('a failure from an earlier dial is progress, not an error', () {
      // The dial that failed ran before the tab opened: the page wakes the
      // target instead of painting an error the user never saw begin.
      expect(
        phase(tailnet: true, target: true, link: HerdrLink.failed, stale: true),
        AgentsPhase.connecting,
      );
      // With no target there is nothing to wake: first setup, never an error.
      expect(
        phase(tailnet: true, link: HerdrLink.failed, stale: true),
        AgentsPhase.setup,
      );
      // A stale failure never paints while the node is still coming up.
      expect(
        phase(target: true, link: HerdrLink.failed, stale: true),
        AgentsPhase.tailnet,
      );
    });
  });

  group('HerdrFailure', () {
    test('maps the Go messages people actually hit', () {
      expect(
        HerdrFailure.of('connect bangwu:22: lookup bangwu: no such host'),
        HerdrFailure.unknownHost,
      );
      expect(
        HerdrFailure.of('connect 100.64.0.2:22: i/o timeout'),
        HerdrFailure.timeout,
      );
      expect(
        HerdrFailure.of('connect 100.64.0.2:22: connection refused'),
        HerdrFailure.unreachable,
      );
      expect(
        HerdrFailure.of('ssh: handshake failed: unable to authenticate'),
        HerdrFailure.auth,
      );
      expect(
        HerdrFailure.of('HERDR_NOT_RUNNING: no server is running'),
        HerdrFailure.notRunning,
      );
      expect(
        HerdrFailure.of('HERDR_NOT_INSTALLED: herdr was not found'),
        HerdrFailure.notInstalled,
      );
    });

    test('the UI sentence never repeats the Go error', () {
      for (final locale in const [Locale('en'), Locale('zh')]) {
        final l10n = AppLocalizations(locale);
        final text = l10n.herdrFailure('bangwu', HerdrFailure.unknownHost);
        expect(text, isNot(contains('no such host')));
        expect(text, contains('bangwu'));
      }
    });
  });

  group('HerdrController', () {
    testWidgets(
      'a silent dial is bounded and cannot restore a closed session',
      (tester) async {
        final bridge = _FakeBridge()..herdrGate = Completer<void>();
        final herdr = HerdrController(bridge);
        addTearDown(herdr.dispose);
        final first = herdr.connect(node: 'bangwu');
        await tester.pump(const Duration(seconds: 26));
        await first;
        expect(herdr.failure, HerdrFailure.timeout);
        final retry = herdr.connect(node: 'bangwu');
        await herdr.disconnect();
        bridge.herdrGate!.complete();
        await retry;
        expect(herdr.link, HerdrLink.idle);
        expect(herdr.agents, isEmpty);
      },
    );

    testWidgets('one dial, then the human failure', (tester) async {
      final bridge = _FakeBridge()
        ..herdrError = 'connect bangwu:22: lookup bangwu: no such host';
      final herdr = HerdrController(bridge);
      final done = herdr.connect(node: 'bangwu');
      expect(herdr.link, HerdrLink.connecting);
      expect(herdr.waking, isTrue);
      await done;
      expect(bridge.herdrDials, 1);
      expect(herdr.link, HerdrLink.failed);
      expect(herdr.failure, HerdrFailure.unknownHost);
      expect(herdr.waking, isFalse);
      expect(herdr.detail, contains('no such host'));
    });

    testWidgets('a manual retry dials once more and can land', (tester) async {
      final bridge = _FakeBridge()
        ..herdrError = 'connect bangwu:22: lookup bangwu: no such host';
      final herdr = HerdrController(bridge);
      await herdr.connect(node: 'bangwu');
      expect(bridge.herdrDials, 1);
      bridge.herdrError = '';
      final retry = herdr.connect(node: 'bangwu');
      await tester.pump();
      await retry;
      expect(bridge.herdrDials, 2);
      expect(herdr.link, HerdrLink.ready);
      expect(herdr.agents, hasLength(1));
      expect(herdr.failure, HerdrFailure.none);
    });
  });

  group('tailnet readiness', () {
    TaildeckBackend signedIn(_FakeBridge bridge) => TaildeckBackend(
      bridge: bridge,
      storage: _MemoryStorage()
        ..config = const StoredConfig(signedIn: true, herdrNode: 'bangwu'),
    );

    testWidgets('a slow relay can finish connecting without a retry', (
      tester,
    ) async {
      final bridge = _FakeBridge()
        ..statusReply = _FakeBridge.route()
        ..herdrGate = Completer<void>();
      final backend = signedIn(bridge);
      addTearDown(backend.dispose);
      await backend.init();
      await tester.pump(const Duration(seconds: 7));
      bridge.herdrGate!.complete();
      await tester.pump();
      expect(backend.herdr!.failure, HerdrFailure.none);
      expect(backend.herdr!.ready, isTrue);
      expect(bridge.herdrDials, 1);
    });

    testWidgets('herdr probes its path without manual ping or holding up SSH', (
      tester,
    ) async {
      final bridge = _FakeBridge()
        ..pingGate = Completer<Map<String, dynamic>>();
      final backend = signedIn(bridge);
      addTearDown(backend.dispose);
      await backend.init();
      await tester.pump();
      expect(backend.herdr!.ready, isTrue);
      expect(bridge.pings, ['100.64.0.2']);
      bridge.statusReply = _FakeBridge.route(direct: true);
      bridge.pingGate!.complete({'endpoint': '192.0.2.1:41641'});
      await tester.pump();
      expect(backend.peers.single.direct, isTrue);
      await tester.pump(const Duration(seconds: 5));
      expect(bridge.pings, hasLength(1));
    });

    testWidgets('relay discovery stops after three probes and never redials', (
      tester,
    ) async {
      final bridge = _FakeBridge()..statusReply = _FakeBridge.route();
      final backend = signedIn(bridge);
      addTearDown(backend.dispose);
      await backend.init();
      for (var tick = 0; tick < 6; tick++) {
        await tester.pump(const Duration(seconds: 5));
      }
      expect(bridge.pings, hasLength(3));
      expect(backend.peers.single.direct, isFalse);
      expect(backend.herdr!.ready, isTrue);
      expect(bridge.herdrDials, 1);
    });

    testWidgets(
      'discovery waits for a direct link to drop and respects manual ping',
      (tester) async {
        final bridge = _FakeBridge()
          ..statusReply = _FakeBridge.route(direct: true);
        final backend = signedIn(bridge);
        addTearDown(backend.dispose);
        await backend.init();
        expect(bridge.pings, isEmpty);
        bridge.statusReply = _FakeBridge.route();
        bridge.pingGate = Completer<Map<String, dynamic>>();
        final manual = backend.ping('100.64.0.2');
        await tester.pump(const Duration(seconds: 5));
        expect(bridge.pings, hasLength(1));
        bridge.pingGate!.complete({'derp': 'tok'});
        expect((await manual).ok, isTrue);
        await tester.pump(const Duration(seconds: 5));
        expect(bridge.pings, hasLength(2));
      },
    );

    test('a Running status without a netmap is not ready', () async {
      final bridge = _FakeBridge()..statusReply = _FakeBridge.preNetmapStatus;
      final backend = signedIn(bridge);
      await backend.init();

      expect(backend.tailnetSignals, (
        running: true,
        netmap: false,
        selfIp: false,
      ));
      expect(backend.tailnetReady, isFalse);
      expect(backend.tailnetStarting, isTrue);
      // The OS hostname and an empty peer table are not a tailnet.
      expect(backend.self, isNull);
      expect(backend.peers, isEmpty);
      expect(bridge.herdrDials, 0);
      backend.dispose();
    });

    test('a netmap that lags Running is already ready', () async {
      // The state string trails the netmap by seconds on a slow start; the
      // pages and the herdr dial only need the netmap and a self address.
      final bridge = _FakeBridge()
        ..statusReply = {..._FakeBridge.readyStatus, 'state': 'Starting'};
      final backend = signedIn(bridge);
      await backend.init();

      expect(backend.tailnetReady, isTrue);
      expect(backend.tailnetStarting, isFalse);
      await Future<void>.delayed(const Duration(milliseconds: 5));
      expect(bridge.herdrDials, 1);
      backend.dispose();
    });

    test('the first netmap makes it ready and dials herdr once', () async {
      final bridge = _FakeBridge();
      final backend = signedIn(bridge);
      await backend.init();

      expect(backend.tailnetReady, isTrue);
      expect(backend.self?.ip, '100.64.0.1');
      expect(backend.peers.map((peer) => peer.name), ['bangwu']);
      expect(backend.tailnetStarting, isFalse);
      await Future<void>.delayed(Duration.zero);
      expect(bridge.herdrDials, 1);
      backend.dispose();
    });

    testWidgets(
      'node search filters by name or IP and clears back to the list',
      (tester) async {
        final backend = signedIn(_FakeBridge());
        await backend.init();
        addTearDown(backend.dispose);
        await tester.pumpWidget(_nodesApp(backend));
        await tester.pumpAndSettle();
        final input = find.byType(EditableText);
        for (final query in ['  BANGWU ', '100.64.0.2']) {
          await tester.enterText(input, query);
          await tester.pumpAndSettle();
          expect(find.text('bangwu'), findsOneWidget);
          expect(find.text('This device · 100.64.0.1'), findsNothing);
          expect(find.text('Relay'), findsNothing);
        }
        await tester.enterText(input, 'missing');
        await tester.pumpAndSettle();
        expect(find.text('No results'), findsOneWidget);
        expect(find.text('No nodes yet.'), findsNothing);
        await tester.enterText(input, '');
        await tester.pumpAndSettle();
        expect(find.text('This device · 100.64.0.1'), findsOneWidget);
        expect(find.text('100.64.0.2'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      },
    );

    testWidgets('the node page waits instead of drawing localhost', (
      tester,
    ) async {
      final backend = signedIn(
        _FakeBridge()..statusReply = _FakeBridge.preNetmapStatus,
      );
      await backend.init();
      await tester.pumpWidget(_nodesApp(backend));
      await tester.pump();

      expect(find.text('Connecting to the tailnet…'), findsOneWidget);
      expect(find.textContaining('localhost'), findsNothing);
      expect(find.text('No nodes yet.'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      backend.dispose();
      await tester.pump();
    });
  });

  testWidgets('cold start: tailnet loading, no error and no form', (
    tester,
  ) async {
    final backend = TaildeckBackend(
      bridge: _FakeBridge(),
      storage: _MemoryStorage(),
    );
    await backend.init(); // signed out: the node never starts
    await tester.pumpWidget(_app(backend));
    await tester.pump();

    expect(find.text('Connecting to the tailnet…'), findsOneWidget);
    expect(find.text('Connect herdr'), findsNothing);
    expect(find.textContaining('no such host'), findsNothing);
    expect(find.text('Retry'), findsNothing);
  });

  testWidgets('a saved target dials at launch, again on opening the tab', (
    tester,
  ) async {
    final bridge = _FakeBridge()
      ..herdrError = 'connect bangwu:22: lookup bangwu: no such host';
    final storage = _MemoryStorage()
      ..config = const StoredConfig(signedIn: true, herdrNode: 'bangwu');
    final backend = TaildeckBackend(bridge: bridge, storage: storage);
    await backend.init();
    await tester.pumpWidget(_app(backend));
    await tester.pump();
    await tester.pump();

    // One dial at launch, then the wake the opened tab started: the launch
    // failure ran while the page was not on screen, so it never painted.
    expect(bridge.herdrDials, 2);
    expect(find.text(_humanError), findsOneWidget);
    expect(find.textContaining('no such host'), findsNothing);
    expect(find.text('Retry'), findsOneWidget);
    // The form is behind the settings row, not on the page.
    expect(find.text('Connect herdr'), findsNothing);
    await tester.tap(find.text('Connection settings'));
    await tester.pump();
    expect(find.text('Connect herdr'), findsOneWidget);

    // Drop the backend so its status poll does not outlive the test.
    await tester.pumpWidget(const SizedBox());
    backend.dispose();
    await tester.pump();
  });

  testWidgets('Retry makes one manual dial with the same loading and error', (
    tester,
  ) async {
    final bridge = _FakeBridge()
      ..herdrError = 'connect bangwu:22: lookup bangwu: no such host';
    final storage = _MemoryStorage()
      ..config = const StoredConfig(signedIn: true, herdrNode: 'bangwu');
    final backend = TaildeckBackend(bridge: bridge, storage: storage);
    await backend.init();
    await tester.pumpWidget(_app(backend));
    await tester.pump();
    await tester.pump();
    expect(bridge.herdrDials, 2);
    expect(find.text('Retry'), findsOneWidget);

    bridge.herdrGate = Completer<void>();
    await tester.tap(find.text('Retry'));
    await tester.pump();
    // Let the swap animation finish so only the new phase is on screen.
    await tester.pump(const Duration(milliseconds: 400));
    expect(bridge.herdrDials, 3);
    expect(find.text('Connecting to herdr · bangwu'), findsOneWidget);
    expect(find.text('Retry'), findsNothing);

    bridge.herdrGate!.complete();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(bridge.herdrDials, 3);
    expect(find.text(_humanError), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    backend.dispose();
    await tester.pump();
  });

  testWidgets(
    'a failure from an earlier dial never paints after the tab opens',
    (tester) async {
      final bridge = _FakeBridge()
        ..herdrError = 'connect bangwu:22: lookup bangwu: no such host';
      final backend = TaildeckBackend(
        bridge: bridge,
        storage: _MemoryStorage()
          ..config = const StoredConfig(signedIn: true, herdrNode: 'bangwu'),
      );
      // The launch dial fails while another tab is on screen.
      await backend.init();
      await tester.pump();
      expect(backend.herdr!.link, HerdrLink.failed);

      // The tab opens; the wake it starts stays in flight for every frame.
      bridge.herdrGate = Completer<void>();
      await tester.pumpWidget(_app(backend, live: false));
      await tester.pumpWidget(_app(backend));
      for (var frame = 0; frame < 20; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
        expect(find.text(_humanError), findsNothing, reason: 'frame $frame');
        expect(
          find.text('Connecting to herdr · bangwu'),
          findsOneWidget,
          reason: 'frame $frame',
        );
      }
      expect(bridge.herdrDials, 2);

      // The attempt this visit started fails: that one is the user's to see.
      bridge.herdrGate!.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text(_humanError), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      backend.dispose();
      await tester.pump();
    },
  );

  testWidgets('reopening the tab never fades in the failure left on screen', (
    tester,
  ) async {
    final bridge = _FakeBridge()
      ..herdrError = 'connect bangwu:22: lookup bangwu: no such host';
    final backend = TaildeckBackend(
      bridge: bridge,
      storage: _MemoryStorage()
        ..config = const StoredConfig(signedIn: true, herdrNode: 'bangwu'),
    );
    await backend.init();
    await tester.pumpWidget(_app(backend));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text(_humanError), findsOneWidget);

    // Another tab is up long enough for anything frozen to settle unseen.
    await tester.pumpWidget(_app(backend, live: false));
    await tester.pump(const Duration(milliseconds: 400));

    bridge.herdrGate = Completer<void>();
    await tester.pumpWidget(_app(backend));
    await tester.pump(const Duration(milliseconds: 16));
    // The opened tab starts its own transition, so the card it left behind is
    // not even in the tree to fade in.
    expect(find.text(_humanError, skipOffstage: false), findsNothing);
    for (var frame = 0; frame < 20; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(find.text(_humanError), findsNothing, reason: 'frame $frame');
      expect(
        find.text('Connecting to herdr · bangwu'),
        findsOneWidget,
        reason: 'frame $frame',
      );
    }
    expect(bridge.herdrDials, 3);

    bridge.herdrGate!.complete();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text(_humanError), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    backend.dispose();
    await tester.pump();
  });
}
