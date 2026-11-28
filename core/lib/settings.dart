import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'streams.dart';
import 'ui.dart';

/// Settings → Appearance → Theme. System follows the platform's light/dark setting.
enum Appearance {
  system('System', ThemeMode.system),
  light('Light', ThemeMode.light),
  dark('Dark', ThemeMode.dark);

  final String label;
  final ThemeMode mode;
  const Appearance(this.label, this.mode);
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
            ]),
          ),
          actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Done'))],
        );
      }),
    );
