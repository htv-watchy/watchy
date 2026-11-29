import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'api.dart';
import 'auth.dart' show authHost, authOrigin, codeExpired, codeInvalid, formatUserCode, platformLabel;
import 'icons.dart';
import 'ui.dart';

/// Approve a TV sign-in from the phone (Figma phone `38:1610`). Opened by the TV's QR code,
/// `https://watchy.zuxi.me/link?code=…` (or the old key.zuxi.me link), once this phone is signed in. Same wording as the web `/link`
/// page (pi-auth-service.md → TV sign-in). Pops `'signout'` when this phone's sign-in has ended.
class ApproveScreen extends StatefulWidget {
  final Api api;
  /// The normalised 8-character code, no dash.
  final String code;
  /// Tests swap the browser.
  final Future<void> Function(Uri)? openBrowser;
  const ApproveScreen({super.key, required this.api, required this.code, this.openBrowser});

  static const signOut = 'signout';

  @override
  State<ApproveScreen> createState() => _ApproveScreenState();
}

enum _Stage { loading, ready, approving, denying, approved, denied, error }

class _ApproveScreenState extends State<ApproveScreen> {
  _Stage _stage = _Stage.loading;
  PendingDevice? _device;
  String _error = '';

  @override
  void initState() {
    super.initState();
    _lookup();
  }

  Future<void> _run(Future<void> Function() f) async {
    try {
      await f();
    } on AuthException {
      if (mounted) Navigator.of(context).pop(ApproveScreen.signOut);
    } on ApiException catch (e) {
      if (mounted) setState(() { _stage = _Stage.error; _error = e.message; });
    }
  }

  Future<void> _lookup() {
    setState(() => _stage = _Stage.loading);
    return _run(() async {
      final d = await widget.api.lookupDevice(widget.code);
      if (mounted) setState(() { _device = d; _stage = _Stage.ready; });
    });
  }

  Future<void> _answer(bool approve) {
    setState(() => _stage = approve ? _Stage.approving : _Stage.denying);
    return _run(() async {
      await widget.api.approveDevice(widget.code, approve);
      if (mounted) setState(() => _stage = approve ? _Stage.approved : _Stage.denied);
    });
  }

  Future<void> _browser() async {
    final url = Uri.parse('$authOrigin/link').replace(queryParameters: {'code': widget.code});
    // In-app browser view (Safari view, Custom Tab): an external browser would hand the verified
    // /link URL straight back to this app.
    final open = widget.openBrowser ?? (u) => launchUrl(u, mode: LaunchMode.inAppBrowserView);
    try { await open(url); } catch (_) {}
    if (mounted) Navigator.of(context).pop();
  }

  void _close() => Navigator.of(context).pop();

  Widget _button(String label, VoidCallback? onPressed, {bool primary = false, bool busy = false}) {
    final c = context.c;
    final fg = primary ? c.onAccent : c.text;
    return SizedBox(
      height: 46,
      child: FilledButton(
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: primary ? c.accent : c.accentDim,
          disabledBackgroundColor: (primary ? c.accent : c.accentDim).withValues(alpha: .5),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
        child: busy
            ? SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2, color: fg))
            : Text(label, style: context.type.label.copyWith(color: fg), overflow: TextOverflow.ellipsis),
      ),
    );
  }

  Widget _icon(IconData icon, Color color) => Center(
        child: Container(
          width: 88,
          height: 88,
          decoration: BoxDecoration(color: context.c.surfaceHi, shape: BoxShape.circle),
          child: Icon(icon, size: 44, color: color),
        ),
      );

  Widget _title(String text) => Text(text, textAlign: TextAlign.center, style: context.type.title2.copyWith(color: context.c.text));

  Widget _body(String text, {Color? color}) => Text(text, textAlign: TextAlign.center, style: context.type.body.copyWith(color: color ?? context.c.dim));

  List<Widget> _details() {
    final c = context.c;
    final d = _device!;
    final busy = _stage == _Stage.approving || _stage == _Stage.denying;
    final label = platformLabel(d.platform);
    return [
      _icon(Ph.device, c.accent),
      const SizedBox(height: 24),
      _title('Approve sign-in on ${d.name}${label.isEmpty ? '' : ' ($label)'}?'),
      const SizedBox(height: 24),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(12), border: Border.all(color: c.stroke)),
        child: Column(children: [
          Text('CODE', style: context.type.overline.copyWith(color: c.dim)),
          const SizedBox(height: 6),
          Text(formatUserCode(widget.code), style: context.type.code.copyWith(color: c.text)),
        ]),
      ),
      const SizedBox(height: 16),
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: c.strokeStrong)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(Ph.warning, size: 20, color: c.text),
          const SizedBox(width: 10),
          Expanded(child: Text('Only approve if this code is on your TV right now.', style: context.type.body.copyWith(color: c.text, fontWeight: FontWeight.w700))),
        ]),
      ),
      const SizedBox(height: 32),
      _button('Approve', busy ? null : () => _answer(true), primary: true, busy: _stage == _Stage.approving),
      const SizedBox(height: 12),
      _button('Deny', busy ? null : () => _answer(false), busy: _stage == _Stage.denying),
      if (widget.api.username.isNotEmpty) ...[
        const SizedBox(height: 16),
        Text('Signed in as ${widget.api.username}', textAlign: TextAlign.center, style: context.type.caption.copyWith(color: c.dim)),
      ],
    ];
  }

  List<Widget> _result(IconData icon, Color color, String title, String body) => [
        _icon(icon, color),
        const SizedBox(height: 24),
        _title(title),
        const SizedBox(height: 8),
        _body(body),
        const SizedBox(height: 32),
        _button('Done', _close, primary: true),
      ];

  List<Widget> _failed() {
    final c = context.c;
    final inBrowser = _error == Api.approveInBrowser;
    // A wrong or expired code needs a new scan; anything else (offline, rate limit) can be retried.
    final retry = !inBrowser && _error != codeInvalid && _error != codeExpired;
    return [
      _icon(Ph.error, c.error),
      const SizedBox(height: 24),
      _title(inBrowser ? 'Approve in your browser' : "Couldn't approve this TV"),
      const SizedBox(height: 8),
      Semantics(liveRegion: true, child: _body(inBrowser ? 'This Watchy server approves TVs on $authHost/link.' : _error)),
      const SizedBox(height: 32),
      if (inBrowser) _button('Open in browser', _browser, primary: true),
      if (retry) _button('Try again', _lookup, primary: true),
      if (inBrowser || retry) const SizedBox(height: 12),
      _button('Close', _close),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final children = switch (_stage) {
      _Stage.loading => [const SizedBox(height: 120), Center(child: CircularProgressIndicator(color: c.accent))],
      _Stage.ready || _Stage.approving || _Stage.denying => _details(),
      _Stage.approved => _result(Ph.success, c.accent, 'Your TV is signing in', 'You can close this now.'),
      _Stage.denied => _result(Ph.close, c.dim, 'Sign-in denied', 'The TV was not signed in.'),
      _Stage.error => _failed(),
    };
    return Scaffold(
      body: SafeArea(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 8, 6),
            child: Row(children: [
              const Wordmark(size: 26),
              const Spacer(),
              IconButton(tooltip: 'Close', onPressed: _close, icon: Icon(Ph.close, color: c.dim, size: 24)),
            ]),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 56, 24, 32),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 342),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
                ),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}
