import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:deep_sky/domain/drawing/drawing_models.dart';
import 'package:deep_sky/presentation/deep_sky_controller.dart';
import 'package:deep_sky/presentation/l10n/deep_sky_strings.dart';
import 'package:deep_sky/presentation/theme/deep_sky_theme.dart';
import 'package:material_ui/material_ui.dart';

/// Active drawing tool in [DrawingBoardPage] (`S6-D02`, `docs/design/S3-6/drawing-board/`).
enum DrawingTool { hand, brush, eraser, bucket, text }

sealed class _TurnOp {
  const _TurnOp();
}

class _StrokeOp extends _TurnOp {
  _StrokeOp({
    required this.points,
    required this.color,
    required this.strokeWidth,
    required this.isEraser,
  });

  final List<Offset> points;
  final Color color;
  final double strokeWidth;
  final bool isEraser;
}

class _FillTintOp extends _TurnOp {
  const _FillTintOp(this.color);
  final Color color;
}

class _TextStickerOp extends _TurnOp {
  _TextStickerOp({
    required this.text,
    required this.color,
    required this.position,
    required this.fontSize,
  });

  final String text;
  final Color color;
  Offset position;
  final double fontSize;
}

class _PhotoStickerOp extends _TurnOp {
  _PhotoStickerOp({
    required this.image,
    required this.center,
    required this.size,
  });

  final ui.Image image;
  Offset center;
  final Size size;
}

/// Interactive turn-based drawing workspace (`F-05`, `F-15`, `S6-D02`, `ADR-0016`).
///
/// The `1:1` dot-grid canvas remains dark midnight (`#13091e`) across both Light
/// and Dark app themes so white and pastel strokes remain crisp on every device
/// and float cleanly on dark cardless widgets. Surrounding UI chrome follows the
/// active `Intimate Sanctuary` theme (`V-06`, `V-07`).
class DrawingBoardPage extends StatefulWidget {
  const DrawingBoardPage({
    super.key,
    required this.controller,
    required this.partnerLabel,
    this.existingDrawing,
  });

  final DeepSkyController controller;
  final String partnerLabel;
  final SharedDrawing? existingDrawing;

  static const Color canvasMidnight = Color(0xFF13091E);
  static const List<Color> pastelPalette = <Color>[
    Color(0xFFF472B6), // blush-core
    Color(0xFFFDE68A), // lantern-amber-soft
    Color(0xFFFFF1F2), // blush-mist
    Color(0xFFFDA4AF), // blush-petal
  ];
  static const List<double> strokeWidths = <double>[3.5, 6.5, 12.0];

  @override
  State<DrawingBoardPage> createState() => _DrawingBoardPageState();
}

class _DrawingBoardPageState extends State<DrawingBoardPage> {
  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _noteController = TextEditingController();
  final TextEditingController _textStickerController = TextEditingController();

  final List<_TurnOp> _ops = <_TurnOp>[];
  final List<ui.Image> _priorTurnImages = <ui.Image>[];
  final List<ui.Image> _ownedStickerImages = <ui.Image>[];
  final TransformationController _transformController =
      TransformationController();

  Color _currentColor = DrawingBoardPage.pastelPalette.first;
  bool _isCustomRgbColor = false;
  double _currentStrokeWidth = DrawingBoardPage.strokeWidths[1];
  DrawingTool _currentTool = DrawingTool.brush;

  _StrokeOp? _activeStroke;
  _TurnOp? _draggingSticker;
  Offset? _lastDragNorm;

  bool _loadingPriorTurns = false;
  bool _sending = false;
  bool _showCanvasHint = true;
  double _canvasLogicalSize = 320;
  String? _toastMessage;
  Timer? _toastTimer;

  bool get _hasUnsentContent => _ops.isNotEmpty || _activeStroke != null;
  int get _nextTurnNumber => (widget.existingDrawing?.turnCount ?? 0) + 1;
  bool get _isOverDrawing => widget.existingDrawing != null;

  @override
  void initState() {
    super.initState();
    if (_isOverDrawing) {
      unawaited(_loadPriorTurnImages());
    }
  }

  @override
  void dispose() {
    _toastTimer?.cancel();
    _titleController.dispose();
    _noteController.dispose();
    _textStickerController.dispose();
    _transformController.dispose();
    for (final ui.Image img in _priorTurnImages) {
      img.dispose();
    }
    for (final ui.Image img in _ownedStickerImages) {
      img.dispose();
    }
    super.dispose();
  }

  Future<void> _loadPriorTurnImages() async {
    final SharedDrawing? drawing = widget.existingDrawing;
    if (drawing == null || drawing.turns.isEmpty) {
      return;
    }
    setState(() => _loadingPriorTurns = true);
    final List<ui.Image> decoded = <ui.Image>[];
    for (final DrawingTurn turn in drawing.turns) {
      try {
        final Uint8List? bytes = await widget.controller.loadDrawingTurnBytes(
          turn.layerBlob,
        );
        if (bytes == null || bytes.isEmpty) {
          continue;
        }
        final ui.Codec codec = await ui.instantiateImageCodec(
          bytes,
          targetWidth: SharedDrawing.canvasPixelSize,
          targetHeight: SharedDrawing.canvasPixelSize,
        );
        final ui.FrameInfo frame = await codec.getNextFrame();
        decoded.add(frame.image);
        codec.dispose();
      } catch (_) {
        // Skip unreadable layers gracefully.
      }
    }
    if (!mounted) {
      for (final ui.Image img in decoded) {
        img.dispose();
      }
      return;
    }
    setState(() {
      _priorTurnImages.addAll(decoded);
      _loadingPriorTurns = false;
    });
  }

  void _showToast(String message) {
    _toastTimer?.cancel();
    if (!mounted) {
      return;
    }
    setState(() => _toastMessage = message);
    _toastTimer = Timer(const Duration(milliseconds: 2200), () {
      if (mounted) {
        setState(() => _toastMessage = null);
      }
    });
  }

  Offset _toNormalized(Offset localPosition) {
    final double size = math.max(_canvasLogicalSize, 1.0);
    return Offset(
      (localPosition.dx / size).clamp(0.0, 1.0),
      (localPosition.dy / size).clamp(0.0, 1.0),
    );
  }

  _TurnOp? _hitTestSticker(Offset normPos) {
    for (int i = _ops.length - 1; i >= 0; i--) {
      final _TurnOp op = _ops[i];
      if (op is _PhotoStickerOp) {
        final double halfW = op.size.width / 2.0;
        final double halfH = op.size.height / 2.0;
        final Rect rect = Rect.fromLTRB(
          op.center.dx - halfW,
          op.center.dy - halfH,
          op.center.dx + halfW,
          op.center.dy + halfH,
        );
        if (rect.contains(normPos)) {
          return op;
        }
      } else if (op is _TextStickerOp) {
        final double dx = (normPos.dx - op.position.dx).abs();
        final double dy = (normPos.dy - op.position.dy).abs();
        if (dx <= 0.16 && dy <= 0.08) {
          return op;
        }
      }
    }
    return null;
  }

  void _handlePointerDown(PointerDownEvent event, DeepSkyStrings s) {
    final Offset norm = _toNormalized(event.localPosition);
    if (_currentTool == DrawingTool.hand) {
      final _TurnOp? hit = _hitTestSticker(norm);
      if (hit != null) {
        _draggingSticker = hit;
        _lastDragNorm = norm;
      }
      return;
    }
    if (_currentTool == DrawingTool.bucket) {
      setState(() {
        _showCanvasHint = false;
        _ops.add(_FillTintOp(_currentColor));
      });
      _showToast(s.drawingBucketFilledToast);
      return;
    }
    if (_currentTool != DrawingTool.brush &&
        _currentTool != DrawingTool.eraser) {
      return;
    }
    setState(() {
      _showCanvasHint = false;
      _activeStroke = _StrokeOp(
        points: <Offset>[norm],
        color: _currentColor,
        strokeWidth: _currentTool == DrawingTool.eraser
            ? _currentStrokeWidth * 2.2
            : _currentStrokeWidth,
        isEraser: _currentTool == DrawingTool.eraser,
      );
    });
  }

  void _handlePointerMove(PointerMoveEvent event) {
    final Offset norm = _toNormalized(event.localPosition);
    if (_currentTool == DrawingTool.hand &&
        _draggingSticker != null &&
        _lastDragNorm != null) {
      final Offset delta = norm - _lastDragNorm!;
      _lastDragNorm = norm;
      setState(() {
        final _TurnOp? target = _draggingSticker;
        if (target is _TextStickerOp) {
          target.position = Offset(
            (target.position.dx + delta.dx).clamp(0.05, 0.95),
            (target.position.dy + delta.dy).clamp(0.05, 0.95),
          );
        } else if (target is _PhotoStickerOp) {
          target.center = Offset(
            (target.center.dx + delta.dx).clamp(0.08, 0.92),
            (target.center.dy + delta.dy).clamp(0.08, 0.92),
          );
        }
      });
      return;
    }
    final _StrokeOp? stroke = _activeStroke;
    if (stroke == null) {
      return;
    }
    final Offset last = stroke.points.last;
    if ((norm - last).distance >= 0.002) {
      setState(() {
        stroke.points.add(norm);
      });
    }
  }

  void _handlePointerUp() {
    if (_draggingSticker != null) {
      _draggingSticker = null;
      _lastDragNorm = null;
      return;
    }
    final _StrokeOp? stroke = _activeStroke;
    if (stroke == null) {
      return;
    }
    setState(() {
      _ops.add(stroke);
      _activeStroke = null;
    });
  }

  void _undoLastOp() {
    if (_ops.isEmpty) {
      return;
    }
    setState(() {
      _ops.removeLast();
    });
  }

  void _clearCurrentTurn(DeepSkyStrings s) {
    if (_ops.isEmpty && _activeStroke == null) {
      return;
    }
    setState(() {
      _ops.clear();
      _activeStroke = null;
    });
    _showToast(s.drawingClearedToast);
  }

  void _stampTextSticker(DeepSkyStrings s) {
    final String value = _textStickerController.text.trim();
    if (value.isEmpty) {
      return;
    }
    final double offsetJitter = ((_ops.length % 5) - 2) * 0.04;
    setState(() {
      _showCanvasHint = false;
      _ops.add(
        _TextStickerOp(
          text: value.length > 24 ? value.substring(0, 24) : value,
          color: _currentColor,
          position: Offset(0.5 + offsetJitter, 0.5 + offsetJitter * 0.7),
          fontSize: 0.072,
        ),
      );
      _textStickerController.clear();
      _currentTool = DrawingTool.hand;
    });
    _showToast(s.drawingStickerAddedToast);
  }

  Future<void> _pickPhotoSticker(DeepSkyStrings s) async {
    try {
      final Uint8List? pngBytes = await widget.controller
          .pickDrawingPhotoSticker();
      if (pngBytes == null || pngBytes.isEmpty) {
        return;
      }
      final ui.Codec codec = await ui.instantiateImageCodec(
        pngBytes,
        targetWidth: SharedDrawing.maxPhotoStickerSize,
        targetHeight: SharedDrawing.maxPhotoStickerSize,
      );
      final ui.FrameInfo frame = await codec.getNextFrame();
      final ui.Image image = frame.image;
      codec.dispose();
      if (!mounted) {
        image.dispose();
        return;
      }
      const double maxFrac = 0.44;
      final double aspect = image.width / math.max(image.height, 1);
      final Size normSize = aspect >= 1.0
          ? Size(maxFrac, maxFrac / aspect)
          : Size(maxFrac * aspect, maxFrac);
      setState(() {
        _ownedStickerImages.add(image);
        _showCanvasHint = false;
        _ops.add(
          _PhotoStickerOp(
            image: image,
            center: const Offset(0.5, 0.5),
            size: normSize,
          ),
        );
        _currentTool = DrawingTool.hand;
      });
      _showToast(s.drawingPhotoAddedToast);
    } catch (_) {
      _showToast(s.drawingPhotoInvalidError);
    }
  }

  Future<void> _openRgbPicker(DeepSkyStrings s) async {
    int r = (_currentColor.r * 255).round();
    int g = (_currentColor.g * 255).round();
    int b = (_currentColor.b * 255).round();
    final Color? picked = await showDialog<Color>(
      context: context,
      builder: (BuildContext ctx) {
        return StatefulBuilder(
          builder: (BuildContext ctx, StateSetter setLocalState) {
            final Color preview = Color.fromARGB(255, r, g, b);
            return AlertDialog(
              title: Text(s.drawingRgbPickerTitle),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Container(
                    width: double.infinity,
                    height: 44,
                    decoration: BoxDecoration(
                      color: preview,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: Theme.of(ctx).colorScheme.outlineVariant,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  _RgbSliderRow(
                    label: 'R',
                    value: r,
                    activeColor: const Color(0xFFFB7185),
                    onChanged: (int v) => setLocalState(() => r = v),
                  ),
                  _RgbSliderRow(
                    label: 'G',
                    value: g,
                    activeColor: const Color(0xFF34D399),
                    onChanged: (int v) => setLocalState(() => g = v),
                  ),
                  _RgbSliderRow(
                    label: 'B',
                    value: b,
                    activeColor: const Color(0xFF60A5FA),
                    onChanged: (int v) => setLocalState(() => b = v),
                  ),
                ],
              ),
              actions: <Widget>[
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: Text(s.drawingStayButton),
                ),
                FilledButton(
                  onPressed: () => Navigator.of(ctx).pop(preview),
                  child: Text(s.drawingInsertTextButton),
                ),
              ],
            );
          },
        );
      },
    );
    if (picked != null && mounted) {
      setState(() {
        _currentColor = picked;
        _isCustomRgbColor = true;
      });
    }
  }

  Future<Uint8List> _exportCurrentTurnPng() async {
    const int pixelSize = SharedDrawing.canvasPixelSize;
    final ui.PictureRecorder recorder = ui.PictureRecorder();
    final Canvas canvas = Canvas(
      recorder,
      Rect.fromLTWH(0, 0, pixelSize.toDouble(), pixelSize.toDouble()),
    );
    _paintTurnOps(
      canvas: canvas,
      canvasSize: pixelSize.toDouble(),
      ops: _ops,
      activeStroke: null,
    );
    final ui.Picture picture = recorder.endRecording();
    final ui.Image image = await picture.toImage(pixelSize, pixelSize);
    final ByteData? byteData = await image.toByteData(
      format: ui.ImageByteFormat.png,
    );
    image.dispose();
    picture.dispose();
    if (byteData == null) {
      throw StateError('Failed to encode drawing layer PNG.');
    }
    return byteData.buffer.asUint8List();
  }

  Future<void> _sendTurn(DeepSkyStrings s) async {
    if (_sending || widget.controller.isOffline) {
      return;
    }
    if (_ops.isEmpty) {
      _showToast(s.drawingEmptyCanvasError);
      return;
    }
    setState(() => _sending = true);
    try {
      final Uint8List pngBytes = await _exportCurrentTurnPng();
      await widget.controller.submitDrawingTurn(
        existingDrawingId: widget.existingDrawing?.drawingId,
        layerPngBytes: pngBytes,
        nextTurnIndex: _nextTurnNumber,
        title: _isOverDrawing ? null : _titleController.text,
        note: _noteController.text,
      );
      if (!mounted) {
        return;
      }
      Navigator.of(context).pop(true);
    } catch (_) {
      if (mounted) {
        _showToast(
          widget.controller.errorNotice ?? s.drawingEmptyCanvasError,
        );
      }
    } finally {
      if (mounted) {
        setState(() => _sending = false);
      }
    }
  }

  Future<bool> _confirmLeaveIfDirty(DeepSkyStrings s) async {
    if (!_hasUnsentContent || _sending) {
      return true;
    }
    final bool? leave = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: Text(s.drawingUnsavedTitle),
        content: Text(s.drawingUnsavedBody),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(s.drawingStayButton),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(s.drawingDiscardButton),
          ),
        ],
      ),
    );
    return leave ?? false;
  }

  static void _paintTurnOps({
    required Canvas canvas,
    required double canvasSize,
    required List<_TurnOp> ops,
    required _StrokeOp? activeStroke,
  }) {
    final Rect bounds = Rect.fromLTWH(0, 0, canvasSize, canvasSize);
    canvas.saveLayer(bounds, Paint());

    // Gentle translucent tint layers (`Riempi`) sit behind strokes.
    for (final _TurnOp op in ops) {
      if (op is _FillTintOp) {
        canvas.drawRect(
          bounds,
          Paint()..color = op.color.withValues(alpha: 0.22),
        );
      }
    }

    final double strokeScale = canvasSize / 340.0;
    void drawStroke(_StrokeOp stroke) {
      if (stroke.points.isEmpty) {
        return;
      }
      final Paint paint = Paint()
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke.strokeWidth * strokeScale;
      if (stroke.isEraser) {
        paint.blendMode = BlendMode.clear;
        paint.color = const Color(0x00000000);
      } else {
        paint.color = stroke.color;
      }
      if (stroke.points.length == 1) {
        final Offset p = stroke.points.first * canvasSize;
        canvas.drawCircle(
          p,
          paint.strokeWidth / 2.0,
          Paint()
            ..color = paint.color
            ..blendMode = paint.blendMode,
        );
        return;
      }
      final Path path = Path();
      final Offset first = stroke.points.first * canvasSize;
      path.moveTo(first.dx, first.dy);
      for (int i = 1; i < stroke.points.length - 1; i++) {
        final Offset p0 = stroke.points[i] * canvasSize;
        final Offset p1 = stroke.points[i + 1] * canvasSize;
        final Offset mid = Offset((p0.dx + p1.dx) / 2.0, (p0.dy + p1.dy) / 2.0);
        path.quadraticBezierTo(p0.dx, p0.dy, mid.dx, mid.dy);
      }
      final Offset last = stroke.points.last * canvasSize;
      path.lineTo(last.dx, last.dy);
      canvas.drawPath(path, paint);
    }

    for (final _TurnOp op in ops) {
      if (op is _StrokeOp) {
        drawStroke(op);
      } else if (op is _PhotoStickerOp) {
        final Rect rect = Rect.fromCenter(
          center: op.center * canvasSize,
          width: op.size.width * canvasSize,
          height: op.size.height * canvasSize,
        );
        final RRect rrect = RRect.fromRectAndRadius(
          rect,
          Radius.circular(math.min(18.0 * strokeScale, rect.shortestSide * 0.1)),
        );
        canvas.save();
        canvas.clipRRect(rrect);
        paintImage(
          canvas: canvas,
          rect: rect,
          image: op.image,
          fit: BoxFit.cover,
        );
        canvas.restore();
        canvas.drawRRect(
          rrect,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = math.max(2.0, canvasSize * 0.004)
            ..color = const Color(0x8CFFAFD3),
        );
      } else if (op is _TextStickerOp) {
        final TextPainter painter = TextPainter(
          text: TextSpan(
            text: op.text,
            style: TextStyle(
              color: op.color,
              fontSize: op.fontSize * canvasSize,
              fontWeight: FontWeight.w700,
              fontFamily: DeepSkyTheme.displayFontFamily,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        final Offset topLeft =
            op.position * canvasSize -
            Offset(painter.width / 2.0, painter.height / 2.0);
        painter.paint(canvas, topLeft);
      }
    }

    if (activeStroke != null) {
      drawStroke(activeStroke);
    }

    canvas.restore();
  }

  @override
  Widget build(BuildContext context) {
    final DeepSkyStrings s = DeepSkyStrings(widget.controller.languageCode);
    final ThemeData theme = Theme.of(context);
    final ColorScheme cs = theme.colorScheme;
    final bool isOffline = widget.controller.isOffline;
    final bool isMyTurn = widget.existingDrawing?.isMyTurn ?? true;
    final String partnerName = widget.partnerLabel.trim().isEmpty
        ? 'Partner'
        : widget.partnerLabel.trim();
    final String partnerInitial = partnerName.characters.first.toUpperCase();

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (bool didPop, Object? result) async {
        if (didPop) return;
        final bool ok = await _confirmLeaveIfDirty(s);
        if (ok && context.mounted) {
          Navigator.of(context).pop(false);
        }
      },
      child: Scaffold(
        backgroundColor: cs.surface,
        appBar: AppBar(
          backgroundColor: cs.surface,
          surfaceTintColor: Colors.transparent,
          leading: IconButton(
            tooltip: MaterialLocalizations.of(context).backButtonTooltip,
            onPressed: () async {
              final bool ok = await _confirmLeaveIfDirty(s);
              if (ok && context.mounted) {
                Navigator.of(context).pop(false);
              }
            },
            icon: const Icon(Icons.arrow_back_rounded),
          ),
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                s.drawingBoardTitle,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Container(
                    width: 6,
                    height: 6,
                    decoration: const BoxDecoration(
                      color: Color(0xFFFBBF24),
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      isMyTurn
                          ? s.drawingBoardYourTurnSubtitle
                          : s.drawingBoardAddStrokeSubtitle,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
          actions: <Widget>[
            IconButton(
              key: const ValueKey<String>('drawing-undo-button'),
              tooltip: s.drawingUndoTooltip,
              onPressed: _ops.isEmpty ? null : _undoLastOp,
              icon: const Icon(Icons.undo_rounded),
            ),
            IconButton(
              key: const ValueKey<String>('drawing-clear-button'),
              tooltip: s.drawingClearTooltip,
              onPressed: _ops.isEmpty ? null : () => _clearCurrentTurn(s),
              icon: const Icon(Icons.delete_outline_rounded),
            ),
          ],
        ),
        body: SafeArea(
          child: Stack(
            children: <Widget>[
              SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 460),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        if (isOffline)
                          Container(
                            margin: const EdgeInsets.only(bottom: 12),
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: cs.surfaceContainerHigh,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: cs.outlineVariant),
                            ),
                            child: Text(
                              s.drawingOfflineNotice,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ),
                        _buildContextHeader(
                          theme: theme,
                          cs: cs,
                          s: s,
                          partnerName: partnerName,
                          partnerInitial: partnerInitial,
                        ),
                        const SizedBox(height: 12),
                        _buildCanvasStage(s),
                        const SizedBox(height: 14),
                        _buildToolbar(theme, cs, s),
                        const SizedBox(height: 12),
                        TextField(
                          key: const ValueKey<String>('drawing-note-input'),
                          controller: _noteController,
                          maxLength: DrawingTurn.maxNoteLength,
                          decoration: InputDecoration(
                            hintText: s.drawingNoteHint,
                            counterText: '',
                            prefixIcon: const Icon(Icons.edit_note_rounded),
                            filled: true,
                            fillColor: cs.surfaceContainer,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(16),
                              borderSide: BorderSide(color: cs.outlineVariant),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          key: const ValueKey<String>('drawing-send-button'),
                          onPressed: (isOffline || _sending)
                              ? null
                              : () => _sendTurn(s),
                          style: FilledButton.styleFrom(
                            minimumSize: const Size.fromHeight(52),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                          icon: _sending
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.favorite_rounded),
                          label: Text(s.drawingSendCta(partnerName)),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (_toastMessage != null)
                Positioned(
                  bottom: 20,
                  left: 24,
                  right: 24,
                  child: Center(
                    child: Material(
                      elevation: 6,
                      borderRadius: BorderRadius.circular(999),
                      color: cs.surfaceContainerHighest,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 10,
                        ),
                        child: Text(
                          _toastMessage!,
                          style: theme.textTheme.labelMedium,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildContextHeader({
    required ThemeData theme,
    required ColorScheme cs,
    required DeepSkyStrings s,
    required String partnerName,
    required String partnerInitial,
  }) {
    if (!_isOverDrawing) {
      return TextField(
        key: const ValueKey<String>('drawing-title-input'),
        controller: _titleController,
        maxLength: SharedDrawing.maxTitleLength,
        decoration: InputDecoration(
          hintText: s.drawingTitleInputHint,
          counterText: '',
          prefixIcon: const Icon(Icons.auto_awesome_rounded),
          suffixIcon: Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Align(
              widthFactor: 1,
              alignment: Alignment.centerRight,
              child: Chip(
                label: Text(s.drawingTurnNumber(1)),
                visualDensity: VisualDensity.compact,
              ),
            ),
          ),
          filled: true,
          fillColor: cs.surfaceContainer,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: BorderSide(color: cs.outlineVariant),
          ),
        ),
      );
    }

    final SharedDrawing drawing = widget.existingDrawing!;
    final DrawingTurn? last = drawing.latestTurn;
    final String summary = last == null
        ? s.drawingPartnerStartedSubtitle(partnerName)
        : last.isFromLocalUser
        ? drawing.resolvedTitle(widget.controller.languageCode)
        : drawing.turnCount == 1
        ? s.drawingPartnerStartedSubtitle(partnerName)
        : s.drawingPartnerAddedTurnSubtitle(partnerName);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: cs.surfaceContainer,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: cs.primary.withValues(alpha: 0.25)),
      ),
      child: Row(
        children: <Widget>[
          CircleAvatar(
            radius: 16,
            backgroundColor: cs.primary.withValues(alpha: 0.2),
            child: Text(
              last?.isFromLocalUser == true
                  ? s.drawingYouLabel.characters.first.toUpperCase()
                  : partnerInitial,
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w700,
                color: cs.primary,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  summary,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (last?.note != null && last!.note!.isNotEmpty)
                  Text(
                    last.note!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: cs.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: cs.primary.withValues(alpha: 0.28)),
            ),
            child: Text(
              s.drawingTurnNumber(_nextTurnNumber),
              style: theme.textTheme.labelSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCanvasStage(DeepSkyStrings s) {
    return AspectRatio(
      aspectRatio: 1,
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          _canvasLogicalSize = constraints.maxWidth;
          return ClipRRect(
            borderRadius: BorderRadius.circular(24),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: DrawingBoardPage.canvasMidnight,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(
                  color: const Color(0x4DFFAFD3),
                  width: 1.2,
                ),
              ),
              child: Stack(
                children: <Widget>[
                  InteractiveViewer(
                    transformationController: _transformController,
                    panEnabled: _currentTool == DrawingTool.hand,
                    scaleEnabled: _currentTool == DrawingTool.hand,
                    minScale: 1.0,
                    maxScale: 3.0,
                    child: Listener(
                      behavior: HitTestBehavior.opaque,
                      onPointerDown: (PointerDownEvent e) =>
                          _handlePointerDown(e, s),
                      onPointerMove: _handlePointerMove,
                      onPointerUp: (_) => _handlePointerUp(),
                      onPointerCancel: (_) => _handlePointerUp(),
                      child: RepaintBoundary(
                        child: CustomPaint(
                          size: Size.square(constraints.maxWidth),
                          painter: _DrawingCanvasPainter(
                            priorTurnImages: _priorTurnImages,
                            ops: _ops,
                            activeStroke: _activeStroke,
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (_loadingPriorTurns)
                    const Positioned.fill(
                      child: ColoredBox(
                        color: Color(0x6613091E),
                        child: Center(child: CircularProgressIndicator()),
                      ),
                    ),
                  if (_showCanvasHint && !_loadingPriorTurns)
                    Positioned(
                      top: 12,
                      left: 12,
                      child: IgnorePointer(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xCC190F24),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: const Color(0x26FFFFFF)),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              const Icon(
                                Icons.gesture_rounded,
                                size: 14,
                                color: Color(0xFFFDE68A),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                s.drawingCanvasHint,
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: Color(0xFFD9C0C9),
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildToolbar(ThemeData theme, ColorScheme cs, DeepSkyStrings s) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: cs.surfaceContainer,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.5)),
      ),
      child: Column(
        children: <Widget>[
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: <Widget>[
              Wrap(
                spacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  for (final Color swatch in DrawingBoardPage.pastelPalette)
                    Semantics(
                      button: true,
                      selected:
                          !_isCustomRgbColor && _currentColor == swatch,
                      child: InkResponse(
                        onTap: () => setState(() {
                          _currentColor = swatch;
                          _isCustomRgbColor = false;
                        }),
                        radius: 22,
                        child: Container(
                          width: 30,
                          height: 30,
                          decoration: BoxDecoration(
                            color: swatch,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color:
                                  !_isCustomRgbColor && _currentColor == swatch
                                  ? cs.onSurface
                                  : Colors.white24,
                              width:
                                  !_isCustomRgbColor && _currentColor == swatch
                                  ? 2.5
                                  : 1,
                            ),
                          ),
                        ),
                      ),
                    ),
                  Semantics(
                    button: true,
                    label: s.drawingRgbPickerTitle,
                    child: InkResponse(
                      key: const ValueKey<String>('drawing-rgb-picker'),
                      onTap: () => _openRgbPicker(s),
                      radius: 22,
                      child: Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: const SweepGradient(
                            colors: <Color>[
                              Color(0xFFF472B6),
                              Color(0xFFFBBF24),
                              Color(0xFF34D399),
                              Color(0xFF60A5FA),
                              Color(0xFFC084FC),
                              Color(0xFFF472B6),
                            ],
                          ),
                          border: Border.all(
                            color: _isCustomRgbColor
                                ? cs.onSurface
                                : Colors.transparent,
                            width: _isCustomRgbColor ? 2.5 : 0,
                          ),
                        ),
                        child: Center(
                          child: Container(
                            width: 22,
                            height: 22,
                            decoration: BoxDecoration(
                              color: _isCustomRgbColor
                                  ? _currentColor
                                  : cs.surfaceContainer,
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(Icons.palette_outlined, size: 13),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                decoration: BoxDecoration(
                  color: cs.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: cs.outlineVariant.withValues(alpha: 0.4),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    for (int i = 0; i < DrawingBoardPage.strokeWidths.length; i++)
                      InkWell(
                        borderRadius: BorderRadius.circular(999),
                        onTap: () => setState(
                          () => _currentStrokeWidth =
                              DrawingBoardPage.strokeWidths[i],
                        ),
                        child: Container(
                          width: 30,
                          height: 30,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color:
                                _currentStrokeWidth ==
                                    DrawingBoardPage.strokeWidths[i]
                                ? cs.primary.withValues(alpha: 0.22)
                                : Colors.transparent,
                          ),
                          child: Center(
                            child: Container(
                              width: (i + 1) * 4.5 + 2,
                              height: (i + 1) * 4.5 + 2,
                              decoration: BoxDecoration(
                                color: cs.onSurface,
                                shape: BoxShape.circle,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const Divider(height: 20),
          Row(
            children: <Widget>[
              _ToolButton(
                key: const ValueKey<String>('drawing-tool-hand'),
                icon: Icons.pan_tool_rounded,
                label: s.drawingToolHand,
                selected: _currentTool == DrawingTool.hand,
                onTap: () => setState(() => _currentTool = DrawingTool.hand),
              ),
              _ToolButton(
                key: const ValueKey<String>('drawing-tool-brush'),
                icon: Icons.brush_rounded,
                label: s.drawingToolBrush,
                selected: _currentTool == DrawingTool.brush,
                onTap: () => setState(() => _currentTool = DrawingTool.brush),
              ),
              _ToolButton(
                key: const ValueKey<String>('drawing-tool-eraser'),
                icon: Icons.cleaning_services_rounded,
                label: s.drawingToolEraser,
                selected: _currentTool == DrawingTool.eraser,
                onTap: () => setState(() => _currentTool = DrawingTool.eraser),
              ),
              _ToolButton(
                key: const ValueKey<String>('drawing-tool-bucket'),
                icon: Icons.format_color_fill_rounded,
                label: s.drawingToolBucket,
                selected: _currentTool == DrawingTool.bucket,
                onTap: () => setState(() => _currentTool = DrawingTool.bucket),
              ),
              _ToolButton(
                key: const ValueKey<String>('drawing-tool-text'),
                icon: Icons.title_rounded,
                label: s.drawingToolText,
                selected: _currentTool == DrawingTool.text,
                onTap: () => setState(() => _currentTool = DrawingTool.text),
              ),
              _ToolButton(
                key: const ValueKey<String>('drawing-tool-photo'),
                icon: Icons.add_photo_alternate_outlined,
                label: s.drawingToolPhoto,
                selected: false,
                onTap: () => unawaited(_pickPhotoSticker(s)),
              ),
            ],
          ),
          if (_currentTool == DrawingTool.text) ...<Widget>[
            const SizedBox(height: 10),
            Row(
              children: <Widget>[
                Expanded(
                  child: TextField(
                    key: const ValueKey<String>('drawing-text-sticker-input'),
                    controller: _textStickerController,
                    maxLength: 24,
                    onSubmitted: (_) => _stampTextSticker(s),
                    decoration: InputDecoration(
                      hintText: s.drawingTextInputHint,
                      counterText: '',
                      isDense: true,
                      filled: true,
                      fillColor: cs.surfaceContainerLow,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton.tonal(
                  onPressed: () => _stampTextSticker(s),
                  child: Text(s.drawingInsertTextButton),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _ToolButton extends StatelessWidget {
  const _ToolButton({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
            decoration: BoxDecoration(
              color: selected
                  ? cs.primary.withValues(alpha: 0.2)
                  : cs.surfaceContainerLow,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: selected
                    ? cs.primary.withValues(alpha: 0.5)
                    : cs.outlineVariant.withValues(alpha: 0.3),
              ),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Icon(
                  icon,
                  size: 18,
                  color: selected ? cs.primary : cs.onSurfaceVariant,
                ),
                const SizedBox(height: 2),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: selected ? cs.onSurface : cs.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RgbSliderRow extends StatelessWidget {
  const _RgbSliderRow({
    required this.label,
    required this.value,
    required this.activeColor,
    required this.onChanged,
  });

  final String label;
  final int value;
  final Color activeColor;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        SizedBox(width: 18, child: Text(label)),
        Expanded(
          child: Slider(
            value: value.toDouble(),
            min: 0,
            max: 255,
            activeColor: activeColor,
            onChanged: (double v) => onChanged(v.round()),
          ),
        ),
        SizedBox(width: 32, child: Text('$value', textAlign: TextAlign.end)),
      ],
    );
  }
}

class _DrawingCanvasPainter extends CustomPainter {
  const _DrawingCanvasPainter({
    required this.priorTurnImages,
    required this.ops,
    required this.activeStroke,
  });

  final List<ui.Image> priorTurnImages;
  final List<_TurnOp> ops;
  final _StrokeOp? activeStroke;

  @override
  void paint(Canvas canvas, Size size) {
    final double side = size.shortestSide;
    final Rect rect = Offset.zero & Size.square(side);

    // 1. Subtle 16px dot-grid midnight paper (`V-06`).
    final Paint dotPaint = Paint()..color = const Color(0x24FFF1F2);
    const double step = 16.0;
    for (double y = step / 2; y < side; y += step) {
      for (double x = step / 2; x < side; x += step) {
        canvas.drawCircle(Offset(x, y), 1.0, dotPaint);
      }
    }

    // 2. Read-only prior turn layers (`0..n-1`) — never affected by eraser/clear.
    for (final ui.Image img in priorTurnImages) {
      paintImage(
        canvas: canvas,
        rect: rect,
        image: img,
        fit: BoxFit.contain,
      );
    }

    // 3. Isolated local unsent turn layer.
    _DrawingBoardPageState._paintTurnOps(
      canvas: canvas,
      canvasSize: side,
      ops: ops,
      activeStroke: activeStroke,
    );
  }

  @override
  bool shouldRepaint(covariant _DrawingCanvasPainter oldDelegate) => true;
}
