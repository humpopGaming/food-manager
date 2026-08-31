import 'package:flutter/material.dart';

import '../services/alexa_connection_service.dart';
import '../services/session_token_store.dart' show ConnectEntryPoint;
import '../theme.dart';
import 'alexa_troubleshooting_page.dart';

/// The hidden fallback (research.md §6) — reached **only** after the primary App-to-App hand-off
/// could not start or failed (FR-018), never on the normal path. Step order is deliberately
/// *sign in with Google first*, then the skill-store deep link, then a by-identity confirmation
/// (FR-019/FR-020). A still-failed confirmation routes to troubleshooting — never a dead end.
class AlexaFallbackWizardPage extends StatefulWidget {
  const AlexaFallbackWizardPage({
    required this.connectionService,
    this.entryPoint = ConnectEntryPoint.list,
    super.key,
  });

  final AlexaConnectionService connectionService;
  final ConnectEntryPoint entryPoint;

  @override
  State<AlexaFallbackWizardPage> createState() => _AlexaFallbackWizardPageState();
}

enum _Step { signIn, enableSkill, confirming }

class _AlexaFallbackWizardPageState extends State<AlexaFallbackWizardPage> {
  _Step _step = _Step.signIn;
  bool _busy = false;
  String? _error;

  // Every wizard step wraps its call in try/catch/finally: an unhandled throw here (a launcher
  // platform exception, an offline poll) would permanently disable every button and strand the
  // user in the fallback — the FR-018/SC-004 dead-end this feature must never have (Workstream D).

  Future<void> _signIn() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final bool ok = await widget.connectionService.fallbackSignIn();
      if (!mounted) return;
      setState(() {
        if (ok) {
          _step = _Step.enableSkill;
        } else {
          _error = "Couldn't sign in with Google. Try again.";
        }
      });
    } catch (e) {
      debugPrint('[AlexaFallback] sign-in: $e');
      if (mounted) setState(() => _error = "Couldn't sign in with Google. Try again.");
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openSkillStore() async {
    setState(() => _busy = true);
    try {
      await widget.connectionService.launchSkillStore();
    } catch (e) {
      debugPrint('[AlexaFallback] open skill store: $e');
      if (mounted) setState(() => _error = "Couldn't open the skill store. Try again.");
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirm() async {
    setState(() {
      _busy = true;
      _step = _Step.confirming;
      _error = null;
    });
    bool linked = false;
    try {
      linked = await widget.connectionService.confirmViaIdentity(entryPoint: widget.entryPoint);
    } catch (e) {
      debugPrint('[AlexaFallback] confirm: $e');
    }
    if (!mounted) return;
    if (linked) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      _busy = false;
      _step = _Step.enableSkill;
    });
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: (_) => const AlexaTroubleshootingPage()),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.appBackground,
      appBar: AppBar(title: const Text('Connect to Alexa')),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: _stepBody()),
      ),
    );
  }

  List<Widget> _stepBody() {
    switch (_step) {
      case _Step.signIn:
        return <Widget>[
          const Text('First, sign in with Google',
              style: TextStyle(color: AppColors.textPrimary, fontSize: 20, fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
          const Text(
            "The Alexa app isn't available for the one-tap flow, so we'll connect a different way. "
            'Sign in first so we can confirm the link afterwards.',
            style: TextStyle(color: AppColors.textSecondary),
          ),
          const SizedBox(height: 24),
          FilledButton(
            key: const Key('fallback-signin'),
            onPressed: _busy ? null : _signIn,
            child: const Text('Sign in with Google'),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(_error!, style: const TextStyle(color: AppColors.danger)),
            ),
        ];
      case _Step.enableSkill:
        return <Widget>[
          const Text('Enable the Food Manager skill',
              style: TextStyle(color: AppColors.textPrimary, fontSize: 20, fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
          const Text(
            'Open the skill store, enable "Food Manager", and sign in with the same Google account. '
            'Then come back here.',
            style: TextStyle(color: AppColors.textSecondary),
          ),
          const SizedBox(height: 24),
          FilledButton(
            key: const Key('fallback-open-store'),
            onPressed: _busy ? null : _openSkillStore,
            child: const Text('Open the skill store'),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            key: const Key('fallback-confirm'),
            onPressed: _busy ? null : _confirm,
            child: const Text("I've enabled it"),
          ),
        ];
      case _Step.confirming:
        return <Widget>[
          const SizedBox(height: 40),
          const Center(child: CircularProgressIndicator()),
          const SizedBox(height: 24),
          Semantics(
            liveRegion: true,
            child: const Text('Checking your connection…',
                textAlign: TextAlign.center, style: TextStyle(color: AppColors.textSecondary)),
          ),
        ];
    }
  }
}
