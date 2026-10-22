import 'package:flutter/material.dart';

import '../design/design.dart';
import '../services/entitlement_service.dart';

/// The one place a user can pay. Pops with `true` once premium is active. A failed purchase or
/// restore keeps the page open with a plain message, since the usual cause is no connection.
class PaywallPage extends StatefulWidget {
  const PaywallPage({required this.entitlement, super.key});

  final EntitlementService entitlement;

  @override
  State<PaywallPage> createState() => _PaywallPageState();
}

class _PaywallPageState extends State<PaywallPage> {
  bool _busy = false;
  String? _message;

  Future<void> _run(Future<PurchaseOutcome> Function() action, {required String nothingMessage}) async {
    setState(() {
      _busy = true;
      _message = null;
    });
    final PurchaseOutcome outcome = await action();
    if (!mounted) return;
    switch (outcome) {
      case PurchaseOutcome.success:
        Navigator.of(context).pop(true);
        return;
      case PurchaseOutcome.cancelled:
        setState(() {
          _busy = false;
        });
      case PurchaseOutcome.nothingToRestore:
        setState(() {
          _busy = false;
          _message = nothingMessage;
        });
      case PurchaseOutcome.failed:
        setState(() {
          _busy = false;
          _message = "We couldn't reach the store. Check your connection and try again.";
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: FmAppTheme.of(Theme.of(context).brightness),
      child: Builder(
        builder: (BuildContext context) {
          final FmColorScheme colors = context.fmColors;
          return Scaffold(
            backgroundColor: colors.canvas,
            body: SafeArea(
              child: Column(
                children: <Widget>[
                  const FmSubPageHeader(title: 'Go Premium'),
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.all(16),
                      children: <Widget>[
                        Text('One yearly subscription unlocks everything',
                            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: colors.onSurface)),
                        const SizedBox(height: 4),
                        Text('Your shopping lists stay free and work offline either way.',
                            style: TextStyle(fontSize: 13, color: colors.onSurfaceVariant)),
                        const SizedBox(height: 16),
                        for (final Feature f in Feature.values)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: Row(
                              children: <Widget>[
                                Icon(Icons.check_circle, size: 20, color: colors.primary),
                                const SizedBox(width: 12),
                                Text(f.label, style: TextStyle(fontSize: 15, color: colors.onSurface)),
                              ],
                            ),
                          ),
                        const SizedBox(height: 8),
                        Text('Recipes and the meal planner need an internet connection.',
                            style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant)),
                        if (_message != null) ...<Widget>[
                          const SizedBox(height: 16),
                          Text(_message!, style: TextStyle(fontSize: 13, color: colors.red)),
                        ],
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    child: Column(
                      children: <Widget>[
                        SizedBox(
                          width: double.infinity,
                          height: 48,
                          child: FilledButton(
                            onPressed: _busy ? null : () => _run(widget.entitlement.purchase, nothingMessage: ''),
                            child: _busy
                                ? const SizedBox(
                                    width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                                : const Text('Subscribe'),
                          ),
                        ),
                        TextButton(
                          onPressed: _busy
                              ? null
                              : () => _run(widget.entitlement.restore,
                                  nothingMessage: 'No previous purchase was found for this account.'),
                          child: const Text('Restore purchase'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
