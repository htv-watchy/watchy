import 'dart:convert';
import 'dart:ui' show Color;
import 'package:http/http.dart' as http;
import 'auth.dart' show ApiException, AuthException, authOrigin;

/// NHL stats for the Stats page (Figma "Stats · Direction B"), read from the watchy backend's
/// read-only stats routes (`GET /api/stats/…`, Bearer device token; watchy/docs/nhl-stats.md).
/// The parsers accept snake_case and camelCase names and the raw NHL feed fields, so a renamed
/// field in the backend degrades to a blank cell, never a crash.

/// One leader board the page shows, in rail order.
class BoardDef {
  final String id, group, label, unit, title, short;
  const BoardDef(this.id, this.group, this.label, this.unit, this.title, this.short);
  bool get goalie => group == 'goalies';
}

/// Rail / chip groups, in order.
const boardGroups = [('skaters', 'Skaters'), ('defense', 'Defencemen'), ('rookies', 'Rookies'), ('goalies', 'Goalies')];

/// The boards on the page (nhl.com/stats front page plus +/- and goalie wins), rail order.
const boards = [
  BoardDef('leaders.skaters.points', 'skaters', 'Points', 'PTS', 'Points leaders', 'Points'),
  BoardDef('leaders.skaters.goals', 'skaters', 'Goals', 'G', 'Goals leaders', 'Goals'),
  BoardDef('leaders.skaters.assists', 'skaters', 'Assists', 'A', 'Assists leaders', 'Assists'),
  BoardDef('leaders.skaters.plusminus', 'skaters', '+/−', '+/−', '+/− leaders', '+/−'),
  BoardDef('leaders.defense.points', 'defense', 'Points', 'PTS', 'Defencemen points leaders', 'D points'),
  BoardDef('leaders.rookies.points', 'rookies', 'Points', 'PTS', 'Rookie points leaders', 'Rookie points'),
  BoardDef('leaders.goalies.wins', 'goalies', 'Wins', 'W', 'Wins leaders', 'Wins'),
  BoardDef('leaders.goalies.gaa', 'goalies', 'GAA', 'GAA', 'Goals against average leaders', 'GAA'),
  BoardDef('leaders.goalies.savepct', 'goalies', 'Save %', 'SV%', 'Save percentage leaders', 'Save %'),
  BoardDef('leaders.goalies.shutouts', 'goalies', 'Shutouts', 'SO', 'Shutout leaders', 'Shutouts'),
];

/// The categories of the "`<team>` leaders" panel (Figma 61:2), in order.
const teamPanelBoards = ['leaders.skaters.points', 'leaders.skaters.goals', 'leaders.skaters.assists', 'leaders.skaters.plusminus', 'leaders.defense.points', 'leaders.goalies.shutouts'];

BoardDef? boardDef(String id) => boards.where((b) => b.id == id).firstOrNull;

/// A board's value as nhl.com shows it: GAA 2.11, save % .925, +/- with a sign, counts as integers.
String formatValue(String boardId, num? v) {
  if (v == null) return '–';
  if (boardId.endsWith('.gaa')) return v.toStringAsFixed(2);
  if (boardId.endsWith('.savepct')) return _pct3(v);
  if (boardId.endsWith('.plusminus')) return v > 0 ? '+${v.round()}' : '${v.round()}';
  return v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(1);
}

String _pct3(num v) {
  final s = v.toStringAsFixed(3);
  return s.startsWith('0') ? s.substring(1) : s;
}

/// "1st", "T2nd": a rank ("1", "T2") with its English suffix.
String ordinal(String rank) {
  final tie = rank.startsWith('T');
  final n = int.tryParse(tie ? rank.substring(1) : rank);
  if (n == null) return rank;
  final suf = (n % 100 >= 11 && n % 100 <= 13) ? 'th' : switch (n % 10) { 1 => 'st', 2 => 'nd', 3 => 'rd', _ => 'th' };
  return '${tie ? 'T' : ''}$n$suf';
}

Object? _pick(Map j, List<String> keys) {
  for (final k in keys) {
    final v = j[k];
    if (v != null) return v;
  }
  return null;
}

String _str(Map j, List<String> keys) {
  final v = _pick(j, keys);
  if (v is Map) return (v['default'] ?? '').toString(); // api-web names: {"default": "Connor"}
  return v?.toString() ?? '';
}

num? _num(Object? v) => v is num ? v : v is String ? num.tryParse(v) : null;

/// One player on a leader board.
class Leader {
  final String rank, first, last, position, team, headshot;
  final int playerId;
  final num? value;
  const Leader({required this.rank, required this.playerId, required this.first, required this.last, required this.position, required this.team, required this.value, this.headshot = ''});

  static Leader? fromJson(Object? o) {
    if (o is! Map) return null;
    final full = _str(o, ['full_name', 'fullName', 'skaterFullName', 'goalieFullName']);
    var first = _str(o, ['first_name', 'firstName']), last = _str(o, ['last_name', 'lastName']);
    // Boards built from the summary report (+/-, goalie wins) and team entries outside the top 10 may
    // carry only full_name and last_name.
    if (full.contains(' ')) {
      final i = full.indexOf(' ');
      if (first.isEmpty) first = full.substring(0, i);
      if (last.isEmpty) last = full.substring(i + 1);
    }
    final rank = _str(o, ['rank']);
    return Leader(
      rank: rank.isEmpty ? '${_num(o['position']) ?? ''}' : rank,
      playerId: _num(_pick(o, ['player_id', 'playerId', 'id']))?.toInt() ?? 0,
      first: first,
      last: last.isEmpty ? full : last,
      position: _str(o, ['position_code', 'positionCode', 'player_position', 'position']).replaceAll(RegExp(r'^\d+$'), ''),
      team: _str(o, ['team_abbrev', 'teamAbbrev', 'team']).toUpperCase(),
      value: _num(_pick(o, ['value'])),
      headshot: _str(o, ['headshot_url', 'headshot', '_headshot_url']),
    );
  }

  /// "C. McDavid"
  String get shortName => first.isEmpty ? last : '${first[0]}. $last';
}

/// The team's best player on one board, with their league rank (the team panel).
typedef TeamLeader = ({String board, Leader leader});

/// Everything the Leaders view shows.
class StatsLeaders {
  final String season; // "2026-27"
  final String gameType; // "Regular season" / "Playoffs"
  final Map<String, List<Leader>> boards;
  const StatsLeaders({required this.season, required this.gameType, required this.boards});

  static StatsLeaders parse(Map j) {
    final out = <String, List<Leader>>{};
    final list = j['boards'];
    if (list is List) {
      for (final b in list) {
        if (b is! Map) continue;
        final id = _str(b, ['id', 'board']);
        final e = _pick(b, ['entries', 'leaders', 'rows']);
        if (id.isEmpty || e is! List) continue;
        out[id] = [for (final x in e) Leader.fromJson(x)].whereType<Leader>().toList();
      }
    } else if (j['leaders'] is List) {
      // The admin route's flat shape: one row per board and rank.
      for (final r in j['leaders'] as List) {
        if (r is! Map) continue;
        final l = Leader.fromJson(r);
        if (l != null) (out[_str(r, ['board'])] ??= []).add(l);
      }
    } else if (list is Map) {
      for (final MapEntry(:key, :value) in list.entries) {
        if (value is List) out['$key'] = [for (final x in value) Leader.fromJson(x)].whereType<Leader>().toList();
      }
    }
    return StatsLeaders(season: seasonLabel(_pick(j, ['season'])), gameType: gameTypeLabel(_pick(j, ['game_type', 'gameType'])), boards: out);
  }
}

/// 20262027 → "2026–27".
String seasonLabel(Object? s) {
  final t = '${s ?? ''}';
  if (RegExp(r'^\d{8}$').hasMatch(t)) return '${t.substring(0, 4)}–${t.substring(6)}';
  return t.replaceAll('-', '–');
}

String gameTypeLabel(Object? g) => switch ('${g ?? 2}') { '3' || 'playoffs' => 'Playoffs', '1' || 'preseason' => 'Preseason', _ => 'Regular season' };

/// A full stats table: raw rows (every feed field), filtered and sorted on the device.
class StatsTable {
  final List<Map<String, Object?>> rows;
  const StatsTable(this.rows);
  static StatsTable parse(Map j) {
    final r = _pick(j, ['rows', 'data']);
    // Rows carry their numbers under `stats` ({"pts": 62, …}); flatten them next to the player fields.
    return StatsTable([
      for (final x in r is List ? r : const [])
        if (x is Map) {...x.cast<String, Object?>(), if (x['stats'] is Map) ...(x['stats'] as Map).cast<String, Object?>()},
    ]);
  }
}

/// One table column: its header, the row fields it reads, how it formats, and which way sorts first.
class StatColumn {
  final String id, label;
  final List<String> keys;
  final String Function(num v)? format;
  final bool ascending;
  const StatColumn(this.id, this.label, this.keys, {this.format, this.ascending = false});
  num? read(Map<String, Object?> row) => _num(_pick(row, keys));
  String show(Map<String, Object?> row) {
    final v = read(row);
    if (v == null) return '–';
    return format != null ? format!(v) : '${v.round()}';
  }
}

String _signed(num v) => v > 0 ? '+${v.round()}' : '${v.round()}';
String _toi(num s) => '${s ~/ 60}:${(s.round() % 60).toString().padLeft(2, '0')}';
String _pctPoint(num v) => (v <= 1 ? v * 100 : v).toStringAsFixed(1);

const skaterColumns = [
  StatColumn('gp', 'GP', ['gp', 'gamesPlayed', 'games_played']),
  StatColumn('g', 'G', ['g', 'goals']),
  StatColumn('a', 'A', ['a', 'assists']),
  StatColumn('pts', 'PTS', ['pts', 'points']),
  StatColumn('pm', '+/−', ['pm', 'plusMinus', 'plus_minus'], format: _signed),
  StatColumn('pim', 'PIM', ['pim', 'penaltyMinutes', 'penalty_minutes']),
  StatColumn('ppp', 'PPP', ['ppp', 'ppPoints', 'pp_points']),
  StatColumn('pgp', 'P/GP', ['ppg', 'pgp', 'pointsPerGame', 'points_per_game'], format: _fix2),
  StatColumn('s', 'S', ['s', 'shots']),
  StatColumn('spct', 'S%', ['spct', 'shootingPct', 'shooting_pct'], format: _pctPoint),
  StatColumn('toi', 'TOI/GP', ['toi', 'timeOnIcePerGame', 'time_on_ice_per_game'], format: _toi),
];

const goalieColumns = [
  StatColumn('gp', 'GP', ['gp', 'gamesPlayed', 'games_played']),
  StatColumn('gs', 'GS', ['gs', 'gamesStarted', 'games_started']),
  StatColumn('w', 'W', ['w', 'wins']),
  StatColumn('l', 'L', ['l', 'losses']),
  StatColumn('ot', 'OT', ['otl', 'ot', 'otLosses', 'ot_losses']),
  StatColumn('svpct', 'SV%', ['svpct', 'savePct', 'save_pct', 'savePctg'], format: _pct3),
  StatColumn('gaa', 'GAA', ['gaa', 'goalsAgainstAverage', 'goals_against_average'], format: _fix2, ascending: true),
  StatColumn('so', 'SO', ['so', 'shutouts']),
  StatColumn('sa', 'SA', ['sa', 'shotsAgainst', 'shots_against']),
  StatColumn('sv', 'SV', ['sv', 'saves']),
  StatColumn('ga', 'GA', ['ga', 'goalsAgainst', 'goals_against'], ascending: true),
  StatColumn('toi', 'TOI', ['toi', 'timeOnIce', 'time_on_ice'], format: _toi),
];

String _fix2(num v) => v.toStringAsFixed(2);

/// Row accessors shared by both tables.
int rowPlayerId(Map<String, Object?> r) => _num(_pick(r, ['player_id', 'playerId', 'id']))?.toInt() ?? 0;
String rowName(Map<String, Object?> r) => _str(r, ['name', 'full_name', 'skaterFullName', 'goalieFullName', 'fullName']);
String rowLast(Map<String, Object?> r) {
  final l = _str(r, ['last_name', 'lastName']);
  if (l.isNotEmpty) return l;
  final n = rowName(r);
  return n.contains(' ') ? n.substring(n.indexOf(' ') + 1) : n;
}
String rowFirst(Map<String, Object?> r) {
  final f = _str(r, ['first_name', 'firstName']);
  if (f.isNotEmpty) return f;
  final n = rowName(r);
  return n.contains(' ') ? n.substring(0, n.indexOf(' ')) : '';
}
/// The player's current team (the last of "TOR, EDM" for a traded player).
String rowTeam(Map<String, Object?> r) {
  final t = _str(r, ['team_abbrev', 'teamAbbrev', 'teamAbbrevs', 'team']).split(RegExp(r'[,\s]+')).where((x) => x.isNotEmpty);
  return t.isEmpty ? '' : t.last.toUpperCase();
}
String rowPosition(Map<String, Object?> r) => _str(r, ['position_code', 'positionCode', 'position']).replaceAll(RegExp(r'^\d+$'), '');
bool rowRookie(Map<String, Object?> r) {
  final v = _pick(r, ['rookie', 'is_rookie', 'isRookie']);
  return v == true || v == 1 || v == 'Y' || v == '1' || v == 'true';
}
String rowHeadshot(Map<String, Object?> r) => _str(r, ['headshot_url', '_headshot_url', 'headshot']);

/// Ranks for [sorted] by [col] as nhl.com shows them: tied values share "T`n`".
List<String> tableRanks(List<Map<String, Object?>> sorted, StatColumn col) {
  final out = <String>[];
  for (var i = 0; i < sorted.length; i++) {
    final v = col.read(sorted[i]);
    var start = i;
    while (start > 0 && col.read(sorted[start - 1]) == v) {
      start--;
    }
    final tied = (start < i) || (i + 1 < sorted.length && col.read(sorted[i + 1]) == v);
    out.add('${tied ? 'T' : ''}${start + 1}');
  }
  return out;
}

/// Reads the stats routes. Errors: [AuthException] on 401, [ApiException] otherwise.
class StatsClient {
  final http.Client client;
  final String? Function() token;
  StatsClient({required this.client, required this.token});

  Future<Map<String, Object?>> _get(String path, [Map<String, String>? q]) async {
    final t = token();
    http.Response r;
    try {
      r = await client.get(Uri.parse('$authOrigin$path').replace(queryParameters: q), headers: {if (t != null) 'Authorization': 'Bearer $t'}).timeout(const Duration(seconds: 20));
    } catch (_) {
      throw ApiException("Can't reach the Watchy server");
    }
    if (r.statusCode == 401) throw AuthException('Your session ended. Sign in again.');
    if (r.statusCode == 404) throw ApiException("Stats aren't available yet.");
    if (r.statusCode != 200) throw ApiException('Stats failed to load (${r.statusCode})');
    try {
      return (jsonDecode(utf8.decode(r.bodyBytes)) as Map).cast<String, Object?>();
    } catch (_) {
      throw ApiException('Stats failed to load');
    }
  }

  Future<StatsLeaders> leaders() async => StatsLeaders.parse(await _get('/api/stats/leaders'));

  /// The team's best player and league rank per board. Null when the route isn't there: the page
  /// then falls back to the team's players on the top-10 boards.
  Future<List<TeamLeader>?> team(String abbrev) async {
    try {
      final j = await _get('/api/stats/team/$abbrev');
      final list = j['boards'];
      if (list is! List) return null;
      return [
        for (final b in list)
          if (b is Map)
            if (Leader.fromJson(_pick(b, ['entry', 'leader'])) case final l?) (board: _str(b, ['id', 'board']), leader: l),
      ];
    } on AuthException {
      rethrow;
    } on ApiException {
      return null;
    }
  }

  /// Every row of the skater or goalie table (filtered and sorted on the device), a page at a time.
  Future<StatsTable> table(String entity) async {
    final rows = <Map<String, Object?>>[];
    for (var page = 0; page < 20; page++) {
      final j = await _get('/api/stats/table', {'entity': entity, 'limit': '500', 'offset': '${rows.length}'});
      final got = StatsTable.parse(j).rows;
      rows.addAll(got);
      final total = _num(j['total'])?.toInt();
      if (got.isEmpty || total == null || rows.length >= total) break;
    }
    return StatsTable(rows);
  }
}

/// The team's players on the top-10 boards (best per board): the panel's fallback.
List<TeamLeader> teamFromBoards(StatsLeaders l, String team) => [
      for (final id in teamPanelBoards)
        if (l.boards[id]?.where((e) => e.team == team).firstOrNull case final e?) (board: id, leader: e),
    ];

/// Team primary colours for the podium wash (NHL brand colours).
const _teamColors = {
  'ANA': 0xFFF47A38, 'BOS': 0xFFFFB81C, 'BUF': 0xFF003087, 'CAR': 0xFFCE1126, 'CBJ': 0xFF002654, 'CGY': 0xFFD2001C,
  'CHI': 0xFFCF0A2C, 'COL': 0xFF6F263D, 'DAL': 0xFF006847, 'DET': 0xFFCE1126, 'EDM': 0xFFFF4C00, 'FLA': 0xFFC8102E,
  'LAK': 0xFF6F6F6F, 'MIN': 0xFF154734, 'MTL': 0xFFAF1E2D, 'NJD': 0xFFCE1126, 'NSH': 0xFFFFB81C, 'NYI': 0xFF00539B,
  'NYR': 0xFF0038A8, 'OTT': 0xFFC52032, 'PHI': 0xFFF74902, 'PIT': 0xFFFCB514, 'SEA': 0xFF68A2B9, 'SJS': 0xFF006D75,
  'STL': 0xFF002F87, 'TBL': 0xFF002868, 'TOR': 0xFF00205B, 'UTA': 0xFF6CACE4, 'VAN': 0xFF00205B, 'VGK': 0xFFB4975A,
  'WPG': 0xFF041E42, 'WSH': 0xFFC8102E,
};
Color teamColor(String team) => Color(_teamColors[team] ?? 0xFF2B3748);
