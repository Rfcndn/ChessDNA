import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_theme.dart';

/// The bottom bar: one square per tab, the open one filled.
class SquareNavigation extends StatelessWidget {
  final List<(IconData, String)> items;
  final int selected;
  final ValueChanged<int> onSelected;

  const SquareNavigation({
    super.key,
    required this.items,
    required this.selected,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.background,
      child: DecoratedBox(
        decoration: const BoxDecoration(
            border: Border(top: BorderSide(color: AppColors.outline))),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: 66,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, item) in items.indexed)
                  Expanded(child: _tab(i, item)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _tab(int index, (IconData, String) item) {
    final open = index == selected;
    final color = open ? AppColors.onGreen : AppColors.textPrimary;
    return MergeSemantics(
      child: Semantics(
        button: true,
        selected: open,
        child: Material(
          color: open ? AppColors.green : AppColors.background,
          child: InkWell(
            onTap: () => onSelected(index),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(item.$1, size: 24, color: color),
                const SizedBox(height: 3),
                // The bar keeps its height with a large system font.
                MediaQuery.withClampedTextScaling(
                  maxScaleFactor: 1.2,
                  child: Text(item.$2,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.body(13,
                          weight: 600, color: color, height: 1.1)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
