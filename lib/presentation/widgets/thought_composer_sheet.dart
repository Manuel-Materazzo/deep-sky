import 'package:deep_sky/presentation/l10n/deep_sky_strings.dart';
import 'package:deep_sky/presentation/theme/deep_sky_theme.dart';
import 'package:material_ui/material_ui.dart';

/// Soft bottom sheet opened on every tap on the `floor_lamp` slot (`S2-D10`, `F-03`).
///
/// Pre-contexted as "Leave a gentle light on" when calm, or "Send a light back to `<Partner>`"
/// when an unseen `< 6h` partner thought is active (preventing accidental 1-tap replies).
Future<void> showThoughtComposerSheet({
  required BuildContext context,
  required bool isReply,
  required String partnerName,
  required String? incomingNote,
  required bool canWrite,
  required DeepSkyStrings strings,
  required Future<bool> Function(String? note) onSend,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (BuildContext sheetContext) {
      return ThoughtComposerSheet(
        isReply: isReply,
        partnerName: partnerName,
        incomingNote: incomingNote,
        canWrite: canWrite,
        strings: strings,
        onSend: onSend,
      );
    },
  );
}

class ThoughtComposerSheet extends StatefulWidget {
  const ThoughtComposerSheet({
    super.key,
    required this.isReply,
    required this.partnerName,
    required this.incomingNote,
    required this.canWrite,
    required this.strings,
    required this.onSend,
  });

  final bool isReply;
  final String partnerName;
  final String? incomingNote;
  final bool canWrite;
  final DeepSkyStrings strings;
  final Future<bool> Function(String? note) onSend;

  @override
  State<ThoughtComposerSheet> createState() => _ThoughtComposerSheetState();
}

class _ThoughtComposerSheetState extends State<ThoughtComposerSheet> {
  final TextEditingController _noteController = TextEditingController();
  bool _sending = false;

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!widget.canWrite || _sending) {
      return;
    }
    setState(() => _sending = true);
    final bool ok = await widget.onSend(_noteController.text);
    if (!mounted) {
      return;
    }
    setState(() => _sending = false);
    if (ok) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final DeepSkyTokens tokens = DeepSkyTheme.tokensOf(context);
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final DeepSkyStrings s = widget.strings;
    final String? cleanIncoming = widget.incomingNote?.trim().isNotEmpty == true
        ? widget.incomingNote!.trim()
        : null;
    final double bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: Material(
        key: const Key('thought-composer-sheet'),
        color: tokens.elevatedSurface,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
        ),
        clipBehavior: Clip.antiAlias,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Center(
                child: Container(
                  width: 40,
                  height: 5,
                  decoration: BoxDecoration(
                    color: tokens.cardBorder.withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: <Widget>[
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: tokens.amberGlow.withValues(alpha: 0.16),
                    ),
                    child: Icon(
                      widget.isReply
                          ? Icons.volunteer_activism_rounded
                          : Icons.lightbulb_outline_rounded,
                      color: tokens.amberGlow,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      widget.isReply
                          ? s.thoughtComposerReplyTitle(widget.partnerName)
                          : s.thoughtComposerCalmTitle,
                      style: Theme.of(context).textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                  ),
                  IconButton(
                    key: const Key('close-thought-composer-button'),
                    tooltip: s.thoughtHistoryCloseTooltip,
                    constraints: const BoxConstraints(
                      minWidth: 48,
                      minHeight: 48,
                    ),
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(Icons.close_rounded, color: tokens.mutedInk),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                s.thoughtComposerSubtitle,
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: tokens.mutedInk),
              ),
              if (widget.isReply && cleanIncoming != null) ...<Widget>[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: tokens.surfaceHigh.withValues(alpha: 0.72),
                    borderRadius: BorderRadius.circular(DeepSkyTheme.radiusMd),
                  ),
                  child: Text(
                    '“$cleanIncoming”',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
              ],
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  for (int i = 0; i < s.thoughtComposerPrompts.length; i++)
                    ActionChip(
                      key: Key('thought-prompt-$i'),
                      label: Text(s.thoughtComposerPrompts[i]),
                      onPressed: widget.canWrite && !_sending
                          ? () {
                              final String prompt = s.thoughtComposerPrompts[i];
                              setState(() {
                                if (_noteController.text.trim() == prompt) {
                                  _noteController.clear();
                                } else {
                                  _noteController.text = prompt;
                                }
                              });
                            }
                          : null,
                    ),
                ],
              ),
              const SizedBox(height: 14),
              TextField(
                key: const Key('composer-thought-note-field'),
                controller: _noteController,
                enabled: widget.canWrite && !_sending,
                maxLength: 140,
                maxLines: 2,
                minLines: 1,
                textInputAction: TextInputAction.send,
                onSubmitted: widget.canWrite && !_sending
                    ? (_) => _submit()
                    : null,
                decoration: InputDecoration(
                  hintText: widget.isReply
                      ? s.replyThoughtNoteHint
                      : s.thoughtNoteHint,
                  counterText: '',
                ),
              ),
              if (!widget.canWrite) ...<Widget>[
                const SizedBox(height: 10),
                Text(
                  s.thoughtComposerOfflineHint,
                  key: const Key('thought-composer-offline-hint'),
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: tokens.offlineBannerInk),
                ),
              ],
              const SizedBox(height: 16),
              FilledButton.icon(
                key: const Key('composer-send-thought-button'),
                onPressed: widget.canWrite && !_sending ? _submit : null,
                style: FilledButton.styleFrom(
                  minimumSize: const Size(double.infinity, 48),
                ),
                icon: _sending
                    ? SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: scheme.onPrimary,
                        ),
                      )
                    : const Icon(Icons.favorite_rounded, size: 18),
                label: Text(
                  widget.isReply
                      ? s.replyThoughtButton
                      : s.thoughtComposerSendButton,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
