import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'assets.dart';
import 'auth.dart' show ApiException, AuthException;
import 'desktop.dart';
import 'icons.dart';
import 'nav.dart';
import 'stats.dart';
import 'ui.dart';

/// The Stats page, Direction B "Spotlight board" (Figma Watchy App, page "Stats · Direction B":
/// 61:2 desktop, 62:2 desktop table, 63:2 tablet, 64:2 phone, 65:2 phone table).
/// One board at a time: a top-3 podium with a team-colour wash, ranks 4–10 with value bars, and the
/// favourite team's leaders. Desktop has a category rail and a team panel; tablet and phone have
/// Skaters/Goalies, category chips and the team panel as a grid (tablet) or a strip pinned above the
/// tab bar (phone). Leaders / Table switches to the sortable full table in place. Favourite-team
/// rows get an ice-blue tint, a 3 px accent bar and a star.
class StatsView extends StatefulWidget {
  final StatsClient client;
  /// The account's favourite team (NHL code), or null.
  final String? favourite;
  /// Bumped by the Shell's Refresh.
  final Listenable? reload;
  /// Phone: the full table has its own title bar, so the Shell hides its header.
  final ValueChanged<bool>? onTableChanged;
  final ValueChanged<String>? onSignedOut;
  const StatsView({super.key, required this.client, this.favourite, this.reload, this.onTableChanged, this.onSignedOut});
  @override
  State<StatsView> createState() => _StatsViewState();
}

/// The table's player filter chips.
enum _Who { all, forwards, defence, rookies }

class _StatsViewState extends State<StatsView> {
  StatsLeaders? _leaders;
  List<TeamLeader>? _teamLeaders;
  String? _error;
  bool _loading = true;
  String _board = boards.first.id;
  bool _table = false;
  final _tables = <String, StatsTable>{};
  String? _tableError;
  _Who _who = _Who.all;
  String? _teamFilter;
  String _query = '';
  bool _searching = false;
  String? _sort;
  bool _asc = false;

  @override
  void initState() {
    super.initState();
    widget.reload?.addListener(_reload);
    _load();
  }

  @override
  void didUpdateWidget(StatsView old) {
    super.didUpdateWidget(old);
    if (old.reload != widget.reload) {
      old.reload?.removeListener(_reload);
      widget.reload?.addListener(_reload);
    }
    if (old.favourite != widget.favourite) {
      _teamLeaders = null;
      _loadTeam();
    }
  }

  @override
  void dispose() {
    widget.reload?.removeListener(_reload);
    super.dispose();
  }

  void _reload() {
    _tables.clear();
    _load();
    if (_table) _loadTable();
  }

  Future<T?> _guard<T>(Future<T> Function() f, void Function(String) onError) async {
    try {
      return await f();
    } on AuthException catch (e) {
      widget.onSignedOut?.call(e.message);
    } on ApiException catch (e) {
      onError(e.message);
    }
    return null;
  }

  Future<void> _load() async {
    if (!_loading) setState(() => _loading = true);
    final l = await _guard(widget.client.leaders, (m) => _error = m);
    if (!mounted) return;
    setState(() {
      _loading = false;
      if (l != null) { _leaders = l; _error = null; }
    });
    _loadTeam();
  }

  Future<void> _loadTeam() async {
    final t = widget.favourite;
    if (t == null) return;
    final r = await _guard(() => widget.client.team(t), (_) {});
    if (!mounted || t != widget.favourite) return;
    setState(() => _teamLeaders = r);
  }

  String get _entity => boardDef(_board)?.goalie == true ? 'goalie' : 'skater';

  Future<void> _loadTable() async {
    final e = _entity;
    if (_tables.containsKey(e)) return;
    setState(() => _tableError = null);
    final t = await _guard(() => widget.client.table(e), (m) => _tableError = m);
    if (!mounted) return;
    setState(() { if (t != null) _tables[e] = t; });
  }

  void _setTable(bool on) {
    if (on == _table) return;
    setState(() => _table = on);
    widget.onTableChanged?.call(on);
    if (on) _loadTable();
  }

  void _pickBoard(String id) {
    final entityChanged = boardDef(id)?.goalie != boardDef(_board)?.goalie;
    setState(() {
      _board = id;
      if (entityChanged) { _sort = null; _who = _Who.all; }
    });
    if (_table) _loadTable();
  }

  /// The favourite team's panel rows: the server's ranks, else the team's players on the top-10 boards.
  List<TeamLeader> get _teamRows {
    final t = widget.favourite;
    if (t == null) return const [];
    final r = _teamLeaders;
    if (r != null && r.isNotEmpty) {
      final order = {for (final (i, id) in teamPanelBoards.indexed) id: i};
      return r.where((x) => order.containsKey(x.board)).toList()..sort((a, b) => order[a.board]!.compareTo(order[b.board]!));
    }
    return _leaders == null ? const [] : teamFromBoards(_leaders!, t);
  }

  @override
  Widget build(BuildContext context) {
    final form = FormFactor.of(context);
    final c = context.c;
    if (_leaders == null) {
      if (_loading) return Center(child: CircularProgressIndicator(color: c.accent));
      return _Message(text: _error ?? "Stats aren't available yet.", onRetry: _load);
    }
    return switch (form) {
      FormFactor.desktop => _desktop(context),
      _ => _touch(context, form),
    };
  }

  // ---- Desktop ---------------------------------------------------------------------------------

  Widget _desktop(BuildContext context) {
    final c = context.c;
    return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        width: 232,
        decoration: BoxDecoration(border: Border(right: BorderSide(color: c.stroke))),
        child: _Rail(leaders: _leaders!, board: _board, table: _table, onBoard: (id) { _pickBoard(id); _setTable(false); }, onTable: () => _setTable(true)),
      ),
      Expanded(child: _table ? _tablePane(context, FormFactor.desktop) : _desktopLeaders(context)),
    ]);
  }

  Widget _desktopLeaders(BuildContext context) {
    final def = boardDef(_board)!;
    final entries = _leaders!.boards[_board] ?? const [];
    final team = widget.favourite;
    return LayoutBuilder(builder: (context, box) {
      final panel = team != null && box.maxWidth >= 860;
      final main = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              _Overline('${_groupLabel(def.group)} · ${_leaders!.season} ${_leaders!.gameType}'),
              const SizedBox(height: 4),
              Text(def.title, style: context.type.title1.copyWith(color: context.c.text, height: 1.15)),
            ]),
          ),
          _ViewToggle(table: false, onChanged: _setTable),
        ]),
        const SizedBox(height: 16),
        _Board(def: def, entries: entries, favourite: team, form: FormFactor.desktop),
      ]);
      // Figma 61:2: the team panel runs from the top, beside the title row and the podium.
      return ListView(padding: const EdgeInsets.fromLTRB(28, 24, 28, 32), children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: main),
          if (panel) ...[const SizedBox(width: 24), SizedBox(width: 268, child: _TeamPanel(team: team, rows: _teamRows, columns: 1))],
        ]),
      ]);
    });
  }

  // ---- Tablet and phone ------------------------------------------------------------------------

  Widget _touch(BuildContext context, FormFactor form) {
    if (_table) return _tablePane(context, form);
    final phone = form == FormFactor.phone;
    final def = boardDef(_board)!;
    final entries = _leaders!.boards[_board] ?? const [];
    final team = widget.favourite;
    final bottom = MediaQuery.paddingOf(context).bottom;
    final strip = phone && team != null;
    final list = RefreshIndicator(
      onRefresh: () async => _reload(),
      color: context.c.accent,
      backgroundColor: context.c.surface,
      child: ListView(
        padding: EdgeInsets.fromLTRB(phone ? 16 : 24, 4, phone ? 16 : 24, bottom + (strip ? 84 : 24)),
        children: [
          Row(children: [
            _Segmented(
              options: const ['Skaters', 'Goalies'],
              selected: def.goalie ? 1 : 0,
              onChanged: (i) => _pickBoard(i == 1 ? 'leaders.goalies.wins' : 'leaders.skaters.points'),
            ),
            const Spacer(),
            _LinkButton(icon: Ph.guide, label: phone ? 'Table' : 'Full table', onTap: () => _setTable(true)),
          ]),
          const SizedBox(height: 14),
          _Chips(
            items: [for (final b in boards.where((b) => def.goalie ? b.goalie : !b.goalie)) (b.id, b.group == 'skaters' || b.goalie ? b.label : _groupLabel(b.group))],
            selected: _board,
            onSelect: _pickBoard,
          ),
          if (!phone) ...[
            const SizedBox(height: 20),
            Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  _Overline('${_groupLabel(def.group)} · ${_leaders!.season} ${_leaders!.gameType}'),
                  const SizedBox(height: 4),
                  Text(def.title, style: context.type.title1.copyWith(color: context.c.text, height: 1.15)),
                ]),
              ),
              _ViewToggle(table: false, onChanged: _setTable),
            ]),
          ],
          SizedBox(height: phone ? 16 : 18),
          _Board(def: def, entries: entries, favourite: team, form: form),
          if (!phone && team != null) ...[
            const SizedBox(height: 20),
            _TeamPanel(team: team, rows: _teamRows, columns: 2),
          ],
        ],
      ),
    );
    if (!strip) return list;
    return Stack(children: [
      Positioned.fill(child: list),
      Positioned(
        left: 12,
        right: 12,
        bottom: bottom + 8,
        child: _TeamStrip(team: team, entries: entries, onOpen: () => _openTeamSheet(context, team)),
      ),
    ]);
  }

  void _openTeamSheet(BuildContext context, String team) => showModalBottomSheet<void>(
        context: context,
        backgroundColor: context.c.surface,
        isScrollControlled: true,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
        builder: (context) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
            child: _TeamPanel(team: team, rows: _teamRows, columns: 1),
          ),
        ),
      );

  // ---- Full table ------------------------------------------------------------------------------

  /// Phones lead with the main numbers (Figma 65:2: PTS G A +/- GP …), then swipe for the rest.
  List<StatColumn> _columnsFor(FormFactor form) {
    final cols = _entity == 'goalie' ? goalieColumns : skaterColumns;
    if (form != FormFactor.phone) return cols;
    final lead = _entity == 'goalie' ? ['w', 'svpct', 'gaa', 'so', 'gp'] : ['pts', 'g', 'a', 'pm', 'gp'];
    return [for (final id in lead) cols.firstWhere((c) => c.id == id), ...cols.where((c) => !lead.contains(c.id))];
  }

  List<StatColumn> get _columns => _columnsFor(FormFactor.desktop);

  StatColumn get _sortColumn {
    final cols = _columns;
    return cols.where((x) => x.id == _sort).firstOrNull ?? cols.firstWhere((x) => x.id == (_entity == 'goalie' ? 'w' : 'pts'));
  }

  void _sortBy(StatColumn col) => setState(() {
        if (_sortColumn.id == col.id) {
          _asc = !_asc;
        } else {
          _sort = col.id;
          _asc = col.ascending;
        }
      });

  List<Map<String, Object?>> _rows(StatsTable t) {
    final q = _query.trim().toLowerCase();
    final col = _sortColumn;
    final rows = t.rows.where((r) {
      final pos = rowPosition(r);
      final ok = switch (_who) {
        _Who.all => true,
        _Who.forwards => pos == 'C' || pos == 'L' || pos == 'R' || pos == 'F',
        _Who.defence => pos == 'D',
        _Who.rookies => rowRookie(r),
      };
      return ok && (_teamFilter == null || rowTeam(r) == _teamFilter) && (q.isEmpty || rowName(r).toLowerCase().contains(q));
    }).toList();
    final sign = _asc ? 1 : -1;
    rows.sort((a, b) {
      final x = col.read(a), y = col.read(b);
      if (x == null || y == null) return x == null ? (y == null ? 0 : 1) : -1;
      final d = x.compareTo(y) * sign;
      return d != 0 ? d : rowLast(a).compareTo(rowLast(b));
    });
    return rows;
  }

  Widget _tablePane(BuildContext context, FormFactor form) {
    final c = context.c;
    final phone = form == FormFactor.phone;
    final goalie = _entity == 'goalie';
    final t = _tables[_entity];
    final title = goalie ? 'Goalie stats' : 'Skater stats';
    final whoChips = [
      (_Who.all.name, goalie ? 'All goalies' : 'All skaters'),
      if (!goalie) ...[(_Who.forwards.name, 'Forwards'), (_Who.defence.name, 'Defence'), (_Who.rookies.name, 'Rookies')],
      if (form.touch) (goalie ? 'skaters' : 'goalies', goalie ? 'Skaters' : 'Goalies'),
    ];
    void pickWho(String id) {
      if (id == 'goalies' || id == 'skaters') {
        _pickBoard(id == 'goalies' ? 'leaders.goalies.wins' : 'leaders.skaters.points');
        return;
      }
      setState(() => _who = _Who.values.byName(id));
    }

    final search = SizedBox(
      width: phone ? null : 220,
      height: 40,
      child: TextField(
        autofocus: phone,
        onChanged: (v) => setState(() => _query = v),
        style: context.type.body.copyWith(color: c.text),
        decoration: InputDecoration(
          hintText: 'Search players',
          hintStyle: context.type.body.copyWith(color: c.faint),
          prefixIcon: Icon(Ph.search, size: 16, color: c.faint),
          prefixIconConstraints: const BoxConstraints(minWidth: 36),
          isDense: true,
          filled: true,
          fillColor: c.surface,
          contentPadding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(20), borderSide: BorderSide(color: c.stroke)),
          focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(20), borderSide: BorderSide(color: c.accent)),
        ),
      ),
    );

    final header = phone
        ? Padding(
            padding: const EdgeInsets.fromLTRB(4, 4, 8, 0),
            child: Row(children: [
              IconButton(tooltip: 'Back to leaders', onPressed: () { setState(() { _searching = false; _query = ''; }); _setTable(false); }, icon: Icon(Ph.back, color: c.text, size: 24)),
              const SizedBox(width: 4),
              Expanded(child: _searching ? search : Text(title, style: context.type.title1.copyWith(color: c.text))),
              IconButton(
                tooltip: _searching ? 'Close search' : 'Search players',
                onPressed: () => setState(() { _searching = !_searching; if (!_searching) _query = ''; }),
                icon: Icon(_searching ? Ph.close : Ph.search, color: c.text, size: 24),
              ),
            ]),
          )
        : Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                _Overline('${_leaders!.season} ${_leaders!.gameType}'),
                const SizedBox(height: 4),
                Text(title, style: context.type.title1.copyWith(color: c.text, height: 1.15)),
              ]),
            ),
            _ViewToggle(table: true, onChanged: _setTable),
          ]);

    final filters = Row(children: [
      Expanded(
        child: _Chips(
          items: whoChips,
          selected: _who.name,
          onSelect: pickWho,
          trailing: phone ? null : _TeamFilter(team: _teamFilter, onChanged: (t) => setState(() => _teamFilter = t)),
        ),
      ),
      if (!phone) ...[const SizedBox(width: 16), search],
    ]);

    final col = _sortColumn;
    final Widget body;
    if (t == null) {
      body = _tableError != null ? _Message(text: _tableError!, onRetry: _loadTable) : Center(child: CircularProgressIndicator(color: c.accent));
    } else {
      final rows = _rows(t);
      body = rows.isEmpty
          ? _Message(text: _query.isEmpty ? 'No players match these filters.' : 'No players match “$_query”.')
          : _FullTable(
              rows: rows,
              ranks: tableRanks(rows, col),
              columns: _columnsFor(form),
              sort: col,
              ascending: _asc,
              onSort: _sortBy,
              favourite: widget.favourite,
              form: form,
              bottomPad: MediaQuery.paddingOf(context).bottom + 16,
            );
    }

    final pad = phone ? 16.0 : form == FormFactor.tablet ? 24.0 : 28.0;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(padding: EdgeInsets.fromLTRB(phone ? 0 : pad, phone ? 0 : (form == FormFactor.tablet ? 4 : 24), phone ? 0 : pad, 0), child: header),
      SizedBox(height: phone ? 8 : 16),
      Padding(padding: EdgeInsets.symmetric(horizontal: pad), child: filters),
      if (phone) ...[
        const SizedBox(height: 10),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: pad),
          child: Text('Sorted by ${col.label == 'PTS' ? 'points' : col.label} · tap a column to sort · swipe for more', style: context.type.bodyS.copyWith(color: c.faint)),
        ),
      ],
      SizedBox(height: phone ? 12 : 16),
      Expanded(child: Padding(padding: EdgeInsets.symmetric(horizontal: phone ? 0 : pad), child: body)),
    ]);
  }
}

String _groupLabel(String g) => boardGroups.firstWhere((x) => x.$1 == g, orElse: () => (g, g)).$2;

// ---- Building blocks ---------------------------------------------------------------------------

class _Overline extends StatelessWidget {
  final String text;
  const _Overline(this.text);
  @override
  Widget build(BuildContext context) => Text(text.toUpperCase(), style: context.type.overline.copyWith(color: context.c.faint));
}

class _Message extends StatelessWidget {
  final String text;
  final VoidCallback? onRetry;
  const _Message({required this.text, this.onRetry});
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(Ph.stats, size: 40, color: c.faint),
          const SizedBox(height: 12),
          Text(text, textAlign: TextAlign.center, style: context.type.body.copyWith(color: c.dim)),
          if (onRetry != null) ...[
            const SizedBox(height: 16),
            DesktopButton(label: 'Try again', icon: Ph.retry, primary: false, onTap: onRetry!),
          ],
        ]),
      ),
    );
  }
}

/// Desktop category rail (Figma 61:24): group overlines, one row per board with its leader's last
/// name, the selected row on surfaceHi with a 3 px accent bar; "Full stats table" at the bottom.
class _Rail extends StatelessWidget {
  final StatsLeaders leaders;
  final String board;
  final bool table;
  final ValueChanged<String> onBoard;
  final VoidCallback onTable;
  const _Rail({required this.leaders, required this.board, required this.table, required this.onBoard, required this.onTable});
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Expanded(
        child: ListView(padding: const EdgeInsets.fromLTRB(24, 24, 12, 12), children: [
          const Padding(padding: EdgeInsets.only(left: 12), child: _Overline('Leaders')),
          for (final (g, label) in boardGroups) ...[
            Padding(padding: const EdgeInsets.only(left: 12, top: 18, bottom: 6), child: _Overline(label)),
            for (final b in boards.where((b) => b.group == g))
              _RailItem(
                label: b.label,
                leader: leaders.boards[b.id]?.firstOrNull?.last ?? '',
                selected: !table && b.id == board,
                onTap: () => onBoard(b.id),
              ),
          ],
        ]),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 12, 24),
        child: DecoratedBox(
          decoration: BoxDecoration(border: Border(top: BorderSide(color: c.stroke))),
          child: Padding(
            padding: const EdgeInsets.only(top: 14),
            child: _RailItem(label: 'Full stats table', icon: Ph.guide, selected: table, onTap: onTable, tall: true),
          ),
        ),
      ),
    ]);
  }
}

class _RailItem extends StatelessWidget {
  final String label;
  final String? leader;
  final IconData? icon;
  final bool selected, tall;
  final VoidCallback onTap;
  const _RailItem({required this.label, this.leader, this.icon, required this.selected, required this.onTap, this.tall = false});
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    const r = BorderRadius.all(Radius.circular(8));
    return Semantics(
      selected: selected,
      button: true,
      label: label,
      excludeSemantics: true,
      child: Hoverable(
        onTap: onTap,
        builder: (context, hover, focus) => FocusRing(
          show: focus,
          radius: r,
          child: Container(
            height: tall ? 44 : 38,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: selected ? c.surfaceHi : hover ? c.surface : Colors.transparent,
              borderRadius: r,
              border: selected ? Border(left: BorderSide(color: c.accent, width: 3)) : null,
            ),
            child: Row(children: [
              if (icon != null) ...[Icon(icon, size: 16, color: selected ? c.text : c.dim), const SizedBox(width: 12)],
              Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: icon != null ? TextAlign.center : TextAlign.start, style: context.type.label.copyWith(color: selected || hover ? c.text : c.dim))),
              if (leader != null && leader!.isNotEmpty) Text(leader!, style: context.type.caption.copyWith(color: c.faint)),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Leaders | Table segmented toggle (Figma 61:2, top right).
class _ViewToggle extends StatelessWidget {
  final bool table;
  final ValueChanged<bool> onChanged;
  const _ViewToggle({required this.table, required this.onChanged});
  @override
  Widget build(BuildContext context) => _Segmented(
        options: const ['Leaders', 'Table'],
        icons: const [Ph.stats, Ph.guide],
        selected: table ? 1 : 0,
        onChanged: (i) => onChanged(i == 1),
      );
}

/// A small segmented control: rounded track on surface, the selected segment on surfaceHi with
/// the 24×3 accent rule under it (Ice selected rule).
class _Segmented extends StatelessWidget {
  final List<String> options;
  final List<IconData>? icons;
  final int selected;
  final ValueChanged<int> onChanged;
  const _Segmented({required this.options, this.icons, required this.selected, required this.onChanged});
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(12), border: Border.all(color: c.stroke)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        for (final (i, label) in options.indexed)
          Semantics(
            selected: i == selected,
            button: true,
            label: label,
            excludeSemantics: true,
            child: Hoverable(
              onTap: () => onChanged(i),
              builder: (context, hover, focus) {
                final on = i == selected;
                const r = BorderRadius.all(Radius.circular(9));
                return FocusRing(
                  show: focus,
                  radius: r,
                  child: Container(
                    height: 36,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: BoxDecoration(
                      color: on ? c.surfaceHi : Colors.transparent,
                      borderRadius: r,
                      border: on ? Border(bottom: BorderSide(color: c.accent, width: 2)) : null,
                    ),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      if (icons != null) ...[Icon(icons![i], size: 16, color: on || hover ? c.text : c.dim), const SizedBox(width: 6)],
                      Text(label, style: context.type.label.copyWith(color: on || hover ? c.text : c.dim)),
                    ]),
                  ),
                );
              },
            ),
          ),
      ]),
    );
  }
}

class _LinkButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const _LinkButton({required this.icon, required this.label, required this.onTap});
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 20, color: c.accent),
            const SizedBox(width: 8),
            Text(label, style: context.type.labelL.copyWith(color: c.accent)),
          ]),
        ),
      ),
    );
  }
}

/// Horizontal pill chips; the selected one filled with accent.
class _Chips extends StatelessWidget {
  final List<(String, String)> items;
  final String selected;
  final ValueChanged<String> onSelect;
  final Widget? trailing;
  const _Chips({required this.items, required this.selected, required this.onSelect, this.trailing});
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(children: [
        for (final (id, label) in items)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Semantics(
              selected: id == selected,
              button: true,
              label: label,
              excludeSemantics: true,
              child: Hoverable(
                onTap: () => onSelect(id),
                builder: (context, hover, focus) {
                  final on = id == selected;
                  const r = BorderRadius.all(Radius.circular(20));
                  return FocusRing(
                    show: focus,
                    radius: r,
                    child: Container(
                      height: 36,
                      alignment: Alignment.center,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      decoration: BoxDecoration(
                        color: on ? c.accent : hover ? c.surfaceHi : Colors.transparent,
                        borderRadius: r,
                        border: Border.all(color: on ? c.accent : c.stroke),
                      ),
                      child: Text(label, style: context.type.label.copyWith(color: on ? c.onAccent : c.text)),
                    ),
                  );
                },
              ),
            ),
          ),
        if (trailing != null) trailing!,
      ]),
    );
  }
}

/// "All teams" filter (desktop and tablet tables).
class _TeamFilter extends StatelessWidget {
  final String? team;
  final ValueChanged<String?> onChanged;
  const _TeamFilter({required this.team, required this.onChanged});
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final codes = teamNames.keys.toList()..sort((a, b) => teamNames[a]!.compareTo(teamNames[b]!));
    return PopupMenuButton<String>(
      tooltip: 'Filter by team',
      color: c.surface,
      onSelected: (v) => onChanged(v.isEmpty ? null : v),
      itemBuilder: (_) => [
        PopupMenuItem(value: '', child: Text('All teams', style: context.type.body.copyWith(color: c.text))),
        for (final t in codes)
          PopupMenuItem(
            value: t,
            child: Row(children: [SizedBox(width: 20, height: 20, child: assetImage(teamLogo(t)!)), const SizedBox(width: 10), Text(teamNames[t]!, style: context.type.body.copyWith(color: c.text))]),
          ),
      ],
      child: Container(
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(20), border: Border.all(color: team != null ? c.accent : c.stroke)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Ph.filter, size: 16, color: c.dim),
          const SizedBox(width: 8),
          Text(team == null ? 'All teams' : teamNames[team] ?? team!, style: context.type.label.copyWith(color: c.text)),
          const SizedBox(width: 6),
          Icon(Ph.dropdown, size: 16, color: c.dim),
        ]),
      ),
    );
  }
}

/// Player photo on a team-tinted disc (the feed's headshot PNG; a bust while it loads or fails).
class Headshot extends StatelessWidget {
  final String url, team;
  final double size;
  const Headshot({super.key, required this.url, required this.team, required this.size});
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final tint = teamColor(team);
    final bust = CustomPaint(size: Size.square(size), painter: _BustPainter(c.dim.withValues(alpha: .9)));
    return Container(
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: c.stroke),
        gradient: RadialGradient(center: const Alignment(0, 1.4), radius: 1.1, colors: [tint, tint.withValues(alpha: .33), c.surfaceHi], stops: const [0, .45, .8]),
      ),
      child: url.isEmpty || !url.startsWith('https://')
          ? bust
          : Image.network(url, width: size, height: size, fit: BoxFit.cover, alignment: Alignment.topCenter, errorBuilder: (_, __, ___) => bust, frameBuilder: (_, child, frame, sync) => frame == null && !sync ? bust : child),
    );
  }
}

class _BustPainter extends CustomPainter {
  final Color color;
  _BustPainter(this.color);
  @override
  void paint(Canvas canvas, Size s) {
    final p = Paint()..color = color;
    canvas.drawCircle(Offset(s.width / 2, s.height * .38), s.width * .17, p);
    canvas.drawOval(Rect.fromCenter(center: Offset(s.width / 2, s.height * .92), width: s.width * .7, height: s.height * .55), p);
  }
  @override
  bool shouldRepaint(_BustPainter o) => o.color != color;
}

class _Logo extends StatelessWidget {
  final String team;
  final double size;
  const _Logo(this.team, {this.size = 20});
  @override
  Widget build(BuildContext context) {
    final p = teamLogo(team);
    return SizedBox(width: size * 1.2, height: size, child: p == null ? null : assetImage(p, fit: BoxFit.contain));
  }
}

/// The podium and ranks 4–10 for one board.
class _Board extends StatelessWidget {
  final BoardDef def;
  final List<Leader> entries;
  final String? favourite;
  final FormFactor form;
  const _Board({required this.def, required this.entries, required this.favourite, required this.form});
  @override
  Widget build(BuildContext context) {
    if (entries.isEmpty) return const SizedBox(height: 240, child: _Message(text: 'No leaders on this board yet.'));
    final top = entries.take(3).toList(), rest = entries.skip(3).take(7).toList();
    final values = entries.map((e) => e.value ?? 0).toList();
    final asc = def.id.endsWith('.gaa');
    final hi = values.reduce(math.max), lo = values.reduce(math.min);
    double frac(num? v) {
      if (v == null || hi == 0) return 0;
      if (asc) return v == 0 ? 1 : (lo / v).clamp(0, 1).toDouble();
      if (lo < 0) return ((v - lo) / (hi - lo == 0 ? 1 : hi - lo)).clamp(0, 1).toDouble();
      return (v / hi).clamp(0, 1).toDouble();
    }

    final phone = form == FormFactor.phone;
    Widget card(int i, _CardSize size) => _PodiumCard(leader: top[i], def: def, place: i + 1, favourite: favourite, size: size, form: form);
    final podium = phone
        ? Column(children: [
            card(0, _CardSize.wide),
            if (top.length > 1) ...[
              const SizedBox(height: 12),
              IntrinsicHeight(
                child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Expanded(child: card(1, _CardSize.compact)),
                  const SizedBox(width: 12),
                  Expanded(child: top.length > 2 ? card(2, _CardSize.compact) : const SizedBox()),
                ]),
              ),
            ],
          ])
        : SizedBox(
            height: form == FormFactor.tablet ? 380 : 300,
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (var i = 0; i < 3; i++) ...[
                if (i > 0) const SizedBox(width: 12),
                Expanded(child: i < top.length ? card(i, i == 0 ? _CardSize.first : _CardSize.medium) : const SizedBox()),
              ],
            ]),
          );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      podium,
      const SizedBox(height: 8),
      for (final e in rest) _RankRow(leader: e, def: def, fav: e.team == favourite, bar: phone ? null : frac(e.value), phone: phone),
    ]);
  }
}

enum _CardSize { first, medium, wide, compact }

/// A podium card (Figma 61:150): surface, 14 radius, the team's colour washed in from the top left
/// at 55 %; #1 larger. The favourite team's cards get an accent border, a 3 px accent bar and a star.
class _PodiumCard extends StatelessWidget {
  final Leader leader;
  final BoardDef def;
  final int place;
  final String? favourite;
  final _CardSize size;
  final FormFactor form;
  const _PodiumCard({required this.leader, required this.def, required this.place, required this.favourite, required this.size, required this.form});
  @override
  Widget build(BuildContext context) {
    final c = context.c, t = context.type;
    final fav = leader.team == favourite;
    final tint = teamColor(leader.team);
    final big = size == _CardSize.first;
    final value = formatValue(def.id, leader.value);
    final rank = leader.rank.startsWith('T') ? leader.rank : '#$place';
    final meta = Row(mainAxisSize: MainAxisSize.min, children: [
      _Logo(leader.team, size: 16),
      const SizedBox(width: 6),
      Text('${teamName(leader.team) ?? leader.team}${leader.position.isEmpty ? '' : ' · ${leader.position}'}', style: t.caption.copyWith(color: c.dim)),
      if (fav) ...[const SizedBox(width: 6), Icon(Ph.favourite, size: 13, color: c.accent, semanticLabel: 'Your team')],
    ]);
    Text valueText(double s) => Text(value, style: t.display.copyWith(fontSize: s, height: 1, color: c.text));
    final unit = Text(def.unit, style: t.badge.copyWith(color: c.dim));
    final Widget content = switch (size) {
      _CardSize.first || _CardSize.medium => Padding(
          padding: const EdgeInsets.fromLTRB(14, 18, 14, 18),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Center(child: Headshot(url: leader.headshot, team: leader.team, size: big ? (form == FormFactor.tablet ? 132 : 96) : (form == FormFactor.tablet ? 88 : 64))),
            const SizedBox(height: 8),
            Text(leader.first, textAlign: TextAlign.center, style: t.bodyS.copyWith(color: c.dim)),
            FittedBox(fit: BoxFit.scaleDown, child: Text(leader.last, maxLines: 1, style: (big ? t.title2 : t.title3).copyWith(color: c.text, height: 1.15, fontSize: big ? 30 : 22))),
            const SizedBox(height: 2),
            FittedBox(fit: BoxFit.scaleDown, child: meta),
            const Spacer(),
            Center(child: valueText(big ? 56 : 36)),
            const SizedBox(height: 4),
            Center(child: unit),
          ]),
        ),
      _CardSize.wide => Padding(
          padding: const EdgeInsets.fromLTRB(56, 18, 20, 18),
          child: Row(children: [
            Headshot(url: leader.headshot, team: leader.team, size: 64),
            const SizedBox(width: 16),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text(leader.first, style: t.bodyS.copyWith(color: c.dim)),
                FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(leader.last, maxLines: 1, style: t.title1.copyWith(color: c.text, height: 1.15))),
                FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: meta),
              ]),
            ),
            const SizedBox(width: 8),
            Column(mainAxisSize: MainAxisSize.min, children: [valueText(48), const SizedBox(height: 4), unit]),
          ]),
        ),
      _CardSize.compact => Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Headshot(url: leader.headshot, team: leader.team, size: 56),
            const SizedBox(height: 10),
            Text(leader.first, style: t.bodyS.copyWith(color: c.dim)),
            FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(leader.last, maxLines: 1, style: t.title3.copyWith(color: c.text, height: 1.2))),
            FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: meta),
            const SizedBox(height: 10),
            valueText(32),
            const SizedBox(height: 4),
            unit,
          ]),
        ),
    };
    final rankAlign = size == _CardSize.compact ? Alignment.topRight : Alignment.topLeft;
    return Semantics(
      container: true,
      label: '$rank ${leader.first} ${leader.last}, ${teamName(leader.team) ?? leader.team}, $value ${def.unit}${fav ? ', your team' : ''}',
      excludeSemantics: true,
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(14), border: Border.all(color: fav ? c.accent : c.stroke)),
        child: Stack(children: [
          Positioned.fill(
            child: Opacity(
              opacity: .55,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [tint, tint.withValues(alpha: .4), tint.withValues(alpha: 0)],
                    stops: const [.08, .37, .71],
                  ),
                ),
              ),
            ),
          ),
          if (fav) Positioned(left: 0, top: 0, bottom: 0, child: Container(width: 3, color: c.accent)),
          content,
          Positioned.fill(
            child: Align(
              alignment: rankAlign,
              child: Padding(
                padding: EdgeInsets.fromLTRB(size == _CardSize.wide ? 18 : 12, size == _CardSize.wide ? 0 : 10, 12, 0),
                child: SizedBox(
                  height: size == _CardSize.wide ? null : 28,
                  child: size == _CardSize.wide
                      ? Center(widthFactor: 1, child: Text(rank, style: t.title3.copyWith(color: c.dim)))
                      : Text(rank, style: t.title3.copyWith(color: c.dim)),
                ),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

/// Ranks 4–10 (Figma 61:2): rank, photo, "First **Last**", team, a value bar (not on phones) and the value.
class _RankRow extends StatelessWidget {
  final Leader leader;
  final BoardDef def;
  final bool fav, phone;
  final double? bar;
  const _RankRow({required this.leader, required this.def, required this.fav, required this.bar, required this.phone});
  @override
  Widget build(BuildContext context) {
    final c = context.c, t = context.type;
    final value = formatValue(def.id, leader.value);
    return Semantics(
      container: true,
      label: '${leader.rank} ${leader.first} ${leader.last}, ${leader.team}, $value ${def.unit}${fav ? ', your team' : ''}',
      excludeSemantics: true,
      child: Container(
        height: phone ? 56 : 46,
        decoration: BoxDecoration(
          color: fav ? c.accentDim.withValues(alpha: .55) : null,
          border: Border(bottom: BorderSide(color: c.stroke), left: BorderSide(color: fav ? c.accent : Colors.transparent, width: 3)),
        ),
        padding: const EdgeInsets.only(left: 8, right: 12),
        child: Row(children: [
          SizedBox(width: phone ? 34 : 40, child: Text(leader.rank, style: t.body.copyWith(color: c.faint))),
          Headshot(url: leader.headshot, team: leader.team, size: phone ? 40 : 32),
          const SizedBox(width: 12),
          Expanded(
            flex: phone ? 1 : 0,
            child: SizedBox(
              width: phone ? null : 170,
              child: Text.rich(
                TextSpan(children: [
                  if (leader.first.isNotEmpty) TextSpan(text: '${leader.first} '),
                  TextSpan(text: leader.last, style: const TextStyle(fontWeight: FontWeight.w700)),
                ]),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: (phone ? t.bodyL : t.body).copyWith(color: c.text, height: 1.2),
              ),
            ),
          ),
          if (!phone) const Spacer(),
          _Logo(leader.team, size: phone ? 18 : 16),
          const SizedBox(width: 8),
          SizedBox(width: 36, child: Text(leader.team, style: t.bodyS.copyWith(color: c.dim))),
          if (bar != null) ...[
            const SizedBox(width: 8),
            Expanded(
              flex: 2,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 260),
                child: _ValueBar(frac: bar!, color: fav ? c.accent : c.strokeStrong),
              ),
            ),
          ],
          SizedBox(width: phone ? 48 : 64, child: Text(value, textAlign: TextAlign.right, style: t.matchup.copyWith(color: c.text, height: 1))),
        ]),
      ),
    );
  }
}

class _ValueBar extends StatelessWidget {
  final double frac;
  final Color color;
  const _ValueBar({required this.frac, required this.color});
  @override
  Widget build(BuildContext context) => Container(
        height: 6,
        decoration: BoxDecoration(color: context.c.stroke, borderRadius: BorderRadius.circular(3)),
        child: FractionallySizedBox(
          alignment: Alignment.centerLeft,
          widthFactor: frac,
          child: DecoratedBox(decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3))),
        ),
      );
}

/// "`<team>` leaders" (Figma 61:2 right, 63:2 bottom): where the team's best player ranks on each board.
class _TeamPanel extends StatelessWidget {
  final String team;
  final List<TeamLeader> rows;
  final int columns;
  const _TeamPanel({required this.team, required this.rows, required this.columns});
  @override
  Widget build(BuildContext context) {
    final c = context.c, t = context.type;
    final name = teamName(team) ?? team;
    final header = Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: [Color.alphaBlend(c.accentDim.withValues(alpha: .9), c.surface), Color.alphaBlend(teamColor(team).withValues(alpha: .28), c.surface)], stops: const [.45, 1]),
        border: Border(bottom: BorderSide(color: c.stroke)),
      ),
      child: Row(children: [
        _Logo(team, size: 28),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('$name leaders', style: t.title3.copyWith(color: c.text, height: 1.15)),
            Text('Your team · synced to your account', style: t.caption.copyWith(color: c.dim)),
          ]),
        ),
      ]),
    );
    final cells = [for (final r in rows) _TeamRow(row: r)];
    final Widget grid;
    if (cells.isEmpty) {
      grid = Padding(padding: const EdgeInsets.all(16), child: Text('No $name players on the leader boards yet.', style: t.body.copyWith(color: c.dim)));
    } else if (columns == 1) {
      grid = Column(children: [for (final (i, x) in cells.indexed) _divided(context, x, top: i > 0)]);
    } else {
      grid = Column(children: [
        for (var i = 0; i < cells.length; i += columns)
          _divided(
            context,
            IntrinsicHeight(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (var j = 0; j < columns; j++) ...[
                  if (j > 0) VerticalDivider(width: 1, thickness: 1, color: c.stroke),
                  Expanded(child: i + j < cells.length ? cells[i + j] : const SizedBox()),
                ],
              ]),
            ),
            top: i > 0,
          ),
      ]);
    }
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(14), border: Border.all(color: c.stroke)),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [header, grid]),
    );
  }

  Widget _divided(BuildContext context, Widget w, {required bool top}) =>
      DecoratedBox(decoration: BoxDecoration(border: top ? Border(top: BorderSide(color: context.c.stroke)) : null), child: w);
}

class _TeamRow extends StatelessWidget {
  final TeamLeader row;
  const _TeamRow({required this.row});
  @override
  Widget build(BuildContext context) {
    final c = context.c, t = context.type;
    final l = row.leader;
    final def = boardDef(row.board);
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      child: Row(children: [
        Headshot(url: l.headshot, team: l.team, size: 32),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text((def?.short ?? row.board).toUpperCase(), style: t.overline.copyWith(color: c.faint)),
            Text.rich(
              TextSpan(children: [
                if (l.first.isNotEmpty) TextSpan(text: '${l.first[0]}. '),
                TextSpan(text: l.last, style: const TextStyle(fontWeight: FontWeight.w700)),
              ]),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: t.body.copyWith(color: c.text, height: 1.3),
            ),
          ]),
        ),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(formatValue(row.board, l.value), style: t.matchupS.copyWith(color: c.text, height: 1.2)),
          Text('${ordinal(l.rank)} in NHL', style: t.badge.copyWith(color: c.accent, letterSpacing: 0)),
        ]),
      ]),
    );
  }
}

/// Phone: the team strip pinned above the tab bar (Figma 64:2): "Oilers: McDavid 1st · …"; opens the panel.
class _TeamStrip extends StatelessWidget {
  final String team;
  final List<Leader> entries;
  final VoidCallback onOpen;
  const _TeamStrip({required this.team, required this.entries, required this.onOpen});
  @override
  Widget build(BuildContext context) {
    final c = context.c, t = context.type;
    final mine = entries.where((e) => e.team == team).take(3).toList();
    final name = teamName(team) ?? team;
    final text = mine.isEmpty ? 'no one in the top 10' : mine.map((e) => '${e.last} ${ordinal(e.rank)}').join(' · ');
    return Semantics(
      container: true,
      button: true,
      label: '$name: $text. Show $name leaders',
      excludeSemantics: true,
      child: Material(
        color: Color.alphaBlend(c.accentDim.withValues(alpha: .95), c.surface),
        elevation: 6,
        shadowColor: Colors.black54,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: onOpen,
          borderRadius: BorderRadius.circular(14),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
            child: Row(children: [
              _Logo(team, size: 24),
              const SizedBox(width: 12),
              Expanded(
                child: Text.rich(
                  TextSpan(children: [TextSpan(text: '$name: ', style: const TextStyle(fontWeight: FontWeight.w700)), TextSpan(text: text)]),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: t.body.copyWith(color: c.text, height: 1.35),
                ),
              ),
              const SizedBox(width: 8),
              Icon(Ph.expand, size: 20, color: c.text),
            ]),
          ),
        ),
      ),
    );
  }
}

/// The full sortable table (Figma 62:2 desktop, 65:2 phone): a frozen player column and stat
/// columns that scroll sideways when they don't fit; the sorted column is tinted and its header
/// accent with a caret. Favourite-team rows get the ice-blue tint and accent bar.
class _FullTable extends StatefulWidget {
  final List<Map<String, Object?>> rows;
  final List<String> ranks;
  final List<StatColumn> columns;
  final StatColumn sort;
  final bool ascending;
  final ValueChanged<StatColumn> onSort;
  final String? favourite;
  final FormFactor form;
  final double bottomPad;
  const _FullTable({required this.rows, required this.ranks, required this.columns, required this.sort, required this.ascending, required this.onSort, required this.favourite, required this.form, required this.bottomPad});
  @override
  State<_FullTable> createState() => _FullTableState();
}

class _FullTableState extends State<_FullTable> {
  final _left = ScrollController(), _right = ScrollController();
  bool _syncing = false;

  @override
  void initState() {
    super.initState();
    _left.addListener(() => _sync(_left, _right));
    _right.addListener(() => _sync(_right, _left));
  }

  void _sync(ScrollController from, ScrollController to) {
    if (_syncing || !to.hasClients) return;
    _syncing = true;
    if (to.offset != from.offset) to.jumpTo(from.offset.clamp(0, to.position.maxScrollExtent));
    _syncing = false;
  }

  @override
  void dispose() {
    _left.dispose();
    _right.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c, t = context.type;
    final phone = widget.form == FormFactor.phone;
    final desktop = widget.form == FormFactor.desktop;
    final rowH = phone ? 64.0 : 44.0, headH = phone ? 48.0 : 40.0;
    final playerW = phone ? 200.0 : desktop ? 232.0 : 240.0;
    final teamW = desktop ? 84.0 : 0.0;
    const colW = 60.0;
    final cols = widget.columns;

    Widget headCell(StatColumn col) {
      final on = col.id == widget.sort.id;
      return Semantics(
        button: true,
        label: 'Sort by ${col.label}',
        selected: on,
        excludeSemantics: true,
        child: InkWell(
          onTap: () => widget.onSort(col),
          child: Container(
            alignment: Alignment.centerRight,
            padding: const EdgeInsets.only(right: 10),
            color: on ? c.surface : null,
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Text(col.label, style: t.labelXS.copyWith(color: on ? c.accent : c.faint, letterSpacing: .5)),
              if (on) Icon(widget.ascending ? Ph.expand : Ph.dropdown, size: 12, color: c.accent),
            ]),
          ),
        ),
      );
    }

    BoxDecoration rowDeco(bool fav, {bool left = false}) => BoxDecoration(
          color: fav ? c.accentDim.withValues(alpha: .55) : null,
          border: Border(bottom: BorderSide(color: c.stroke), left: left ? BorderSide(color: fav ? c.accent : Colors.transparent, width: 3) : BorderSide.none),
        );

    Widget playerCell(int i) {
      final r = widget.rows[i];
      final team = rowTeam(r), pos = rowPosition(r);
      final fav = team == widget.favourite;
      final first = rowFirst(r), last = rowLast(r);
      return Container(
        height: rowH,
        decoration: rowDeco(fav, left: true),
        padding: const EdgeInsets.only(left: 6),
        child: Row(children: [
          SizedBox(width: phone ? 38 : 34, child: Text(widget.ranks[i], style: t.bodyS.copyWith(color: c.faint))),
          Headshot(url: rowHeadshot(r), team: team, size: phone ? 40 : 28),
          const SizedBox(width: 10),
          Expanded(
            child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text.rich(
                TextSpan(children: [
                  if (first.isNotEmpty) TextSpan(text: phone ? '${first[0]}. ' : '$first '),
                  TextSpan(text: last, style: const TextStyle(fontWeight: FontWeight.w700)),
                ]),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: (phone ? t.bodyL : t.bodyS).copyWith(color: c.text, height: 1.2),
              ),
              Text('$team${pos.isEmpty ? '' : ' · $pos'}', style: (phone ? t.body : t.caption).copyWith(color: c.faint, height: 1.3)),
            ]),
          ),
        ]),
      );
    }

    Widget statsRow(int i, double width) {
      final r = widget.rows[i];
      final team = rowTeam(r);
      final fav = team == widget.favourite;
      return Container(
        height: rowH,
        width: width,
        decoration: rowDeco(fav),
        child: Row(children: [
          if (teamW > 0)
            SizedBox(width: teamW, child: Row(children: [const SizedBox(width: 10), _Logo(team, size: 16), const SizedBox(width: 8), Text(team, style: t.bodyS.copyWith(color: c.text))])),
          for (final col in cols)
            Expanded(
              child: Container(
                alignment: Alignment.centerRight,
                padding: const EdgeInsets.only(right: 10),
                color: col.id == widget.sort.id ? c.surface.withValues(alpha: .7) : null,
                child: Text(col.show(r), style: (phone ? t.bodyL : t.bodyS).copyWith(color: c.text, fontWeight: col.id == widget.sort.id ? FontWeight.w700 : null, fontFeatures: const [FontFeature.tabularFigures()])),
              ),
            ),
        ]),
      );
    }

    return LayoutBuilder(builder: (context, box) {
      final rightW = math.max(box.maxWidth - playerW, teamW + cols.length * colW);
      Widget list(ScrollController ctl, Widget Function(int) item) => ListView.builder(
            controller: ctl,
            padding: EdgeInsets.only(bottom: widget.bottomPad),
            itemCount: widget.rows.length,
            itemExtent: rowH,
            itemBuilder: (_, i) => item(i),
          );
      return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(
          width: playerW,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Container(
              height: headH,
              alignment: Alignment.centerLeft,
              padding: const EdgeInsets.only(left: 12),
              decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.stroke))),
              child: Text('PLAYER', style: t.labelXS.copyWith(color: c.faint, letterSpacing: 1)),
            ),
            Expanded(child: list(_left, playerCell)),
          ]),
        ),
        Expanded(
          child: Scrollbar(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SizedBox(
                width: rightW,
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Container(
                    height: headH,
                    decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.stroke))),
                    child: Row(children: [
                      if (teamW > 0) SizedBox(width: teamW, child: Padding(padding: const EdgeInsets.only(left: 10), child: Align(alignment: Alignment.centerLeft, child: Text('TEAM', style: t.labelXS.copyWith(color: c.faint, letterSpacing: 1))))),
                      for (final col in cols) Expanded(child: headCell(col)),
                    ]),
                  ),
                  Expanded(child: ScrollConfiguration(behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false), child: list(_right, (i) => statsRow(i, rightW)))),
                ]),
              ),
            ),
          ),
        ),
      ]);
    });
  }
}

/// For tests: the bust placeholder's colour comes from the palette; nothing else is exported.
@visibleForTesting
const statsViewFigmaFrames = ['61:2', '62:2', '63:2', '64:2', '65:2'];
