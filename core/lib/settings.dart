import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'auth.dart' show authOrigin;
import 'icons.dart';
import 'nav.dart';
import 'streams.dart';
import 'ui.dart';

/// key.zuxi.me/account: passkeys, password and signed-in devices.
String get accountUrl => '$authOrigin/account';

/// "Manage account": opens key.zuxi.me/account in the browser.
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

/// The current Appearance; `WatchyApp` rebuilds its theme when it changes.
final appearance = ValueNotifier<Appearance>(Appearance.system);

/// Settings: Appearance → Theme (System / Light / Dark) and Playback → Stream format (Auto / fMP4 / MPEG-TS). Saved on this device.
Future<void> showSettings(BuildContext context, SharedPreferences prefs) => showDialog(
      context: context,
      builder: (_) => StatefulBuilder(builder: (context, setState) {
        final c = context.c;
        final cur = Streams.setting(prefs);
        final style = SegmentedButton.styleFrom(
          selectedBackgroundColor: c.accent,
          selectedForegroundColor: c.onAccent,
          foregroundColor: c.dim,
          side: BorderSide(color: c.stroke),
        );
        return AlertDialog(
          backgroundColor: c.surface,
          title: Text('Settings', style: context.type.title2.copyWith(color: c.text)),
          content: SizedBox(
            width: 460,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('APPEARANCE', style: context.type.overline.copyWith(color: c.faint)),
              const SizedBox(height: 12),
              Text('Theme', style: context.type.labelL.copyWith(color: c.text)),
              const SizedBox(height: 10),
              SegmentedButton<Appearance>(
                showSelectedIcon: false,
                style: style,
                segments: [for (final a in Appearance.values) ButtonSegment(value: a, label: Text(a.label))],
                selected: {AppearanceSetting.read(prefs)},
                onSelectionChanged: (s) async {
                  await AppearanceSetting.write(prefs, s.first);
                  appearance.value = s.first;
                  setState(() {});
                },
              ),
              const SizedBox(height: 28),
              Text('PLAYBACK', style: context.type.overline.copyWith(color: c.faint)),
              const SizedBox(height: 12),
              Text('Stream format', style: context.type.labelL.copyWith(color: c.text)),
              const SizedBox(height: 10),
              SegmentedButton<StreamFormat>(
                showSelectedIcon: false,
                style: style,
                segments: [for (final f in StreamFormat.values) ButtonSegment(value: f, label: Text(f.label))],
                selected: {cur},
                onSelectionChanged: (s) async {
                  await Streams.setSetting(prefs, s.first);
                  setState(() {});
                },
              ),
              const SizedBox(height: 10),
              Text(cur.hint, style: context.type.bodyS.copyWith(color: c.dim)),
              const SizedBox(height: 28),
              Text('ACCOUNT', style: context.type.overline.copyWith(color: c.faint)),
              const SizedBox(height: 4),
              Text('Passkeys, password and signed-in devices', style: context.type.bodyS.copyWith(color: c.dim)),
              const ManageAccountLink(),
            ]),
          ),
          actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Done'))],
        );
      }),
    );

/// Phone and tablet Settings tab (Figma `20:466` phone, `33:2491` tablet): Appearance, Playback, Account.
/// Same saved settings as the desktop dialog. Tablet centres a 560-wide content column under the header.
class SettingsView extends StatefulWidget {
  final SharedPreferences prefs;
  final String username;
  final VoidCallback onSignOut;
  const SettingsView({super.key, required this.prefs, required this.username, required this.onSignOut});
  @override
  State<SettingsView> createState() => _SettingsViewState();
}

class _SettingsViewState extends State<SettingsView> {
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
          padding: EdgeInsets.fromLTRB(20, phone ? 4 : 0, 20, 24),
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
            overline('ACCOUNT'),
            if (widget.username.isNotEmpty) Text(widget.username, style: t.labelL.copyWith(color: c.text)),
            Padding(padding: const EdgeInsets.only(top: 2), child: Text('Signed in to your Watchy account', style: t.bodyS.copyWith(color: c.dim))),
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
  const Segmented({super.key, required this.values, required this.selected, required this.label, required this.onSelect});

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: c.bg, border: Border.all(color: c.strokeStrong), borderRadius: BorderRadius.circular(10)),
      child: Row(children: [
        for (final (i, v) in values.indexed) ...[
          if (i > 0) const SizedBox(width: 4),
          Expanded(
            child: Semantics(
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
                      padding: const EdgeInsets.fromLTRB(8, 8, 8, 6),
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
}
