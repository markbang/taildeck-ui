import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

/// Pull progress lives below the floating header; the request owns the busy state.
class PullToRefresh extends StatefulWidget {
  const PullToRefresh({
    super.key,
    required this.onRefresh,
    required this.child,
  });

  final Future<void> Function() onRefresh;
  final Widget child;

  /// Distance pulled before a release refreshes, and half of the drag becomes
  /// that distance (`PullToRefreshDefaults.PositionalThreshold`, and the
  /// modifier's 0.5 multiplier).
  static const threshold = 80.0;
  static const _dragMultiplier = 0.5;
  static const _indicatorSize = 40.0;

  @override
  State<PullToRefresh> createState() => _PullToRefreshState();
}

class _PullToRefreshState extends State<PullToRefresh>
    with SingleTickerProviderStateMixin {
  late final _offset = AnimationController.unbounded(vsync: this);
  double _pulled = 0;
  bool _refreshing = false;
  bool _dragging = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _offset.duration = context.motionDuration(
      const Duration(milliseconds: 180),
    );
  }

  @override
  void dispose() {
    _offset.dispose();
    super.dispose();
  }

  bool _onScroll(ScrollNotification notification) {
    if (_refreshing ||
        notification.depth != 0 ||
        notification.metrics.axis != Axis.vertical) {
      return false;
    }
    if (notification is ScrollStartNotification &&
        notification.dragDetails != null) {
      _dragging = true;
    } else if (_dragging &&
        notification is OverscrollNotification &&
        notification.dragDetails != null) {
      final delta = -notification.overscroll;
      if (delta > 0) {
        _pulled += delta;
        _offset.value = math.min(
          _pulled * PullToRefresh._dragMultiplier,
          PullToRefresh.threshold * 1.4,
        );
      }
    } else if (notification is ScrollUpdateNotification &&
        notification.dragDetails != null) {
      // Scrolling back up takes the pull away again.
      if (notification.scrollDelta != null && notification.scrollDelta! > 0) {
        _pulled = math.max(0, _pulled - notification.scrollDelta!);
        _offset.value = math.min(
          _pulled * PullToRefresh._dragMultiplier,
          PullToRefresh.threshold * 1.4,
        );
      }
    }
    if (notification is ScrollEndNotification && _dragging) {
      _dragging = false;
      _settle();
    }
    return false;
  }

  Future<void> _settle() async {
    if (_offset.value < PullToRefresh.threshold) {
      _pulled = 0;
      await _offset.animateTo(0, curve: Curves.easeOut);
      return;
    }
    setState(() => _refreshing = true);
    _offset.animateTo(PullToRefresh.threshold, curve: Curves.easeOut);
    try {
      await widget.onRefresh();
    } finally {
      if (mounted) {
        setState(() => _refreshing = false);
        _pulled = 0;
        await _offset.animateTo(0, curve: Curves.easeOut);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollNotification>(
      onNotification: _onScroll,
      child: Stack(
        children: [
          widget.child,
          Positioned.fill(
            top: context.contentTopPadding,
            child: IgnorePointer(
              child: ClipRect(
                child: AnimatedBuilder(
                  animation: _offset,
                  builder: (context, _) {
                    final fraction = (_offset.value / PullToRefresh.threshold)
                        .clamp(0.0, 1.0);
                    if (fraction == 0) return const SizedBox.shrink();
                    return Align(
                      alignment: Alignment.topCenter,
                      child: Transform.translate(
                        offset: Offset(
                          0,
                          _offset.value - PullToRefresh._indicatorSize,
                        ),
                        child: Opacity(
                          opacity: fraction,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: SurfaceLevel.card.colorOf(
                                context.colorScheme,
                              ),
                            ),
                            child: SizedBox.square(
                              dimension: PullToRefresh._indicatorSize,
                              child: Center(
                                child: _refreshing
                                    ? const ActivityIndicator(size: 22)
                                    : Transform.rotate(
                                        angle: fraction * math.pi,
                                        child: const GlyphIcon(
                                          Glyphs.chevronDown,
                                          size: 18,
                                        ),
                                      ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
