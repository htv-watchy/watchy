import 'package:flutter/material.dart';
import 'icons.dart';
import 'ui.dart';

/// Layout by window width: phone under 600, tablet 600 to 1100, desktop above.
/// Phone and tablet get the bottom nav; desktop keeps the header tabs.
enum FormFactor {
  phone,
  tablet,
  desktop;

  static FormFactor forWidth(double width) => width < 600
      ? phone
      : width <= 1100
          ? tablet
          : desktop;
  static FormFactor of(BuildContext context) => forWidth(MediaQuery.sizeOf(context).width);
  bool get touch => this != desktop;
}

/// The Shell's tab ids: Home 0, Guide 1, Settings 2 (a dialog on desktop), Stats 3.
const homeTab = 0, guideTab = 1, settingsTab = 2, statsTab = 3;

/// The tablet destinations, in bottom nav order: (label, icon, Shell tab id).
const navTabs = [('Home', Ph.home, homeTab), ('Guide', Ph.guide, guideTab), ('Stats', Ph.stats, statsTab), ('Settings', Ph.settings, settingsTab)];

/// The phone destinations, in bottom nav and swipe order. Home is in the middle; Settings is the
/// gear in the phone header instead.
const phoneNavTabs = [('Guide', Ph.guide, guideTab), ('Home', Ph.home, homeTab), ('Stats', Ph.stats, statsTab)];

/// Phone and tablet bottom nav ([phoneNavTabs] or [navTabs]): a floating rounded pill, inset 16 from the sides and above the
/// bottom safe area, at most 420 wide. The Shell's Scaffold uses `extendBody`, so content scrolls
/// behind it; scroll views add `MediaQuery.paddingOf(context).bottom` so their last row clears it.
/// Selected: text icon and label with a 4×24 accent bar; rest: dim.
class BottomNav extends StatelessWidget {
  /// The selected Shell tab id ([homeTab], [guideTab], [statsTab], [settingsTab]).
  final int selected;
  final ValueChanged<int> onSelect;
  /// The destinations, in order: [navTabs] (tablet) or [phoneNavTabs].
  final List<(String, IconData, int)> tabs;
  const BottomNav({super.key, required this.selected, required this.onSelect, this.tabs = navTabs});

  /// Gap under the pill: the safe area (home indicator) plus 4, or 12 without one.
  static double bottomGap(BuildContext context) {
    final b = MediaQuery.viewPaddingOf(context).bottom;
    return b > 0 ? b + 4 : 12;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, bottomGap(context)),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Material(
            key: const ValueKey('bottom-nav-pill'),
            color: c.surface.withValues(alpha: .96),
            elevation: 8,
            shadowColor: Colors.black54,
            shape: StadiumBorder(side: BorderSide(color: c.stroke)),
            clipBehavior: Clip.antiAlias,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              child: Row(children: [
                for (final (label, icon, id) in tabs) Expanded(child: _NavItem(label: label, icon: icon, selected: id == selected, onTap: () => onSelect(id))),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;
  const _NavItem({required this.label, required this.icon, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final fg = selected ? c.text : c.dim;
    return Semantics(
      selected: selected,
      button: true,
      excludeSemantics: true,
      label: label,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(24),
        focusColor: c.accent.withValues(alpha: .25),
        child: SizedBox(
          width: double.infinity,
          child: Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 6),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, size: 24, color: fg),
              const SizedBox(height: 2),
              Text(label, style: context.type.labelXS.copyWith(color: fg), maxLines: 1),
              const SizedBox(height: 2),
              SelectedBar(selected),
            ]),
          ),
        ),
      ),
    );
  }
}

/// The Ice selected rule's 4×24 accent bar (bottom nav items, settings segments); clear when not selected.
class SelectedBar extends StatelessWidget {
  final bool selected;
  const SelectedBar(this.selected, {super.key});
  @override
  Widget build(BuildContext context) => Container(
        width: 24,
        height: 4,
        decoration: BoxDecoration(color: selected ? context.c.accent : Colors.transparent, borderRadius: BorderRadius.circular(2)),
      );
}
