import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import '../backend.dart';
import '../connection_memory.dart';
import '../data.dart';
import '../demo/demo.dart';
import '../l10n.dart';
import '../glyphs.dart';
import '../motion.dart';
import '../widgets/controls.dart';
import '../widgets/foundation.dart';
import '../widgets/net_loading.dart';

class NodesPage extends StatefulWidget {
  const NodesPage({
    super.key,
    required this.onOpenNode,
    required this.onToggleTheme,
    this.onNodeActions,
    this.connecting = const {},
  });

  /// A tap: the device's saved connection, or its actions.
  final ValueChanged<NodeItem> onOpenNode;

  /// A long press (or secondary click): the actions, always.
  final ValueChanged<NodeItem>? onNodeActions;

  /// `deviceKey`s dialing their saved connection.
  final Set<String> connecting;
  final VoidCallback onToggleTheme;

  @override
  State<NodesPage> createState() => _NodesPageState();
}

class _NodesPageState extends State<NodesPage> {
  final _search = TextEditingController();
  String _query = '';
  bool _showTraffic = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  bool _matches(NodeItem node) => [
    node.name,
    node.dns,
    node.os,
    ...node.addresses,
    ...node.tags,
  ].any((text) => text.toLowerCase().contains(_query));

  @override
  Widget build(BuildContext context) {
    final onOpenNode = widget.onOpenNode;
    final onNodeActions = widget.onNodeActions;
    final scheme = context.colorScheme;
    final l10n = AppLocalizations.of(context);
    final backend = BackendScope.of(context);
    // Until the netmap is in, the node has no name and no peers to report:
    // the page keeps its loading state rather than drawing that as the node.
    final live =
        backend.available && backend.tailnetReady && backend.self != null;
    // The preview draws the demo tailnet; a release build only ever shows what
    // the node reports, and says so when it reports nothing.
    final self = live ? backend.self : (demoData ? demoSelfNode : null);
    final nodes = live
        ? backend.peers
        : (demoData ? demoPeers : const <NodeItem>[]);
    final filtered = _query.isEmpty ? nodes : nodes.where(_matches);
    final online = filtered.where((node) => node.online).toList();
    final offline = filtered.where((node) => !node.online).toList();
    // Nothing to show yet: the node is coming up, not missing.
    final starting = backend.tailnetPending;
    return PageBody(
      title: live ? backend.tailnet : (demoData ? demoTailnet : l10n.tabNodes),
      onRefresh: live ? backend.refresh : null,
      trailing: IconButton(
        onPressed: widget.onToggleTheme,
        icon: const GlyphIcon(Glyphs2.sun),
        tooltip: AppLocalizations.of(context).theme,
      ),
      children: [
        if (!backend.available && !kIsWeb) ...[
          InlineNotice(text: l10n.backendUnavailable),
          const SizedBox(height: 14),
        ],
        if (!starting) ...[
          SearchField(
            controller: _search,
            hintText: l10n.searchNodes,
            fill: SurfaceLevel.card.colorOf(scheme),
            autocorrect: false,
            onChanged: (value) =>
                setState(() => _query = value.trim().toLowerCase()),
          ),
          const SizedBox(height: 14),
        ],
        if (starting) ...[
          TailnetStatus(compact: backend.peers.isNotEmpty),
          if (backend.peers.isNotEmpty) ...[
            SectionLabel(l10n.lastKnownNodes),
            GroupCard(
              children: [
                for (final node in backend.peers)
                  Padding(
                    padding: const EdgeInsets.all(14),
                    child: Text(
                      '${node.name} · ${node.ip}',
                      style: context.listCaptionStyle,
                    ),
                  ),
              ],
            ),
          ],
        ] else if (self case final self? when _query.isEmpty) ...[
          Reveal(
            key: const ValueKey('self-card'),
            child: _SelfCard(
              node: self,
              expanded: _showTraffic,
              onToggle: online.isEmpty
                  ? null
                  : () => setState(() => _showTraffic = !_showTraffic),
              peers: online,
              connecting: widget.connecting,
              onOpenNode: onOpenNode,
              onNodeActions: onNodeActions,
            ),
          ),
          const SizedBox(height: 14),
        ],
        if (!starting && online.isEmpty && offline.isEmpty)
          EmptyPage(
            label: _query.isEmpty ? l10n.nodesEmpty : l10n.noSearchResults,
            illustration: _query.isEmpty
                ? PageIllustration.nodes
                : Illustration.search,
          ),
        if (!starting)
          for (final (label, peers) in [
            (l10n.online, online),
            (l10n.offline, offline),
          ])
            if (peers.isNotEmpty) ...[
              SectionLabel('$label · ${peers.length}'),
              Reveal(
                key: ValueKey(peers.first.online),
                index: 1,
                child: AnimatedGroupCard(
                  dividerInset: 68,
                  children: [
                    for (final node in peers)
                      _PeerRow(
                        key: ValueKey(deviceKey(node)),
                        node: node,
                        saved: switch (backend.connectionFor(node)) {
                          final saved? when saved.ready => saved,
                          _ => null,
                        },
                        connecting: widget.connecting.contains(deviceKey(node)),
                        onTap: () => onOpenNode(node),
                        onLongPress: onNodeActions == null
                            ? null
                            : () => onNodeActions(node),
                      ),
                  ],
                ),
              ),
            ],
      ],
    );
  }
}

class _SelfCard extends StatelessWidget {
  const _SelfCard({
    required this.node,
    required this.peers,
    required this.expanded,
    required this.onToggle,
    required this.connecting,
    required this.onOpenNode,
    this.onNodeActions,
  });

  final NodeItem node;
  final List<NodeItem> peers;
  final bool expanded;
  final VoidCallback? onToggle;
  final Set<String> connecting;

  final ValueChanged<NodeItem> onOpenNode;
  final ValueChanged<NodeItem>? onNodeActions;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    final l10n = AppLocalizations.of(context);
    return Card(
      radius: AppCorner.listGroup,
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            container: true,
            button: onToggle != null,
            expanded: onToggle == null ? null : expanded,
            hint: onToggle == null ? null : l10n.peerTraffic,
            onTap: onToggle,
            excludeSemantics: true,
            label: l10n.nodeSemantics(
              '${l10n.thisDeviceSection} · ${node.name}',
              online: node.online,
              ip: node.ip,
              direct: node.direct,
              relay: node.relay,
            ),
            child: TapFeedback(
              onTap: onToggle,
              shape: AppShape.all(AppCorner.listGroup),
              child: ListRow(
                minVerticalPadding: 16,
                horizontalTitleGap: 8,
                leading: NodeBadge(node, size: 44),
                title: Text(
                  node.name,
                  style: AppTextStyle.title3.of(context, emphasized: true),
                ),
                subtitle: Text(
                  l10n.thisDevice(node.ip),
                  style: context.listCaptionStyle,
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 8,
                  children: [
                    StatusPill(
                      label: node.online ? l10n.online : l10n.offline,
                      tint: node.online
                          ? scheme.success
                          : scheme.onSurfaceVariant,
                      dot: true,
                    ),
                    if (onToggle != null)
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
          ExpandVisibility(
            visible: expanded && peers.isNotEmpty,
            child: Builder(builder: _traffic),
          ),
        ],
      ),
    );
  }

  Widget _traffic(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 0, 16, 8),
      child: Column(
        children: [
          for (var i = 0; i < peers.length; i++)
            RowSemantics(
              label: connecting.contains(deviceKey(peers[i]))
                  ? '${peers[i].name}, ${l10n.connecting}'
                  : '${peers[i].name}, ${l10n.trafficSemantics(peers[i].rx, peers[i].tx)}',
              onTap: () => onOpenNode(peers[i]),
              onLongPress: onNodeActions == null
                  ? null
                  : () => onNodeActions!(peers[i]),
              child: _LongPress(
                onLongPress: onNodeActions == null
                    ? null
                    : () => onNodeActions!(peers[i]),
                child: TapFeedback(
                  onTap: () => onOpenNode(peers[i]),
                  child: SizedBox(
                    height: 44,
                    child: Row(
                      children: [
                        Connector(isLast: i == peers.length - 1),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            peers[i].name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyle.subheadline.of(
                              context,
                              emphasized: true,
                            ),
                          ),
                        ),
                        if (connecting.contains(deviceKey(peers[i])))
                          const ActivityIndicator(size: 18)
                        else
                          TrafficLabel(node: peers[i]),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Long press and secondary click open a device's actions; the tap stays
/// with the row's own press feedback.
class _LongPress extends StatelessWidget {
  const _LongPress({required this.onLongPress, required this.child});

  final VoidCallback? onLongPress;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (onLongPress == null) return child;
    return GestureDetector(
      onLongPress: onLongPress,
      onSecondaryTap: onLongPress,
      excludeFromSemantics: true,
      child: child,
    );
  }
}

class _PeerRow extends StatelessWidget {
  const _PeerRow({
    super.key,
    required this.node,
    required this.onTap,
    this.onLongPress,
    this.saved,
    this.connecting = false,
  });

  final NodeItem node;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  /// The saved connection a tap uses; null when the tap opens the actions.
  final SavedConnection? saved;
  final bool connecting;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    final l10n = AppLocalizations.of(context);
    final now = DateTime.now();
    final seenAt = node.online ? null : node.lastSeenAt;
    final seen = seenAt == null ? null : l10n.lastSeen(seenAt, now);
    final saved = this.saved;
    final method = connecting
        ? l10n.connecting
        : saved == null
        ? null
        : connectionLabel(l10n, saved);
    final nodeLabel = l10n.nodeSemantics(
      node.name,
      online: node.online,
      ip: node.ip,
      direct: node.direct,
      relay: node.relay,
      lastSeen: seenAt == null ? null : l10n.lastSeenSpoken(seenAt, now),
    );
    final identity = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 1,
      children: [
        Text(node.name, style: AppTextStyle.body.of(context, emphasized: true)),
        Text(
          seen == null ? node.ip : '${node.ip} · $seen',
          style: context.listCaptionStyle,
        ),
        if (method != null)
          Text(
            method,
            key: const ValueKey('saved-connection'),
            style: context.listCaptionStyle,
          ),
      ],
    );
    return RowSemantics(
      label: method == null ? nodeLabel : '$nodeLabel, $method',
      hint: onLongPress == null ? null : l10n.nodeActionsHint,
      onTap: onTap,
      onLongPress: onLongPress,
      child: _LongPress(
        onLongPress: onLongPress,
        child: TapFeedback(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                NodeBadge(node),
                const SizedBox(width: 12),
                Expanded(
                  child: OverflowBar(
                    alignment: MainAxisAlignment.spaceBetween,
                    spacing: 8,
                    overflowSpacing: 5,
                    overflowAlignment: OverflowBarAlignment.start,
                    children: [
                      identity,
                      if (node.online && !connecting) PathBadge(node: node),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                if (connecting)
                  const ActivityIndicator(size: 18)
                else
                  GlyphIcon(
                    switch (saved?.action) {
                      ConnectionAction.ssh => Glyphs2.terminal,
                      ConnectionAction.ping => Glyphs2.ping,
                      null => Glyphs.chevronForward,
                    },
                    size: 16,
                    color: scheme.onSurfaceVariant,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
