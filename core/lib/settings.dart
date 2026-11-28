import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'streams.dart';
import 'ui.dart';

/// Settings → Playback → Stream format (Auto / fMP4 / MPEG-TS). Saved on this device.
Future<void> showSettings(BuildContext context, SharedPreferences prefs) => showDialog(
      context: context,
      builder: (_) => StatefulBuilder(builder: (context, setState) {
        final cur = Streams.setting(prefs);
        return AlertDialog(
          backgroundColor: C.surface,
          title: Text('Settings', style: context.type.title2),
          content: SizedBox(
            width: 460,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('PLAYBACK', style: context.type.overline.copyWith(color: C.faint)),
              const SizedBox(height: 12),
              Text('Stream format', style: context.type.labelL),
              const SizedBox(height: 10),
              SegmentedButton<StreamFormat>(
                showSelectedIcon: false,
                style: SegmentedButton.styleFrom(
                  selectedBackgroundColor: C.accent,
                  selectedForegroundColor: C.text,
                  foregroundColor: C.dim,
                  side: const BorderSide(color: C.stroke),
                ),
                segments: [for (final f in StreamFormat.values) ButtonSegment(value: f, label: Text(f.label))],
                selected: {cur},
                onSelectionChanged: (s) async {
                  await Streams.setSetting(prefs, s.first);
                  setState(() {});
                },
              ),
              const SizedBox(height: 10),
              Text(cur.hint, style: context.type.bodyS.copyWith(color: C.dim)),
            ]),
          ),
          actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Done'))],
        );
      }),
    );
