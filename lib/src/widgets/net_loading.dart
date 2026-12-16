import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart';

import '../backend.dart';
import '../l10n.dart';
import 'controls.dart';

class TailnetStatus extends StatelessWidget {
  const TailnetStatus({super.key, this.compact = false});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    final backend = BackendScope.of(context);
    final l10n = AppLocalizations.of(context);
    final message = switch (backend) {
      TaildeckBackend(approvalPending: true) => l10n.nodeApproval,
      TaildeckBackend(nodeStopped: true) => l10n.nodeStopped,
      TaildeckBackend(state: BackendState.error) => l10n.nodeStartFailed,
      TaildeckBackend(statusFailed: true) => l10n.nodeStatusFailed,
      TaildeckBackend(slow: true) => l10n.tailnetSlow,
      _ => null,
    };
    if (message == null) {
      return NetLoading(
        title: l10n.tailnetWaiting,
        caption: l10n.tailnetWaitingBody,
        compact: compact,
      );
    }
    final restart = backend.nodeStopped || backend.state == BackendState.error;
    return Card(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          Semantics(
            liveRegion: true,
            child: Text(message, style: context.listTitleStyle),
          ),
          if ((backend.state == BackendState.error || backend.statusFailed) &&
              backend.error.isNotEmpty)
            Text(backend.error, style: context.listCaptionStyle),
          LoadingButton(
            label: restart ? l10n.retry : l10n.checkAgain,
            loading: backend.retrying,
            onPressed: backend.retryTailnet,
          ),
        ],
      ),
    );
  }
}

/// The page relay for an initial load, or a small inline arc above saved content.
class NetLoading extends StatelessWidget {
  const NetLoading({
    super.key,
    required this.title,
    this.caption,
    this.compact = false,
  });

  final String title;
  final String? caption;

  final bool compact;

  @override
  Widget build(BuildContext context) {
    final label = Text(
      title,
      textAlign: compact ? TextAlign.start : TextAlign.center,
      style: AppTextStyle.subheadline.of(context, emphasized: true),
    );
    return Semantics(
      liveRegion: true,
      label: [title, ?caption].join(' '),
      excludeSemantics: true,
      child: compact
          ? Row(
              spacing: 10,
              children: [
                const ActivityIndicator(size: 18),
                Expanded(child: label),
              ],
            )
          : ConstrainedBox(
              constraints: BoxConstraints(
                minHeight:
                    (MediaQuery.sizeOf(context).height -
                            context.contentTopPadding -
                            context.bottomInset -
                            40)
                        .clamp(0.0, 620.0),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const ActivityIndicator.page(),
                  label,
                  if (caption case final caption?) ...[
                    const SizedBox(height: 6),
                    Text(
                      caption,
                      textAlign: TextAlign.center,
                      style: AppTextStyle.footnote
                          .of(context)
                          .copyWith(
                            color: context.colorScheme.onSurfaceVariant,
                          ),
                    ),
                  ],
                ],
              ),
            ),
    );
  }
}
