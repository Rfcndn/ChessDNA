import 'package:flutter/material.dart';

import '../services/game_repository.dart';
import '../theme/app_colors.dart';

/// Small glyph identifying Lichess (knight) or Chess.com (pawn).
class PlatformIcon extends StatelessWidget {
  final GamePlatform platform;
  final double size;
  final Color? color;

  const PlatformIcon(this.platform, {super.key, this.size = 16, this.color});

  @override
  Widget build(BuildContext context) {
    final isLichess = platform == GamePlatform.lichess;
    return ExcludeSemantics(
        child: Text(
      isLichess ? '♞' : '♟',
      style: TextStyle(
        fontSize: size,
        height: 1.0,
        color: color ?? (isLichess ? Colors.white : AppColors.chessCom),
      ),
    ));
  }
}
