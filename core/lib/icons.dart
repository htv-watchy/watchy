import 'package:flutter/widgets.dart';
import 'bundle.dart';

/// The Phosphor font family (prefixed in the phone app, see bundle.dart).
const phosphorFont = '${assetPrefix}Phosphor';

/// Phosphor Icons, Regular weight (MIT, phosphoricons.com), one icon per concept as listed in
/// `watchy/docs/design/foundations/fonts-and-icons.md` §3. The font is `assets/fonts/Phosphor-Regular.ttf`
/// (from phosphor_flutter 2.1.0, whose own IconData subclasses no longer compile on Flutter stable).
/// Sizes: inline 16, controls 20, navigation 24, primary/play 32, status 40 desktop / 44 phone.
/// No Fill or Duotone: selected and focused states change colour only.
@staticIconProvider
abstract final class Ph {
  static const _f = phosphorFont;
  static const home = IconData(0xe2c2, fontFamily: _f); // house
  static const guide = IconData(0xe476, fontFamily: _f); // table
  static const settings = IconData(0xe272, fontFamily: _f); // gear-six
  static const playerOptions = IconData(0xe434, fontFamily: _f); // sliders-horizontal
  static const signOut = IconData(0xe42a, fontFamily: _f, matchTextDirection: true); // sign-out
  static const play = IconData(0xe3d0, fontFamily: _f); // play
  static const tilePlay = IconData(0xe3d2, fontFamily: _f); // play-circle
  static const pause = IconData(0xe39e, fontFamily: _f); // pause
  static const back10 = IconData(0xe1a0, fontFamily: _f); // clock-counter-clockwise
  static const forward10 = IconData(0xe19e, fontFamily: _f); // clock-clockwise
  static const back = IconData(0xe058, fontFamily: _f, matchTextDirection: true); // arrow-left
  static const close = IconData(0xe4f6, fontFamily: _f); // x
  static const broadcasts = IconData(0xe2f2, fontFamily: _f); // list-bullets
  static const cast = IconData(0xe404, fontFamily: _f); // screencast
  static const pip = IconData(0xe64c, fontFamily: _f); // picture-in-picture
  static const passkey = IconData(0xe2d6, fontFamily: _f); // key
  static const device = IconData(0xeae6, fontFamily: _f); // television-simple
  static const done = IconData(0xe182, fontFamily: _f); // check
  static const success = IconData(0xe184, fontFamily: _f); // check-circle
  static const error = IconData(0xe4e2, fontFamily: _f); // warning-circle
  static const warning = IconData(0xe4e0, fontFamily: _f); // warning
  static const openInBrowser = IconData(0xe5de, fontFamily: _f); // arrow-square-out
  static const update = IconData(0xe20c, fontFamily: _f); // download-simple
  static const retry = IconData(0xe036, fontFamily: _f); // arrow-clockwise
  static const disclosure = IconData(0xe13a, fontFamily: _f, matchTextDirection: true); // caret-right
  static const volume = IconData(0xe44a, fontFamily: _f); // speaker-high
  static const muted = IconData(0xe45c, fontFamily: _f); // speaker-x
  static const minus = IconData(0xe32a, fontFamily: _f); // minus
  static const plus = IconData(0xe3d4, fontFamily: _f); // plus
  static const dropdown = IconData(0xe136, fontFamily: _f); // caret-down
  static const stats = IconData(0xed62, fontFamily: _f); // ranking
  static const favourite = IconData(0xe46a, fontFamily: _f); // star
  static const search = IconData(0xe30c, fontFamily: _f); // magnifying-glass
  static const expand = IconData(0xe13c, fontFamily: _f); // caret-up
  static const filter = IconData(0xe268, fontFamily: _f); // funnel-simple
}
