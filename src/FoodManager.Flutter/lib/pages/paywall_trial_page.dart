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
    return ValueListenableBuilder<PaywallOffer>(
        valueListenable: widget.entitlement.offerListenable,
        builder: (BuildContext context, PaywallOffer offer, Widget? _) => Theme(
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
                          // Everything must fit one screen with no scrolling: the content is written compactly,
                          // and scales down as a last resort on a very small phone or a very large text size.
                          Expanded(
                            child: LayoutBuilder(
                              builder:
                                  (BuildContext context, BoxConstraints box) =>
                                      FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.topLeft,
                                child: SizedBox(
                                  width: box.maxWidth,
                                  child: Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                        20, 28, 20, 12),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: <Widget>[
                                        Text(
                                            offer.hasTrial
                                                ? 'How your free trial works'
                                                : 'What you get with Premium',
                                            style: TextStyle(
                                                fontSize: 26,
                                                height: 1.1,
                                                fontWeight: FontWeight.w800,
                                                letterSpacing: -0.5,
                                                color: colors.textHi)),
                                        const SizedBox(height: 4),
                                        Text(
                                            offer.hasTrial
                                                ? 'Try everything free for ${offer.trialDays} days.'
                                                : 'Everything unlocks straight away.',
                                            style: TextStyle(
                                                fontSize: 15,
                                                color:
                                                    colors.onSurfaceVariant)),
                                        const SizedBox(height: 28),
                                        const _Step(
                                          icon: Icons.lock_open,
                                          active: true,
                                          title: 'Today',
                                          body:
                                              'Everything unlocks straight away.',
                                        ),
                                        if (offer.hasTrial) ...<Widget>[
                                          _Step(
                                            icon: Icons.notifications_none,
                                            title: 'Day ${offer.trialDays - 2}',
                                            body:
                                                'Google Play reminds you before the trial ends.',
                                          ),
                                          _Step(
                                            icon: Icons.star_border,
                                            title: 'Day ${offer.trialDays}',
                                            body:
                                                'Your ${offer.yearlyPrice} yearly plan begins, unless you cancel.',
                                            last: true,
                                          )
                                        ],
                                        const SizedBox(height: 28),
                                        _Included(colors: colors),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.fromLTRB(20, 10, 20, 8),
                            decoration: BoxDecoration(
                              color: colors.surfaceContainerLowest,
                              border: Border(
                                  top:
                                      BorderSide(color: colors.outlineVariant)),
                            ),
                            child: Column(
                              children: <Widget>[
                                if (_message != null) ...<Widget>[
                                  Text(_message!,
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                          fontSize: 13, color: colors.red)),
                                  const SizedBox(height: 8),
                                ],
                                Text(
                                    offer.hasTrial
                                        ? '${offer.trialDays}-day free trial, then'
                                        : 'Premium for',
                                    style: TextStyle(
                                        fontSize: 13,
                                        color: colors.onSurfaceVariant)),
                                Text.rich(
                                  TextSpan(
                                    style: TextStyle(
                                        fontSize: 20,
                                        fontWeight: FontWeight.w800,
                                        color: colors.textHi),
                                    children: <InlineSpan>[
                                      TextSpan(
                                          text: '${offer.yearlyPrice} a year'),
                                      TextSpan(
                                        text: '  (billed annually)',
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
                                  height: 50,
                                  child: FilledButton(
                                    onPressed: _busy
                                        ? null
                                        : () => _run(
                                            widget.entitlement.purchase,
                                            nothingMessage: ''),
                                    child: _busy
                                        ? const SizedBox(
                                            width: 20,
                                            height: 20,
                                            child: CircularProgressIndicator(
                                                strokeWidth: 2))
                                        : Text(offer.hasTrial
                                            ? 'Start ${offer.trialDays}-day free trial'
                                            : 'Start your subscription'),
                                  ),
                                ),
                                TextButton(
                                  style: TextButton.styleFrom(
                                      visualDensity: VisualDensity.compact),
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
            ));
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
              // Today is solid green; the later steps are white with a green outline.
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color:
                      active ? colors.primary : colors.surfaceContainerLowest,
                  border: Border.all(color: colors.primary, width: 2),
                ),
                child: Icon(icon,
                    size: 18,
                    color: active ? colors.onPrimary : colors.primary),
              ),
              if (!last)
                Expanded(
                    child: Container(
                        width: 2,
                        color: colors.primary.withValues(alpha: 0.35))),
            ],
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: last ? 0 : 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(title,
                      style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: colors.textHi)),
                  Text(body,
                      style: TextStyle(
                          fontSize: 14,
                          height: 1.3,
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
      width: double.infinity,
      padding: const EdgeInsets.all(14),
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
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (final Feature f in Feature.values)
                Container(
                  padding: const EdgeInsets.fromLTRB(8, 6, 12, 6),
                  decoration: BoxDecoration(
                    border: Border.all(
                        color: colors.primary.withValues(alpha: 0.45),
                        width: 1.5),
                    borderRadius: BorderRadius.circular(FmRadius.pill),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Icon(Icons.check_circle, size: 16, color: colors.primary),
                      const SizedBox(width: 6),
                      Text(f.label,
                          style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: colors.onSurface)),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
