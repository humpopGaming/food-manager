import 'package:flutter/material.dart';

import '../theme.dart';

/// Reached when the fallback wizard's confirmation still finds no link (FR-021), and also from
/// Settings → Help whether connected or not (FR-022). Static, provider-specific copy.
class AlexaTroubleshootingPage extends StatelessWidget {
  const AlexaTroubleshootingPage({super.key});

  static const List<(String, String)> _tips = <(String, String)>[
    (
      'Check the skill name',
      'In the Alexa app, search the Skills store for "Food Manager" and make sure it shows as '
          'Enabled.',
    ),
    (
      'Use the same Amazon account as your Echo',
      'Enable the skill while signed in to the Amazon account your Echo devices use — not a '
          'different one.',
    ),
    (
      'Check your region',
      'Alexa skill account linking is only supported in regions where the Food Manager skill is '
          'published.',
    ),
    (
      'Still stuck?',
      'Contact support and we will help you finish connecting.',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.appBackground,
      appBar: AppBar(title: const Text('Connecting Alexa — help')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: <Widget>[
          for (final (String title, String body) in _tips)
            Padding(
              padding: const EdgeInsets.only(bottom: 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(title,
                      style: const TextStyle(color: AppColors.textPrimary, fontSize: 16, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  Text(body, style: const TextStyle(color: AppColors.textSecondary, height: 1.5)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
