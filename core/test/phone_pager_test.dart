import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watchy_core/phone_pager.dart';

void main() {
  final platforms = TargetPlatformVariant(const {TargetPlatform.android, TargetPlatform.iOS});

  // Page 0 is a sideways rail (20 cards × 200); pages 1 and 2 are plain.
  Future<PageController> pump(WidgetTester t, {bool enabled = true}) async {
    final pages = PageController();
    addTearDown(pages.dispose);
    await t.pumpWidget(MaterialApp(
      home: PhonePager(
        controller: pages,
        enabled: enabled,
        onPageChanged: (_) {},
        pages: [
          ListView(key: const ValueKey('rail'), scrollDirection: Axis.horizontal, children: [for (var i = 0; i < 20; i++) SizedBox(width: 200, child: Text('card $i'))]),
          const Center(child: Text('page 1')),
          const Center(child: Text('page 2')),
        ],
      ),
    ));
    return pages;
  }

  testWidgets('a rail scrolls sideways without moving the page', (t) async {
    final pages = await pump(t);
    await t.drag(find.byKey(const ValueKey('rail')), const Offset(-300, 0));
    await t.pumpAndSettle();
    expect(pages.page, 0);
    expect(t.widget<ListView>(find.byKey(const ValueKey('rail'))).controller, isNull);
    expect(find.text('card 0'), findsNothing); // the rail moved instead
  }, variant: platforms);

  testWidgets('at the rail’s end, the same swipe moves to the next page', (t) async {
    final pages = await pump(t);
    final rail = t.state<ScrollableState>(find.descendant(of: find.byKey(const ValueKey('rail')), matching: find.byType(Scrollable))).position;
    rail.jumpTo(rail.maxScrollExtent);
    await t.pump();
    await t.fling(find.byKey(const ValueKey('rail')), const Offset(-300, 0), 1500);
    await t.pumpAndSettle();
    expect(pages.page, 1);
    expect(find.text('page 1'), findsOneWidget);
  }, variant: platforms);

  testWidgets('at the rail’s start, swiping right does nothing past the first page', (t) async {
    final pages = await pump(t);
    await t.fling(find.byKey(const ValueKey('rail')), const Offset(300, 0), 1500);
    await t.pumpAndSettle();
    expect(pages.page, 0);
  }, variant: platforms);

  testWidgets('disabled: plain pages do not swipe', (t) async {
    final pages = await pump(t, enabled: false);
    pages.jumpToPage(1);
    await t.pump();
    await t.fling(find.text('page 1'), const Offset(-300, 0), 1500);
    await t.pumpAndSettle();
    expect(pages.page, 1);
  });

  testWidgets('pages stay alive between swipes', (t) async {
    final pages = await pump(t);
    await t.drag(find.byKey(const ValueKey('rail')), const Offset(-300, 0));
    await t.pumpAndSettle();
    final offset = t.state<ScrollableState>(find.descendant(of: find.byKey(const ValueKey('rail')), matching: find.byType(Scrollable))).position.pixels;
    pages.jumpToPage(2);
    await t.pump();
    pages.jumpToPage(0);
    await t.pump();
    expect(t.state<ScrollableState>(find.descendant(of: find.byKey(const ValueKey('rail')), matching: find.byType(Scrollable))).position.pixels, offset);
  });
}
