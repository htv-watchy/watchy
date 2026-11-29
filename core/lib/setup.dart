import 'dart:ui' show ImageFilter;
import 'package:flutter/material.dart';
import 'api.dart';
import 'assets.dart';
import 'auth.dart' show authHost, nativePasskeys;
import 'icons.dart';
import 'signin.dart';
import 'ui.dart';

/// Split sign-in (Figma phone `21:436`, tablet `23:2070`, waiting `37:140`): "Sign in with a passkey"
/// is the main button, the username and password form is the fallback. On phones the passkey button
/// opens the system passkey sheet (Face ID, fingerprint); elsewhere, and as the phone fallback, it
/// hands off to watchy.zuxi.me in the browser and shows "Waiting for your browser…".
class SetupScreen extends StatefulWidget {
  final Api api;
  final String? error;
  final VoidCallback onDone;
  /// Tests swap the OS passkey and browser flows.
  final PasskeySignIn? passkeys;
  const SetupScreen({super.key, required this.api, required this.onDone, this.error, this.passkeys});
  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

enum _Busy { none, passkey, browser, password }

class _SetupScreenState extends State<SetupScreen> {
  late final _user = TextEditingController(text: widget.api.username);
  final _pass = TextEditingController();
  late final _passkeys = widget.passkeys ?? PasskeySignIn(widget.api);
  late String? _error = (widget.error?.isEmpty ?? true) ? null : widget.error;
  _Busy _busy = _Busy.none;
  int _run = 0; // ignores a flow that finishes after Cancel

  @override
  void dispose() {
    _user.dispose();
    _pass.dispose();
    super.dispose();
  }

  Future<void> _passkey() async {
    final run = ++_run;
    setState(() { _busy = _Busy.passkey; _error = null; });
    try {
      final upgrade = await _passkeys.signIn(onBrowser: () { if (mounted && run == _run) setState(() => _busy = _Busy.browser); });
      if (!mounted || run != _run) return;
      if (upgrade) await _offerUpgrade();
      if (mounted) widget.onDone();
    } on AuthCancelled {
      if (mounted && run == _run) setState(() => _busy = _Busy.none);
    } on ApiException catch (e) {
      if (mounted && run == _run) setState(() { _busy = _Busy.none; _error = e.message; });
    } catch (_) {
      if (mounted && run == _run) setState(() { _busy = _Busy.none; _error = 'Sign-in failed. Try again.'; });
    }
  }

  void _cancel() {
    _run++;
    _passkeys.cancel();
    setState(() => _busy = _Busy.none);
  }

  Future<void> _password() async {
    if (_user.text.trim().isEmpty || _pass.text.isEmpty) return setState(() => _error = 'Enter your username and password.');
    final run = ++_run;
    setState(() { _busy = _Busy.password; _error = null; });
    try {
      await widget.api.login(_user.text.trim(), _pass.text);
      if (!mounted || run != _run) return;
      await _offerPasskey();
      if (mounted) widget.onDone();
    } on ApiException catch (e) {
      if (mounted && run == _run) setState(() { _busy = _Busy.none; _error = e.message; });
    }
  }

  /// Once per phone, after a password sign-in: "Use Face ID next time?".
  Future<void> _offerPasskey() async {
    const key = 'passkey_offered';
    final prefs = widget.api.prefs;
    if (prefs.getBool(key) == true || !await _passkeys.canAddPasskey() || !mounted) return;
    await prefs.setBool(key, true);
    if (!mounted) return;
    final add = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: context.c.surface,
        icon: Icon(Ph.passkey, size: 44, color: context.c.accent),
        title: Text('Use Face ID next time?', style: context.type.title3.copyWith(color: context.c.text)),
        content: Text('Add a passkey so you can sign in with Face ID, Touch ID or your fingerprint instead of your password.', style: context.type.body.copyWith(color: context.c.dim)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text('Not now', style: context.type.label.copyWith(color: context.c.dim))),
          FilledButton(onPressed: () => Navigator.pop(context, true), style: FilledButton.styleFrom(backgroundColor: context.c.accent), child: Text('Add', style: context.type.label.copyWith(color: context.c.onAccent))),
        ],
      ),
    );
    if (add != true) return;
    try {
      await _passkeys.addPasskey();
    } on ApiException catch (e) {
      if (e is! AuthCancelled && mounted) ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  /// After a sign-in with an old key.zuxi.me passkey (`passkey_upgrade`): one tap saves a new
  /// passkey for watchy.zuxi.me. Asked each time until there is one; the old one keeps working.
  Future<void> _offerUpgrade() async {
    if (!await _passkeys.canAddPasskey() || !mounted) return;
    final add = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: context.c.surface,
        icon: Icon(Ph.passkey, size: 44, color: context.c.accent),
        title: Text('Update your passkey', style: context.type.title3.copyWith(color: context.c.text)),
        content: Text('Watchy accounts moved to $authHost. Save a new passkey for it so Face ID, Touch ID or your fingerprint keeps working.', style: context.type.body.copyWith(color: context.c.dim)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text('Not now', style: context.type.label.copyWith(color: context.c.dim))),
          FilledButton(onPressed: () => Navigator.pop(context, true), style: FilledButton.styleFrom(backgroundColor: context.c.accent), child: Text('Update', style: context.type.label.copyWith(color: context.c.onAccent))),
        ],
      ),
    );
    if (add != true) return;
    try {
      await _passkeys.addPasskey();
      if (mounted) ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text('Passkey updated.')));
    } on ApiException catch (e) {
      if (e is! AuthCancelled && mounted) ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  InputDecoration _deco(String hint) {
    OutlineInputBorder b(Color c, [double w = 1]) => OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: c, width: w));
    return InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(color: context.c.faint),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
      border: b(context.c.strokeStrong),
      enabledBorder: b(context.c.strokeStrong),
      focusedBorder: b(context.c.accent, 2),
    );
  }

  Widget _button({required String label, IconData? icon, required VoidCallback? onPressed, bool primary = false}) {
    final c = context.c;
    final fg = primary ? c.onAccent : c.text;
    return SizedBox(
      width: double.infinity,
      height: 50,
      child: FilledButton(
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: primary ? c.accent : c.accentDim,
          disabledBackgroundColor: (primary ? c.accent : c.accentDim).withValues(alpha: .5),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[Icon(icon, size: 20, color: fg), const SizedBox(width: 10)],
          Flexible(child: Text(label, style: context.type.label.copyWith(color: fg), overflow: TextOverflow.ellipsis)),
        ]),
      ),
    );
  }

  Widget _form() {
    final c = context.c;
    final busy = _busy != _Busy.none;
    final waiting = _busy == _Busy.browser;
    return AutofillGroup(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Text('Sign in', style: context.type.title2.copyWith(color: c.text)),
        const SizedBox(height: 4),
        Text('Use a passkey or your Watchy account.', style: context.type.body.copyWith(color: c.dim)),
        const SizedBox(height: 24),
        if (waiting) ...[
          Container(
            height: 50,
            decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(10), border: Border.all(color: c.stroke)),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(Ph.openInBrowser, size: 20, color: c.dim),
              const SizedBox(width: 10),
              Flexible(child: Text('Waiting for your browser…', style: context.type.label.copyWith(color: c.dim), overflow: TextOverflow.ellipsis)),
            ]),
          ),
          const SizedBox(height: 8),
          Text.rich(
            TextSpan(children: [
              TextSpan(text: 'Finish signing in in your browser. ', style: context.type.bodyS.copyWith(color: c.text, fontWeight: FontWeight.w700)),
              TextSpan(text: '$authHost is open there.', style: context.type.bodyS.copyWith(color: c.dim)),
            ]),
          ),
          const SizedBox(height: 12),
          _button(label: 'Cancel', onPressed: _cancel),
        ] else ...[
          _button(label: _busy == _Busy.passkey ? 'Signing in…' : 'Sign in with a passkey', icon: Ph.passkey, primary: true, onPressed: busy ? null : _passkey),
          const SizedBox(height: 8),
          Text(
            nativePasskeys() ? 'Passkeys use Face ID, Touch ID or your phone’s screen lock.' : 'Passkeys use Face ID, Touch ID, Windows Hello or your phone.',
            style: context.type.caption.copyWith(color: c.faint),
          ),
        ],
        const SizedBox(height: 18),
        Row(children: [
          Expanded(child: Divider(color: c.stroke, height: 1)),
          Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Text('or', style: context.type.bodyS.copyWith(color: c.faint))),
          Expanded(child: Divider(color: c.stroke, height: 1)),
        ]),
        const SizedBox(height: 18),
        TextField(controller: _user, enabled: !busy || waiting, textInputAction: TextInputAction.next, autocorrect: false, autofillHints: const [AutofillHints.username], style: context.type.bodyL.copyWith(color: c.text), decoration: _deco('Username')),
        const SizedBox(height: 12),
        TextField(controller: _pass, enabled: !busy || waiting, obscureText: true, onSubmitted: (_) => busy ? null : _password(), autofillHints: const [AutofillHints.password], style: context.type.bodyL.copyWith(color: c.text), decoration: _deco('Password')),
        Semantics(
          liveRegion: true,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(_error ?? '', style: context.type.bodyS.copyWith(color: c.error), textAlign: TextAlign.center),
          ),
        ),
        _button(label: _busy == _Busy.password ? 'Signing in…' : 'Sign in', onPressed: busy && !waiting ? null : _password),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final form = ConstrainedBox(constraints: const BoxConstraints(maxWidth: 440), child: _form());
    if (w >= 1100) {
      return Scaffold(
        body: Row(children: [
          const Expanded(child: _BrandStrip()),
          SizedBox(width: 560, child: Center(child: SingleChildScrollView(padding: const EdgeInsets.all(48), child: form))),
        ]),
      );
    }
    final phone = w < 600;
    return Scaffold(
      body: SingleChildScrollView(
        child: Column(children: [
          SizedBox(height: phone ? 280 : 400, child: const _BrandStrip()),
          Padding(
            padding: phone ? const EdgeInsets.fromLTRB(24, 28, 24, 32) : const EdgeInsets.fromLTRB(48, 48, 48, 48),
            child: Center(child: form),
          ),
        ]),
      ),
    );
  }
}

/// Wordmark and "Live NHL, every broadcast." over blurred matchup art. Always Dark.
class _BrandStrip extends StatelessWidget {
  const _BrandStrip();
  @override
  Widget build(BuildContext context) => AlwaysDark(
        child: Builder(builder: (context) {
          final c = context.c;
          final phone = MediaQuery.sizeOf(context).width < 600;
          final pad = phone ? 24.0 : 48.0;
          return Container(
            color: c.bg,
            child: Stack(fit: StackFit.expand, children: [
              Opacity(
                opacity: .18,
                child: ImageFiltered(imageFilter: ImageFilter.blur(sigmaX: 8, sigmaY: 8), child: assetImage(matchupImage('EDM', 'VAN')!)),
              ),
              DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [c.surface.withValues(alpha: .6), c.bg]))),
              Padding(
                padding: EdgeInsets.fromLTRB(pad, phone ? 62 : 48, pad, phone ? 36 : 48),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Wordmark(size: phone ? 30 : 36),
                  const Spacer(),
                  Text('Live NHL,', style: context.type.title1.copyWith(color: c.text)),
                  Text('every broadcast.', style: context.type.title1.copyWith(color: c.accent)),
                ]),
              ),
            ]),
          );
        }),
      );
}
