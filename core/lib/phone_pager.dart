import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart' show Drag;

/// Phone tabs as swipeable pages (Guide, Home, Stats), kept alive between swipes.
///
/// Sideways scrollers inside a page (Home hero and rails, the guide grid, stats chips) keep the
/// drag while they can scroll. Once one is at its edge, the rest of the same drag moves the pager,
/// so a page full of rails can still be swiped away. [enabled] false locks the pager (the phone
/// stats full table).
class PhonePager extends StatefulWidget {
  final PageController controller;
  final List<Widget> pages;
  final ValueChanged<int> onPageChanged;
  final bool enabled;
  const PhonePager({super.key, required this.controller, required this.pages, required this.onPageChanged, this.enabled = true});

  @override
  State<PhonePager> createState() => _PhonePagerState();
}

class _PhonePagerState extends State<PhonePager> {
  /// The pager drag an inner scroller handed off at its edge, until that scroller's drag ends.
  Drag? _drag;

  bool _onScroll(ScrollNotification n) {
    if (n.depth == 0 || n.metrics.axis != Axis.horizontal || !widget.enabled || !widget.controller.hasClients) return false;
    if (n is OverscrollNotification && n.dragDetails != null) {
      final d = n.dragDetails!;
      _drag ??= widget.controller.position.drag(DragStartDetails(globalPosition: d.globalPosition, localPosition: d.localPosition), () => _drag = null);
      _drag!.update(d);
    } else if (n is ScrollEndNotification) {
      _drag?.end(n.dragDetails ?? DragEndDetails(primaryVelocity: 0));
      _drag = null;
    }
    return false;
  }

  @override
  void dispose() {
    _drag?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final behavior = ScrollConfiguration.of(context);
    return ScrollConfiguration(
      behavior: behavior.copyWith(physics: HorizontalClampPhysics(parent: behavior.getScrollPhysics(context))),
      child: NotificationListener<ScrollNotification>(
        onNotification: _onScroll,
        child: PageView(
          controller: widget.controller,
          physics: widget.enabled ? null : const NeverScrollableScrollPhysics(),
          onPageChanged: widget.onPageChanged,
          children: [for (final p in widget.pages) _KeepAlive(child: p)],
        ),
      ),
    );
  }
}

/// Clamps sideways scrolling at the edges (as Android does) and leaves vertical scrolling to the
/// platform physics, so iOS keeps its vertical bounce and pull to refresh. Clamped scrollers report
/// overscroll, which is what lets [PhonePager] take over at an edge; bouncing ones never do.
class HorizontalClampPhysics extends ScrollPhysics {
  const HorizontalClampPhysics({super.parent});

  static const _clamp = ClampingScrollPhysics();

  @override
  HorizontalClampPhysics applyTo(ScrollPhysics? ancestor) => HorizontalClampPhysics(parent: buildParent(ancestor));

  @override
  double applyBoundaryConditions(ScrollMetrics position, double value) =>
      position.axis == Axis.horizontal ? _clamp.applyBoundaryConditions(position, value) : super.applyBoundaryConditions(position, value);

  @override
  Simulation? createBallisticSimulation(ScrollMetrics position, double velocity) =>
      position.axis == Axis.horizontal ? _clamp.createBallisticSimulation(position, velocity) : super.createBallisticSimulation(position, velocity);
}

class _KeepAlive extends StatefulWidget {
  final Widget child;
  const _KeepAlive({required this.child});
  @override
  State<_KeepAlive> createState() => _KeepAliveState();
}

class _KeepAliveState extends State<_KeepAlive> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}
