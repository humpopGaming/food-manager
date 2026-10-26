import 'package:flutter/material.dart';

import '../design/design.dart';
import '../services/entitlement_service.dart';

/// "How your free trial works": the timeline, what is included, the price, and the one place a
/// user starts the subscription or restores it. Pops with `true` once premium is active. A failed
/// purchase or restore keeps the page open with a plain message, since the usual cause is no
/// connection.
class PaywallTrialPage extends StatefulWidget {
  const PaywallTrialPage({required this.entitlement, super.key});

  final EntitlementService entitlement;

  @override
  State<PaywallTrialPage> createState() => _PaywallTrialPageState();
}

class _PaywallTrialPageState extends State<PaywallTrialPage> {
  bool _busy = false;
  String? _message;

  Future<void> _run(Future<PurchaseOutcome> Function() action,
      {required String nothingMessage}) async {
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
          _message =
              "We couldn't reach the store. Check your connection and try again.";
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final PaywallOffer offer = widget.entitlement.offer;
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
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(20, 24, 20, 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text('How your free trial works',
                              style: TextStyle(
                                  fontSize: 28,
                                  height: 1.1,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.5,
                                  color: colors.textHi)),
                          const SizedBox(height: 8),
                          Text(
                              'Try everything for ${offer.trialDays} days. Cancel before it ends and you pay nothing.',
                              style: TextStyle(
                                  fontSize: 15,
                                  height: 1.4,
                                  color: colors.onSurfaceVariant)),
                          const SizedBox(height: 24),
                          const _Step(
                            icon: Icons.lock_open,
                            active: true,
                            title: 'Today',
                            body:
                                'Everything unlocks straight away: recipes, the meal planner, smart suggestions, '
                                'more icons and no ads.',
                          ),
                          _Step(
                            icon: Icons.notifications_none,
                            title: 'Day ${offer.trialDays - 2}',
                            body:
                                'Google Play reminds you before the trial ends. Cancel any time in Google Play.',
                          ),
                          _Step(
                            icon: Icons.star_border,
                            title: 'Day ${offer.trialDays}',
                            body:
                                'Your yearly subscription starts at ${offer.yearlyPrice}. '
                                'Cancelled before then, nothing is charged.',
                            last: true,
                          ),
                          const SizedBox(height: 16),
                          _Included(colors: colors),
                        ],
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                    decoration: BoxDecoration(
                      color: colors.surfaceContainerLowest,
                      border:
                          Border(top: BorderSide(color: colors.outlineVariant)),
                    ),
                    child: Column(
                      children: <Widget>[
                        if (_message != null) ...<Widget>[
                          Text(_message!,
                              textAlign: TextAlign.center,
                              style:
                                  TextStyle(fontSize: 13, color: colors.red)),
                          const SizedBox(height: 8),
                        ],
                        Text('${offer.trialDays}-day free trial, then',
                            style: TextStyle(
                                fontSize: 13, color: colors.onSurfaceVariant)),
                        Text.rich(
                          TextSpan(
                            style: TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w800,
                                color: colors.textHi),
                            children: <InlineSpan>[
                              TextSpan(text: '${offer.yearlyPrice} a year'),
                              TextSpan(
                                text: '  (${offer.monthlyEquivalent} a month)',
                                style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w500,
                                    color: colors.onSurfaceVariant),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          height: 52,
                          child: FilledButton(
                            onPressed: _busy
                                ? null
                                : () => _run(widget.entitlement.purchase,
                                    nothingMessage: ''),
                            child: _busy
                                ? const SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(
                                        strokeWidth: 2))
                                : Text(
                                    'Start ${offer.trialDays}-day free trial'),
                          ),
                        ),
                        TextButton(
                          onPressed: _busy
                              ? null
                              : () => _run(widget.entitlement.restore,
                                  nothingMessage:
                                      'No previous purchase was found for this account.'),
                          child: const Text('Restore purchase'),
                        ),
                        Text(
                            'Cancel any time in Google Play. Recipes and the meal planner need an internet connection.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                                fontSize: 11, color: colors.textMuted)),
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

class _Step extends StatelessWidget {
  const _Step(
      {required this.icon,
      required this.title,
      required this.body,
      this.active = false,
      this.last = false});

  final IconData icon;
  final String title;
  final String body;
  final bool active;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Column(
            children: <Widget>[
              CircleAvatar(
                radius: 18,
                backgroundColor: active ? colors.primary : colors.greenFill,
                child: Icon(icon,
                    size: 18,
                    color: active ? colors.onPrimary : colors.primary),
              ),
              if (!last)
                Expanded(
                    child: Container(width: 2, color: colors.outlineVariant)),
            ],
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: last ? 0 : 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(title,
                      style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: colors.textHi)),
                  const SizedBox(height: 2),
                  Text(body,
                      style: TextStyle(
                          fontSize: 14,
                          height: 1.4,
                          color: colors.onSurfaceVariant)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Included extends StatelessWidget {
  const _Included({required this.colors});

  final FmColorScheme colors;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(FmRadius.card),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text('INCLUDED IN YOUR TRIAL',
              style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.8,
                  color: colors.textMuted)),
          const SizedBox(height: 8),
          for (final Feature f in Feature.values)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                children: <Widget>[
                  Icon(Icons.check_circle, size: 20, color: colors.primary),
                  const SizedBox(width: 12),
                  Expanded(
                      child: Text(f.label,
                          style: TextStyle(
                              fontSize: 15, color: colors.onSurface))),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
