import 'dart:async';
import 'dart:typed_data';

import 'package:deep_sky/domain/drawing/drawing_models.dart';
import 'package:deep_sky/presentation/deep_sky_controller.dart';
import 'package:deep_sky/presentation/l10n/deep_sky_strings.dart';
import 'package:deep_sky/presentation/screens/drawing_board_page.dart';
import 'package:material_ui/material_ui.dart';

/// Drawing dashboard, parallel active drawings, turn-by-turn slideshow, and
/// archive replay grid (`F-05`, `F-15`, `S6-D01`, `ADR-0016`).
///
/// Mirrors `docs/design/S3-6/drawing-dashboard/screen.png` with Light & Dark
/// `Intimate Sanctuary` chrome and always-dark midnight dot-grid stages.
class DrawingDashboardPage extends StatefulWidget {
  const DrawingDashboardPage({
    super.key,
    required this.controller,
    required this.partnerLabel,
  });

  final DeepSkyController controller;
  final String partnerLabel;

  @override
  State<DrawingDashboardPage> createState() => _DrawingDashboardPageState();
}

class _DrawingDashboardPageState extends State<DrawingDashboardPage> {
  String? _selectedActiveDrawingId;
  int _activeSlideIndex = 0;
  bool _isPlaying = false;
  Timer? _slideshowTimer;

  @override
  void dispose() {
    _slideshowTimer?.cancel();
    super.dispose();
  }

  void _stopSlideshow() {
    _slideshowTimer?.cancel();
    _slideshowTimer = null;
    if (_isPlaying && mounted) {
      setState(() => _isPlaying = false);
    }
  }

  void _toggleSlideshow(SharedDrawing drawing) {
    final bool reduceMotion =
        widget.controller.reduceMotion ||
        MediaQuery.maybeDisableAnimationsOf(context) == true;
    if (reduceMotion) {
      // Respect reduceMotion (`V-07`): step manually instead of auto-advancing.
      setState(() {
        _activeSlideIndex = (_activeSlideIndex + 1) % drawing.turnCount;
      });
      return;
    }
    if (_isPlaying) {
      _stopSlideshow();
      return;
    }
    if (drawing.turnCount <= 1) {
      return;
    }
    setState(() => _isPlaying = true);
    _slideshowTimer?.cancel();
    _slideshowTimer = Timer.periodic(const Duration(milliseconds: 1400), (_) {
      if (!mounted) {
        return;
      }
      final List<SharedDrawing> active =
          widget.controller.sceneState.activeDrawings;
      final SharedDrawing? current = _resolveActiveDrawing(active);
      if (current == null || current.turnCount <= 1) {
        _stopSlideshow();
        return;
      }
      setState(() {
        _activeSlideIndex = (_activeSlideIndex + 1) % current.turnCount;
      });
    });
  }

  SharedDrawing? _resolveActiveDrawing(List<SharedDrawing> activeDrawings) {
    if (activeDrawings.isEmpty) {
      return null;
    }
    if (_selectedActiveDrawingId != null) {
      for (final SharedDrawing d in activeDrawings) {
        if (d.drawingId == _selectedActiveDrawingId) {
          return d;
        }
      }
    }
    return activeDrawings.first;
  }

  Future<void> _openBoard({SharedDrawing? existingDrawing}) async {
    _stopSlideshow();
    final bool? sent = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (BuildContext _) => DrawingBoardPage(
          controller: widget.controller,
          partnerLabel: widget.partnerLabel,
          existingDrawing: existingDrawing,
        ),
      ),
    );
    if (sent == true && mounted) {
      final List<SharedDrawing> active =
          widget.controller.sceneState.activeDrawings;
      if (existingDrawing != null) {
        final SharedDrawing? updated = active
            .where((SharedDrawing d) => d.drawingId == existingDrawing.drawingId)
            .firstOrNull;
        setState(() {
          _activeSlideIndex = updated != null && updated.turnCount > 0
              ? updated.turnCount - 1
              : 0;
        });
      } else if (active.isNotEmpty) {
        setState(() {
          _selectedActiveDrawingId = active.first.drawingId;
          _activeSlideIndex = active.first.turnCount - 1;
        });
      }
    }
  }

  Future<void> _confirmDelete(SharedDrawing drawing, DeepSkyStrings s) async {
    _stopSlideshow();
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: Text(s.drawingDeleteConfirmTitle),
        content: Text(s.drawingDeleteConfirmBody),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(s.drawingStayButton),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(s.drawingDeleteAction),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await widget.controller.deleteDrawing(drawing);
    }
  }

  Future<void> _openArchiveReplay(
    SharedDrawing drawing,
    DeepSkyStrings s,
    String partnerName,
  ) async {
    _stopSlideshow();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (BuildContext ctx) => _ArchiveReplaySheet(
        controller: widget.controller,
        drawing: drawing,
        partnerName: partnerName,
        onUnarchive: () async {
          Navigator.of(ctx).pop();
          await widget.controller.setDrawingArchived(drawing, archived: false);
        },
        onDelete: () async {
          Navigator.of(ctx).pop();
          await _confirmDelete(drawing, s);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final DeepSkyController c = widget.controller;
    final DeepSkyStrings s = DeepSkyStrings(c.languageCode);
    final ThemeData theme = Theme.of(context);
    final ColorScheme cs = theme.colorScheme;
    final bool isOffline = c.isOffline;
    final String partnerName = widget.partnerLabel.trim().isEmpty
        ? 'Partner'
        : widget.partnerLabel.trim();

    final List<SharedDrawing> activeDrawings = c.sceneState.activeDrawings;
    final List<SharedDrawing> archivedDrawings = c.sceneState.archivedDrawings;
    final SharedDrawing? featured = _resolveActiveDrawing(activeDrawings);
    final int safeSlideIndex = featured == null || featured.turnCount == 0
        ? 0
        : _activeSlideIndex.clamp(0, featured.turnCount - 1);

    return RefreshIndicator(
      onRefresh: c.refreshSync,
      child: ListView(
        key: const ValueKey<String>('drawing-dashboard-list'),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: <Widget>[
          // Header: title, counts, + Nuovo CTA
          Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      s.drawingDashboardTitle,
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      s.drawingDashboardCounts(
                        activeDrawings.length,
                        archivedDrawings.length,
                      ),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              FilledButton.icon(
                key: const ValueKey<String>('drawing-new-button'),
                onPressed: isOffline ? null : () => _openBoard(),
                style: FilledButton.styleFrom(
                  minimumSize: const Size(48, 48),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                icon: const Icon(Icons.add_rounded, size: 20),
                label: Text(s.drawingNewButton),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Parallel active drawing switcher pills (only when > 1 active)
          if (activeDrawings.length > 1) ...<Widget>[
            SizedBox(
              height: 40,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: activeDrawings.length,
                separatorBuilder: (BuildContext _, int _) =>
                    const SizedBox(width: 8),
                itemBuilder: (BuildContext context, int index) {
                  final SharedDrawing d = activeDrawings[index];
                  final bool selected = d.drawingId == featured?.drawingId;
                  return ChoiceChip(
                    selected: selected,
                    label: Text(d.resolvedTitle(c.languageCode)),
                    onSelected: (_) {
                      _stopSlideshow();
                      setState(() {
                        _selectedActiveDrawingId = d.drawingId;
                        _activeSlideIndex = d.turnCount - 1;
                      });
                    },
                  );
                },
              ),
            ),
            const SizedBox(height: 12),
          ],

          // Featured Active Drawing Card OR Empty State
          if (featured == null)
            _buildEmptyActiveCard(theme, cs, s, partnerName, isOffline)
          else
            _buildActiveDrawingCard(
              theme: theme,
              cs: cs,
              s: s,
              drawing: featured,
              slideIndex: safeSlideIndex,
              partnerName: partnerName,
              isOffline: isOffline,
            ),

          const SizedBox(height: 24),

          // Archive section: "I vecchi disegni"
          Row(
            children: <Widget>[
              Icon(
                Icons.menu_book_rounded,
                size: 18,
                color: cs.primary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  s.drawingArchiveSectionTitle,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Text(
                s.drawingArchiveSectionHint,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          if (archivedDrawings.isEmpty)
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: cs.surfaceContainer,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: cs.outlineVariant.withValues(alpha: 0.4),
                ),
              ),
              child: Text(
                s.drawingEmptyArchiveHint,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
            )
          else
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                crossAxisSpacing: 12,
                mainAxisSpacing: 12,
                childAspectRatio: 0.80,
              ),
              itemCount: archivedDrawings.length,
              itemBuilder: (BuildContext context, int index) {
                final SharedDrawing d = archivedDrawings[index];
                return _ArchiveGridTile(
                  controller: c,
                  drawing: d,
                  s: s,
                  partnerName: partnerName,
                  onTap: () => _openArchiveReplay(d, s, partnerName),
                );
              },
            ),
        ],
      ),
    );
  }

  Widget _buildEmptyActiveCard(
    ThemeData theme,
    ColorScheme cs,
    DeepSkyStrings s,
    String partnerName,
    bool isOffline,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 20),
      decoration: BoxDecoration(
        color: cs.surfaceContainer,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: cs.primary.withValues(alpha: 0.25)),
      ),
      child: Column(
        children: <Widget>[
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: cs.primary.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: cs.primary.withValues(alpha: 0.35)),
            ),
            child: Icon(Icons.gesture_rounded, size: 28, color: cs.primary),
          ),
          const SizedBox(height: 12),
          Text(
            s.drawingEmptyActiveTitle,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            s.drawingEmptyActiveSubtitle(partnerName),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: cs.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: isOffline ? null : () => _openBoard(),
            icon: const Icon(Icons.brush_rounded, size: 18),
            label: Text(s.drawingEmptyActiveCta),
          ),
        ],
      ),
    );
  }

  Widget _buildActiveDrawingCard({
    required ThemeData theme,
    required ColorScheme cs,
    required DeepSkyStrings s,
    required SharedDrawing drawing,
    required int slideIndex,
    required String partnerName,
    required bool isOffline,
  }) {
    final DrawingTurn currentTurn = drawing.turns[slideIndex];
    final String turnAuthor = currentTurn.isFromLocalUser
        ? s.drawingYouLabel
        : partnerName;
    final String authorInitial = turnAuthor.characters.first.toUpperCase();

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cs.surfaceContainer,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: cs.primary.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          // Top meta row: turn badge, title, Turn K / N pill, overflow menu
          Row(
            children: <Widget>[
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: drawing.isMyTurn
                      ? const Color(0x33FBBF24)
                      : cs.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: drawing.isMyTurn
                        ? const Color(0x80FBBF24)
                        : cs.outlineVariant,
                  ),
                ),
                child: Text(
                  drawing.isMyTurn
                      ? s.drawingYourTurnBadge
                      : s.drawingWaitingBadge(partnerName),
                  style: theme.textTheme.labelSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: drawing.isMyTurn
                        ? const Color(0xFFFDE68A)
                        : cs.onSurfaceVariant,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  drawing.resolvedTitle(widget.controller.languageCode),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: cs.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: cs.primary.withValues(alpha: 0.25),
                  ),
                ),
                child: Text(
                  s.drawingTurnFraction(slideIndex + 1, drawing.turnCount),
                  style: theme.textTheme.labelSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              PopupMenuButton<String>(
                tooltip: MaterialLocalizations.of(context).showMenuTooltip,
                onSelected: (String value) {
                  if (value == 'archive') {
                    unawaited(
                      widget.controller.setDrawingArchived(
                        drawing,
                        archived: true,
                      ),
                    );
                  } else if (value == 'delete') {
                    unawaited(_confirmDelete(drawing, s));
                  }
                },
                itemBuilder: (BuildContext _) => <PopupMenuEntry<String>>[
                  PopupMenuItem<String>(
                    value: 'archive',
                    enabled: !isOffline,
                    child: Text(s.drawingArchiveAction),
                  ),
                  PopupMenuItem<String>(
                    value: 'delete',
                    enabled: !isOffline,
                    child: Text(s.drawingDeleteAction),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Dot-grid slideshow stage (always dark midnight per `V-06`)
          ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: AspectRatio(
              aspectRatio: 1.08,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: DrawingBoardPage.canvasMidnight,
                  border: Border.all(color: const Color(0x33FFAFD3)),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Stack(
                  children: <Widget>[
                    const Positioned.fill(
                      child: CustomPaint(painter: _DotGridPainter()),
                    ),
                    Positioned.fill(
                      child: _DrawingTurnsStack(
                        controller: widget.controller,
                        turns: drawing.turns.sublist(0, slideIndex + 1),
                      ),
                    ),
                    Positioned(
                      left: 10,
                      right: 10,
                      bottom: 10,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xD9190F24),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: const Color(0x2EFFFFFF)),
                        ),
                        child: Row(
                          children: <Widget>[
                            CircleAvatar(
                              radius: 12,
                              backgroundColor: const Color(0x33F472B6),
                              child: Text(
                                authorInitial,
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFFFDA4AF),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                currentTurn.note?.isNotEmpty == true
                                    ? '$turnAuthor: “${currentTurn.note}”'
                                    : '$turnAuthor · ${s.drawingTurnNumber(slideIndex + 1)}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: Color(0xFFFFF1F2),
                                ),
                              ),
                            ),
                            _StageControlButton(
                              key: const ValueKey<String>('slideshow-prev'),
                              icon: Icons.chevron_left_rounded,
                              onTap: drawing.turnCount <= 1
                                  ? null
                                  : () {
                                      _stopSlideshow();
                                      setState(() {
                                        _activeSlideIndex =
                                            (slideIndex - 1 + drawing.turnCount) %
                                            drawing.turnCount;
                                      });
                                    },
                            ),
                            const SizedBox(width: 4),
                            _StageControlButton(
                              key: const ValueKey<String>('slideshow-play'),
                              icon: _isPlaying
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                              highlighted: true,
                              onTap: drawing.turnCount <= 1
                                  ? null
                                  : () => _toggleSlideshow(drawing),
                            ),
                            const SizedBox(width: 4),
                            _StageControlButton(
                              key: const ValueKey<String>('slideshow-next'),
                              icon: Icons.chevron_right_rounded,
                              onTap: drawing.turnCount <= 1
                                  ? null
                                  : () {
                                      _stopSlideshow();
                                      setState(() {
                                        _activeSlideIndex =
                                            (slideIndex + 1) % drawing.turnCount;
                                      });
                                    },
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),

          // Scrollable turn stepper pills
          SizedBox(
            height: 36,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: drawing.turnCount,
              separatorBuilder: (BuildContext _, int _) =>
                  const SizedBox(width: 8),
              itemBuilder: (BuildContext context, int index) {
                final DrawingTurn t = drawing.turns[index];
                final bool selected = index == slideIndex;
                final String label = t.isFromLocalUser
                    ? '${index + 1} · ${s.drawingYouLabel}'
                    : '${index + 1} · $partnerName';
                return ChoiceChip(
                  selected: selected,
                  label: Text(label),
                  onSelected: (_) {
                    _stopSlideshow();
                    setState(() => _activeSlideIndex = index);
                  },
                );
              },
            ),
          ),
          const SizedBox(height: 12),

          // Primary CTA: "Aggiungi il tuo tratto (Turno N+1)"
          FilledButton.icon(
            key: const ValueKey<String>('drawing-add-turn-button'),
            onPressed: isOffline
                ? null
                : () => _openBoard(existingDrawing: drawing),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(50),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            icon: const Icon(Icons.brush_rounded, size: 18),
            label: Text(s.drawingAddTurnCta(drawing.turnCount + 1)),
          ),
        ],
      ),
    );
  }
}

class _ArchiveGridTile extends StatelessWidget {
  const _ArchiveGridTile({
    required this.controller,
    required this.drawing,
    required this.s,
    required this.partnerName,
    required this.onTap,
  });

  final DeepSkyController controller;
  final SharedDrawing drawing;
  final DeepSkyStrings s;
  final String partnerName;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme cs = theme.colorScheme;
    final DateTime localDate = drawing.updatedAtUtc.toLocal();
    final String dateLabel = '${localDate.day}/${localDate.month}';

    return Material(
      color: cs.surfaceContainer,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: DecoratedBox(
                    decoration: const BoxDecoration(
                      color: DrawingBoardPage.canvasMidnight,
                    ),
                    child: Stack(
                      children: <Widget>[
                        const Positioned.fill(
                          child: CustomPaint(painter: _DotGridPainter()),
                        ),
                        Positioned.fill(
                          child: _DrawingTurnsStack(
                            controller: controller,
                            turns: drawing.turns,
                          ),
                        ),
                        Positioned(
                          top: 6,
                          right: 6,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xCC190F24),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: const Color(0x33FFFFFF),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                const Icon(
                                  Icons.play_arrow_rounded,
                                  size: 12,
                                  color: Color(0xFFFDE68A),
                                ),
                                const SizedBox(width: 2),
                                Text(
                                  s.drawingTurnsCountPill(drawing.turnCount),
                                  style: const TextStyle(
                                    fontSize: 10,
                                    color: Color(0xFFFFF1F2),
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                drawing.resolvedTitle(controller.languageCode),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                '$dateLabel · $partnerName & ${s.drawingYouLabel}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ArchiveReplaySheet extends StatefulWidget {
  const _ArchiveReplaySheet({
    required this.controller,
    required this.drawing,
    required this.partnerName,
    required this.onUnarchive,
    required this.onDelete,
  });

  final DeepSkyController controller;
  final SharedDrawing drawing;
  final String partnerName;
  final VoidCallback onUnarchive;
  final VoidCallback onDelete;

  @override
  State<_ArchiveReplaySheet> createState() => _ArchiveReplaySheetState();
}

class _ArchiveReplaySheetState extends State<_ArchiveReplaySheet> {
  int _index = 0;
  bool _playing = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _index = widget.drawing.turnCount > 0 ? widget.drawing.turnCount - 1 : 0;
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _togglePlay() {
    if (widget.drawing.turnCount <= 1) {
      return;
    }
    if (_playing) {
      _timer?.cancel();
      setState(() => _playing = false);
      return;
    }
    setState(() => _playing = true);
    _timer = Timer.periodic(const Duration(milliseconds: 1400), (_) {
      if (!mounted) return;
      setState(() {
        _index = (_index + 1) % widget.drawing.turnCount;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final DeepSkyStrings s = DeepSkyStrings(widget.controller.languageCode);
    final ThemeData theme = Theme.of(context);
    final DrawingTurn turn = widget.drawing.turns[_index];
    final String author = turn.isFromLocalUser
        ? s.drawingYouLabel
        : widget.partnerName;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              widget.drawing.resolvedTitle(widget.controller.languageCode),
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 12),
            AspectRatio(
              aspectRatio: 1,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: DecoratedBox(
                  decoration: const BoxDecoration(
                    color: DrawingBoardPage.canvasMidnight,
                  ),
                  child: Stack(
                    children: <Widget>[
                      const Positioned.fill(
                        child: CustomPaint(painter: _DotGridPainter()),
                      ),
                      Positioned.fill(
                        child: _DrawingTurnsStack(
                          controller: widget.controller,
                          turns: widget.drawing.turns.sublist(0, _index + 1),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              turn.note?.isNotEmpty == true
                  ? '$author: “${turn.note}”'
                  : '$author · ${s.drawingTurnFraction(_index + 1, widget.drawing.turnCount)}',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                IconButton(
                  onPressed: () {
                    _timer?.cancel();
                    setState(() {
                      _playing = false;
                      _index =
                          (_index - 1 + widget.drawing.turnCount) %
                          widget.drawing.turnCount;
                    });
                  },
                  icon: const Icon(Icons.chevron_left_rounded),
                ),
                FilledButton.tonalIcon(
                  onPressed: _togglePlay,
                  icon: Icon(
                    _playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  ),
                  label: Text(
                    s.drawingTurnFraction(_index + 1, widget.drawing.turnCount),
                  ),
                ),
                IconButton(
                  onPressed: () {
                    _timer?.cancel();
                    setState(() {
                      _playing = false;
                      _index = (_index + 1) % widget.drawing.turnCount;
                    });
                  },
                  icon: const Icon(Icons.chevron_right_rounded),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: <Widget>[
                Expanded(
                  child: OutlinedButton(
                    onPressed: widget.controller.isOffline
                        ? null
                        : widget.onUnarchive,
                    child: Text(s.drawingUnarchiveAction),
                  ),
                ),
                const SizedBox(width: 10),
                TextButton(
                  onPressed: widget.controller.isOffline
                      ? null
                      : widget.onDelete,
                  child: Text(s.drawingDeleteAction),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _StageControlButton extends StatelessWidget {
  const _StageControlButton({
    super.key,
    required this.icon,
    required this.onTap,
    this.highlighted = false,
  });

  final IconData icon;
  final VoidCallback? onTap;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: onTap,
      child: Container(
        width: 32,
        height: 32,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: highlighted
              ? const Color(0x40F472B6)
              : const Color(0x26FFFFFF),
          border: Border.all(
            color: highlighted
                ? const Color(0x99FFAFD3)
                : const Color(0x26FFFFFF),
          ),
        ),
        child: Icon(icon, size: 18, color: const Color(0xFFFFF1F2)),
      ),
    );
  }
}

class _DotGridPainter extends CustomPainter {
  const _DotGridPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()..color = const Color(0x22FFF1F2);
    const double step = 16.0;
    for (double y = step / 2; y < size.height; y += step) {
      for (double x = step / 2; x < size.width; x += step) {
        canvas.drawCircle(Offset(x, y), 1.0, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DotGridPainter oldDelegate) => false;
}

class _DrawingTurnsStack extends StatelessWidget {
  const _DrawingTurnsStack({
    required this.controller,
    required this.turns,
  });

  final DeepSkyController controller;
  final List<DrawingTurn> turns;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        for (final DrawingTurn turn in turns)
          _TurnLayerImage(
            key: ValueKey<String>('turn-layer-${turn.turnId}'),
            controller: controller,
            turn: turn,
          ),
      ],
    );
  }
}

class _TurnLayerImage extends StatefulWidget {
  const _TurnLayerImage({
    super.key,
    required this.controller,
    required this.turn,
  });

  final DeepSkyController controller;
  final DrawingTurn turn;

  @override
  State<_TurnLayerImage> createState() => _TurnLayerImageState();
}

class _TurnLayerImageState extends State<_TurnLayerImage> {
  Uint8List? _bytes;

  @override
  void initState() {
    super.initState();
    _bytes = widget.controller.peekDrawingTurnBytes(widget.turn.layerBlob);
    if (_bytes == null) {
      unawaited(_load());
    }
  }

  Future<void> _load() async {
    final Uint8List? loaded = await widget.controller.loadDrawingTurnBytes(
      widget.turn.layerBlob,
    );
    if (mounted && loaded != null) {
      setState(() => _bytes = loaded);
    }
  }

  @override
  Widget build(BuildContext context) {
    final Uint8List? bytes = _bytes;
    if (bytes == null || bytes.isEmpty) {
      return const SizedBox.shrink();
    }
    return Image.memory(
      bytes,
      fit: BoxFit.contain,
      gaplessPlayback: true,
      cacheWidth: 640,
    );
  }
}
