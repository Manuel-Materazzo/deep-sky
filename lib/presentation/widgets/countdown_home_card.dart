import 'dart:typed_data';
import 'dart:ui';

import 'package:deep_sky/domain/countdown/countdown_models.dart';
import 'package:deep_sky/presentation/l10n/deep_sky_strings.dart';
import 'package:deep_sky/presentation/theme/deep_sky_theme.dart';
import 'package:material_ui/material_ui.dart';

/// Home floor Countdown card (empty & active states, `F-06`, `S5-D01`, `V-07`, `ADR-0007`).
class CountdownHomeCard extends StatefulWidget {
  const CountdownHomeCard({
    super.key,
    required this.countdown,
    required this.isCelebratory,
    required this.totalCountdowns,
    required this.nowUtc,
    required this.canWrite,
    required this.strings,
    required this.onTapEmpty,
    required this.onTapActive,
    required this.onTapAll,
    required this.loadCoverBytes,
    this.peekCoverBytes,
  });

  final SharedCountdown? countdown;
  final bool isCelebratory;
  final int totalCountdowns;
  final DateTime nowUtc;
  final bool canWrite;
  final DeepSkyStrings strings;
  final VoidCallback onTapEmpty;
  final ValueChanged<SharedCountdown> onTapActive;
  final VoidCallback onTapAll;
  final Future<Uint8List?> Function(EncryptedBlobRef ref) loadCoverBytes;
  final Uint8List? Function(EncryptedBlobRef? ref)? peekCoverBytes;

  @override
  State<CountdownHomeCard> createState() => _CountdownHomeCardState();
}

class _CountdownHomeCardState extends State<CountdownHomeCard> {
  String? _loadedBlobId;
  Uint8List? _coverBytes;

  @override
  void initState() {
    super.initState();
    _syncCoverPhoto();
  }

  @override
  void didUpdateWidget(covariant CountdownHomeCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.countdown?.coverBlob?.blobId !=
        widget.countdown?.coverBlob?.blobId) {
      _syncCoverPhoto();
    }
  }

  void _syncCoverPhoto() {
    final EncryptedBlobRef? ref = widget.countdown?.coverBlob;
    if (ref == null) {
      _loadedBlobId = null;
      _coverBytes = null;
      return;
    }
    final Uint8List? cached = widget.peekCoverBytes?.call(ref);
    if (cached != null) {
      _loadedBlobId = ref.blobId;
      _coverBytes = cached;
      return;
    }
    _loadedBlobId = ref.blobId;
    _coverBytes = null;
    widget.loadCoverBytes(ref).then((Uint8List? bytes) {
      if (!mounted || _loadedBlobId != ref.blobId) {
        return;
      }
      if (bytes != null) {
        setState(() {
          _coverBytes = bytes;
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final SharedCountdown? active = widget.countdown;
    if (active == null) {
      return _buildEmptyCard(context);
    }
    return _buildActiveCard(context, active);
  }

  Widget _buildEmptyCard(BuildContext context) {
    final DeepSkyTokens tokens =
        Theme.of(context).extension<DeepSkyTokens>() ?? DeepSkyTokens.dark;
    final Color onSurface = Theme.of(context).colorScheme.onSurface;
    final DeepSkyStrings s = widget.strings;
    final bool isDark = Theme.of(context).brightness == Brightness.dark;

    return Semantics(
      button: true,
      enabled: widget.canWrite,
      label: s.countdownEmptySemanticsLabel,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: const Key('home-countdown-empty-card'),
          borderRadius: BorderRadius.circular(24),
          onTap: widget.canWrite ? widget.onTapEmpty : null,
          child: CustomPaint(
            painter: _DashedRRectPainter(
              color: tokens.calmAccent.withValues(alpha: isDark ? 0.35 : 0.45),
              strokeWidth: 1.5,
              radius: 24,
              dashWidth: 6,
              dashSpace: 5,
            ),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(24),
                color: tokens.cardSurface.withValues(
                  alpha: isDark ? 0.72 : 0.88,
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Stack(
                    clipBehavior: Clip.none,
                    children: <Widget>[
                      Container(
                        width: 56,
                        height: 56,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(18),
                          color: tokens.elevatedSurface.withValues(
                            alpha: isDark ? 0.9 : 0.95,
                          ),
                          border: Border.all(
                            color: tokens.calmAccent.withValues(alpha: 0.25),
                          ),
                          boxShadow: <BoxShadow>[
                            BoxShadow(
                              color: tokens.calmAccent.withValues(alpha: 0.16),
                              blurRadius: 18,
                            ),
                          ],
                        ),
                        child: Icon(
                          Icons.calendar_today_rounded,
                          size: 24,
                          color: tokens.calmAccent,
                        ),
                      ),
                      Positioned(
                        top: -5,
                        right: -5,
                        child: Icon(
                          Icons.auto_awesome_rounded,
                          size: 18,
                          color: tokens.amberGlow,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text(
                    s.countdownEmptyTitle,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: onSurface,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    widget.canWrite
                        ? s.countdownEmptySubtitle
                        : s.moodOfflineHint,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: tokens.mutedInk),
                  ),
                  if (widget.totalCountdowns > 0) ...<Widget>[
                    const SizedBox(height: 12),
                    TextButton.icon(
                      key: const Key('home-countdown-empty-all-btn'),
                      onPressed: widget.onTapAll,
                      icon: const Icon(Icons.history_rounded, size: 16),
                      label: Text(
                        '${s.countdownPastSection} (${widget.totalCountdowns})',
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildActiveCard(BuildContext context, SharedCountdown countdown) {
    final DeepSkyTokens tokens =
        Theme.of(context).extension<DeepSkyTokens>() ?? DeepSkyTokens.dark;
    final DeepSkyStrings s = widget.strings;
    final Duration remaining = countdown.targetAtUtc.difference(widget.nowUtc);
    final String remainingText = widget.isCelebratory
        ? s.countdownCelebratoryBadge
        : s.formatCountdownRemaining(remaining);
    final Uint8List? coverBytes = _coverBytes;

    return Semantics(
      button: true,
      label: '${countdown.title}. ${countdown.location ?? ''}. $remainingText',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: const Key('home-countdown-active-card'),
          borderRadius: BorderRadius.circular(24),
          onTap: () => widget.onTapActive(countdown),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(24),
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  if (coverBytes != null)
                    Image(
                      image: ResizeImage(MemoryImage(coverBytes), width: 1280),
                      fit: BoxFit.cover,
                      gaplessPlayback: true,
                      excludeFromSemantics: true,
                    )
                  else
                    _buildGradientFallback(tokens, countdown.emoji),
                  // Subtle bottom scrim for legibility.
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: <Color>[
                          Color(0x33130D1E),
                          Colors.transparent,
                          Color(0xCC130D1E),
                        ],
                        stops: <double>[0.0, 0.4, 1.0],
                      ),
                    ),
                  ),
                  // Top row: badge + "Tutti" list pill.
                  Positioned(
                    top: 12,
                    left: 12,
                    right: 12,
                    child: Row(
                      children: <Widget>[
                        Flexible(
                          child: _FrostedPill(
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                Icon(
                                  Icons.favorite_rounded,
                                  size: 14,
                                  color: tokens.calmAccent,
                                ),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    widget.isCelebratory
                                        ? s.countdownCelebratoryBadge
                                        : s.countdownNextReunionBadge,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Semantics(
                          button: true,
                          label: s.countdownListTitle,
                          child: InkWell(
                            key: const Key('home-countdown-all-btn'),
                            borderRadius: BorderRadius.circular(999),
                            onTap: widget.onTapAll,
                            child: _FrostedPill(
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  Text(
                                    widget.totalCountdowns > 1
                                        ? '${s.countdownAllButton} (${widget.totalCountdowns})'
                                        : s.countdownAllButton,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(width: 3),
                                  const Icon(
                                    Icons.chevron_right_rounded,
                                    size: 16,
                                    color: Colors.white70,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  // Bottom frosted bar: emoji, title, optional location, live ticker pill.
                  Positioned(
                    left: 12,
                    right: 12,
                    bottom: 12,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(18),
                      child: BackdropFilter(
                        filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xB8190F24),
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.14),
                            ),
                          ),
                          child: Row(
                            children: <Widget>[
                              Text(
                                countdown.emoji,
                                style: const TextStyle(fontSize: 22),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: <Widget>[
                                    Text(
                                      countdown.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    if (countdown.location != null &&
                                        countdown.location!.isNotEmpty)
                                      Text(
                                        countdown.location!,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: Colors.white70,
                                          fontSize: 12,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.10),
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(
                                    color: widget.isCelebratory
                                        ? tokens.amberGlow.withValues(
                                            alpha: 0.6,
                                          )
                                        : Colors.white.withValues(alpha: 0.18),
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: <Widget>[
                                    Icon(
                                      widget.isCelebratory
                                          ? Icons.auto_awesome_rounded
                                          : Icons.schedule_rounded,
                                      size: 14,
                                      color: tokens.amberGlow,
                                    ),
                                    const SizedBox(width: 5),
                                    Text(
                                      remainingText,
                                      key: const Key('home-countdown-ticker'),
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildGradientFallback(DeepSkyTokens tokens, String emoji) {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            const Color(0xFF2B1B3E),
            Color.lerp(const Color(0xFF2B1B3E), tokens.calmAccent, 0.42)!,
            const Color(0xFF1F1330),
          ],
        ),
      ),
      child: Center(child: Text(emoji, style: const TextStyle(fontSize: 48))),
    );
  }
}

class _FrostedPill extends StatelessWidget {
  const _FrostedPill({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
          decoration: BoxDecoration(
            color: const Color(0x99190F24),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
          ),
          child: child,
        ),
      ),
    );
  }
}

class _DashedRRectPainter extends CustomPainter {
  const _DashedRRectPainter({
    required this.color,
    required this.strokeWidth,
    required this.radius,
    required this.dashWidth,
    required this.dashSpace,
  });

  final Color color;
  final double strokeWidth;
  final double radius;
  final double dashWidth;
  final double dashSpace;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..color = color
      ..strokeWidth = strokeWidth
      ..style = PaintingStyle.stroke;
    final RRect rrect = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(radius),
    );
    final Path path = Path()..addRRect(rrect);
    for (final PathMetric metric in path.computeMetrics()) {
      double distance = 0.0;
      while (distance < metric.length) {
        final double next = (distance + dashWidth).clamp(0.0, metric.length);
        canvas.drawPath(metric.extractPath(distance, next), paint);
        distance += dashWidth + dashSpace;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedRRectPainter oldDelegate) =>
      oldDelegate.color != color ||
      oldDelegate.strokeWidth != strokeWidth ||
      oldDelegate.radius != radius;
}
