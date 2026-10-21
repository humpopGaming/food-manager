import 'dart:async';

import 'package:flutter/material.dart';

import '../design/design.dart';

/// Something to read while the planner picks the week's meals: a spinner and a line that changes every
/// moment or two.
class PlannerLoading extends StatefulWidget {
  const PlannerLoading({super.key});

  static const List<String> lines = <String>[
    'Sharpening the knives…',
    'Raiding the spice rack…',
    'Asking the oven what it fancies…',
    'Deciding between pasta and more pasta…',
    'Checking nothing is on the turn…',
    'Warming the plates…',
  ];

  @override
  State<PlannerLoading> createState() => _PlannerLoadingState();
}

class _PlannerLoadingState extends State<PlannerLoading> {
  int _line = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(milliseconds: 700), (_) {
      if (mounted) setState(() => _line = (_line + 1) % PlannerLoading.lines.length);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    return Padding(
      key: const Key('planner-loading'),
      padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          const CircularProgressIndicator(),
          const SizedBox(height: 20),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 250),
            child: Text(
              PlannerLoading.lines[_line],
              key: ValueKey<int>(_line),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: colors.onSurface),
            ),
          ),
        ],
      ),
    );
  }
}
