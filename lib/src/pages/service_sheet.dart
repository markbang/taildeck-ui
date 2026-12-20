import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import '../backend.dart';
import '../data.dart';
import '../demo/demo.dart';
import '../l10n.dart';
import '../motion.dart';
import '../services.dart';
import '../widgets/controls.dart';
import '../widgets/entry_row.dart';
import '../widgets/foundation.dart';
import '../widgets/select_row.dart';
import '../widgets/bottom_sheet.dart';

List<NodeItem> serviceNodes(TaildeckBackend backend) => backend.tailnetPending
    ? const []
    : backend.available
    ? backend.nodes
    : (demoData ? [demoSelfNode, ...demoPeers] : const <NodeItem>[]);

/// Adds a service, or edits [initial]. Returns null when dismissed.
Future<Service?> showServiceSheet(
  BuildContext context, {
  List<NodeItem> nodes = const [],
  TaildeckBackend? backend,
  Service? initial,
  String? initialNode,
  int? initialPort,
  Future<void> Function(Service service)? onSave,
}) {
  Widget sheet(List<NodeItem> nodes) => _ServiceSheet(
    nodes: nodes,
    initial: initial,
    initialNode: initialNode,
    initialPort: initialPort,
    onSave: onSave,
  );
  return showMotionSheet<Service>(
    context: context,
    builder: (context) => backend == null
        ? sheet(nodes)
        : ListenableBuilder(
            listenable: backend,
            builder: (context, child) => sheet(serviceNodes(backend)),
          ),
  );
}

class _ServiceSheet extends StatefulWidget {
  const _ServiceSheet({
    required this.nodes,
    this.initial,
    this.initialNode,
    this.initialPort,
    this.onSave,
  });

  final List<NodeItem> nodes;
  final Service? initial;
  final String? initialNode;
  final int? initialPort;
  final Future<void> Function(Service service)? onSave;

  @override
  State<_ServiceSheet> createState() => _ServiceSheetState();
}

class _ServiceSheetState extends State<_ServiceSheet> {
  late String _node;
  late String _scheme;
  late final TextEditingController _name;
  late final TextEditingController _port;
  late final TextEditingController _path;
  bool _showSchemePath = false;
  bool _busy = false;
  String _error = '';

  @override
  void initState() {
    super.initState();
    final initial = widget.initial;
    final seedPort = widget.initialPort;
    _node = initial?.node ?? widget.initialNode ?? _firstNode();
    _scheme =
        initial?.scheme ??
        (seedPort != null && httpsPorts.contains(seedPort) ? 'https' : 'http');
    _name = TextEditingController(text: initial?.name ?? '');
    _port = TextEditingController(
      text: initial == null
          ? (seedPort?.toString() ?? '')
          : initial.port.toString(),
    );
    _path = TextEditingController(
      text: initial == null ? '/' : _pathOf(initial),
    );
  }

  @override
  void didUpdateWidget(covariant _ServiceSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_node.isEmpty) _node = _firstNode();
  }

  String _firstNode() {
    for (final node in widget.nodes) {
      if (node.online && !node.isSelf) return node.name;
    }
    for (final node in widget.nodes) {
      if (node.online) return node.name;
    }
    return widget.nodes.isEmpty ? '' : widget.nodes.first.name;
  }

  static String _pathOf(Service service) {
    final uri = service.uri;
    if (uri == null) return '/';
    final path = uri.path.isEmpty ? '/' : uri.path;
    return uri.hasQuery ? '$path?${uri.query}' : path;
  }

  String _schemePathSummary() {
    final raw = _path.text.trim();
    final path = raw.isEmpty ? '/' : (raw.startsWith('/') ? raw : '/$raw');
    return '$_scheme · $path';
  }

  void _toggleSchemePath() {
    if (_busy) return;
    setState(() => _showSchemePath = !_showSchemePath);
  }

  @override
  void dispose() {
    _name.dispose();
    _port.dispose();
    _path.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final port = portValue(_port.text);
    if (_busy || port == null || _node.isEmpty) return;
    final service = Service(
      id: widget.initial?.id ?? ServiceStore.newId(),
      node: _node,
      name: _name.text.trim().isEmpty ? '$port' : _name.text.trim(),
      url: serviceUrl(
        node: _node,
        scheme: _scheme,
        port: port,
        path: _path.text,
      ),
    );
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      await widget.onSave?.call(service);
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.of(context).pop(service);
      }
    } on Object catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = AppLocalizations.of(context).serviceSaveFailed('$error');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) =>
      PopScope(canPop: !_busy, child: _buildForm(context));

  Widget _buildForm(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = context.colorScheme;
    final editing = widget.initial != null;
    final nodes = [for (final node in widget.nodes) node.name];
    if (_node.isNotEmpty && !nodes.contains(_node)) nodes.insert(0, _node);
    final portText = _port.text.trim();
    final portError = portText.isNotEmpty && portValue(portText) == null;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        22,
        20,
        20 + MediaQuery.paddingOf(context).bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    editing ? l10n.editService : l10n.addService,
                    style: AppTextStyle.title2.of(context, emphasized: true),
                  ),
                ),
                IconButton(
                  onPressed: _busy
                      ? null
                      : () => Navigator.of(context).maybePop(),
                  icon: const GlyphIcon(Glyphs.close),
                  tooltip: l10n.close,
                ),
              ],
            ),
            const SizedBox(height: 14),
            generateGroup([
              SelectRow<String>(
                label: l10n.serviceNode,
                value: _node,
                options: [for (final node in nodes) (node, node)],
                enabled: !_busy && nodes.isNotEmpty,
                onChanged: (value) => setState(() => _node = value),
              ),
              EntryRow(
                label: l10n.servicePort,
                controller: _port,
                hintText: l10n.servicePortHint,
                enabled: !_busy,
                numeric: true,
                errorText: portError ? l10n.portInvalid : null,
                onChanged: (_) => setState(() {}),
              ),
              EntryRow(
                label: l10n.serviceName,
                controller: _name,
                hintText: l10n.serviceNameHint,
                enabled: !_busy,
              ),
            ]),
            const SizedBox(height: 12),
            AnimatedContentSize(
              child: generateGroup([
                Semantics(
                  container: true,
                  button: true,
                  expanded: _showSchemePath,
                  enabled: !_busy,
                  label:
                      '${l10n.serviceSchemeAndPath}, ${_schemePathSummary()}',
                  onTap: _busy ? null : _toggleSchemePath,
                  excludeSemantics: true,
                  child: Opacity(
                    opacity: _busy ? 0.55 : 1,
                    child: DecorationListItem(
                      key: const ValueKey('service-scheme-path-toggle'),
                      title: Text(l10n.serviceSchemeAndPath),
                      onPressed: _busy ? null : _toggleSchemePath,
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          RowValue(_schemePathSummary(), maxWidth: 160),
                          const SizedBox(width: 6),
                          AnimatedRotation(
                            turns: _showSchemePath ? 0.5 : 0,
                            duration: motionDuration(context, chevron),
                            curve: context.disableAnimations
                                ? Curves.linear
                                : chevron.curve,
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
                if (_showSchemePath) ...[
                  SelectRow<String>(
                    label: l10n.serviceScheme,
                    value: _scheme,
                    options: const [('http', 'http'), ('https', 'https')],
                    enabled: !_busy,
                    onChanged: (value) => setState(() => _scheme = value),
                  ),
                  EntryRow(
                    label: l10n.servicePath,
                    controller: _path,
                    hintText: l10n.servicePathHint,
                    enabled: !_busy,
                    onChanged: (_) => setState(() {}),
                  ),
                ],
              ]),
            ),
            if (_error.isNotEmpty) ...[
              const SizedBox(height: 12),
              Semantics(liveRegion: true, child: InlineNotice(text: _error)),
            ],
            const SizedBox(height: 16),
            LoadingButton(
              label: l10n.save,
              loading: _busy,
              onPressed: _busy || portValue(_port.text) == null || _node.isEmpty
                  ? null
                  : _save,
            ),
          ],
        ),
      ),
    );
  }
}
