# ChessDNA

ChessDNA reads your **Lichess** and **Chess.com** games and shows your chess
playstyle:

- **Style DNA**: your playstyle class (aggressive, positional, defensive,
  universal, endgame) and the grandmasters whose habits are closest to yours,
  based on 12 style parameters measured from your games. Works for both
  platforms, entirely on the device.
- **Piece DNA**: how well you handle each piece, from engine evaluations
  (Lichess-analysed games, or an analysis with the built-in engine on the
  device, which also covers Chess.com), normalised against your own play in each game
  phase. Plus fun stats: Gladiator, Victim, Marathoner and more.
- **Statistics**: rating history, results by colour, opening, opponent
  strength, time control and time of day, streaks.
- **All your games in one place**: Lichess and Chess.com games with search and
  filters, and a review board with built-in Stockfish analysis: accuracy,
  mistakes with the better move, side lines, PGN export.

_Türkçe_: ChessDNA, Lichess ve Chess.com oyunlarından oyun tarzını çıkarır:
sana benzeyen büyükustaları, taş bazlı güç haritanı ve tüm oyunlarını tek
yerde gösterir.

## Building

Requires Flutter 3.38+.

```sh
flutter pub get
flutter test
flutter run
```

Release builds need `android/key.properties` and an upload keystore (both
git-ignored):

```sh
flutter build appbundle --release
```

### Grandmaster profiles

`assets/dna/gm_classical.json` holds style vectors for 120+ grandmasters. It
is generated with the same Dart extractor the app uses
(`lib/dna/style_features.dart`), from PGN archives of the ChessDNA research
project:

```sh
dart run tool/build_gm_profiles.dart <path/to/fide_games> assets/dna/gm_classical.json
```

Only derived statistics are shipped; no games are bundled.

## Project layout

| Path | Contents |
| --- | --- |
| `lib/calculation.dart` | Piece DNA: win-chance accuracy per piece and phase |
| `lib/dna/` | Style DNA: feature extraction, grandmaster matching |
| `lib/services/` | Lichess / Chess.com clients, game repository, storage, Stockfish |
| `lib/pages/` | Dashboard, games list, statistics, review, DNA tabs, settings, about |
| `tool/` | Grandmaster profile builder; pictures of the screens for videos (`app_screens.dart`) |
| `docs/` | Privacy policy (GitHub Pages) |
| `fastlane/metadata/android/` | Google Play listing texts and graphics |
| `YAYIN_REHBERI.md` | Release checklist (Turkish) |

## License

ChessDNA is free software under the **GNU General Public License v3.0**; see
[LICENSE](LICENSE).

It includes [Stockfish](https://stockfishchess.org) (GPL v3) through the
[`stockfish_chess_engine`](https://pub.dev/packages/stockfish_chess_engine)
package, version 0.8.2, which carries the exact Stockfish source that is
compiled into the app. Game data comes from the
[Lichess API](https://lichess.org/api) and the
[Chess.com Published-Data API](https://www.chess.com/news/view/published-data-api).
Grandmaster profiles are statistics derived from
[pgnmentor.com](https://www.pgnmentor.com) archives.

Privacy policy: [docs/privacy-policy.md](docs/privacy-policy.md).
