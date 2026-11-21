import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../l10n/app_localizations.dart';
import '../models/analysis_stats.dart';
import '../theme/app_colors.dart';

class CoachCard extends StatelessWidget {
  final CoachInsight insight;

  const CoachCard({super.key, required this.insight});

  void _launchPuzzle() async {
    final url =
        Uri.parse('https://lichess.org/training/${insight.puzzleTheme}');
    if (await canLaunchUrl(url)) {
      await launchUrl(url, mode: LaunchMode.externalApplication);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.surfaceHigh,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.outline),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.psychology,
                    color: AppColors.primary, size: 28),
                const SizedBox(width: 12),
                Text(
                  l10n.translate('coach_title'),
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Spacer(),
                _buildPieceIcon(insight.pieceType),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              l10n.translate(insight.messageKey),
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 14,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _launchPuzzle,
                icon: const Icon(Icons.extension, size: 18),
                label: Text(
                  l10n.translate('coach_puzzle_button'),
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPieceIcon(String piece) {
    String label = '';
    switch (piece) {
      case 'p':
        label = '♟️';
        break;
      case 'n':
        label = '♞';
        break;
      case 'b':
        label = '♝';
        break;
      case 'r':
        label = '♜';
        break;
      case 'q':
        label = '♛';
        break;
      default:
        label = '🧩';
    }
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.1),
        shape: BoxShape.circle,
      ),
      child: Text(label, style: const TextStyle(fontSize: 20)),
    );
  }
}
