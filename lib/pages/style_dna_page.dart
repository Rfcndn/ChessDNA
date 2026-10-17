import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../dna/style_dna_service.dart';
import '../dna/style_features.dart';
import '../dna/style_matcher.dart';
import '../l10n/app_localizations.dart';
import '../services/game_repository.dart';
import '../theme/app_colors.dart';
import '../widgets/platform_icon.dart';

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

  String? _resultKey;
  Future<StyleResult?>? _result;

  static const Map<PlayStyle, IconData> _styleIcons = {
    PlayStyle.aggressive: Icons.local_fire_department,
    PlayStyle.positional: Icons.account_tree,
    PlayStyle.defensive: Icons.shield,
    PlayStyle.universal: Icons.all_inclusive,
    PlayStyle.endgame: Icons.flag_circle,
  };

  static const Map<PlayStyle, Color> _styleColors = {
    PlayStyle.aggressive: Colors.deepOrangeAccent,
    PlayStyle.positional: Colors.lightBlueAccent,
    PlayStyle.defensive: Colors.tealAccent,
    PlayStyle.universal: Colors.purpleAccent,
    PlayStyle.endgame: Colors.amberAccent,
  };

  AppLocalizations get _l10n => AppLocalizations.of(context)!;

  List<GamePlatform> get _connected =>
      GamePlatform.values.where((p) => _repo.of(p).isConnected).toList();

  /// Recomputes only when the selected games actually changed.
  Future<StyleResult?> _resultFor(List<GamePlatform> platforms) {
    final key = platforms.map((p) {
      final s = _repo.of(p);
      return '${p.name}:${s.username}:${s.games.length}:${s.games.isEmpty ? '' : s.games.first['id']}';
    }).join('|');
    if (key != _resultKey || _result == null) {
      _resultKey = key;
      _result = StyleDnaService.instance.analyze([
        for (final p in platforms)
          (username: _repo.of(p).username!, games: _repo.of(p).games),
      ]);
    }
    return _result!;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _repo,
      builder: (context, _) {
        final connected = _connected;
        if (connected.isEmpty) {
          return _message(Icons.person_off, _l10n.translate('style_connect_hint'));
        }
        if (_source != null && !connected.contains(_source)) _source = null;
        final platforms = _source == null ? connected : [_source!];
        final loading = platforms.any((p) => _repo.of(p).loading) &&
            platforms.every((p) => _repo.of(p).games.isEmpty);

        return Column(
          children: [
            if (connected.length > 1) _sourceSelector(connected),
            Expanded(
              child: loading
                  ? const Center(
                      child: CircularProgressIndicator(color: AppColors.primary))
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
                          return _message(Icons.hourglass_empty,
                              _l10n.translate('style_not_enough_games')
                                  .replaceAll('{n}', '${StyleDnaService.minGames}'));
                        }
                        return _buildResult(result);
                      },
                    ),
            ),
          ],
        );
      },
    );
  }

  Widget _sourceSelector(List<GamePlatform> connected) {
    Widget chip(GamePlatform? p) {
      final selected = _source == p;
      return ChoiceChip(
        avatar: p == null ? null : PlatformIcon(p, size: 16),
        label: Text(p == null ? _l10n.translate('style_all_accounts') : p.label),
        selected: selected,
        onSelected: (_) => setState(() => _source = p),
        selectedColor: AppColors.primary,
        backgroundColor: AppColors.surfaceLight,
        labelStyle: TextStyle(
            color: selected ? Colors.black : Colors.white70,
            fontWeight: FontWeight.bold),
      );
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Row(children: [
        chip(null),
        for (final p in connected) ...[const SizedBox(width: 8), chip(p)],
      ]),
    );
  }

  Widget _message(IconData icon, String text, {bool busy = false}) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (busy)
              const CircularProgressIndicator(color: AppColors.primary)
            else
              Icon(icon, size: 56, color: Colors.grey),
            const SizedBox(height: 16),
            Text(text,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70)),
          ],
        ),
      ),
    );
  }

  Widget _buildResult(StyleResult r) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _styleCard(r),
        const SizedBox(height: 24),
        Text(_l10n.translate('style_similar_gms'),
            style: const TextStyle(
                color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
        const SizedBox(height: 12),
        for (int i = 0; i < r.matches.length; i++) _gmCard(i + 1, r.matches[i]),
        Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 24),
          child: Text(_l10n.translate('style_similarity_note'),
              style: const TextStyle(color: Colors.white38, fontSize: 11)),
        ),
        Text(_l10n.translate('style_parameters'),
            style: const TextStyle(
                color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
        const SizedBox(height: 4),
        Text(_l10n.translate('style_parameters_hint'),
            style: const TextStyle(color: Colors.white38, fontSize: 12)),
        const SizedBox(height: 4),
        Text(_l10n.translate('style_time_control_note'),
            style: const TextStyle(color: Colors.white38, fontSize: 12)),
        const SizedBox(height: 12),
        for (int i = 0; i < styleFeatureNames.length; i++)
          _featureRow(styleFeatureNames[i], r.percentiles[i]),
        const SizedBox(height: 16),
        Text(_l10n.translate('style_data_source'),
            style: const TextStyle(color: Colors.white24, fontSize: 10)),
      ],
    );
  }

  Widget _styleCard(StyleResult r) {
    final color = _styleColors[r.style]!;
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
              Icon(_styleIcons[r.style], color: color, size: 36),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_l10n.translate('style_your_style'),
                        style: const TextStyle(color: Colors.white54, fontSize: 12)),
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
              style: const TextStyle(color: Colors.white70, height: 1.4)),
          const SizedBox(height: 12),
          Text(
              _l10n
                  .translate('style_based_on')
                  .replaceAll('{n}', '${r.features.gamesAnalyzed}'),
              style: const TextStyle(color: Colors.white38, fontSize: 12)),
          if (r.lowConfidence) ...[
            const SizedBox(height: 6),
            Row(children: [
              const Icon(Icons.info_outline, size: 14, color: Colors.orangeAccent),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                    _l10n
                        .translate('style_low_confidence')
                        .replaceAll('{n}', '${StyleMatcher.minGames}'),
                    style: const TextStyle(
                        color: Colors.orangeAccent, fontSize: 12)),
              ),
            ]),
          ],
        ],
      ),
    );
  }

  Widget _gmCard(int rank, GmMatch m) {
    final color = _styleColors[m.gm.style]!;
    final percent = NumberFormat.percentPattern(
            Localizations.localeOf(context).toString())
        .format(m.similarity / 100);
    return Card(
      color: AppColors.surfaceLight,
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            CircleAvatar(
              radius: 18,
              backgroundColor: rank == 1 ? AppColors.primary : Colors.white10,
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
                    Icon(_styleIcons[m.gm.style], size: 14, color: color),
                    const SizedBox(width: 4),
                    Text(_l10n.translate('style_${m.gm.style.name}'),
                        style: TextStyle(color: color, fontSize: 12)),
                  ]),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: m.similarity / 100,
                      minHeight: 6,
                      backgroundColor: Colors.white10,
                      color: rank == 1 ? AppColors.primary : Colors.white54,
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
                      style: const TextStyle(color: Colors.white, fontSize: 14)),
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
                backgroundColor: Colors.white10,
                color: AppColors.primary,
              ),
            ),
          ],
        ),
        children: [
          Text(_l10n.translate('feat_${feature}_desc'),
              style: const TextStyle(color: Colors.white60, fontSize: 12)),
        ],
      ),
    );
  }
}
