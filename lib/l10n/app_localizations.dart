import 'package:flutter/material.dart';

class AppLocalizations {
  final Locale locale;

  AppLocalizations(this.locale);

  static AppLocalizations? of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations);
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  static final Map<String, Map<String, String>> _localizedValues = {
    'en': {
      'share_open': "Share my style card",
      'share_title': "Style card",
      'share_my_style': "MY PLAYSTYLE",
      'share_closest_gm': "THE GRANDMASTER I PLAY MOST LIKE",
      'share_question': "Which grandmaster do you play like?",
      'share_footer': "ChessDNA · free on Google Play",
      'share_hint': "Share the card as an image, or take a screenshot.",
      'share_button': "Share",
      'share_text':
          "ChessDNA says I play most like {gm} ({percent}). Which grandmaster do you play like?",
      'share_failed':
          "Could not share the card. You can take a screenshot instead.",
      'app_title': 'ChessDNA',
      'low_sample': 'Not enough data',
      'player_white': 'White',
      'player_black': 'Black',
      'about_title': 'About',
      'about_version': 'Version',
      'about_description':
          'ChessDNA reads your Lichess and Chess.com games and shows your playstyle: the grandmasters you play like, how well you handle each piece, and your games in one place.',
      'about_open_source': 'Open source',
      'about_source_code': 'Source code',
      'about_license': 'License: GNU GPL v3',
      'about_license_desc':
          'You may use, study, share and modify ChessDNA under the GPL v3.',
      'about_stockfish': 'Stockfish',
      'about_stockfish_desc':
          'Built-in chess engine, GPL v3, by the Stockfish developers.',
      'about_third_party': 'Open-source licenses',
      'about_data': 'Data & privacy',
      'about_data_sources': 'Data sources',
      'about_data_sources_desc':
          'Games and ratings come from the public Lichess API and the Chess.com Published-Data API. Grandmaster profiles are statistics derived from pgnmentor.com game archives.',
      'about_privacy': 'Privacy policy',
      'about_privacy_desc':
          'No account, no tracking; everything stays on your device.',
      'about_contact': 'Contact',
      'dna_style_tab': 'Style',
      'dna_pieces_tab': 'Pieces',
      'style_connect_hint':
          'Connect a Lichess or Chess.com account on the dashboard to see your playstyle DNA.',
      'style_computing': 'Reading your games...',
      'style_not_enough_games':
          'At least {n} games are needed to read your style.',
      'style_all_accounts': 'All accounts',
      'style_your_style': 'Your playstyle',
      'style_based_on': 'Based on your last {n} games',
      'style_low_confidence':
          'Fewer than {n} games: the result may still change.',
      'style_similar_gms': 'Grandmasters who play like you',
      'style_similarity_note':
          'Similarity compares playing habits, not strength. Profiles are built from public game archives.',
      'style_parameters': 'Your style parameters',
      'style_time_control_note':
          'Grandmaster profiles come from classical games; fast online games naturally push some values (e.g. queen activity) to the extremes.',
      'style_parameters_hint':
          'Each number is your percentile among 120+ grandmasters: 50 is the typical grandmaster, 90 means higher than 90% of them. Tap a row for what it measures.',
      'style_data_source':
          'Grandmaster profiles: statistics derived from pgnmentor.com archives.',
      'style_aggressive': 'Aggressive Tactician',
      'style_positional': 'Positional Strategist',
      'style_defensive': 'Defensive Master',
      'style_universal': 'Universal Player',
      'style_endgame': 'Endgame Virtuoso',
      'style_aggressive_desc':
          'You keep pieces in contact, play for initiative and bring your queen close to the enemy king.',
      'style_positional_desc':
          'You like closed centres, strong knight outposts and quiet improving moves.',
      'style_defensive_desc':
          'You value safety: fewer tensions, more prophylactic moves and simpler positions.',
      'style_universal_desc':
          'No single trait dominates; you adapt your play to the position.',
      'style_endgame_desc':
          'You trade queens early, activate your rooks and are at home in the endgame.',
      'feat_sharpness': 'Sharpness',
      'feat_sharpness_desc':
          'How many pieces are under attack in your middlegames. High = tense, tactical positions.',
      'feat_complexity': 'Complexity',
      'feat_complexity_desc':
          'How many pieces stay on the board in the middlegame. High = you avoid trades.',
      'feat_prophylaxis': 'Prophylaxis',
      'feat_prophylaxis_desc':
          'Quiet king moves and flank pawn moves that prevent the opponent\'s ideas.',
      'feat_center_character': 'Closed centre',
      'feat_center_character_desc':
          'How often the centre is locked by pawns rather than open.',
      'feat_flank_bias': 'Flank play',
      'feat_flank_bias_desc':
          'Share of your pawn moves on the wings after the opening.',
      'feat_bishop_bias': 'Bishops vs knights',
      'feat_bishop_bias_desc':
          'Whether you keep bishops (high) or knights (low) in the middlegame.',
      'feat_queen_usage': 'Queen activity',
      'feat_queen_usage_desc':
          'How often the queen moves and how close it gets to the enemy king.',
      'feat_knight_outposts': 'Knight outposts',
      'feat_knight_outposts_desc':
          'Knight moves to advanced squares protected by your pawns.',
      'feat_bishop_style': 'Bishop activity',
      'feat_bishop_style_desc':
          'Fianchettos and how many squares your bishops control.',
      'feat_rook_style': 'Rook activity',
      'feat_rook_style_desc': 'Rook moves to open files or the 7th rank.',
      'feat_opening_flexibility': 'Opening variety',
      'feat_opening_flexibility_desc':
          'How varied your openings are (by ECO code).',
      'feat_endgame_transition': 'Early endgames',
      'feat_endgame_transition_desc':
          'How early queens come off the board in your games.',
      'account_disconnected': '{platform} account disconnected.',
      'games_count': '{n} games',
      'duration_hm': '{h} h {m} min',
      'duration_m': '{m} min',
      'speed_bullet': 'Bullet',
      'speed_blitz': 'Blitz',
      'speed_rapid': 'Rapid',
      'speed_classical': 'Classical',
      'speed_daily': 'Daily',
      'rated': 'Rated',
      'casual': 'Casual',
      'error_notFound': 'Account not found. Check the username.',
      'error_rateLimited': 'Too many requests. Please try again in a minute.',
      'error_network': 'No internet connection.',
      'error_timeout': 'The server took too long to respond. Please try again.',
      'error_server': 'The server returned an error. Please try again later.',
      'error_noGames': 'No games found to analyze.',
      'dashboard': 'Home',
      'welcome_title': 'Which grandmaster do you play like?',
      'welcome_body':
          'Connect your Lichess or Chess.com account to see your style DNA, your strength with each piece and all your games in one place.',
      'no_recent_games': 'No games in the last 7 days.',
      'analysis': 'DNA',
      'games': 'Games',
      'accounts_scores': 'Accounts',
      'latest_game': 'Latest Game',
      'weekly_activity': 'Last 7 days',
      'rating': 'Rating',
      'username_hint': 'Username',
      'cancel': 'Cancel',
      'connect': 'Connect',
      'load_error': 'Load Error',
      'new_games': 'new games',
      'retry': 'Retry',
      'more_games': 'More Games',
      'game_review': 'Review',
      'live_analysis': 'Live Analysis',
      'game_over': 'Game Over',
      'win': 'Won',
      'loss': 'Lost',
      'draw': 'Draw',
      'white_won': 'White Won',
      'black_won': 'Black Won',
      'ongoing': 'Ongoing',
      'by_mate': 'Checkmate',
      'by_resign': 'Resignation',
      'by_time': 'Time out',
      'by_agreement': 'Agreement',
      'by_stalemate': 'Stalemate',
      'by_abandon': 'Game abandoned',
      'move_first': 'First move',
      'move_prev': 'Previous move',
      'move_next': 'Next move',
      'move_last': 'Last move',
      'waiting_analysis': 'Turn on Live Analysis to see the evaluation graph.',
      'power_analysis_compare': 'Piece strength',
      'saved_profiles': 'Saved analyses',
      'no_saved_profiles': 'No saved analyses yet',
      'add_player': 'Add player',
      'add_player_lichess': 'Add Player (Lichess)',
      'only_lichess_dialog':
          'Only Lichess accounts and analyzed games are supported.',
      'lichess_username': 'Lichess Username',
      'game_count_hint': 'Game Count (Max 250)',
      'game_count_label': 'Number of Games to Analyze',
      'add': 'Add',
      'max_players_error': 'Max 5 players can be compared.',
      'player_exists_error': 'Player already added.',
      'scanning_games': 'Scanning analyzed games',
      'no_games_error': 'No games found or no analyzed games.',
      'processing_games': 'processing analyzed games...',
      'add_player_hint': 'Add a Lichess player',
      'only_lichess_hint':
          'Piece DNA needs games with computer analysis on Lichess. Request an analysis for a few of your games there, or add another Lichess player.',
      'games_prefix': 'Games',
      'details_link': 'Details',
      'saved': 'Saved analyses',
      'profile_not_selected': 'No account connected',
      'please_select_profile':
          'Connect an account on the Home tab to see your games.',
      'no_games': 'No games found.',
      'all_categories': 'All',
      'classical': 'Classical',
      'no_games_category': 'No games in this category',
      'no_games_lichess': 'No games found on Lichess.',
      'no_games_chesscom': 'No games found on Chess.com.',
      'connect_title': 'Connect {platform} account',
      'connect_hint':
          'No password needed. ChessDNA only reads your public games.',
      // Shapes / Pieces
      'pawn': 'Pawn',
      'knight': 'Knight',
      'bishop': 'Bishop',
      'rook': 'Rook',
      'queen': 'Queen',
      'king': 'King',
      'piece_p': 'Pawn',
      'piece_n': 'Knight',
      'piece_b': 'Bishop',
      'piece_r': 'Rook',
      'piece_q': 'Queen',
      'piece_k': 'King',
      // Stats Titles
      'stat_gladiator': 'Gladiator',
      'stat_gladiator_sub': 'Your piece that captures the most',
      'stat_victim': 'Victim',
      'stat_victim_sub': 'The piece you lose most often',
      'stat_marathoner': 'Marathoner',
      'stat_marathoner_sub': 'The piece you move the most',
      'stat_assassin': 'Assassin',
      'stat_assassin_sub': 'Your piece that mates the most',
      'stat_enemy': 'Nemesis',
      'stat_enemy_sub': 'The piece that mates you the most',
      'stat_time_master': 'On the clock',
      'stat_time_master_sub': 'Win rate in games decided on time',
      'stat_resignation': 'Resignations',
      'stat_resignation_sub': 'Win rate in games ended by resignation',
      'stat_best_moves': 'Favourite move',
      'stat_best_moves_sub': 'The move you play most often',
      'stat_opening': 'Favourite opening',
      'stat_opening_sub': 'The opening you play most often',
      'stat_comeback': 'Comebacks',
      'stat_comeback_sub': 'Wins after being clearly worse',
      // Stat Labels
      'captures_suffix': 'captures',
      'deaths_suffix': 'times lost',
      'moves_suffix': 'moves',
      'mates_suffix': 'mates',
      'mated_by_suffix': 'mates against you',
      'times_suffix': 'times',
      'games_suffix': 'games',
      'from_losing': 'games won from behind',
      'no_detailed_stats': 'No detailed statistics found for this player.',
      'analysed_games_count': 'Analyzed games count',
      'activity_heatmap': 'Where this piece stands (your side at the bottom)',
      'close': 'Close',
      'ranking_title_suffix': 'ranking',
      'most_prefix': 'Most',
      'avg_prefix': 'Per game',
      'relative': 'Your pieces',
      'absolute': 'Overall level',
      'none': 'None',
      'up_to_date': 'Everything up to date.',
      'change_account': 'Change Account',
      'disconnect': 'Disconnect',
      'refresh': 'Refresh',
      'load_older_games': 'Load older games',
      'piece_dna_intro':
          'Which pieces you play best and worst, measured from Lichess computer analysis.',
      'piece_dna_no_analysis': 'No analysed games on your Lichess account',
      'delete': 'Delete',
      'remove': 'Remove',
      'won_count': '{n} won',
      'lost_count': '{n} lost',
      'back_to_game': 'Back to game',
      'promote_to': 'Promote to',
      'radar_relative_hint':
          'Each piece against your own average. Outside the grey ring: you play better with that piece.',
      'radar_absolute_hint':
          'Your accuracy with each piece against a typical club player (grey ring).',
    },
    'tr': {
      'share_open': "Stil kartımı paylaş",
      'share_title': "Stil kartı",
      'share_my_style': "OYUN TARZIM",
      'share_closest_gm': "EN ÇOK BENZEDİĞİM BÜYÜKUSTA",
      'share_question': "Sen hangi büyükusta gibi oynuyorsun?",
      'share_footer': "ChessDNA · Google Play’de ücretsiz",
      'share_hint': "Kartı görsel olarak paylaş ya da ekran görüntüsünü al.",
      'share_button': "Paylaş",
      'share_text':
          "ChessDNA’ya göre en çok {gm} gibi oynuyorum ({percent}). Sen hangi büyükusta gibi oynuyorsun?",
      'share_failed':
          "Kart paylaşılamadı. Bunun yerine ekran görüntüsü alabilirsin.",
      'app_title': 'ChessDNA',
      'low_sample': 'Yetersiz veri',
      'player_white': 'Beyaz',
      'player_black': 'Siyah',
      'about_title': 'Hakkında',
      'about_version': 'Sürüm',
      'about_description':
          'ChessDNA, Lichess ve Chess.com oyunlarını okuyup oyun tarzını gösterir: hangi büyükustalara benzediğini, her taşı ne kadar iyi kullandığını ve tüm oyunlarını tek yerde.',
      'about_open_source': 'Açık kaynak',
      'about_source_code': 'Kaynak kodu',
      'about_license': 'Lisans: GNU GPL v3',
      'about_license_desc':
          'ChessDNA\'yı GPL v3 koşullarıyla kullanabilir, inceleyebilir, paylaşabilir ve değiştirebilirsin.',
      'about_stockfish': 'Stockfish',
      'about_stockfish_desc':
          'Uygulamadaki satranç motoru, GPL v3, Stockfish geliştiricileri.',
      'about_third_party': 'Açık kaynak lisansları',
      'about_data': 'Veri ve gizlilik',
      'about_data_sources': 'Veri kaynakları',
      'about_data_sources_desc':
          'Oyunlar ve puanlar Lichess API ve Chess.com Published-Data API üzerinden alınır. Büyükusta profilleri pgnmentor.com arşivlerinden türetilmiş istatistiklerdir.',
      'about_privacy': 'Gizlilik politikası',
      'about_privacy_desc': 'Hesap yok, takip yok; her şey cihazında kalır.',
      'about_contact': 'İletişim',
      'dna_style_tab': 'Stil',
      'dna_pieces_tab': 'Taşlar',
      'style_connect_hint':
          'Oyun tarzı DNA\'nı görmek için Ana Sayfa\u2019dan Lichess veya Chess.com hesabını bağla.',
      'style_computing': 'Oyunların okunuyor...',
      'style_not_enough_games': 'Tarzını okumak için en az {n} oyun gerekiyor.',
      'style_all_accounts': 'Tüm hesaplar',
      'style_your_style': 'Oyun tarzın',
      'style_based_on': 'Son {n} oyununa göre',
      'style_low_confidence': '{n} oyundan az: sonuç henüz değişebilir.',
      'style_similar_gms': 'Sana benzer oynayan büyükustalar',
      'style_similarity_note':
          'Benzerlik oyun alışkanlıklarını karşılaştırır, güç seviyesini değil. Profiller açık oyun arşivlerinden çıkarılmıştır.',
      'style_parameters': 'Stil parametrelerin',
      'style_time_control_note':
          'Büyükusta profilleri klasik oyunlardan çıkarılmıştır; hızlı online oyunlar bazı değerleri (ör. vezir aktivitesi) doğal olarak uçlara iter.',
      'style_parameters_hint':
          'Her sayı, 120’den fazla büyükusta arasındaki yüzdelik dilimin: 50 tipik bir büyükusta, 90 ise onların %90’ından yüksek demek. Neyi ölçtüğünü görmek için satıra dokun.',
      'style_data_source':
          'Büyükusta profilleri: pgnmentor.com arşivlerinden türetilmiş istatistikler.',
      'style_aggressive': 'Agresif Taktikçi',
      'style_positional': 'Pozisyonel Stratejist',
      'style_defensive': 'Savunma Ustası',
      'style_universal': 'Evrensel Oyuncu',
      'style_endgame': 'Oyun Sonu Virtüözü',
      'style_aggressive_desc':
          'Taşları temas halinde tutuyor, inisiyatif için oynuyor ve vezirini rakip şaha yaklaştırıyorsun.',
      'style_positional_desc':
          'Kapalı merkezleri, güçlü at karakollarını ve sessiz iyileştirme hamlelerini seviyorsun.',
      'style_defensive_desc':
          'Güvenliğe önem veriyorsun: daha az gerginlik, daha çok önleyici hamle ve sade pozisyonlar.',
      'style_universal_desc':
          'Tek bir özellik baskın değil; oyununu pozisyona göre uyarlıyorsun.',
      'style_endgame_desc':
          'Vezirleri erken değiştiriyor, kalelerini aktifleştiriyor ve oyun sonunda rahat ediyorsun.',
      'feat_sharpness': 'Keskinlik',
      'feat_sharpness_desc':
          'Orta oyunda saldırı altındaki taş sayısı. Yüksek = gergin, taktik pozisyonlar.',
      'feat_complexity': 'Karmaşıklık',
      'feat_complexity_desc':
          'Orta oyunda tahtada kalan taş sayısı. Yüksek = değişimlerden kaçınıyorsun.',
      'feat_prophylaxis': 'Profilaksi',
      'feat_prophylaxis_desc':
          'Rakibin fikirlerini önleyen sessiz şah ve kanat piyonu hamleleri.',
      'feat_center_character': 'Kapalı merkez',
      'feat_center_character_desc':
          'Merkezin ne sıklıkla piyonlarla kilitli olduğu.',
      'feat_flank_bias': 'Kanat oyunu',
      'feat_flank_bias_desc':
          'Açılıştan sonra piyon hamlelerinin kanatlarda olma oranı.',
      'feat_bishop_bias': 'Fil mi at mı',
      'feat_bishop_bias_desc':
          'Orta oyunda filleri (yüksek) mi atları (düşük) mı tuttuğun.',
      'feat_queen_usage': 'Vezir aktivitesi',
      'feat_queen_usage_desc':
          'Vezirin ne sıklıkla oynadığı ve rakip şaha ne kadar yaklaştığı.',
      'feat_knight_outposts': 'At karakolları',
      'feat_knight_outposts_desc':
          'Atın piyonla korunan ileri karelere gitmesi.',
      'feat_bishop_style': 'Fil aktivitesi',
      'feat_bishop_style_desc':
          'Fiyanketolar ve fillerinin kontrol ettiği kare sayısı.',
      'feat_rook_style': 'Kale aktivitesi',
      'feat_rook_style_desc': 'Kalenin açık hatlara veya 7. yataya gitmesi.',
      'feat_opening_flexibility': 'Açılış çeşitliliği',
      'feat_opening_flexibility_desc':
          'Açılışlarının (ECO koduna göre) ne kadar çeşitli olduğu.',
      'feat_endgame_transition': 'Erken oyun sonu',
      'feat_endgame_transition_desc':
          'Oyunlarında vezirlerin ne kadar erken değiştiği.',
      'account_disconnected': '{platform} hesabının bağlantısı kesildi.',
      'games_count': '{n} oyun',
      'duration_hm': '{h} sa {m} dk',
      'duration_m': '{m} dk',
      'speed_bullet': 'Bullet',
      'speed_blitz': 'Blitz',
      'speed_rapid': 'Rapid',
      'speed_classical': 'Klasik',
      'speed_daily': 'Günlük',
      'rated': 'Puanlı',
      'casual': 'Puansız',
      'error_notFound': 'Hesap bulunamadı. Kullanıcı adını kontrol et.',
      'error_rateLimited':
          'Çok fazla istek gönderildi. Bir dakika sonra tekrar dene.',
      'error_network': 'İnternet bağlantısı yok.',
      'error_timeout': 'Sunucu zamanında yanıt vermedi. Tekrar dene.',
      'error_server': 'Sunucu bir hata döndürdü. Daha sonra tekrar dene.',
      'error_noGames': 'Analiz edilecek oyun bulunamadı.',
      'dashboard': 'Ana Sayfa',
      'welcome_title': 'Hangi büyükusta gibi oynuyorsun?',
      'welcome_body':
          "Stil DNA'nı, her taştaki gücünü ve tüm oyunlarını tek yerde görmek için Lichess veya Chess.com hesabını bağla.",
      'no_recent_games': 'Son 7 günde oyun yok.',
      'analysis': 'DNA',
      'games': 'Oyunlar',
      'accounts_scores': 'Hesaplar',
      'latest_game': 'Son Oyun',
      'weekly_activity': 'Son 7 gün',
      'rating': 'Puan',
      'username_hint': 'Kullanıcı Adı',
      'cancel': 'İptal',
      'connect': 'Bağlan',
      'load_error': 'Yükleme Hatası',
      'new_games': 'yeni oyun',
      'retry': 'Tekrar Dene',
      'more_games': 'Daha Fazla Oyun',
      'game_review': 'İnceleme',
      'live_analysis': 'Canlı Analiz',
      'game_over': 'Oyun Bitti',
      'win': 'Kazandın',
      'loss': 'Kaybettin',
      'draw': 'Berabere',
      'white_won': 'Beyaz Kazandı',
      'black_won': 'Siyah Kazandı',
      'ongoing': 'Devam Ediyor',
      'by_mate': 'Mat',
      'by_resign': 'Terk',
      'by_time': 'Süre bitti',
      'by_agreement': 'Anlaşma',
      'by_stalemate': 'Pat',
      'by_abandon': 'Oyun terk edildi',
      'move_first': 'İlk hamle',
      'move_prev': 'Önceki hamle',
      'move_next': 'Sonraki hamle',
      'move_last': 'Son hamle',
      'waiting_analysis': 'Değerlendirme grafiği için Canlı Analiz’i aç.',
      'power_analysis_compare': 'Taş gücü',
      'saved_profiles': 'Kayıtlı analizler',
      'no_saved_profiles': 'Henüz kayıtlı analiz yok',
      'add_player': 'Oyuncu ekle',
      'add_player_lichess': 'Oyuncu Ekle (Lichess)',
      'only_lichess_dialog':
          'Sadece Lichess hesapları ve analizi yapılmış oyunlar desteklenmektedir.',
      'lichess_username': 'Lichess Kullanıcı Adı',
      'game_count_hint': 'Oyun Sayısı (Max 250)',
      'game_count_label': 'Analiz Edilecek Oyun Sayısı',
      'add': 'Ekle',
      'max_players_error': 'En fazla 5 oyuncu karşılaştırılabilir.',
      'player_exists_error': 'Bu oyuncu zaten eklendi.',
      'scanning_games': 'Analizli oyunlar taranıyor',
      'no_games_error': 'Oyun bulunamadı veya analiz edilmiş oyun yok.',
      'processing_games': 'analizli oyun işleniyor...',
      'add_player_hint': 'Bir Lichess oyuncusu ekle',
      'only_lichess_hint':
          'Taş DNA’sı için Lichess’te bilgisayar analizi yapılmış oyunlar gerekir. Birkaç oyunun için orada analiz iste ya da başka bir Lichess oyuncusu ekle.',
      'games_prefix': 'Oyun',
      'details_link': 'Detaylar',
      'saved': 'Kayıtlı analizler',
      'profile_not_selected': 'Hesap bağlı değil',
      'please_select_profile':
          'Oyunlarını görmek için Ana Sayfa’dan bir hesap bağla.',
      'no_games': 'Oyun bulunamadı.',
      'all_categories': 'Tümü',
      'classical': 'Klasik',
      'no_games_category': 'Bu kategoride oyun yok',
      'no_games_lichess': "Lichess'te oyun bulunamadı.",
      'no_games_chesscom': "Chess.com'da oyun bulunamadı.",
      'connect_title': '{platform} hesabını bağla',
      'connect_hint':
          'Şifre gerekmez. ChessDNA yalnızca herkese açık oyunlarını okur.',
      // Shapes / Pieces
      'pawn': 'Piyon',
      'knight': 'At',
      'bishop': 'Fil',
      'rook': 'Kale',
      'queen': 'Vezir',
      'king': 'Şah',
      'piece_p': 'Piyon',
      'piece_n': 'At',
      'piece_b': 'Fil',
      'piece_r': 'Kale',
      'piece_q': 'Vezir',
      'piece_k': 'Şah',
      // Stats Titles
      'stat_gladiator': 'Gladyatör',
      'stat_gladiator_sub': 'En çok taş alan taşın',
      'stat_victim': 'Kurban',
      'stat_victim_sub': 'En çok kaybettiğin taş',
      'stat_marathoner': 'Maratoncu',
      'stat_marathoner_sub': 'En çok oynadığın taş',
      'stat_assassin': 'Suikastçı',
      'stat_assassin_sub': 'En çok mat eden taşın',
      'stat_enemy': 'Baş düşman',
      'stat_enemy_sub': 'Seni en çok mat eden taş',
      'stat_time_master': 'Süre',
      'stat_time_master_sub': 'Süreyle biten oyunlarda kazanma oranın',
      'stat_resignation': 'Terk',
      'stat_resignation_sub': 'Terkle biten oyunlarda kazanma oranın',
      'stat_best_moves': 'Favori hamle',
      'stat_best_moves_sub': 'En çok oynadığın hamle',
      'stat_opening': 'Favori açılış',
      'stat_opening_sub': 'En çok oynadığın açılış',
      'stat_comeback': 'Geri dönüşler',
      'stat_comeback_sub': 'Belirgin gerideyken kazandıkların',
      // Stat Labels
      'captures_suffix': 'taş alma',
      'deaths_suffix': 'kez kaybedildi',
      'moves_suffix': 'hamle',
      'mates_suffix': 'mat',
      'mated_by_suffix': 'kez seni mat etti',
      'times_suffix': 'kez',
      'games_suffix': 'oyun',
      'from_losing': 'oyunu geriden kazandın',
      'no_detailed_stats': 'Bu oyuncu için detaylı istatistik bulunamadı.',
      'analysed_games_count': 'Analiz edilen oyun sayısı',
      'activity_heatmap': 'Bu taşın durduğu kareler (senin tarafın altta)',
      'close': 'Kapat',
      'ranking_title_suffix': 'sıralaması',
      'most_prefix': 'En Çok',
      'avg_prefix': 'Oyun başına',
      'relative': 'Taşların',
      'absolute': 'Genel seviye',
      'none': 'Yok',
      'up_to_date': 'Oyunlar güncel.',
      'change_account': 'Hesabı Değiştir',
      'disconnect': 'Bağlantıyı Kes',
      'refresh': 'Yenile',
      'load_older_games': 'Daha eski oyunları yükle',
      'piece_dna_intro':
          'Hangi taşla en iyi, hangisiyle en zayıf oynadığın; Lichess bilgisayar analizinden ölçülür.',
      'piece_dna_no_analysis': 'Lichess hesabında analizli oyun yok',
      'delete': 'Sil',
      'remove': 'Kaldır',
      'won_count': '{n} galibiyet',
      'lost_count': '{n} mağlubiyet',
      'back_to_game': 'Oyuna dön',
      'promote_to': 'Terfi',
      'radar_relative_hint':
          'Her taş, kendi ortalamana göre. Gri halkanın dışı: o taşla ortalamandan iyi oynuyorsun.',
      'radar_absolute_hint':
          'Her taştaki isabetin, tipik bir kulüp oyuncusuna (gri halka) göre.',
    },
  };

  String translate(String key) {
    return _localizedValues[locale.languageCode]?[key] ?? key;
  }

  /// Upper-cases with Turkish dotted/dotless i rules where needed
  /// ("Vezir" -> "VEZİR", not "VEZIR").
  String upper(String text) => locale.languageCode == 'tr'
      ? text.replaceAll('i', 'İ').toUpperCase()
      : text.toUpperCase();
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) => ['en', 'tr'].contains(locale.languageCode);

  @override
  Future<AppLocalizations> load(Locale locale) {
    return Future.value(AppLocalizations(locale));
  }

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}
