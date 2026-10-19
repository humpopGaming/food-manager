import 'package:flutter/material.dart';

import '../design/design.dart';
import '../models/recipe.dart';

/// "Prep 20 min" and "Cook 35 min", each shown only when known.
class RecipeTimes extends StatelessWidget {
  const RecipeTimes({required this.recipe, super.key});

  final Recipe recipe;

  @override
  Widget build(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    final TextStyle style = TextStyle(fontSize: 13, color: colors.onSurfaceVariant);
    return Wrap(
      spacing: 12,
      runSpacing: 2,
      children: <Widget>[
        if (recipe.prepMinutes != null) Text('Prep ${recipe.prepMinutes} min', style: style),
        if (recipe.cookMinutes != null) Text('Cook ${recipe.cookMinutes} min', style: style),
      ],
    );
  }
}

/// A recipe picture, or a quiet placeholder when there is none or it cannot be loaded (a slow or
/// missing connection never breaks a row).
class RecipePicture extends StatelessWidget {
  const RecipePicture({required this.imageUrl, required this.size, required this.radius, this.height, super.key});

  final String? imageUrl;
  final double size;
  final double? height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    final Widget placeholder = Container(
      width: size,
      height: height ?? size,
      alignment: Alignment.center,
      color: colors.surfaceContainer,
      child: Icon(Icons.restaurant_menu, size: size * 0.4, color: colors.outline),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: imageUrl == null
          ? placeholder
          : Image.network(
              imageUrl!,
              width: size,
              height: height ?? size,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => placeholder,
              loadingBuilder: (BuildContext context, Widget child, ImageChunkEvent? progress) =>
                  progress == null ? child : placeholder,
            ),
    );
  }
}
