import 'package:flutter/material.dart';
import 'models.dart';
import 'nav.dart';
import 'ui.dart';

const _slot = Duration(minutes: 30);
const _slots = 6; // 3 hours on screen

/// TV-guide grid: one row per stream on a shared time axis.
class GuideView extends StatefulWidget {
  final List<Channel> channels;
  final List<Programme> programmes;
  final ValueChanged<Channel> onPlay;
  const GuideView({super.key, required this.channels, required this.programmes, required this.onPlay});
  @override
  State<GuideView> createState() => _GuideViewState();
}

class _GuideViewState extends State<GuideView> {
  (Channel, Programme?)? _sel;

  static List<Programme> dedupe(List<Programme> ps) {
    final out = <Programme>[];
    for (final p in ps) {
      final last = out.isEmpty ? null : out.last;
      if (last != null && p.s.isBefore(last.e)) {
        if (last.soon && !p.soon) out[out.length - 1] = Programme(c: p.c, s: p.s.isAfter(last.s) ? p.s : last.s, e: p.e, t: p.t, d: p.d);
        continue;
      }
      out.add(p);
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final form = FormFactor.of(context);
    if (form.touch) return _TouchGuide(channels: widget.channels, programmes: widget.programmes, onPlay: widget.onPlay, tablet: form == FormFactor.tablet);
    final now = DateTime.now();
    final from = DateTime.fromMillisecondsSinceEpoch(now.millisecondsSinceEpoch - now.millisecondsSinceEpoch % _slot.inMilliseconds);
    final to = from.add(_slot * _slots);
    final byCh = <String, List<Programme>>{};
    for (final p in widget.programmes) {
      if (!p.e.isAfter(from) || !p.s.isBefore(to)) continue;
      byCh.putIfAbsent(p.c, () => []).add(p);
    }
    final rows = [
      for (final g in buildGames(widget.channels, widget.programmes))
        for (final c in g.feeds) (c, dedupe((byCh[c.id] ?? [])..sort((a, b) => a.s.compareTo(b.s)))),
    ];
    if (rows.isEmpty) return Center(child: Text('Nothing on right now', style: context.type.title3.copyWith(color: context.c.dim)));
    final sel = _sel ?? (rows.first.$1, rows.first.$2.firstOrNull);

    return Padding(
      padding: const EdgeInsets.fromLTRB(36, 6, 36, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(height: 86, child: _Detail(sel.$1, sel.$2)),
        LayoutBuilder(builder: (context, box) {
          final w = box.maxWidth - 280;
          return Row(children: [
            SizedBox(width: 280, child: Text('TODAY', style: context.type.overline.copyWith(color: context.c.faint))),
            SizedBox(
              width: w,
              height: 30,
              child: Stack(children: [
                for (var i = 0; i < _slots; i++)
                  Positioned(left: w * i / _slots, top: 6, child: Text(fmtTime(from.add(_slot * i)), style: context.type.caption.copyWith(color: context.c.dim))),
              ]),
            ),
          ]);
        }),
        Divider(color: context.c.stroke, height: 12),
        Expanded(
          child: FocusTraversalGroup(
            policy: ReadingOrderTraversalPolicy(),
            child: ListView.builder(
              padding: const EdgeInsets.only(bottom: 36),
              itemCount: rows.length,
              itemExtent: 68,
              itemBuilder: (_, i) => _Row(
                channel: rows[i].$1,
                progs: rows[i].$2,
                from: from,
                to: to,
                now: now,
                autofocus: i == 0,
                onPlay: widget.onPlay,
                onFocus: (c, p) => setState(() => _sel = (c, p)),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}

class _Detail extends StatelessWidget {
  final Channel c;
  final Programme? p;
  const _Detail(this.c, this.p);
  @override
  Widget build(BuildContext context) {
    var meta = [c.broadcaster, ...c.tags].join(' ');
    if (p != null) meta += '  ·  ${fmtTime(p!.s)} – ${fmtTime(p!.e)}  ·  ${p!.soon || DateTime.now().isBefore(p!.s) ? 'Starting soon' : 'Live'}';
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(p?.title ?? c.game, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.type.title3),
      const SizedBox(height: 6),
      Text(meta, style: context.type.body.copyWith(color: context.c.dim)),
      if (p?.d != null) Text(p!.d!, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.type.body.copyWith(color: context.c.dim)),
    ]);
  }
}

class _Row extends StatelessWidget {
  final Channel channel;
  final List<Programme> progs;
  final DateTime from, to, now;
  final bool autofocus;
  final ValueChanged<Channel> onPlay;
  final void Function(Channel, Programme?) onFocus;
  const _Row({required this.channel, required this.progs, required this.from, required this.to, required this.now, required this.autofocus, required this.onPlay, required this.onFocus});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(children: [
        SizedBox(
          width: 280,
          child: Row(children: [
            ProviderAvatar(channel.broadcaster, size: 36),
            const SizedBox(width: 12),
            Expanded(
              child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                nameWithTags(Text(channel.game, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.type.matchupS), channel, spread: true, size: 11),
                const SizedBox(height: 3),
                Text(channel.broadcaster, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.type.caption.copyWith(color: context.c.dim)),
              ]),
            ),
            const SizedBox(width: 12),
          ]),
        ),
        Expanded(
          child: LayoutBuilder(builder: (context, box) {
            final span = to.difference(from).inMilliseconds;
            double x(DateTime t) => box.maxWidth * (t.difference(from).inMilliseconds.clamp(0, span) / span);
            final blocks = progs.isEmpty ? <Programme?>[null] : progs;
            return Stack(clipBehavior: Clip.none, children: [
              for (final (k, p) in blocks.indexed)
                Positioned(
                  left: x(p?.s ?? from),
                  width: (x(p?.e ?? to) - x(p?.s ?? from) - 4).clamp(0, double.infinity),
                  top: 0,
                  bottom: 0,
                  child: Pressable(
                    autofocus: autofocus && k == 0,
                    onTap: () => onPlay(channel),
                    onFocus: (v) { if (v) onFocus(channel, p); },
                    radius: BorderRadius.circular(6),
                    // Guide cell (Figma 10:51): surface at rest, accent-dim while on air, surface-hi on hover.
                    color: p == null || (!p.soon && !now.isBefore(p.s) && now.isBefore(p.e)) ? context.c.accentDim : context.c.surface,
                    builder: (context, on) => MouseRegion(
                      onEnter: (_) => onFocus(channel, p),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(p?.title ?? channel.game, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.type.matchupS.copyWith(color: context.c.text)),
                          const SizedBox(height: 3),
                          Text(p == null ? 'Live stream' : p.soon ? 'Starting soon' : '${fmtTime(p.s)} – ${fmtTime(p.e)}', maxLines: 1, style: context.type.caption.copyWith(color: context.c.dim)),
                        ]),
                      ),
                    ),
                  ),
                ),
              if (!now.isBefore(from) && now.isBefore(to))
                Positioned(left: x(now), top: -4, bottom: -4, width: 2, child: IgnorePointer(child: ColoredBox(color: context.c.accent))),
            ]);
          }),
        ),
      ]),
    );
  }
}

/// Phone and tablet guide (Figma `20:334` phone, `22:692` tablet): the selected programme on top, then a grid
/// with a sticky channel column that scrolls down through streams and sideways through time, a now-line,
/// and tap to watch. Phone rows name the provider (with the matchup under it); tablet rows lead with the matchup.
class _TouchGuide extends StatefulWidget {
  final List<Channel> channels;
  final List<Programme> programmes;
  final ValueChanged<Channel> onPlay;
  final bool tablet;
  const _TouchGuide({required this.channels, required this.programmes, required this.onPlay, required this.tablet});
  @override
  State<_TouchGuide> createState() => _TouchGuideState();
}

class _TouchGuideState extends State<_TouchGuide> {
  final _grid = ScrollController(), _axis = ScrollController();
  (Channel, Programme?)? _sel;

  @override
  void initState() {
    super.initState();
    // The time axis follows the grid's sideways scroll.
    _grid.addListener(() { if (_axis.hasClients) _axis.jumpTo(_grid.offset.clamp(0, _axis.position.maxScrollExtent)); });
  }

  @override
  void dispose() {
    _grid.dispose();
    _axis.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c, t = context.type, tablet = widget.tablet;
    final now = DateTime.now();
    // Start half an hour back so the now-line sits inside the first hour, and run to the last programme (3 to 12 hours).
    final from = DateTime.fromMillisecondsSinceEpoch(now.millisecondsSinceEpoch - now.millisecondsSinceEpoch % _slot.inMilliseconds).subtract(_slot);
    var to = from.add(_slot * 6);
    for (final p in widget.programmes) {
      if (p.e.isAfter(to)) to = p.e;
    }
    if (to.isAfter(from.add(const Duration(hours: 12)))) to = from.add(const Duration(hours: 12));
    final slots = (to.difference(from).inMilliseconds / _slot.inMilliseconds).ceil();
    to = from.add(_slot * slots);

    final byCh = <String, List<Programme>>{};
    for (final p in widget.programmes) {
      if (!p.e.isAfter(from) || !p.s.isBefore(to)) continue;
      byCh.putIfAbsent(p.c, () => []).add(p);
    }
    final rows = [
      for (final g in buildGames(widget.channels, widget.programmes))
        for (final ch in g.feeds) (ch, _GuideViewState.dedupe((byCh[ch.id] ?? [])..sort((a, b) => a.s.compareTo(b.s)))),
    ];
    if (rows.isEmpty) return Center(child: Text('Nothing on right now', style: t.title3.copyWith(color: c.dim)));
    Programme? onAir(List<Programme> ps) => ps.where((p) => !p.soon && !now.isBefore(p.s) && now.isBefore(p.e)).firstOrNull ?? ps.firstOrNull;
    final sel = _sel ?? (rows.first.$1, onAir(rows.first.$2));

    final pad = tablet ? 32.0 : 20.0;
    final col = tablet ? 200.0 : 120.0; // channel column, after the left padding
    final rowH = tablet ? 72.0 : 64.0, cellH = tablet ? 64.0 : 56.0;

    return LayoutBuilder(builder: (context, box) {
      // Phone: 86 px per half hour, as drawn. Tablet: two hours fill the width.
      final slotW = tablet ? ((box.maxWidth - pad * 2 - col) / 4).clamp(120.0, 240.0) : 86.0;
      final gridW = slotW * slots;
      double x(DateTime d) => slotW * d.difference(from).inMilliseconds.clamp(0, to.difference(from).inMilliseconds) / _slot.inMilliseconds;

      final axis = SizedBox(
        height: 28,
        child: Row(children: [
          SizedBox(width: pad + col, child: Padding(padding: EdgeInsets.only(left: pad), child: Text('TODAY', style: t.overline.copyWith(color: c.faint)))),
          Expanded(
            child: SingleChildScrollView(
              controller: _axis,
              scrollDirection: Axis.horizontal,
              physics: const NeverScrollableScrollPhysics(),
              child: SizedBox(
                width: gridW + pad,
                child: Stack(children: [
                  for (var i = 0; i < slots; i++)
                    Positioned(left: slotW * i, top: 4, child: Text(tablet ? fmtTime(from.add(_slot * i)) : fmtTime(from.add(_slot * i)).split(' ').first, style: t.caption.copyWith(color: c.dim))),
                ]),
              ),
            ),
          ),
        ]),
      );

      final grid = Stack(children: [
        Column(children: [
          for (final (i, (ch, ps)) in rows.indexed)
            SizedBox(
              height: rowH,
              child: Stack(children: [
                for (final p in ps.isEmpty ? <Programme?>[null] : ps)
                  Positioned(
                    left: x(p?.s ?? from),
                    width: (x(p?.e ?? to) - x(p?.s ?? from) - 4).clamp(0, double.infinity),
                    top: (rowH - cellH) / 2,
                    height: cellH,
                    child: _Cell(
                      key: ValueKey('guide-cell-$i-${p?.s.millisecondsSinceEpoch}'),
                      channel: ch,
                      p: p,
                      now: now,
                      onTap: () {
                        setState(() => _sel = (ch, p));
                        widget.onPlay(ch);
                      },
                      onLongPress: () => setState(() => _sel = (ch, p)),
                    ),
                  ),
              ]),
            ),
        ]),
        if (!now.isBefore(from) && now.isBefore(to))
          Positioned(left: x(now) - 1, top: 0, bottom: 0, width: 2, child: IgnorePointer(child: ColoredBox(key: const ValueKey('guide-now-line'), color: c.accent))),
      ]);

      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(padding: EdgeInsets.fromLTRB(pad, 16, pad, 20), child: _TouchDetail(sel.$1, sel.$2, tablet: tablet)),
        axis,
        Padding(padding: EdgeInsets.only(right: tablet ? pad : 0), child: Divider(color: c.stroke, height: 1, thickness: 1)),
        Expanded(
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(), // pull to refresh even when the grid fits
            padding: EdgeInsets.only(top: 6, bottom: 24 + MediaQuery.paddingOf(context).bottom), // clear of the floating nav
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(
                width: pad + col,
                child: Column(children: [
                  for (final (ch, _) in rows) SizedBox(height: rowH, child: Padding(padding: EdgeInsets.only(left: pad, right: 8), child: _ChannelLabel(ch, tablet: tablet))),
                ]),
              ),
              Expanded(
                child: SingleChildScrollView(
                  controller: _grid,
                  scrollDirection: Axis.horizontal,
                  padding: EdgeInsets.only(right: pad),
                  child: SizedBox(width: gridW, child: grid),
                ),
              ),
            ]),
          ),
        ),
      ]);
    });
  }
}

class _TouchDetail extends StatelessWidget {
  final Channel c;
  final Programme? p;
  final bool tablet;
  const _TouchDetail(this.c, this.p, {required this.tablet});
  @override
  Widget build(BuildContext context) {
    final t = context.type, dim = context.c.dim;
    var meta = [c.broadcaster, ...c.tags].join(' ');
    if (p != null) meta += '  ·  ${fmtTime(p!.s)} – ${fmtTime(p!.e)}  ·  ${p!.soon || DateTime.now().isBefore(p!.s) ? 'Starting soon' : 'Live'}';
    return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      Text(p?.title ?? c.game, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.title3),
      const SizedBox(height: 4),
      Text(meta, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodyS.copyWith(color: dim)),
      if (tablet && p?.d != null) Text(p!.d!, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodyS.copyWith(color: dim)),
    ]);
  }
}

class _ChannelLabel extends StatelessWidget {
  final Channel ch;
  final bool tablet;
  const _ChannelLabel(this.ch, {required this.tablet});
  @override
  Widget build(BuildContext context) {
    final t = context.type, c = context.c;
    return Row(children: [
      ProviderAvatar(ch.broadcaster, size: 32),
      const SizedBox(width: 8),
      Expanded(
        child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
          nameWithTags(Text(tablet ? ch.game : ch.broadcaster, maxLines: 1, overflow: TextOverflow.ellipsis, style: tablet ? t.matchupS : t.labelS), ch, spread: true, size: 10),
          const SizedBox(height: 2),
          Text(tablet ? ch.broadcaster : ch.game, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.caption.copyWith(color: c.dim, height: 1.2)),
        ]),
      ),
    ]);
  }
}

/// Guide cell (Figma 10:51): surface at rest, accent-dim while on air, focus ring for keyboard and switch access.
class _Cell extends StatefulWidget {
  final Channel channel;
  final Programme? p;
  final DateTime now;
  final VoidCallback onTap, onLongPress;
  const _Cell({super.key, required this.channel, required this.p, required this.now, required this.onTap, required this.onLongPress});
  @override
  State<_Cell> createState() => _CellState();
}

class _CellState extends State<_Cell> {
  bool _focus = false;
  @override
  Widget build(BuildContext context) {
    final c = context.c, t = context.type, p = widget.p;
    final onAir = p == null || (!p.soon && !widget.now.isBefore(p.s) && widget.now.isBefore(p.e));
    final time = p == null ? 'Live stream' : p.soon ? 'Starting soon' : '${fmtTime(p.s)} – ${fmtTime(p.e)}';
    return Semantics(
      button: true,
      label: '${p?.title ?? widget.channel.game}, ${[widget.channel.broadcaster, if (tagsLabel(widget.channel) != null) tagsLabel(widget.channel)].join(', ')}, $time',
      excludeSemantics: true,
      child: FocusableActionDetector(
        onShowFocusHighlight: (v) => setState(() => _focus = v),
        actions: {ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) => widget.onTap())},
        child: Material(
          color: onAir ? c.accentDim : c.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(6),
            side: _focus ? BorderSide(color: c.focus, width: 2, strokeAlign: BorderSide.strokeAlignOutside) : BorderSide.none,
          ),
          child: InkWell(
            onTap: widget.onTap,
            onLongPress: widget.onLongPress,
            borderRadius: BorderRadius.circular(6),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(p?.title ?? widget.channel.game, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.matchupS.copyWith(color: c.text)),
                const SizedBox(height: 2),
                Text(time, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.caption.copyWith(color: c.dim, height: 1.2)),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
