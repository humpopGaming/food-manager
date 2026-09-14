import 'package:flutter/material.dart';

import '../theme.dart';

/// Placeholder root tab — see [FridgePage]'s header for why this exists
/// (spec 014, T-SL-17 follow-up).
class RecipesPage extends StatelessWidget {
  const RecipesPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.appBackground,
      appBar: AppBar(backgroundColor: AppColors.appBackground, title: const Text('Recipes')),
      body: const Center(
        child: Text(
          'Coming soon',
          style: TextStyle(color: AppColors.textMuted, fontSize: 16, fontWeight: FontWeight.bold),
        ),
      ),
    );
  }
}
