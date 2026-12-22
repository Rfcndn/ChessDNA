import 'game_view.dart';

/// Wins, draws and losses.
class Record {
  int wins = 0;
  int draws = 0;
  int losses = 0;

  int get total => wins + draws + losses;

  /// Points per game as a share (0-1): a draw counts half.
  double get score => total == 0 ? 0 : (wins + draws / 2) / total;

  void add(GameOutcome outcome) {
    switch (outcome) {
      case GameOutcome.win:
        wins++;
      case GameOutcome.draw:
        draws++;
      case GameOutcome.loss:
        losses++;
    }
  }
}

class OpeningStat {
  final String name;
  final Record record = Record();
  OpeningStat(this.name);
}

/// Ratings after each rated game of one account and time control.
class RatingSeries {
  /// Identifies the account, e.g. the platform name.
  final String source;
  final String speed;

  /// Oldest first.
  final List<({DateTime time, int rating})> points = [];
  RatingSeries(this.source, this.speed);

  int get change =>
      points.length < 2 ? 0 : points.last.rating - points.first.rating;
  int get peak => points.map((p) => p.rating).reduce((a, b) => a > b ? a : b);
}

enum OpponentStrength { stronger, similar, weaker }

enum DayPart { morning, afternoon, evening, night }

/// How decided games end.
enum GameEnding { mate, resign, time, other }

typedef StatsAccount = ({
  String source,
  String username,
  List<Map<String, dynamic>> games
});

/// Statistics over the loaded games of one or more accounts.
class GameStats {
  /// An opponent within this many rating points counts as similar.
  static const int similarRange = 50;

  final Record overall = Record();
  final Record asWhite = Record();
  final Record asBlack = Record();
  final Map<String, Record> bySpeed = {};
  final Map<OpponentStrength, Record> byStrength = {
    for (final s in OpponentStrength.values) s: Record(),
  };
  final Map<DayPart, Record> byDayPart = {
    for (final p in DayPart.values) p: Record(),
  };
  final Map<GameEnding, int> winEndings = {};
  final Map<GameEnding, int> lossEndings = {};

  /// Most played first.
  List<OpeningStat> whiteOpenings = const [];
  List<OpeningStat> blackOpenings = const [];

  /// Most games first; only series with at least two points.
  List<RatingSeries> ratings = const [];

  /// The win against the highest rated opponent.
  ({Map<String, dynamic> game, String source, int rating})? bestWin;

  int longestWinStreak = 0;

  /// Length of the run of equal results the player is on, and its kind.
  int currentStreak = 0;
  GameOutcome? currentOutcome;

  static GameStats compute(List<StatsAccount> accounts,
      {String speed = 'all', DateTime? since}) {
    final stats = GameStats();
    final entries = <({Map<String, dynamic> game, StatsAccount account})>[
      for (final a in accounts)
        for (final g in a.games)
          if (matchesSpeed(g, speed) &&
              (since == null || !GameView(g).createdAt.isBefore(since)))
            (game: g, account: a),
    ]..sort((x, y) =>
        GameView(x.game).createdAt.compareTo(GameView(y.game).createdAt));

    final white = <String, OpeningStat>{};
    final black = <String, OpeningStat>{};
    final series = <String, RatingSeries>{};
    int winRun = 0;

    for (final e in entries) {
      final view = GameView(e.game);
      final isWhite = view.isWhite(e.account.username);
      final outcome = view.outcome(e.account.username);
      final myRating = view.rating(isWhite ? 'white' : 'black');
      final theirRating = view.rating(isWhite ? 'black' : 'white');

      stats.overall.add(outcome);
      (isWhite ? stats.asWhite : stats.asBlack).add(outcome);
      stats.bySpeed
          .putIfAbsent(_speedGroup(view.speed), Record.new)
          .add(outcome);
      stats.byDayPart[_dayPart(view.createdAt.hour)]!.add(outcome);

      if (myRating != null && theirRating != null) {
        final diff = theirRating - myRating;
        final strength = diff > similarRange
            ? OpponentStrength.stronger
            : diff < -similarRange
                ? OpponentStrength.weaker
                : OpponentStrength.similar;
        stats.byStrength[strength]!.add(outcome);
      }

      final opening = openingFamily(view.openingName);
      if (opening != null) {
        (isWhite ? white : black)
            .putIfAbsent(opening, () => OpeningStat(opening))
            .record
            .add(outcome);
      }

      if (e.game['rated'] == true && myRating != null) {
        final player = e.game['players'][isWhite ? 'white' : 'black'] as Map;
        // Lichess gives the rating before the game and its change;
        // Chess.com gives the rating after the game.
        final after = myRating + ((player['ratingDiff'] as num?)?.toInt() ?? 0);
        series
            .putIfAbsent('${e.account.source}:${view.speed}',
                () => RatingSeries(e.account.source, view.speed))
            .points
            .add((time: view.createdAt, rating: after));
      }

      final ending = _ending(e.game['status']?.toString());
      if (outcome == GameOutcome.win) {
        stats.winEndings[ending] = (stats.winEndings[ending] ?? 0) + 1;
        winRun++;
        if (winRun > stats.longestWinStreak) stats.longestWinStreak = winRun;
        if (theirRating != null && theirRating > (stats.bestWin?.rating ?? 0)) {
          stats.bestWin =
              (game: e.game, source: e.account.source, rating: theirRating);
        }
      } else {
        winRun = 0;
        if (outcome == GameOutcome.loss) {
          stats.lossEndings[ending] = (stats.lossEndings[ending] ?? 0) + 1;
        }
      }

      if (outcome == stats.currentOutcome) {
        stats.currentStreak++;
      } else {
        stats.currentOutcome = outcome;
        stats.currentStreak = 1;
      }
    }

    stats.whiteOpenings = _ranked(white);
    stats.blackOpenings = _ranked(black);
    stats.ratings = series.values.where((s) => s.points.length > 1).toList()
      ..sort((a, b) => b.points.length.compareTo(a.points.length));
    return stats;
  }

  static List<OpeningStat> _ranked(Map<String, OpeningStat> openings) =>
      openings.values.toList()
        ..sort((a, b) {
          final byCount = b.record.total.compareTo(a.record.total);
          return byCount != 0 ? byCount : a.name.compareTo(b.name);
        });

  /// Whether [game] belongs to the time control filter [speed]; daily games
  /// are listed with classical ones.
  static bool matchesSpeed(Map<String, dynamic> game, String speed) =>
      speed == 'all' || _speedGroup(GameView(game).speed) == speed;

  static String _speedGroup(String speed) =>
      speed == 'daily' ? 'classical' : speed;

  static DayPart _dayPart(int hour) => switch (hour) {
        >= 6 && < 12 => DayPart.morning,
        >= 12 && < 18 => DayPart.afternoon,
        >= 18 => DayPart.evening,
        _ => DayPart.night,
      };

  static GameEnding _ending(String? status) => switch (status) {
        'mate' => GameEnding.mate,
        'resign' => GameEnding.resign,
        'outoftime' => GameEnding.time,
        _ => GameEnding.other,
      };
}

final RegExp _familyEnd = RegExp(
    r'^(.*?\b(?:Defense|Defence|Opening|Game|Gambit|Attack|System|Countergambit)'
    r'(?:\s+(?:Accepted|Declined))?)\b');

/// "Sicilian Defense: Najdorf Variation" and "Sicilian Defense Open Najdorf
/// Variation" both belong to "Sicilian Defense", so variations are counted
/// together.
String? openingFamily(String? name) {
  if (name == null) return null;
  final head = name.split(':').first.trim();
  if (head.isEmpty || head == '?' || head == 'Unknown') return null;
  return _familyEnd.firstMatch(head)?.group(1) ?? head;
}

/// Reads the opening name out of a Chess.com ECOUrl such as
/// "https://www.chess.com/openings/Caro-Kann-Defense-Exchange-Variation-3...cxd5".
String? openingNameFromUrl(String? url) {
  if (url == null) return null;
  final match = RegExp(r'/openings/([^/?#]+)').firstMatch(url);
  if (match == null) return null;
  var slug = match.group(1)!;
  // Moves at the end: "-3...cxd5-4.Nf3".
  slug = slug.replaceFirst(RegExp(r'-\d+\..*$'), '');
  final name = slug
      .replaceAll('-', ' ')
      .replaceAll('Caro Kann', 'Caro-Kann')
      .replaceAll('Nimzo ', 'Nimzo-')
      .replaceAll('Semi Slav', 'Semi-Slav')
      .replaceAllMapped(RegExp(r'\b(King|Queen|Bishop|Petrov|Bird)s\b'),
          (m) => "${m.group(1)}'s")
      .trim();
  return name.isEmpty || name == 'Undefined' ? null : name;
}
