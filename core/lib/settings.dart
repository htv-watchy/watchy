import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'account.dart';
import 'assets.dart';
import 'auth.dart' show authOrigin;
import 'code_push.dart';
import 'desktop.dart';
import 'icons.dart';
import 'nav.dart';
import 'profile_ui.dart';
import 'streams.dart';
import 'ui.dart';
import 'updater.dart' show appVersion;

/// watchy.zuxi.me/account: passkeys, password and signed-in devices.
String get accountUrl => '$authOrigin/account';

/// "Manage account": opens watchy.zuxi.me/account in the browser.
class ManageAccountLink extends StatelessWidget {
  const ManageAccountLink({super.key});
  @override
  Widget build(BuildContext context) => TextButton.icon(
        onPressed: () => launchUrl(Uri.parse(accountUrl), mode: LaunchMode.externalApplication),
        style: TextButton.styleFrom(foregroundColor: context.c.accent, padding: const EdgeInsets.symmetric(vertical: 12), textStyle: context.type.label, alignment: Alignment.centerLeft),
        icon: const Icon(Ph.openInBrowser, size: 20),
        label: const Text('Manage account'),
      );
}

/// Settings → Appearance → Theme. System follows the platform's light/dark setting.
enum Appearance {
  system('System', ThemeMode.system),
  light('Light', ThemeMode.light),
  dark('Dark', ThemeMode.dark);

  final String label;
  final ThemeMode mode;
  const Appearance(this.label, this.mode);

  /// The line under the Theme choice. [device] is "phone" or "device"; [platform] is the OS setting now.
  String hint(String device, Brightness platform) => switch (this) {
        system => 'Follows your $device\u2019s appearance, which is ${platform == Brightness.dark ? 'Dark' : 'Light'} right now.',
        light => 'Always light, whatever your $device uses.',
        dark => 'Always dark, whatever your $device uses.',
      };
}

/// The saved Appearance choice (pref `appearance`, default System).
class AppearanceSetting {
  static const key = 'appearance';
  static Appearance read(SharedPreferences prefs) => Appearance.values.asNameMap()[prefs.getString(key)] ?? Appearance.system;
  static Future<void> write(SharedPreferences prefs, Appearance a) => prefs.setString(key, a.name);
}

/// Settings → Home → Favourite team (pref `favouriteTeam`, an NHL code; unset hides the Home team rail).
/// The account's first `favourite_teams` entry: [AccountSync] keeps this copy and saves changes to the account.
class FavouriteTeam {
  static const key = 'favouriteTeam';
  static String? read(SharedPreferences prefs) {
    final t = prefs.getString(key);
    return isTeam(t) ? t : null;
  }

  static Future<void> write(SharedPreferences prefs, String? team) => team == null ? prefs.remove(key) : prefs.setString(key, team);
}

/// The current Appearance; `WatchyApp` rebuilds its theme when it changes.
final appearance = ValueNotifier<Appearance>(Appearance.system);

/// Desktop Settings dialog (Figma "Settings dialog" 14:418): Appearance → Theme, Playback → Stream format, Home → Favourite team,
/// Account (avatar and name, Edit profile, Manage account, Sign out), Done. Same saved settings as the phone Settings tab.
/// With [account], the favourite team and time format are the account's (synced to every app).
Future<void> showSettings(BuildContext context, SharedPreferences prefs, {String username = '', AccountSync? account, VoidCallback? onSignOut}) => showDialog(
      context: context,
      barrierColor: context.c.scrim,
      builder: (_) => StatefulBuilder(builder: (context, setState) {
        final c = context.c, t = context.type;
        final theme = AppearanceSetting.read(prefs), format = Streams.setting(prefs);
        Widget overline(String s) => Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(s, style: t.overline.copyWith(color: c.faint)));
        Widget label(String s) => Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(s, style: t.labelL.copyWith(color: c.text)));
        Widget hint(String s) => Padding(padding: const EdgeInsets.only(top: 10), child: Text(s, style: t.bodyS.copyWith(color: c.dim)));
        return Dialog(
          backgroundColor: c.surface,
          insetPadding: const EdgeInsets.all(24),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: BorderSide(color: c.stroke)),
          child: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(28, 28, 28, 24),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Settings', style: t.title3.copyWith(color: c.text)),
                const SizedBox(height: 22),
                overline('APPEARANCE'),
                label('Theme'),
                Segmented<Appearance>(
                  expand: false,
                  values: Appearance.values,
                  selected: theme,
                  label: (a) => a.label,
                  onSelect: (a) async {
                    await AppearanceSetting.write(prefs, a);
                    appearance.value = a;
                    setState(() {});
                  },
                ),
                hint(theme.hint('system', MediaQuery.platformBrightnessOf(context))),
                const SizedBox(height: 26),
                overline('PLAYBACK'),
                label('Stream format'),
                Segmented<StreamFormat>(
                  expand: false,
                  values: StreamFormat.values,
                  selected: format,
                  label: (f) => f.label,
                  onSelect: (f) async {
                    await Streams.setSetting(prefs, f);
                    setState(() {});
                  },
                ),
                hint(format.hint),
                const SizedBox(height: 26),
                overline('HOME'),
                label('Favourite team'),
                _TeamPicker(
                  team: FavouriteTeam.read(prefs),
                  onSelect: (team) async {
                    await _saveTeam(prefs, account, team);
                    setState(() {});
                  },
                ),
                hint('Puts this team\u2019s games first on Home, in a row of their own.'),
                if (account != null) ...[
                  const SizedBox(height: 20),
                  label('Time format'),
                  _TimeFormat(account: account, expand: false, onChanged: () => setState(() {})),
                ],
                const SizedBox(height: 24),
                overline('ACCOUNT'),
                if (account != null) ...[
                  AccountSummary(account: account, username: username),
                  const ManageAccountLink(),
                ] else
                  Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        if (username.isNotEmpty) Text(username, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.labelL.copyWith(color: c.text)),
                        Padding(padding: const EdgeInsets.only(top: 2), child: Text('Signed in to your Watchy account', style: t.bodyS.copyWith(color: c.dim))),
                      ]),
                    ),
                    const ManageAccountLink(),
                  ]),
                if (onSignOut != null) ...[
                  const SizedBox(height: 16),
                  DesktopButton(
                    label: 'Sign out',
                    icon: Ph.signOut,
                    primary: false,
                    onTap: () {
                      Navigator.of(context).pop();
                      onSignOut();
                    },
                  ),
                ],
                const SizedBox(height: 24),
                Align(alignment: Alignment.centerRight, child: DesktopButton(label: 'Done', autofocus: true, onTap: () => Navigator.of(context).pop())),
              ]),
            ),
          ),
        );
      }),
    );

/// Phone and tablet Settings tab (Figma `20:466` phone, `33:2491` tablet): Appearance, Playback, Account.
/// Same saved settings as the desktop dialog. Tablet centres a 560-wide content column under the header.
class SettingsView extends StatefulWidget {
  final SharedPreferences prefs;
  final String username;
  final VoidCallback onSignOut;
  /// The account's synced profile and preferences; null keeps the favourite team on this device only.
  final AccountSync? account;
  /// Reads the Shorebird patch state; tests pass a fake.
  final Future<CodePushState> Function()? codePush;
  const SettingsView({super.key, required this.prefs, required this.username, required this.onSignOut, this.account, this.codePush});
  @override
  State<SettingsView> createState() => _SettingsViewState();
}

class _SettingsViewState extends State<SettingsView> {
  CodePushState _codePush = CodePushState.none;

  @override
  void initState() {
    super.initState();
    (widget.codePush ?? readCodePush)().then((s) {
      if (mounted) setState(() => _codePush = s);
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c, t = context.type, prefs = widget.prefs;
    final phone = FormFactor.of(context) == FormFactor.phone;
    final theme = AppearanceSetting.read(prefs), format = Streams.setting(prefs);
    Widget overline(String s) => Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(s, style: t.overline.copyWith(color: c.faint)));
    Widget label(String s) => Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(s, style: t.labelL.copyWith(color: c.text)));
    Widget hint(String s) => Padding(padding: const EdgeInsets.only(top: 10), child: Text(s, style: t.bodyS.copyWith(color: c.dim)));
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: phone ? double.infinity : 600),
        child: ListView(
          padding: EdgeInsets.fromLTRB(20, phone ? 4 : 0, 20, 24 + MediaQuery.paddingOf(context).bottom), // clear of the floating nav
          children: [
            Padding(padding: const EdgeInsets.only(bottom: 24), child: Text('Settings', style: t.title1.copyWith(color: c.text, height: 34 / 28))),
            overline('APPEARANCE'),
            label('Theme'),
            Segmented<Appearance>(
              values: Appearance.values,
              selected: theme,
              label: (a) => a.label,
              onSelect: (a) async {
                await AppearanceSetting.write(prefs, a);
                appearance.value = a;
                if (mounted) setState(() {});
              },
            ),
            hint(theme.hint(phone ? 'phone' : 'device', MediaQuery.platformBrightnessOf(context))),
            const SizedBox(height: 28),
            overline('PLAYBACK'),
            label('Stream format'),
            Segmented<StreamFormat>(
              values: StreamFormat.values,
              selected: format,
              label: (f) => f.label,
              onSelect: (f) async {
                await Streams.setSetting(prefs, f);
                if (mounted) setState(() {});
              },
            ),
            hint(format.hint),
            const SizedBox(height: 28),
            overline('HOME'),
            label('Favourite team'),
            _TeamPicker(
              team: FavouriteTeam.read(prefs),
              onSelect: (team) async {
                await _saveTeam(prefs, widget.account, team);
                if (mounted) setState(() {});
              },
            ),
            hint('Adds a row of this team\u2019s games to Home.'),
            if (widget.account != null) ...[
              const SizedBox(height: 20),
              label('Time format'),
              _TimeFormat(account: widget.account!, onChanged: () { if (mounted) setState(() {}); }),
            ],
            const SizedBox(height: 28),
            overline('ACCOUNT'),
            if (widget.account != null)
              AccountSummary(account: widget.account!, username: widget.username)
            else ...[
              if (widget.username.isNotEmpty) Text(widget.username, style: t.labelL.copyWith(color: c.text)),
              Padding(padding: const EdgeInsets.only(top: 2), child: Text('Signed in to your Watchy account', style: t.bodyS.copyWith(color: c.dim))),
            ],
            const Align(alignment: Alignment.centerLeft, child: ManageAccountLink()),
            const SizedBox(height: 8),
            SizedBox(
              height: 46,
              child: FilledButton.icon(
                onPressed: widget.onSignOut,
                style: FilledButton.styleFrom(
                  backgroundColor: c.accentDim,
                  foregroundColor: c.text,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  textStyle: t.label,
                ),
                icon: const Icon(Ph.signOut, size: 20),
                label: const Text('Sign out'),
              ),
            ),
            const SizedBox(height: 28),
            overline('ABOUT'),
            label(versionLabel(appVersion, _codePush.patch)),
            if (_codePush.restartToUpdate) ...[
              Row(children: [
                Icon(Ph.update, size: 20, color: c.accent),
                const SizedBox(width: 8),
                Text('Restart to update', style: t.labelL.copyWith(color: c.text)),
              ]),
              hint('An update is downloaded. Close Watchy and open it again to use it.'),
            ],
          ],
        ),
      ),
    );
  }
}

/// Segmented setting (Figma "Segment" 9:44): a bordered bg track with equal-width options;
/// the selected one gets surface-hi, text colour and the 4×24 accent bar.
class Segmented<T> extends StatelessWidget {
  final List<T> values;
  final T selected;
  final String Function(T) label;
  final ValueChanged<T> onSelect;
  /// Equal-width options filling the row (phone, tablet); false hugs each label (desktop dialog).
  final bool expand;
  const Segmented({super.key, required this.values, required this.selected, required this.label, required this.onSelect, this.expand = true});

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: c.bg, border: Border.all(color: c.strokeStrong), borderRadius: BorderRadius.circular(10)),
      child: Row(mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min, children: [
        for (final (i, v) in values.indexed) ...[
          if (i > 0) const SizedBox(width: 4),
          Segmented._flex(
            expand,
            Semantics(
              selected: v == selected,
              button: true,
              excludeSemantics: true,
              label: label(v),
              child: Material(
                color: v == selected ? c.surfaceHi : Colors.transparent,
                borderRadius: BorderRadius.circular(8),
                child: InkWell(
                  onTap: () => onSelect(v),
                  borderRadius: BorderRadius.circular(8),
                  focusColor: c.accent.withValues(alpha: .25),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 44),
                    child: Padding(
                      padding: expand ? const EdgeInsets.fromLTRB(8, 8, 8, 6) : const EdgeInsets.fromLTRB(16, 8, 16, 6),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Text(label(v), maxLines: 1, overflow: TextOverflow.ellipsis, style: context.type.labelS.copyWith(color: v == selected ? c.text : c.dim)),
                        const SizedBox(height: 5),
                        SelectedBar(v == selected),
                      ]),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ]),
    );
  }

  static Widget _flex(bool expand, Widget child) => expand ? Expanded(child: child) : child;
}

/// Saves the favourite team to the account (and this device's copy), or only here without one.
Future<void> _saveTeam(SharedPreferences prefs, AccountSync? account, String? team) async {
  if (account == null) return FavouriteTeam.write(prefs, team);
  await account.setFavouriteTeam(team);
}

/// Settings → Home → Time format (the account's `time_format`): 12-hour or 24-hour, every time in the app.
class _TimeFormat extends StatelessWidget {
  final AccountSync account;
  final bool expand;
  final VoidCallback onChanged;
  const _TimeFormat({required this.account, required this.onChanged, this.expand = true});
  @override
  Widget build(BuildContext context) => Segmented<String>(
        expand: expand,
        values: const ['12h', '24h'],
        selected: account.timeFormat,
        label: (v) => v == '24h' ? '24-hour' : '12-hour',
        onSelect: (v) async {
          await account.setPrefs({'time_format': v});
          onChanged();
        },
      );
}

/// Favourite team field: a bordered row with the team's logo and name; tapping opens the team list.
class _TeamPicker extends StatelessWidget {
  final String? team;
  final ValueChanged<String?> onSelect;
  const _TeamPicker({required this.team, required this.onSelect});

  Future<void> _open(BuildContext context) async {
    final picked = await showModalBottomSheet<(String?,)>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.c.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (context) {
        final c = context.c;
        final codes = teamNames.keys.toList()..sort((a, b) => teamNames[a]!.compareTo(teamNames[b]!));
        Widget row(String? code) => ListTile(
              leading: SizedBox(width: 32, height: 32, child: code == null ? Icon(Ph.close, color: c.dim, size: 20) : assetImage(teamLogo(code)!, fit: BoxFit.contain)),
              title: Text(code == null ? 'None' : teamNames[code]!, style: context.type.labelL.copyWith(color: c.text)),
              trailing: code == team ? Icon(Ph.done, color: c.accent, size: 20) : null,
              onTap: () => Navigator.of(context).pop((code,)),
            );
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: .7,
          maxChildSize: .92,
          builder: (context, scroll) => ListView(controller: scroll, padding: const EdgeInsets.only(top: 12, bottom: 24), children: [
            Padding(padding: const EdgeInsets.fromLTRB(20, 4, 20, 8), child: Text('Favourite team', style: context.type.title3.copyWith(color: c.text))),
            row(null),
            for (final code in codes) row(code),
          ]),
        );
      },
    );
    if (picked != null) onSelect(picked.$1);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      button: true,
      label: 'Favourite team, ${team == null ? 'none' : teamNames[team]}',
      excludeSemantics: true,
      child: Material(
        color: c.bg,
        shape: RoundedRectangleBorder(side: BorderSide(color: c.strokeStrong), borderRadius: BorderRadius.circular(10)),
        child: InkWell(
          onTap: () => _open(context),
          borderRadius: BorderRadius.circular(10),
          focusColor: c.accent.withValues(alpha: .25),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(children: [
              if (team != null) ...[SizedBox(width: 28, height: 28, child: assetImage(teamLogo(team)!, fit: BoxFit.contain)), const SizedBox(width: 12)],
              Expanded(child: Text(team == null ? 'None' : teamNames[team]!, style: context.type.labelL.copyWith(color: team == null ? c.dim : c.text))),
              Icon(Ph.dropdown, color: c.dim, size: 20),
            ]),
          ),
        ),
      ),
    );
  }
}
