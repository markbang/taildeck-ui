import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import '../data.dart';
import '../glyphs.dart';
import '../l10n.dart';
import 'foundation.dart';

/// The network path is independent of the SSH and herdr handshake.
class HerdrRoute extends StatelessWidget {
  const HerdrRoute({super.key, required this.local, required this.peer});

  final NodeItem local;
  final NodeItem peer;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    final l10n = AppLocalizations.of(context);
    final path = peer.pathLabel(l10n);
    final color = peer.direct ? scheme.primary : scheme.onSurfaceVariant;
    final line = Expanded(
      child: Container(height: 1.5, color: color.withValues(alpha: 0.5)),
    );
    return Semantics(
      identifier: 'herdr-route',
      image: true,
      container: true,
      excludeSemantics: true,
      label: '${l10n.thisDeviceSection} ${local.name}, ${peer.name}, $path',
      child: Card(
        inert: true,
        radius: AppCorner.listGroup,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 16),
        child: Column(
          spacing: 8,
          children: [
            Row(
              children: [
                Expanded(flex: 3, child: Center(child: NodeBadge(local))),
                Expanded(
                  flex: 4,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    spacing: 8,
                    children: [
                      line,
                      GlyphIcon(
                        peer.direct ? Glyphs2.bolt : Glyphs2.relay,
                        size: 20,
                        color: color,
                      ),
                      line,
                    ],
                  ),
                ),
                Expanded(flex: 3, child: Center(child: NodeBadge(peer))),
              ],
            ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (index, label) in [
                  local.name,
                  path,
                  peer.name,
                ].indexed)
                  Expanded(
                    flex: index == 1 ? 4 : 3,
                    child: Text(
                      label,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: index == 1
                          ? context.listCaptionStyle.copyWith(color: color)
                          : AppTextStyle.footnote.of(context, emphasized: true),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
