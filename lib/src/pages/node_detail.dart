import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import '../backend.dart';
import '../data.dart';
import '../demo/demo.dart' show demoData;
import '../l10n.dart';
import '../glyphs.dart';
import '../herdr.dart';
import '../motion.dart';
import '../native/bridge.dart';
import '../service_open.dart';
import '../services.dart';
import '../terminal_store.dart';
import '../webview/web_page.dart';
import '../widgets/controls.dart';
import '../widgets/foundation.dart';
import '../widgets/shape_badge.dart';
import 'service_sheet.dart';

class NodeDetailPage extends StatefulWidget {
  const NodeDetailPage({
    super.key,
    required this.node,
    required this.onBack,
    required this.onOpenAgents,
    required this.onOpenSsh,
    this.session,
    this.onDisconnectSsh,
    this.onEditConnection,
    this.onPinged,
    this.pingOnOpen = false,
    this.previewPing = false,
  });

  final NodeItem node;
  final VoidCallback onBack;
  final VoidCallback onOpenAgents;
  final VoidCallback onOpenSsh;

  /// A shell still running on this node, left open by the terminal page.
  final SshTerminal? session;
  final VoidCallback? onDisconnectSsh;

  /// Opens the SSH sheet on the saved connection; null when none is saved.
  final VoidCallback? onEditConnection;

  /// A ping answered.
  final VoidCallback? onPinged;

  /// The device's saved action is Ping: run it on open.
  final bool pingOnOpen;

  /// `?ping=1` runs the Ping button on open, so the Android smoke test can
  /// exercise the FFI path without tapping through uiautomator.
  final bool previewPing;

  @override
  State<NodeDetailPage> createState() => _NodeDetailPageState();
}

class _NodeDetailPageState extends State<NodeDetailPage> {
  final _focus = FocusNode(debugLabel: 'node detail');
  bool _pinging = false;
  TaildeckBackend? _backend;

  @override
  void initState() {
    super.initState();
    // Takes focus on open, so Esc leaves the page before a click.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _focus.requestFocus();
        if (widget.previewPing) {
          unawaited(_runPing(fromPreview: true));
        } else if (widget.pingOnOpen) {
          unawaited(_runPing());
        }
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _backend = BackendScope.of(context);
  }

  @override
  void dispose() {
    // Leaving the page frees the node instead of waiting out the ping timeout.
    _backend?.pingCancel(widget.node.ip);
    _focus.dispose();
    super.dispose();
  }

  PingResult? _ping;
  bool _scanning = false;
  List<int>? _ports;
  String _scanError = '';
  String _notice = '';
  bool _detailsExpanded = false;

  Future<void> _openService(Service service) async {
    final l10n = AppLocalizations.of(context);
    final fallback =
        BackendScope.of(context).openInApp && !inAppWebViewSupported;
    final result = await openService(context, service);
    if (!mounted) return;
    setState(() {
      _notice = switch (result) {
        ServiceOpen.needsGateway =>
          fallback ? l10n.inAppDesktopOnlyNoGateway : l10n.serviceNeedsGateway,
        ServiceOpen.openFailed => l10n.serviceOpenFailed,
        ServiceOpen.fallbackToBrowser => l10n.inAppDesktopOnly,
        _ => '',
      };
    });
  }

  Future<void> _runPing({bool fromPreview = false}) async {
    if (_pinging) return;
    final backend = _backend ?? BackendScope.of(context);
    if (!backend.available) {
      setState(() => _notice = AppLocalizations.of(context).nodeNotRunning);
      return;
    }
    setState(() {
      _notice = '';
      _pinging = true;
      _ping = null;
    });
    if (fromPreview) debugPrint('taildeck ping: start ${widget.node.ip}');
    final result = fromPreview
        ? await backend.previewPing(widget.node.ip)
        : await backend.ping(widget.node.ip);
    if (fromPreview) {
      final answer = result.ok
          ? 'ok ${result.latencyMs?.round()}ms '
                '${(result.derp ?? '').isEmpty ? 'direct' : 'derp ${result.derp}'}'
          : 'failed ${result.error}';
      debugPrint('taildeck ping: done $answer');
    }
    if (!mounted) return;
    setState(() {
      _pinging = false;
      _ping = result;
    });
    if (result.ok) widget.onPinged?.call();
  }

  Future<void> _scan() async {
    if (_scanning) return;
    final l10n = AppLocalizations.of(context);
    final backend = BackendScope.of(context);
    if (!widget.node.online) {
      setState(() {
        _ports = null;
        _scanError = l10n.scanOffline;
      });
      return;
    }
    if (!backend.available) {
      setState(() {
        _ports = null;
        _scanError = l10n.scanNeedsBackend;
      });
      return;
    }
    if (!backend.signedIn) {
      setState(() {
        _ports = null;
        _scanError = l10n.nodeNotRunning;
      });
      return;
    }
    setState(() {
      _scanning = true;
      _ports = null;
      _scanError = '';
    });
    try {
      final ports = await backend.probe(widget.node.name, commonPorts);
      if (!mounted) return;
      setState(() {
        _scanning = false;
        _ports = ports;
      });
    } on BridgeException catch (error) {
      if (!mounted) return;
      setState(() {
        _scanning = false;
        _scanError = l10n.scanFailed(error.message);
      });
    }
  }

  Future<void> _addService([int? port]) async {
    final store = ServicesScope.of(context);
    final service = await showServiceSheet(
      context,
      nodes: [widget.node],
      initialNode: widget.node.name,
      initialPort: port,
      onSave: store.upsert,
    );
    if (service == null || !mounted) return;
    setState(() => _notice = AppLocalizations.of(context).serviceSaved);
  }

  @override
  Widget build(BuildContext context) {
    final node = widget.node;
    final scheme = context.colorScheme;
    final l10n = AppLocalizations.of(context);
    final services = ServicesScope.of(context).forNode(node.name);
    final addresses = [
      ...node.addresses.where((ip) => ip.isNotEmpty),
      if (node.dns.isNotEmpty) node.dns,
    ];
    final body = PageBody(
      title: node.name,
      subtitle: '${node.os} · ${node.pathLabel(l10n)}',
      onBack: widget.onBack,
      children: [
        Focus(focusNode: _focus, child: const SizedBox.shrink()),
        Wrap(
          spacing: 10,
          runSpacing: 8,
          children: [
            _NodeActionPill(
              key: const ValueKey('node-ssh'),
              label: l10n.connectSsh,
              primary: true,
              onPressed: widget.onOpenSsh,
            ),
            _NodeActionPill(
              key: const ValueKey('node-ping'),
              label: l10n.pingAction,
              onPressed: () => unawaited(_runPing()),
              loading: _pinging,
            ),
            if (widget.onEditConnection case final onEdit?)
              _NodeActionPill(
                key: const ValueKey('node-edit-connection'),
                label: l10n.editConnection,
                onPressed: onEdit,
              ),
          ],
        ),
        if (widget.session case final session?) ...[
          const SizedBox(height: 12),
          _SessionCard(
            session: session,
            onResume: widget.onOpenSsh,
            onDisconnect: widget.onDisconnectSsh,
          ),
        ],
        if (_notice.isNotEmpty) ...[
          const SizedBox(height: 12),
          Semantics(
            liveRegion: true,
            child: InlineNotice(text: _notice, tint: scheme.onSurfaceVariant),
          ),
        ],
        ExpandVisibility(
          visible: _pinging || _ping != null,
          child: Padding(
            padding: const EdgeInsets.only(top: 10),
            child: _PingLabel(
              pinging: _pinging,
              result: _ping,
              onRetry: () => unawaited(_runPing()),
            ),
          ),
        ),
        const SizedBox(height: 12),
        _ServicesHeader(
          scanning: _scanning,
          onScan: () => unawaited(_scan()),
          onAdd: () => unawaited(_addService()),
        ),
        // The scan block joins the list as Kotlin's `animateItem()` row does,
        // and resizes with `animateContentSize(Motion.slow())`.
        PlacementVisibility(
          visible: _scanning || _ports != null || _scanError.isNotEmpty,
          child: Padding(
            padding: EdgeInsets.only(bottom: services.isNotEmpty ? 12 : 4),
            child: AnimatedContentSize(
              child: _ScanResult(
                scanning: _scanning,
                ports: _ports,
                error: _scanError,
                onAdd: (port) => unawaited(_addService(port)),
              ),
            ),
          ),
        ),
        if (services.isNotEmpty)
          GroupCard(
            dividerInset: 62,
            children: [
              for (final service in services)
                ServiceTile(
                  service,
                  muted: !node.online,
                  onPressed: () => unawaited(_openService(service)),
                  trailing: GlyphIcon(
                    Glyphs.chevronForward,
                    size: 16,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
            ],
          )
        else if (!_scanning && _ports == null && _scanError.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 0, 6, 4),
            child: Text(
              l10n.noServicesNode,
              style: AppTextStyle.footnote
                  .of(context)
                  .copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
        _AgentsSection(node: node, onOpen: widget.onOpenAgents),
        if (addresses.isNotEmpty) ...[
          const SizedBox(height: 10),
          SectionLabel(l10n.addresses),
          generateGroup([for (final value in addresses) _AddressRow(value)]),
        ],
        const SizedBox(height: 16),
        _DetailsCard(
          node: node,
          expanded: _detailsExpanded,
          onToggle: () => setState(() => _detailsExpanded = !_detailsExpanded),
        ),
      ],
    );
    return Reveal(key: ValueKey('node-${node.name}'), child: body);
  }
}

class _NodeActionPill extends StatelessWidget {
  const _NodeActionPill({
    super.key,
    required this.label,
    required this.onPressed,
    this.primary = false,
    this.loading = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool primary;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    final enabled = onPressed != null && !loading;
    final fg = primary ? scheme.onPrimary : scheme.onSurface;
    final fill = primary
        ? scheme.primary
        : scheme.brightness == Brightness.light
        ? SurfaceLevel.card.colorOf(scheme)
        : scheme.surfaceContainerHigh;
    return TapFeedback(
      onTap: enabled ? onPressed : null,
      semanticsLabel: label,
      squish: true,
      shape: AppShape.full,
      child: Container(
        constraints: const BoxConstraints(minHeight: 44),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
        decoration: ShapeDecoration(color: fill, shape: AppShape.full),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (loading) ...[
              SizedBox.square(
                dimension: 15,
                child: ActivityIndicator(size: 15, color: fg),
              ),
              const SizedBox(width: 8),
            ],
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyle.subheadline
                    .of(context, emphasized: primary)
                    .copyWith(color: fg),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ServicesHeader extends StatelessWidget {
  const _ServicesHeader({
    required this.scanning,
    required this.onScan,
    required this.onAdd,
  });

  final bool scanning;
  final VoidCallback onScan;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = context.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 2, 0, 6),
      child: SizedBox(
        width: double.infinity,
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 2,
          children: [
            Text(
              l10n.tabServices,
              style: AppTextStyle.subheadline
                  .of(context)
                  .copyWith(color: scheme.onSurfaceVariant),
            ),
            Wrap(
              spacing: 4,
              runSpacing: 2,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _SectionAction(
                  key: const ValueKey('node-scan-ports'),
                  label: l10n.scanPorts,
                  loading: scanning,
                  onPressed: onScan,
                ),
                _SectionAction(
                  key: const ValueKey('node-add-service'),
                  label: l10n.addService,
                  glyph: Glyphs2.plus,
                  onPressed: onAdd,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionAction extends StatelessWidget {
  const _SectionAction({
    super.key,
    required this.label,
    required this.onPressed,
    this.glyph,
    this.loading = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final Glyph? glyph;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    final enabled = onPressed != null && !loading;
    final fg = scheme.primary;
    return TapFeedback(
      onTap: enabled ? onPressed : null,
      semanticsLabel: label,
      shape: AppShape.all(AppCorner.sm),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (loading) ...[
                SizedBox.square(
                  dimension: 14,
                  child: ActivityIndicator(size: 14, color: fg),
                ),
                const SizedBox(width: 6),
              ] else if (glyph != null) ...[
                GlyphIcon(glyph!, size: 14, color: fg),
                const SizedBox(width: 4),
              ],
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyle.footnote
                      .of(context, emphasized: true)
                      .copyWith(color: fg),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DetailsCard extends StatelessWidget {
  const _DetailsCard({
    required this.node,
    required this.expanded,
    required this.onToggle,
  });

  final NodeItem node;
  final bool expanded;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = context.colorScheme;
    final rows = <Widget>[
      if ((node.online ? null : node.lastSeenAt) case final seen?)
        _DetailRow(
          label: l10n.lastSeenLabel,
          child: Text(l10n.lastSeen(seen, DateTime.now())),
        ),
      if (node.owner.isNotEmpty)
        _DetailRow(label: l10n.owner, child: Text(node.owner)),
      if (node.tags.isNotEmpty)
        _DetailRow(
          label: l10n.tags,
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final tag in node.tags)
                TonalChip(
                  label: tag,
                  color: scheme.surfaceContainerHigh,
                  foregroundColor: scheme.onSurfaceVariant,
                ),
            ],
          ),
        ),
      if (node.expiryAt case final expiry?)
        _DetailRow(
          label: l10n.keyExpiry,
          child: Text(l10n.shortDate(expiry.toLocal())),
        ),
      _DetailRow(
        label: l10n.traffic,
        child: TrafficLabel(node: node),
      ),
    ];
    return Card(
      radius: AppCorner.listGroup,
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            key: const ValueKey('node-details-toggle'),
            container: true,
            button: true,
            expanded: expanded,
            label: node.os.isEmpty
                ? l10n.deviceDetails
                : '${l10n.deviceDetails}, ${node.os}',
            onTap: onToggle,
            excludeSemantics: true,
            child: TapFeedback(
              onTap: onToggle,
              shape: AppShape.all(AppCorner.listGroup),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          l10n.deviceDetails,
                          style: context.listTitleStyle,
                        ),
                      ),
                      if (node.os.isNotEmpty) ...[
                        const SizedBox(width: 12),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 120),
                          child: Text(
                            node.os,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.end,
                            style: context.listValueStyle,
                          ),
                        ),
                      ],
                      const SizedBox(width: 8),
                      RotatedBox(
                        quarterTurns: expanded ? 2 : 0,
                        child: GlyphIcon(
                          Glyphs.chevronDown,
                          size: 16,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          ExpandVisibility(
            visible: expanded,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final row in rows) ...[
                  const Padding(
                    padding: EdgeInsets.only(left: 16),
                    child: Divider(height: 0.5, thickness: 0.5),
                  ),
                  row,
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The SSH shell keeps running after its page closes; this reopens it.
class _SessionCard extends StatelessWidget {
  const _SessionCard({
    required this.session,
    required this.onResume,
    required this.onDisconnect,
  });

  final SshTerminal session;
  final VoidCallback onResume;
  final VoidCallback? onDisconnect;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    final l10n = AppLocalizations.of(context);
    return Card(
      radius: AppCorner.xxl,
      onPressed: onResume,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              alignment: Alignment.center,
              decoration: ShapeDecoration(
                color: scheme.primary.withValues(alpha: 0.16),
                shape: AppShape.all(12),
              ),
              child: GlyphIcon(
                Glyphs2.terminal,
                size: 20,
                color: scheme.primary,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.sshSessionRunning,
                    style: AppTextStyle.body.of(context, emphasized: true),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${session.user}@${session.node.name}:${session.port}',
                    style: context.listCaptionStyle,
                  ),
                ],
              ),
            ),
            TextButton(
              onPressed: onResume,
              style: ButtonStyle.from(minimumSize: const Size(44, 44)),
              child: Text(l10n.resume),
            ),
            IconButton(
              onPressed: onDisconnect,
              icon: const GlyphIcon(Glyphs.close, size: 18),
              tooltip: l10n.disconnect,
            ),
          ],
        ),
      ),
    );
  }
}

class _ScanResult extends StatelessWidget {
  const _ScanResult({
    required this.scanning,
    required this.ports,
    required this.error,
    required this.onAdd,
  });

  final bool scanning;
  final List<int>? ports;
  final String error;
  final ValueChanged<int> onAdd;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = context.colorScheme;
    final ports = this.ports;
    if (scanning) {
      return Row(
        children: [
          const SizedBox(width: 4),
          const ActivityIndicator(size: 16),
          const SizedBox(width: 10),
          Text(
            l10n.scanning,
            style: AppTextStyle.footnote
                .of(context)
                .copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
      );
    }
    if (error.isNotEmpty) return InlineNotice(text: error);
    if (ports == null || ports.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(left: 4),
        child: Text(
          l10n.scanNone,
          style: AppTextStyle.footnote
              .of(context)
              .copyWith(color: scheme.onSurfaceVariant),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionLabel(l10n.scanFound(ports.length)),
        GroupCard(
          dividerInset: 0,
          children: [
            for (final port in ports)
              ListRow(
                padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
                title: Text(
                  '$port',
                  style: AppTextStyle.body
                      .of(context, emphasized: true)
                      .copyWith(fontFamily: 'DejaVuSansMono'),
                ),
                subtitle: Text(
                  httpsPorts.contains(port) ? 'https' : 'http',
                  style: context.listCaptionStyle,
                ),
                trailing: IconButton(
                  onPressed: () => onAdd(port),
                  icon: const GlyphIcon(Glyphs2.plus),
                  tooltip: l10n.addService,
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _PingLabel extends StatelessWidget {
  const _PingLabel({
    required this.pinging,
    required this.result,
    required this.onRetry,
  });

  final bool pinging;
  final PingResult? result;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    final l10n = AppLocalizations.of(context);
    final result = this.result;
    final failed = result != null && !pinging && !result.ok;
    final String text;
    if (pinging || result == null) {
      text = l10n.pinging;
    } else if (failed) {
      text = l10n.pingFailed(result.error ?? '');
    } else {
      final latency = result.latencyMs;
      final derp = result.derp ?? '';
      // A disco ping reports an endpoint for direct UDP and a region code when
      // it had to go through DERP.
      final endpoint = result.endpoint ?? '';
      final path = derp.isNotEmpty
          ? l10n.pingRelay(derp)
          : endpoint.isNotEmpty
          ? '${l10n.pingDirect} · $endpoint'
          : '';
      text = [
        if (latency != null) '${latency.toStringAsFixed(1)} ms',
        if (path.isNotEmpty) path,
      ].join(' · ');
    }
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Row(
        children: [
          Flexible(
            child: Semantics(
              liveRegion: true,
              child: FadeThrough(
                child: Text(
                  key: ValueKey(text),
                  text,
                  style: AppTextStyle.footnote
                      .of(context)
                      .copyWith(
                        color: failed ? scheme.error : scheme.onSurfaceVariant,
                      ),
                ),
              ),
            ),
          ),
          if (failed) ...[
            const SizedBox(width: 8),
            TextButton(
              onPressed: onRetry,
              style: ButtonStyle.from(minimumSize: const Size(44, 44)),
              child: Text(l10n.retry),
            ),
          ],
        ],
      ),
    );
  }
}

class _AddressRow extends StatefulWidget {
  _AddressRow(this.value) : super(key: ValueKey(value));

  final String value;

  @override
  State<_AddressRow> createState() => _AddressRowState();
}

class _AddressRowState extends State<_AddressRow> {
  Timer? _reset;
  bool? _copied;

  @override
  void dispose() {
    _reset?.cancel();
    super.dispose();
  }

  Future<void> _copy() async {
    var success = true;
    try {
      await Clipboard.setData(ClipboardData(text: widget.value));
    } on Exception {
      success = false;
    }
    if (!mounted) return;
    _reset?.cancel();
    setState(() => _copied = success);
    _reset = Timer(
      const Duration(seconds: 3),
      () => setState(() => _copied = null),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = context.colorScheme;
    return Semantics(
      container: true,
      button: true,
      excludeSemantics: true,
      label: widget.value,
      liveRegion: _copied != null,
      value: switch (_copied) {
        true => l10n.terminalCopied,
        false => l10n.copyFailed,
        null => null,
      },
      hint: l10n.copy,
      onTap: _copy,
      child: DecorationListItem(
        onPressed: _copy,
        minHeight: 48,
        title: Text(
          widget.value,
          style: AppTextStyle.subheadline
              .of(context)
              .copyWith(fontFamily: 'DejaVuSansMono'),
        ),
        subtitle: _copied == false
            ? Text(
                l10n.copyFailed,
                style: context.listCaptionStyle.copyWith(color: scheme.error),
              )
            : null,
        trailing: _copied == true
            ? GlyphIcon(Glyphs.check, size: 17, color: scheme.success)
            : GlyphIcon(Glyphs.copy, size: 17, color: scheme.onSurfaceVariant),
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: OverflowBar(
          alignment: MainAxisAlignment.spaceBetween,
          spacing: 16,
          overflowSpacing: 4,
          overflowAlignment: OverflowBarAlignment.start,
          children: [
            Text(label, style: context.listTitleStyle),
            DefaultTextStyle(style: context.listValueStyle, child: child),
          ],
        ),
      ),
    );
  }
}

/// The agents card on the node page: how many agents herdr reports on this
/// node, who is blocked, and a badge that spins while one of them works
/// (Kotlin's `HerdrSummary`). Without herdr, or without agents, it says so
/// instead of showing sample data.
class _AgentsSection extends StatelessWidget {
  const _AgentsSection({required this.node, required this.onOpen});

  final NodeItem node;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final backend = BackendScope.of(context);
    final herdr = backend.herdr;
    if (herdr == null) {
      return _AgentsCard(
        summary: demoData ? 'herdr · ${l10n.demo}' : l10n.herdrNeedsBackend,
        onOpen: onOpen,
      );
    }
    return ListenableBuilder(
      listenable: herdr,
      builder: (context, _) {
        final target = herdr.node.isEmpty
            ? backend.herdrAttempt.node
            : herdr.node;
        final matches =
            target == node.name || backend.peerForHost(target) == node;
        final summary = switch (herdr.link) {
          _ when !matches =>
            herdr.ready
                ? '${l10n.herdrConnected} · $target'
                : l10n.herdrNotConnected,
          HerdrLink.connecting => l10n.herdrDialing,
          HerdrLink.failed || HerdrLink.notInstalled || HerdrLink.notRunning =>
            herdr.failure == HerdrFailure.timeout
                ? l10n.herdrTimedOut
                : l10n.herdrFailure(target, herdr.failure),
          HerdrLink.ready when herdr.agentsLoadFailed =>
            l10n.herdrAgentsLoadFailed,
          HerdrLink.ready when !herdr.agentsLoaded => l10n.herdrLoadingAgents,
          HerdrLink.ready when herdr.agents.isEmpty => l10n.herdrNoAgents,
          HerdrLink.ready => null,
          _ => l10n.herdrNotConnected,
        };
        if (summary != null) {
          return _AgentsCard(summary: summary, onOpen: onOpen);
        }
        final agents = herdr.agents;
        final blocked = agents
            .where((a) => a.status == HerdrStatus.blocked)
            .length;
        final working = agents
            .where((a) => a.status == HerdrStatus.working)
            .length;
        return _AgentsCard(
          summary: [
            l10n.agentsCount(agents.length),
            if (working > 0) l10n.agentsWorkingCount(working),
            if (blocked > 0) l10n.agentsBlockedCount(blocked),
          ].join(' · '),
          blocked: blocked > 0,
          working: working > 0,
          onOpen: onOpen,
        );
      },
    );
  }
}

class _AgentsCard extends StatelessWidget {
  const _AgentsCard({
    required this.summary,
    required this.onOpen,
    this.blocked = false,
    this.working = false,
  });

  final String summary;
  final VoidCallback onOpen;
  final bool blocked;
  final bool working;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    final l10n = AppLocalizations.of(context);
    final tint = blocked
        ? scheme.warning
        : working
        ? scheme.success
        : scheme.primary;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: RowSemantics(
        key: const ValueKey('node-agents'),
        label: '${l10n.agentsTitle}, $summary',
        onTap: onOpen,
        child: Card(
          onPressed: onOpen,
          padding: EdgeInsets.zero,
          radius: AppCorner.listGroup,
          child: ListRow(
            leading: ShapeBadge(
              shape: blocked ? BlobShape.softBurst : BlobShape.cookie9,
              color: tint.withValues(alpha: 0.14),
              size: 38,
              spin: working,
              child: GlyphIcon(Glyphs2.agents, size: 20, color: tint),
            ),
            title: Text(l10n.agentsTitle),
            subtitle: Text(
              summary,
              style: context.listCaptionStyle.copyWith(
                color: blocked ? tint : null,
              ),
            ),
            trailing: GlyphIcon(
              Glyphs.chevronForward,
              size: 16,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}
