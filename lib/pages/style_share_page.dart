import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../dna/style_matcher.dart';
import '../l10n/app_localizations.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../widgets/style_share_card.dart';

/// Hands a PNG and a caption to the system share sheet.
typedef ShareImage = Future<void> Function(Uint8List png, String text);

Future<void> _shareWithSystem(Uint8List png, String text) async {
  final dir = await getTemporaryDirectory();
  final file = File('${dir.path}/chessdna_style.png');
  await file.writeAsBytes(png, flush: true);
  await SharePlus.instance.share(ShareParams(
    files: [XFile(file.path, mimeType: 'image/png')],
    text: text,
  ));
}

/// Shows the share card on its own, ready for a screenshot, with a button
/// that sends it as an image.
class StyleSharePage extends StatefulWidget {
  final StyleResult result;
  final String account;
  final ShareImage shareImage;

  const StyleSharePage({
    super.key,
    required this.result,
    required this.account,
    this.shareImage = _shareWithSystem,
  });

  @override
  State<StyleSharePage> createState() => _StyleSharePageState();
}

class _StyleSharePageState extends State<StyleSharePage> {
  final GlobalKey _cardKey = GlobalKey();
  bool _busy = false;

  Future<void> _share() async {
    if (_busy) return;
    final l10n = AppLocalizations.of(context)!;
    final messenger = ScaffoldMessenger.of(context);
    final top = widget.result.matches.first;
    final text = l10n
        .translate('share_text')
        .replaceAll('{gm}', top.gm.name)
        .replaceAll('{percent}', formatSimilarity(context, top.similarity));
    setState(() => _busy = true);
    try {
      final boundary =
          _cardKey.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 3);
      final ByteData? data;
      try {
        data = await image.toByteData(format: ui.ImageByteFormat.png);
      } finally {
        image.dispose();
      }
      await widget.shareImage(data!.buffer.asUint8List(), text);
    } catch (_) {
      if (mounted) {
        messenger.showSnackBar(
            SnackBar(content: Text(l10n.translate('share_failed'))));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.translate('share_title'))),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: RepaintBoundary(
                    key: _cardKey,
                    child: StyleShareCard(
                        result: widget.result, account: widget.account),
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                Text(l10n.translate('share_hint'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                        color: AppColors.textSecondary, fontSize: 13)),
                const SizedBox(height: AppSpacing.lg),
                FilledButton.icon(
                  onPressed: _busy ? null : _share,
                  icon: _busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.share),
                  label: Text(l10n.translate('share_button')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
