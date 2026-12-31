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
import '../widgets/chess_piece.dart';
import '../widgets/connect_prompt.dart';
import '../widgets/style_board.dart';
import '../widgets/style_share_card.dart';
import 'gm_compare_page.dart';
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
          return ConnectPrompt(message: _l10n.translate('style_connect_hint'));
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
                  ? const Center(child: CircularProgressIndicator())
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
    final text = Theme.of(context).textTheme;
    final top = r.matches.firstOrNull;
    final board = top != null && top.percentiles.isNotEmpty ? top : null;
    Widget padded(Widget child, {double top = AppSpacing.sm}) => Padding(
          padding: EdgeInsets.fromLTRB(AppSpacing.lg, top, AppSpacing.lg, 0),
          child: child,
        );

    return ListView(
      padding: const EdgeInsets.only(bottom: AppSpacing.xl),
      children: [
        Container(
          color: AppColors.green,
          padding:
              const EdgeInsets.fromLTRB(AppSpacing.lg, 6, AppSpacing.md, 8),
          child: Row(children: [
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(_l10n.translate('style_${r.style.name}'),
                    maxLines: 1,
                    style: AppText.display(50,
                        weight: 900, height: 1, color: AppColors.onGreen)),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            ChessPiece(stylePieces[r.style]!, white: true, size: 52),
          ]),
        ),
        StyleBoard(
          mine: r.percentiles,
          theirs: board?.percentiles,
          theirName: board?.gm.name,
        ),
        if (board != null)
          padded(
              Text(
                  _l10n
                      .translate('white_you_black')
                      .replaceAll('{gm}', board.gm.name),
                  style: text.bodySmall),
              top: 2),
        padded(
            Text(_l10n.translate('style_${r.style.name}_desc'),
                style: text.bodyLarge),
            top: AppSpacing.md),
        padded(
            Text(
                _l10n
                    .translate('style_based_on')
                    .replaceAll('{n}', '${r.features.gamesAnalyzed}'),
                style: text.bodySmall),
            top: 6),
        if (r.lowConfidence)
          Container(
            margin: const EdgeInsets.only(top: AppSpacing.md),
            color: AppColors.yellow,
            padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.lg, vertical: 10),
            child: Text(
                _l10n
                    .translate('style_low_confidence')
                    .replaceAll('{n}', '${StyleMatcher.minGames}'),
                style: AppText.body(15, weight: 600)),
          ),
        SectionHeader(_l10n.translate('style_similar_gms')),
        for (final (i, m) in r.matches.indexed) _gmRow(r, i, m),
        if (r.matches.isNotEmpty)
          Material(
            color: AppColors.yellow,
            child: InkWell(
              onTap: () => _openShare(r, platforms),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.lg, vertical: 17),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(Icons.ios_share_sharp, size: 24),
                    const SizedBox(width: 10),
                    Flexible(
                      child: Text(_l10n.translate('share_open'),
                          style: AppText.display(25)),
                    ),
                  ],
                ),
              ),
            ),
          ),
        padded(
            Text(_l10n.translate('style_similarity_note'),
                style: text.bodySmall),
            top: AppSpacing.md),
        SectionHeader(_l10n.translate('style_parameters'),
            trailing: Text(_l10n.translate('percentile_short'),
                textAlign: TextAlign.end, style: text.bodySmall)),
        for (int i = 0; i < styleFeatureNames.length; i++)
          _featureRow(i, styleFeatureNames[i], r.percentiles[i]),
        for (final key in const [
          'style_parameters_hint',
          'style_time_control_note',
          'style_data_source'
        ])
          padded(Text(_l10n.translate(key), style: text.bodySmall),
              top: AppSpacing.md),
      ],
    );
  }

  Widget _gmRow(StyleResult r, int index, GmMatch m) {
    final text = Theme.of(context).textTheme;
    final comparable = m.percentiles.isNotEmpty;
    return Material(
      color: stripe(index),
      child: InkWell(
        onTap: comparable
            ? () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => GmComparePage(result: r, match: m)))
            : null,
        child: Padding(
          padding:
              const EdgeInsets.fromLTRB(AppSpacing.lg, 9, AppSpacing.md, 9),
          child: Row(children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(m.gm.name, style: AppText.display(25, height: 1.05)),
                  Text(_l10n.translate('style_${m.gm.style.name}'),
                      style: text.bodySmall),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Text(formatSimilarity(context, m.similarity),
                style: AppText.display(32, height: 1)),
            if (comparable) const Icon(Icons.chevron_right_sharp, size: 28),
          ]),
        ),
      ),
    );
  }

  Widget _featureRow(int index, String feature, double percentile) {
    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        backgroundColor: stripe(index),
        collapsedBackgroundColor: stripe(index),
        iconColor: AppColors.textPrimary,
        collapsedIconColor: AppColors.textPrimary,
        tilePadding:
            const EdgeInsets.only(left: AppSpacing.lg, right: AppSpacing.md),
        childrenPadding:
            const EdgeInsets.fromLTRB(AppSpacing.lg, 0, AppSpacing.lg, 14),
        expandedAlignment: Alignment.centerLeft,
        title: Row(children: [
          Expanded(
            flex: 5,
            child: Text(_l10n.translate('feat_$feature'),
                style: AppText.body(16, weight: 600, height: 1.2)),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            flex: 4,
            child: Container(
              height: 10,
              color: index.isEven ? AppColors.outline : AppColors.creamDark,
              alignment: Alignment.centerLeft,
              child: FractionallySizedBox(
                  widthFactor: percentile.clamp(0.0, 1.0),
                  heightFactor: 1,
                  child: const ColoredBox(color: AppColors.green)),
            ),
          ),
          SizedBox(
            width: 44,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Text('${(percentile * 100).round()}',
                  style: AppText.display(23)),
            ),
          ),
        ]),
        children: [
          Text(_l10n.translate('feat_${feature}_desc'),
              style: Theme.of(context).textTheme.bodyMedium),
        ],
      ),
    );
  }
}
