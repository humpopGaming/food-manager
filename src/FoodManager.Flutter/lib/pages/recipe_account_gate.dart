import 'package:flutter/material.dart';

/// Saving a recipe or a favourite needs a signed-in account (#76, P4b). Browsing does not. This is the
/// one place that asks: when nobody is signed in it explains why in a short dialog and, if the
/// user agrees, hands over to the existing sign-in page. Pages only bind to it.
class RecipeAccountGate {
  const RecipeAccountGate({required this.isSignedIn, required this.signIn});

  /// A gate that always lets the user through (tests, and anywhere sign-in does not apply).
  static const RecipeAccountGate open = RecipeAccountGate(isSignedIn: _always, signIn: _never);

  static bool _always() => true;
  static Future<bool> _never(BuildContext context) async => false;

  final bool Function() isSignedIn;

  /// Opens the sign-in page; true once the user is signed in.
  final Future<bool> Function(BuildContext context) signIn;

  /// True when the user may go ahead and save. [what] finishes "Sign in to …", for example
  /// "save recipes" or "keep favourites".
  Future<bool> ensureSignedIn(BuildContext context, {required String what}) async {
    if (isSignedIn()) return true;
    final bool? agreed = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        key: const Key('recipes-sign-in-dialog'),
        title: Text('Sign in to $what'),
        content:
            const Text('Your recipes are kept on your Food Manager account, so you can get them back on a new phone.'),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Not now')),
          FilledButton(
            key: const Key('recipes-sign-in-confirm'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Sign in'),
          ),
        ],
      ),
    );
    if (agreed != true || !context.mounted) return false;
    return signIn(context);
  }
}
