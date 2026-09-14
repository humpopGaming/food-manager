import 'package:flutter/material.dart';

import '../theme.dart';

/// Placeholder root tab (spec 014, T-SL-17 follow-up: Stitch's Shopping List
/// mockup showed a persistent 4-icon bar — list/fridge/recipes/settings —
/// as in-screen chrome; the app has no such bar today, and no Fridge
/// feature at all. This tab exists only to give that bar a real 4th
/// destination without inventing fridge functionality that isn't spec'd
/// anywhere — see `RootShellPage`.
class FridgePage extends StatelessWidget {
  const FridgePage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.appBackground,
      appBar: AppBar(backgroundColor: AppColors.appBackground, title: const Text('Fridge')),
      body: const Center(
        child: Text(
          'Coming soon',
          style: TextStyle(color: AppColors.textMuted, fontSize: 16, fontWeight: FontWeight.bold),
        ),
      ),
    );
  }
}
