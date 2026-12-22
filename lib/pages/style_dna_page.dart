import 'package:flutter/material.dart';

import '../dna/style_dna_service.dart';
import '../dna/style_features.dart';
import '../dna/style_matcher.dart';
import '../l10n/app_localizations.dart';
import '../models/game_stats.dart';
import '../services/api_client.dart';
import '../services/game_repository.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../widgets/app_ui.dart';
import '../widgets/connect_prompt.dart';
import '../widgets/gm_compare_sheet.dart';
import '../widgets/style_share_card.dart';
import 'style_share_page.dart';

/// Playstyle DNA for the user's own accounts: style class, closest
/// grandmasters and the 12 style parameters.
class StyleDnaPage extends StatefulWidget {
  const StyleDnaPage({super.key});

  @override
  State<StyleDnaPage> createState() => _StyleDnaPageState();
}

class _StyleDnaPageState extends State<StyleDnaPage> {
  final GameRepository _repo = GameRepository.instance;

  /// null = all connected accounts combined.
  GamePlatform? _source;

  /// Time control the style is read from.
  String _speed = 'all';

  AppLocalizations get _l10n => AppLocalizations.of(context)!;

  List<GamePlatform> get _connected =>
      GamePlatform.values.where((p) => _repo.of(p).isConnected).toList();

  /// Kept by the service until the selected games change.
  Future<StyleResult?> _resultFor(List<GamePlatform> platforms) =>
      StyleDnaService.instance.analyzeCached([
        for (final p in platforms)
          (
            username: _repo.of(p).username!,
            games: _speed == 'all'
                ? _repo.of(p).games
                : _repo
                    .of(p)
                    .games
                    .where((g) => GameStats.matchesSpeed(g, _speed))
                    .toList()
          ),
      ]);

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _repo,
      builder: (context, _) {
        final connected = _connected;
        if (connected.isEmpty) {
          return ConnectPrompt(
              icon: Icons.fingerprint_rounded,
              message: _l10n.translate('style_connect_hint'));
        }
        if (_source != null && !connected.contains(_source)) _source = null;
        final platforms = _source == null ? connected : [_source!];
        final noGames = platforms.every((p) => _repo.of(p).games.isEmpty);
        final loading = noGames && platforms.any((p) => _repo.of(p).loading);
        // Without games a failed download must not read as "play more games".
        final error = noGames
            ? platforms
                .map((p) => _repo.of(p).error)
                .whereType<AppException>()
                .firstOrNull
            : null;

        return Column(
          children: [
            GameFilterBar(
              connected: connected,
              platform: _source,
              onPlatform: (p) => setState(() => _source = p),
              speed: _speed,
              onSpeed: (s) => setState(() => _speed = s),
            ),
            Expanded(
              child: loading
                  ? const Center(
                      child:
                          CircularProgressIndicator(color: AppColors.primary))
                  : error != null
                      ? EmptyState(
                          icon: Icons.cloud_off,
                          title: _l10n.translate(error.l10nKey),
                          actionLabel: _l10n.translate('retry'),
                          onAction: () {
                            for (final p in platforms) {
                              _repo.refresh(p).catchError((_) => 0);
                            }
                          },
                        )
                      : FutureBuilder<StyleResult?>(
                          future: _resultFor(platforms),
                          builder: (context, snap) {
                            if (snap.connectionState != ConnectionState.done) {
                              return _message(Icons.biotech,
                                  _l10n.translate('style_computing'),
                                  busy: true);
                            }
                            final result = snap.data;
                            if (result == null) {
                              return _message(
                                  Icons.hourglass_empty,
                                  _l10n
                                      .translate(_speed == 'all'
                                          ? 'style_not_enough_games'
                                          : 'style_not_enough_filtered')
                                      .replaceAll('{n}',
                                          '${StyleDnaService.minGames}'));
                            }
                            return _buildResult(result, platforms);
                          },
                        ),
            ),
          ],
        );
      },
    );
  }

  Widget _message(IconData icon, String text, {bool busy = false}) {
    if (!busy) return EmptyState(icon: icon, title: text);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const CircularProgressIndicator(),
          const SizedBox(height: AppSpacing.lg),
          Text(text, style: Theme.of(context).textTheme.bodyMedium),
        ],
      ),
    );
  }

  /// The usernames behind a result, without repeating a shared one.
  String _accountLabel(List<GamePlatform> platforms) {
    final names = <String>[];
    for (final p in platforms) {
      final name = _repo.of(p).username;
      if (name != null &&
          !names.any((n) => n.toLowerCase() == name.toLowerCase())) {
        names.add(name);
      }
    }
    return names.join(' · ');
  }

  void _openShare(StyleResult r, List<GamePlatform> platforms) {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) =>
          StyleSharePage(result: r, account: _accountLabel(platforms)),
    ));
  }

  Widget _buildResult(StyleResult r, List<GamePlatform> platforms) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _styleCard(r),
        const SizedBox(height: 24),
        Text(_l10n.translate('style_similar_gms'),
            style: const TextStyle(
                color: AppColors.textPrimary,
                fontSize: 16,
                fontWeight: FontWeight.w600)),
        const SizedBox(height: 4),
        Text(_l10n.translate('gm_tap_hint'),
            style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 12),
        for (int i = 0; i < r.matches.length; i++)
          _gmCard(r, i + 1, r.matches[i]),
        if (r.matches.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 8),
            child: SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () => _openShare(r, platforms),
                icon: const Icon(Icons.share, size: 18),
                label: Text(_l10n.translate('share_open')),
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 24),
          child: Text(_l10n.translate('style_similarity_note'),
              style: const TextStyle(
                  color: AppColors.textSecondary, fontSize: 12)),
        ),
        Text(_l10n.translate('style_parameters'),
            style: const TextStyle(
                color: AppColors.textPrimary,
                fontSize: 16,
                fontWeight: FontWeight.w600)),
        const SizedBox(height: 4),
        Text(_l10n.translate('style_parameters_hint'),
            style:
                const TextStyle(color: AppColors.textSecondary, fontSize: 12)),
        const SizedBox(height: 4),
        Text(_l10n.translate('style_time_control_note'),
            style:
                const TextStyle(color: AppColors.textSecondary, fontSize: 12)),
        const SizedBox(height: 12),
        for (int i = 0; i < styleFeatureNames.length; i++)
          _featureRow(styleFeatureNames[i], r.percentiles[i]),
        const SizedBox(height: 16),
        Text(_l10n.translate('style_data_source'),
            style:
                const TextStyle(color: AppColors.textSecondary, fontSize: 12)),
      ],
    );
  }

  Widget _styleCard(StyleResult r) {
    final color = styleColors[r.style]!;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        gradient: LinearGradient(colors: [
          color.withValues(alpha: 0.18),
          color.withValues(alpha: 0.04),
        ]),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(styleIcons[r.style], color: color, size: 36),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_l10n.translate('style_your_style'),
                        style: const TextStyle(
                            color: AppColors.textSecondary, fontSize: 12)),
                    Text(_l10n.translate('style_${r.style.name}'),
                        style: TextStyle(
                            color: color,
                            fontSize: 22,
                            fontWeight: FontWeight.bold)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(_l10n.translate('style_${r.style.name}_desc'),
              style:
                  const TextStyle(color: AppColors.textSecondary, height: 1.4)),
          const SizedBox(height: 12),
          Text(
              _l10n
                  .translate('style_based_on')
                  .replaceAll('{n}', '${r.features.gamesAnalyzed}'),
              style: const TextStyle(
                  color: AppColors.textSecondary, fontSize: 12)),
          if (r.lowConfidence) ...[
            const SizedBox(height: 6),
            Row(children: [
              const Icon(Icons.info_outline,
                  size: 14, color: AppColors.warning),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                    _l10n
                        .translate('style_low_confidence')
                        .replaceAll('{n}', '${StyleMatcher.minGames}'),
                    style: const TextStyle(
                        color: AppColors.warning, fontSize: 12)),
              ),
            ]),
          ],
        ],
      ),
    );
  }

  Widget _gmCard(StyleResult r, int rank, GmMatch m) {
    final color = styleColors[m.gm.style]!;
    final percent = formatSimilarity(context, m.similarity);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: AppCard(
        padding: const EdgeInsets.all(14),
        onTap: m.percentiles.isEmpty
            ? null
            : () => GmCompareSheet.show(context, r, m),
        child: Row(
          children: [
            CircleAvatar(
              radius: 18,
              backgroundColor:
                  rank == 1 ? AppColors.primary : AppColors.surfaceHigh,
              child: Text('$rank',
                  style: TextStyle(
                      color: rank == 1 ? Colors.black : Colors.white,
                      fontWeight: FontWeight.bold)),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(m.gm.name,
                      style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 16)),
                  const SizedBox(height: 2),
                  Row(children: [
                    Icon(styleIcons[m.gm.style], size: 14, color: color),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(_l10n.translate('style_${m.gm.style.name}'),
                          style: TextStyle(color: color, fontSize: 12)),
                    ),
                  ]),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: m.similarity / 100,
                      minHeight: 6,
                      backgroundColor: AppColors.surfaceHigh,
                      color: rank == 1
                          ? AppColors.primary
                          : AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 14),
            Text(percent,
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.bold)),
            const Icon(Icons.chevron_right,
                color: AppColors.textMuted, size: 20),
          ],
        ),
      ),
    );
  }

  Widget _featureRow(String feature, double percentile) {
    final percent = (percentile * 100).round();
    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        tilePadding: EdgeInsets.zero,
        childrenPadding: const EdgeInsets.only(bottom: 8),
        expandedAlignment: Alignment.centerLeft,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(_l10n.translate('feat_$feature'),
                      style:
                          const TextStyle(color: Colors.white, fontSize: 14)),
                ),
                Text('$percent',
                    style: const TextStyle(
                        color: AppColors.primary, fontWeight: FontWeight.bold)),
              ],
            ),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: percentile,
                minHeight: 6,
                backgroundColor: AppColors.surfaceHigh,
                color: AppColors.primary,
              ),
            ),
          ],
        ),
        children: [
          Text(_l10n.translate('feat_${feature}_desc'),
              style: const TextStyle(
                  color: AppColors.textSecondary, fontSize: 12)),
        ],
      ),
    );
  }
}
