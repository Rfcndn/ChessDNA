import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../widgets/app_ui.dart';
import 'analysis_compare_page.dart';
import 'style_dna_page.dart';

/// The DNA tab: playstyle (grandmaster matching) and per-piece strength.
class DnaPage extends StatefulWidget {
  const DnaPage({super.key});

  @override
  State<DnaPage> createState() => _DnaPageState();
}

class _DnaPageState extends State<DnaPage> {
  bool _pieces = false;

  /// The pieces load an analysis, so not before they are looked at.
  bool _piecesOpened = false;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Column(children: [
      SquareTabs<bool>(
        options: [
          (false, l10n.translate('dna_style_tab')),
          (true, l10n.translate('dna_pieces_tab')),
        ],
        selected: _pieces,
        onChanged: (v) => setState(() {
          _pieces = v;
          _piecesOpened |= v;
        }),
      ),
      Expanded(
        child: IndexedStack(index: _pieces ? 1 : 0, children: [
          const StyleDnaPage(),
          _piecesOpened ? const AnalysisComparePage() : const SizedBox.shrink(),
        ]),
      ),
    ]);
  }
}
