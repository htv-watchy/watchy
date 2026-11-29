import 'models.dart';

// Stream tags: HOME or AWAY, plus a two-letter language code when the stream isn't in English
// ("HOME", "AWAY", "FR", "HOME FR"). Twin of watchy-web `src/lib/streamTags.ts` and watchy-tv
// `StreamTags.kt` / `streamTags` in tizen/js/app.js: keep the rules in step.
//
// htv names every channel "AWY @ HOM · Broadcaster" and adds the feed in brackets when it isn't the home
// feed ("ESPN+ (away feed)", "TVA Sports (french)", "Nova Sport 2 (czech)"). National feeds (TSN, NHL
// Network) cover both teams, and a feed named only by its language doesn't say which side it is, so
// those get no HOME/AWAY tag.

/// ISO 639-1 codes for the language words onhockey writes in its feed column. English has no tag.
const _languages = {
  'french': 'FR',
  'francais': 'FR',
  'français': 'FR',
  'spanish': 'ES',
  'español': 'ES',
  'espanol': 'ES',
  'german': 'DE',
  'deutsch': 'DE',
  'italian': 'IT',
  'portuguese': 'PT',
  'czech': 'CS',
  'slovak': 'SK',
  'polish': 'PL',
  'russian': 'RU',
  'ukrainian': 'UK',
  'swedish': 'SV',
  'finnish': 'FI',
  'norwegian': 'NO',
  'danish': 'DA',
  'dutch': 'NL',
  'hungarian': 'HU',
  'latvian': 'LV',
  'lithuanian': 'LT',
  'estonian': 'ET',
  'slovenian': 'SL',
  'croatian': 'HR',
  'serbian': 'SR',
  'romanian': 'RO',
  'bulgarian': 'BG',
  'greek': 'EL',
  'turkish': 'TR',
  'hebrew': 'HE',
  'arabic': 'AR',
  'chinese': 'ZH',
  'japanese': 'JA',
  'korean': 'KO',
  'belarusian': 'BE',
  'kazakh': 'KK',
};

const _sep = ' · ';
final _suffix = RegExp(r'\s*\(([^()]*)\)\s*$');

/// The feed htv put in brackets, lowercased ("away feed", "french"); "home" when a broadcaster has none.
String feedOf(Channel c) {
  final k = c.name.indexOf(_sep);
  final part = k != -1 ? c.name.substring(k + _sep.length) : (c.provider != 'Main feed' ? c.provider : '');
  if (part.isEmpty) return '';
  return _suffix.firstMatch(part)?[1]!.trim().toLowerCase() ?? 'home';
}

/// The broadcaster without htv's feed suffix: "ESPN+ (away feed)" -> "ESPN+".
String streamName(String provider) {
  final s = provider.replaceFirst(_suffix, '').trim();
  return s.isEmpty ? provider : s;
}

/// "home", "away" or null (national feeds, language-only feeds, no broadcaster).
String? streamSide(Channel c, {String? role}) {
  final r = role?.toLowerCase();
  if (r == 'home' || r == 'away') return r;
  final f = feedOf(c);
  if (RegExp(r'^home\b').hasMatch(f)) return 'home';
  if (RegExp(r'^away\b').hasMatch(f)) return 'away';
  return null;
}

/// ["HOME"], ["AWAY", "FR"], ["FR"], or [] for an English national feed.
List<String> streamTags(Channel c, {String? role}) {
  final side = streamSide(c, role: role);
  final lang = _languages[feedOf(c)] ?? (role?.toLowerCase() == 'french' ? 'FR' : null);
  return [if (side != null) side.toUpperCase(), if (lang != null) lang];
}

extension StreamTagsChannel on Channel {
  /// The broadcaster as shown: htv's feed suffix is left to the tags.
  String get broadcaster => streamName(provider);
  List<String> get tags => streamTags(this);
}
