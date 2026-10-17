import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../theme/app_colors.dart';
import 'analysis_compare_page.dart';
import 'style_dna_page.dart';

/// The DNA tab: playstyle (grandmaster matching) and per-piece strength.
class DnaPage extends StatelessWidget {
  const DnaPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return DefaultTabController(
      length: 2,
      child: Column(
        children: [
          TabBar(
            indicatorColor: AppColors.primary,
            labelColor: AppColors.primary,
            unselectedLabelColor: Colors.white54,
            tabs: [
              Tab(text: l10n.translate('dna_style_tab')),
              Tab(text: l10n.translate('dna_pieces_tab')),
            ],
          ),
          const Expanded(
            child: TabBarView(
              // Swiping would fight the radar chart's touch handling.
              physics: NeverScrollableScrollPhysics(),
              children: [StyleDnaPage(), AnalysisComparePage()],
            ),
          ),
        ],
      ),
    );
  }
}
