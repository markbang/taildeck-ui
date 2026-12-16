import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart';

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
