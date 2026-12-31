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
      body: ColoredBox(
        color: AppColors.surface,
        child: Column(children: [
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Column(children: [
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
                      style: Theme.of(context)
                          .textTheme
                          .bodyMedium
                          ?.copyWith(color: AppColors.textSecondary)),
                ]),
              ),
            ),
          ),
          // As wide as the page, down to its edge.
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                padding: EdgeInsets.fromLTRB(AppSpacing.lg, 16, AppSpacing.lg,
                    16 + MediaQuery.paddingOf(context).bottom),
                textStyle: AppText.display(26, color: null),
              ),
              onPressed: _busy ? null : _share,
              icon: _busy
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.ios_share_sharp, size: 24),
              label: Text(l10n.translate('share_button')),
            ),
          ),
        ]),
      ),
    );
  }
}
