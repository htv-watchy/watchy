import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'account.dart';
import 'auth.dart' show authOrigin;
import 'desktop.dart';
import 'icons.dart';
import 'ui.dart';

/// Phosphor Regular glyphs for the avatar icons (the contract's names; codepoints from phosphor_flutter 2.1.0).
const avatarGlyphs = <String, IconData>{
  'hockey': IconData(0xec86, fontFamily: phosphorFont),
  'trophy': IconData(0xe67e, fontFamily: phosphorFont),
  'star': IconData(0xe46a, fontFamily: phosphorFont),
  'lightning': IconData(0xe2de, fontFamily: phosphorFont),
  'fire': IconData(0xe242, fontFamily: phosphorFont),
  'snowflake': IconData(0xe5aa, fontFamily: phosphorFont),
  'rocket': IconData(0xe3fc, fontFamily: phosphorFont),
  'crown': IconData(0xe614, fontFamily: phosphorFont),
  'ghost': IconData(0xe62a, fontFamily: phosphorFont),
  'cat': IconData(0xe748, fontFamily: phosphorFont),
  'dog': IconData(0xe74a, fontFamily: phosphorFont),
  'bird': IconData(0xe72c, fontFamily: phosphorFont),
  'smiley': IconData(0xe436, fontFamily: phosphorFont),
  'popcorn': IconData(0xeb4e, fontFamily: phosphorFont),
  'game-controller': IconData(0xe26e, fontFamily: phosphorFont),
  'heart': IconData(0xe2a8, fontFamily: phosphorFont),
};

/// The account's avatar, as on the website (`UserAvatar`): the uploaded picture, a Phosphor icon or the
/// first letter of the shown name, on a tone picked from the username. [avatar] overrides the account's.
class AccountAvatar extends StatelessWidget {
  final AccountSync account;
  final String username;
  final double size;
  final Avatar? avatar;
  const AccountAvatar({super.key, required this.account, required this.username, this.size = 32, this.avatar});

  @override
  Widget build(BuildContext context) {
    final p = account.profile;
    final a = avatar ?? p?.avatar ?? const Avatar.letter();
    final image = avatar == null && a.kind == 'image' ? account.avatarImage : null;
    final Widget inner;
    if (image != null) {
      inner = Image.memory(image, width: size, height: size, fit: BoxFit.cover, gaplessPlayback: true, errorBuilder: (_, __, ___) => _letter(context, p));
    } else if (a.kind == 'icon' && avatarGlyphs[a.icon] != null) {
      inner = Icon(avatarGlyphs[a.icon], size: size * .55, color: Colors.white);
    } else {
      inner = _letter(context, p);
    }
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(shape: BoxShape.circle, color: Color(avatarTone(username))),
        child: inner,
      ),
    );
  }

  Widget _letter(BuildContext context, Profile? p) => Text(avatarLetter(shownName(p, username)), style: context.type.labelXS.copyWith(color: Colors.white, fontSize: size * .42, height: 1));
}

/// Settings → Account: avatar, shown name and username, Edit profile.
class AccountSummary extends StatelessWidget {
  final AccountSync account;
  final String username;
  const AccountSummary({super.key, required this.account, required this.username});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: account,
        builder: (context, _) {
          final c = context.c, t = context.type;
          final name = shownName(account.profile, username);
          return Row(children: [
            AccountAvatar(account: account, username: username, size: 48),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (name.isNotEmpty) Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.labelL.copyWith(color: c.text)),
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(name != username && username.isNotEmpty ? 'Signed in as $username' : 'Signed in to your Watchy account', maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodyS.copyWith(color: c.dim)),
                ),
              ]),
            ),
            TextButton(
              onPressed: () => showProfileEditor(context, account, username),
              style: TextButton.styleFrom(foregroundColor: c.accent, textStyle: t.label),
              child: const Text('Edit profile'),
            ),
          ]);
        },
      );
}

/// Edit profile: display name and avatar (letter or icon), saved to the account so every app shows them.
/// Photos are uploaded on the website (the app has no picture picker yet).
Future<void> showProfileEditor(BuildContext context, AccountSync account, String username) => showDialog(
      context: context,
      barrierColor: context.c.scrim,
      builder: (_) => _ProfileEditor(account: account, username: username),
    );

class _ProfileEditor extends StatefulWidget {
  final AccountSync account;
  final String username;
  const _ProfileEditor({required this.account, required this.username});
  @override
  State<_ProfileEditor> createState() => _ProfileEditorState();
}

class _ProfileEditorState extends State<_ProfileEditor> {
  late final _name = TextEditingController(text: widget.account.profile?.displayName ?? '');
  late Avatar _avatar = widget.account.profile?.avatar ?? const Avatar.letter();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final a = widget.account, before = a.profile;
    final name = cleanDisplayName(_name.text);
    final nameChanged = name != (before?.displayName ?? '');
    final avatarChanged = _avatar != (before?.avatar ?? const Avatar.letter()) && _avatar.kind != 'image';
    if (!nameChanged && !avatarChanged) return Navigator.of(context).pop();
    setState(() { _busy = true; _error = null; });
    final e = await a.updateProfile(setName: nameChanged, displayName: name, avatar: avatarChanged ? _avatar : null);
    if (!mounted) return;
    if (e == null) return Navigator.of(context).pop();
    setState(() { _busy = false; _error = e; });
  }

  Future<void> _removePhoto() async {
    setState(() { _busy = true; _error = null; });
    final e = await widget.account.removeAvatarImage();
    if (!mounted) return;
    setState(() { _busy = false; _error = e; if (e == null) _avatar = const Avatar.letter(); });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c, t = context.type;
    final hasPhoto = widget.account.profile?.avatar.kind == 'image';
    Widget option(Avatar a, String label) {
      final on = _avatar == a;
      return Semantics(
        selected: on,
        button: true,
        label: label,
        excludeSemantics: true,
        child: InkWell(
          onTap: _busy ? null : () => setState(() => _avatar = a),
          customBorder: const CircleBorder(),
          child: Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: on ? c.accent : Colors.transparent, width: 2)),
            child: AccountAvatar(account: widget.account, username: widget.username, size: 40, avatar: a),
          ),
        ),
      );
    }

    return Dialog(
      backgroundColor: c.surface,
      insetPadding: const EdgeInsets.all(20),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: BorderSide(color: c.stroke)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Edit profile', style: t.title3.copyWith(color: c.text)),
            const SizedBox(height: 6),
            Text('Shown in every Watchy app you sign in to.', style: t.bodyS.copyWith(color: c.dim)),
            const SizedBox(height: 20),
            Text('Display name (optional)', style: t.labelL.copyWith(color: c.text)),
            const SizedBox(height: 8),
            TextField(
              controller: _name,
              enabled: !_busy,
              maxLength: displayNameMax,
              textCapitalization: TextCapitalization.words,
              autofillHints: const [AutofillHints.nickname],
              style: t.bodyL.copyWith(color: c.text),
              decoration: InputDecoration(
                hintText: widget.username,
                hintStyle: t.bodyL.copyWith(color: c.faint),
                filled: true,
                fillColor: c.bg,
                counterStyle: t.caption.copyWith(color: c.dim),
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: c.strokeStrong)),
                focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: c.accent, width: 2)),
                disabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: c.stroke)),
              ),
            ),
            const SizedBox(height: 12),
            Text('Avatar', style: t.labelL.copyWith(color: c.text)),
            const SizedBox(height: 10),
            Wrap(spacing: 6, runSpacing: 6, children: [
              if (hasPhoto) option(widget.account.profile!.avatar, 'Your photo'),
              option(const Avatar.letter(), 'Letter'),
              for (final i in avatarIcons) option(Avatar.icon(i), i.replaceAll('-', ' ')),
            ]),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(
                child: TextButton.icon(
                  onPressed: () => launchUrl(Uri.parse('$authOrigin/settings/profile'), mode: LaunchMode.externalApplication),
                  style: TextButton.styleFrom(foregroundColor: c.accent, padding: EdgeInsets.zero, alignment: Alignment.centerLeft, textStyle: t.label),
                  icon: const Icon(Ph.openInBrowser, size: 20),
                  label: Text(hasPhoto ? 'Change photo on the website' : 'Upload a photo on the website'),
                ),
              ),
              if (hasPhoto) TextButton(onPressed: _busy ? null : _removePhoto, style: TextButton.styleFrom(foregroundColor: c.dim, textStyle: t.label), child: const Text('Remove photo')),
            ]),
            if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: t.bodyS.copyWith(color: c.error))),
            const SizedBox(height: 16),
            Row(mainAxisAlignment: MainAxisAlignment.end, children: [
              DesktopButton(label: 'Cancel', primary: false, onTap: () { if (!_busy) Navigator.of(context).pop(); }),
              const SizedBox(width: 10),
              DesktopButton(label: _busy ? 'Saving…' : 'Save', onTap: () { if (!_busy) _save(); }),
            ]),
          ]),
        ),
      ),
    );
  }
}
