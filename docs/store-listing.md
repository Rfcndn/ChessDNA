# Google Play release kit

## App details

- **App name**: ChessDNA
- **Category**: Board (Games) — or Tools if Play rejects a non-game in Games
- **Contact email**: chessdnaofficial@gmail.com
- **Privacy policy URL**: https://rfcndn.github.io/ChessDNA/privacy-policy
- **Ads**: No · **In-app purchases**: No
- **Target audience**: 13+ (no content aimed at children)

## Short description (max 80 chars)

- EN: `Your chess style DNA: grandmaster match, piece strength, all games in one`
- TR: `Satranç DNA'n: benzediğin büyükusta, taş gücün ve tüm oyunların tek yerde`

## Full description

### TR

Hangi büyükusta gibi oynuyorsun?

ChessDNA, Lichess ve Chess.com oyunlarını okuyup oyun tarzını çıkarır:

♟ **Stil DNA'sı**: Keskinlik, profilaksi, at karakolları, kale aktivitesi gibi
12 parametreyle oyun tarzını ölçer; seni Agresif Taktikçi, Pozisyonel
Stratejist, Savunma Ustası, Oyun Sonu Virtüözü veya Evrensel Oyuncu olarak
tanımlar ve sana en çok benzeyen büyükustaları gösterir.

♞ **Taş DNA'sı**: Motor değerlendirmeleriyle her taşı ne kadar iyi kullandığını
ölçer. Gladyatör, Kurban, Maratoncu gibi eğlenceli istatistikler ve kişisel
koç ipucu.

♜ **Tüm oyunların tek yerde**: Lichess ve Chess.com oyunların, puanların ve
haftalık aktiviten bir arada. Yerleşik Stockfish ile oyunlarını tekrar izle.

✓ Hesap gerekmez, sadece kullanıcı adın
✓ Reklam yok, takip yok; veriler cihazında kalır
✓ Açık kaynak (GPL v3)

### EN

Which grandmaster do you play like?

ChessDNA reads your Lichess and Chess.com games and reveals your playstyle:

♟ **Style DNA**: 12 parameters such as sharpness, prophylaxis, knight outposts
and rook activity classify you as an Aggressive Tactician, Positional
Strategist, Defensive Master, Endgame Virtuoso or Universal Player, and show
the grandmasters whose habits are closest to yours.

♞ **Piece DNA**: engine evaluations show how well you handle each piece. Fun
stats like Gladiator, Victim and Marathoner, plus a personal coach tip.

♜ **All your games in one place**: Lichess and Chess.com games, ratings and
weekly activity together. Replay your games with built-in Stockfish.

✓ No sign-up, just your username
✓ No ads, no tracking; your data stays on your device
✓ Open source (GPL v3)

## Screenshots (phone, 1080×1920 or larger, 4–8)

1. Style DNA: style card + top grandmasters
2. Style parameters list
3. Piece radar
4. Dashboard with both accounts
5. Replay with live Stockfish analysis
6. Games list

Feature graphic: 1024×500, logo + "Which grandmaster do you play like?"

## Data safety form

- Does the app collect or share user data? **No.**
  - Usernames and game caches are stored only on the device and are never
    sent to the developer. Requests go directly to Lichess / Chess.com to
    fetch public data the user asks for.
- Is data encrypted in transit? **Yes** (HTTPS only).
- Can users request deletion? Data is local; disconnecting an account or
  uninstalling deletes it.

## Content rating questionnaire

No violence, no user-generated content shared with others, no gambling, no
location. Expected rating: Everyone / PEGI 3.

## Release checklist

- [ ] Repository public on GitHub (GPL source offer) and GitHub Pages enabled
      for `/docs` so the privacy policy URL resolves
- [ ] Keystore and `key.properties` backed up outside the repo
- [ ] `version:` bumped in `pubspec.yaml` (build number +1 per upload)
- [ ] `flutter test` and `flutter analyze` clean
- [ ] `flutter build appbundle --release`
- [ ] Internal testing track upload, install on a real device
- [ ] Closed test with 12+ testers for 14 days (required for new personal
      developer accounts before production)
- [ ] Production release
