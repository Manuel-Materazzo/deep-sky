import 'package:deep_sky/domain/countdown/countdown_models.dart';
import 'package:deep_sky/presentation/l10n/deep_sky_strings.dart';
import 'package:deep_sky/presentation/theme/deep_sky_theme.dart';
import 'package:material_ui/material_ui.dart';

/// Opens the S3-5 Countdown List & Manage modal sheet (`F-06`, `S5-D03`, `DD-04`).
Future<void> showCountdownListSheet({
  required BuildContext context,
  required List<SharedCountdown> upcomingCountdowns,
  required List<SharedCountdown> pastCountdowns,
  required DateTime nowUtc,
  required bool canWrite,
  required DeepSkyStrings strings,
  required VoidCallback onCreateNew,
  required ValueChanged<SharedCountdown> onSelectCountdown,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (BuildContext sheetContext) {
      return CountdownListSheet(
        upcomingCountdowns: upcomingCountdowns,
        pastCountdowns: pastCountdowns,
        nowUtc: nowUtc,
        canWrite: canWrite,
        strings: strings,
        onCreateNew: () {
          Navigator.of(sheetContext).pop();
          onCreateNew();
        },
        onSelectCountdown: (SharedCountdown c) {
          Navigator.of(sheetContext).pop();
          onSelectCountdown(c);
        },
      );
    },
  );
}

class CountdownListSheet extends StatefulWidget {
  const CountdownListSheet({
    super.key,
    required this.upcomingCountdowns,
    required this.pastCountdowns,
    required this.nowUtc,
    required this.canWrite,
    required this.strings,
    required this.onCreateNew,
    required this.onSelectCountdown,
  });

  final List<SharedCountdown> upcomingCountdowns;
  final List<SharedCountdown> pastCountdowns;
  final DateTime nowUtc;
  final bool canWrite;
  final DeepSkyStrings strings;
  final VoidCallback onCreateNew;
  final ValueChanged<SharedCountdown> onSelectCountdown;

  @override
  State<CountdownListSheet> createState() => _CountdownListSheetState();
}

class _CountdownListSheetState extends State<CountdownListSheet> {
  bool _showPast = false;

  @override
  Widget build(BuildContext context) {
    final DeepSkyTokens tokens =
        (Theme.of(context).extension<DeepSkyTokens>() ?? DeepSkyTokens.dark);
    final DeepSkyStrings s = widget.strings;

    return Container(
      key: const Key('countdown-list-sheet'),
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.85,
      ),
      decoration: BoxDecoration(
        color: tokens.cardSurface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        border: Border(
          top: BorderSide(color: tokens.cardBorder.withValues(alpha: 0.3)),
        ),
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: tokens.cardBorder.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      s.countdownListTitle,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: Theme.of(context).colorScheme.onSurface,
                      ),
                    ),
                  ),
                  FilledButton.tonalIcon(
                    key: const Key('countdown-list-new-btn'),
                    onPressed: widget.canWrite ? widget.onCreateNew : null,
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: Text(s.countdownNewMomentButton),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                s.countdownUpcomingSection.toUpperCase(),
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: tokens.calmAccent,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.6,
                ),
              ),
              const SizedBox(height: 8),
              if (widget.upcomingCountdowns.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    s.countdownNoUpcomingHint,
                    style: Theme.of(context).textTheme.bodyMedium
                        ?.copyWith(color: tokens.mutedInk),
                  ),
                )
              else
                for (final SharedCountdown item in widget.upcomingCountdowns)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: _buildItemTile(context, tokens, item, isPast: false),
                  ),
              if (widget.pastCountdowns.isNotEmpty) ...<Widget>[
                const SizedBox(height: 8),
                InkWell(
                  key: const Key('countdown-list-past-toggle'),
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => setState(() => _showPast = !_showPast),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      children: <Widget>[
                        Text(
                          '${s.countdownPastSection.toUpperCase()} (${widget.pastCountdowns.length})',
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(
                                color: tokens.mutedInk,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.6,
                              ),
                        ),
                        const Spacer(),
                        Icon(
                          _showPast
                              ? Icons.expand_less_rounded
                              : Icons.expand_more_rounded,
                          color: tokens.mutedInk,
                        ),
                      ],
                    ),
                  ),
                ),
                if (_showPast)
                  for (final SharedCountdown item in widget.pastCountdowns)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: _buildItemTile(
                        context,
                        tokens,
                        item,
                        isPast: true,
                      ),
                    ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildItemTile(
    BuildContext context,
    DeepSkyTokens tokens,
    SharedCountdown item, {
    required bool isPast,
  }) {
    final DeepSkyStrings s = widget.strings;
    final bool celebratory = item.isCelebratory(widget.nowUtc);
    final String timeLabel = isPast
        ? s.formatCountdownDate(item.targetAtUtc.toLocal())
        : (celebratory
              ? s.countdownCelebratoryBadge
              : s.formatCountdownRemaining(
                  item.targetAtUtc.difference(widget.nowUtc),
                ));

    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: Key('countdown-list-item-${item.countdownId}'),
        borderRadius: BorderRadius.circular(16),
        onTap: () => widget.onSelectCountdown(item),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: tokens.surfaceLow,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: celebratory
                  ? tokens.amberGlow.withValues(alpha: 0.45)
                  : tokens.cardBorder.withValues(alpha: 0.2),
            ),
          ),
          child: Row(
            children: <Widget>[
              Text(item.emoji, style: const TextStyle(fontSize: 24)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: Theme.of(context).colorScheme.onSurface,
                      ),
                    ),
                    if (item.location != null && item.location!.isNotEmpty)
                      Text(
                        item.location!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(color: tokens.mutedInk),
                      ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: <Widget>[
                        Text(
                          timeLabel,
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(
                                color: isPast
                                    ? tokens.mutedInk
                                    : tokens.amberGlow,
                                fontWeight: FontWeight.w600,
                              ),
                        ),
                        if (item.totalTodoCount > 0)
                          Text(
                            '• ${item.completedTodoCount}/${item.totalTodoCount}',
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(color: tokens.calmAccent),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: tokens.mutedInk),
            ],
          ),
        ),
      ),
    );
  }
}
