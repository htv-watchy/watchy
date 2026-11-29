import 'bundle.dart';

const _teams = {'ANA','BOS','BUF','CAR','CBJ','CGY','CHI','COL','DAL','DET','EDM','FLA','LAK','MIN','MTL','NJD','NSH','NYI','NYR','OTT','PHI','PIT','SEA','SJS','STL','TBL','TOR','UTA','VAN','VGK','WPG','WSH'};
const _root = '${assetPrefix}assets/public';

bool isTeam(String? c) => c != null && _teams.contains(c);
String? teamLogo(String? c) => isTeam(c) ? '$_root/teams/$c.svg' : null;
String? matchupImage(String? away, String? home) =>
    isTeam(away) && isTeam(home) && away != home ? '$_root/matchups/${away}_vs_$home.webp' : null;

final _rules = <(RegExp, String)>[
  (RegExp(r'^main feed$', caseSensitive: false), 'watchy.svg'),
  (RegExp(r'^espn\s*\+', caseSensitive: false), 'espn-plus'),
  (RegExp(r'^espn', caseSensitive: false), 'espn'),
  (RegExp(r'^(sportsnet|sn)(?=$|[\s+\d]|one|west|east|ontario|pacific)', caseSensitive: false), 'sportsnet-all'),
  (RegExp(r'^tsn', caseSensitive: false), 'tsn'),
  (RegExp(r'^rds', caseSensitive: false), 'rds'),
  (RegExp(r'^tva', caseSensitive: false), 'tva-sports'),
  (RegExp(r'^bein', caseSensitive: false), 'bein-sports'),
  (RegExp(r'^viaplay', caseSensitive: false), 'viaplay'),
  (RegExp(r'^v\s*sport', caseSensitive: false), 'v-sport'),
  (RegExp(r'^nova\s*sport', caseSensitive: false), 'nova-sport'),
  (RegExp(r'^chsn', caseSensitive: false), 'chsn'),
  (RegExp(r'^nhl\s*(n$|n\b|network)', caseSensitive: false), 'nhl-network'),
  (RegExp(r'^max\s*sport', caseSensitive: false), 'max-sport'),
  (RegExp(r'^premier\s*sports?', caseSensitive: false), 'premier-sports'),
  (RegExp(r'^sport\s*tv', caseSensitive: false), 'sport-tv'),
  (RegExp(r'^(sport\s*5|5\s*stars?|sport\s*five)', caseSensitive: false), 'sport-five-stars'),
];

String? providerLogo(String provider) {
  final n = provider.trim();
  for (final (re, key) in _rules) {
    if (re.hasMatch(n)) return '$_root/providers/${key.contains('.') ? key : '$key.webp'}';
  }
  return null;
}

/// Team nicknames for display ("Oilers at Canucks", the team rail title), by NHL code.
const teamNames = {
  'ANA': 'Ducks', 'BOS': 'Bruins', 'BUF': 'Sabres', 'CAR': 'Hurricanes', 'CBJ': 'Blue Jackets', 'CGY': 'Flames',
  'CHI': 'Blackhawks', 'COL': 'Avalanche', 'DAL': 'Stars', 'DET': 'Red Wings', 'EDM': 'Oilers', 'FLA': 'Panthers',
  'LAK': 'Kings', 'MIN': 'Wild', 'MTL': 'Canadiens', 'NJD': 'Devils', 'NSH': 'Predators', 'NYI': 'Islanders',
  'NYR': 'Rangers', 'OTT': 'Senators', 'PHI': 'Flyers', 'PIT': 'Penguins', 'SEA': 'Kraken', 'SJS': 'Sharks',
  'STL': 'Blues', 'TBL': 'Lightning', 'TOR': 'Maple Leafs', 'UTA': 'Mammoth', 'VAN': 'Canucks', 'VGK': 'Golden Knights',
  'WPG': 'Jets', 'WSH': 'Capitals',
};
String? teamName(String? c) => c == null ? null : teamNames[c];

/// One name per game (shared naming rule, all apps):
/// - short: three-letter codes, "EDM @ SEA". Home everywhere, and every phone screen.
/// - long: team nicknames, "Oilers @ Kraken". Player header on desktop and tablet.
/// Falls back to [fallback] (the playlist's game name) when a side isn't a known NHL team.
String matchupName(String? away, String? home, String fallback, {bool long = false}) {
  final a = teamName(away), h = teamName(home);
  if (a == null || h == null) return fallback;
  return long ? '$a @ $h' : '$away @ $home';
}
