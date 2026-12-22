import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../services/api_client.dart';
import '../services/game_repository.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import 'app_ui.dart';

/// Opens the dialog that connects an account of [platform].
Future<void> showConnectDialog(BuildContext context, GamePlatform platform) =>
    showDialog<void>(
      context: context,
      builder: (_) => ConnectDialog(
        platform: platform,
        onConnect: (username, onValidated) async {
          bool validated = false;
          try {
            await GameRepository.instance.connect(platform, username,
                onValidated: () {
              validated = true;
              onValidated();
            });
          } on AppException catch (e) {
            // Before validation the dialog shows the error itself; after it
            // the dialog is gone, so report it on the page.
            if (!validated) rethrow;
            if (context.mounted) {
              showErrorSnackBar(
                  context, AppLocalizations.of(context)!.translate(e.l10nKey));
            }
          }
        },
      ),
    );

/// Asks for a username and connects from inside the dialog, so a wrong
/// username can be corrected without typing it again. The dialog closes as
/// soon as the account is found; loading its games continues behind it.
class ConnectDialog extends StatefulWidget {
  final GamePlatform platform;

  /// Connects [username] and calls [onValidated] once the account exists.
  /// Errors before that point are shown in the dialog.
  final Future<void> Function(String username, VoidCallback onValidated)
      onConnect;

  const ConnectDialog(
      {super.key, required this.platform, required this.onConnect});

  @override
  State<ConnectDialog> createState() => _ConnectDialogState();
}

class _ConnectDialogState extends State<ConnectDialog> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focus = FocusNode();
  bool _busy = false;
  bool _closed = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final username = _controller.text.trim();
    if (username.isEmpty || _busy) return;
    final l10n = AppLocalizations.of(context)!;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onConnect(username, _close);
      _close();
    } on AppException catch (e) {
      _showError(l10n.translate(e.l10nKey));
    } catch (_) {
      // Anything unexpected must still give the buttons back.
      _showError(l10n.translate('error_server'));
    }
  }

  /// Closes the dialog once. The state stays mounted while the dialog
  /// animates out, so a second pop would close the page underneath.
  void _close() {
    if (!mounted || _closed) return;
    _closed = true;
    Navigator.pop(context);
  }

  void _showError(String message) {
    if (!mounted || _closed) return;
    setState(() {
      _busy = false;
      _error = message;
    });
    // Ready to be corrected: keyboard back up, old text selected.
    _focus.requestFocus();
    _controller.selection =
        TextSelection(baseOffset: 0, extentOffset: _controller.text.length);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return AlertDialog(
      title: Text(l10n
          .translate('connect_title')
          .replaceAll('{platform}', widget.platform.label)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l10n.translate('connect_hint')),
          const SizedBox(height: AppSpacing.lg),
          TextField(
            controller: _controller,
            focusNode: _focus,
            autofocus: true,
            autocorrect: false,
            enableSuggestions: false,
            readOnly: _busy,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
            style: const TextStyle(color: AppColors.textPrimary),
            decoration: InputDecoration(
              hintText: l10n.translate('username_hint'),
              errorText: _error,
              errorMaxLines: 3,
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
            onPressed: _busy ? null : _close,
            child: Text(l10n.translate('cancel'))),
        FilledButton(
          onPressed: _busy ? null : _submit,
          child: _busy
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2))
              : Text(l10n.translate('connect')),
        ),
      ],
    );
  }
}
