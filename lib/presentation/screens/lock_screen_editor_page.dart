import 'package:deep_sky/domain/widget/lock_screen_layout.dart';
import 'package:deep_sky/domain/widget/widget_projection.dart';
import 'package:deep_sky/presentation/deep_sky_controller.dart';
import 'package:deep_sky/presentation/l10n/deep_sky_strings.dart';
import 'package:deep_sky/presentation/theme/deep_sky_theme.dart';
import 'package:deep_sky/presentation/widgets/lock_screen_preview_canvas.dart';
import 'package:deep_sky/scene/local_scene_view_state.dart';
import 'package:material_ui/material_ui.dart';

/// Dedicated interactive WYSIWYG editor for the opt-in `FLAG_LOCK` lock-screen
/// wallpaper widget (`F-13`, `P-07`, `S-02`, `N-07`, `V-07`, `ADR-0015`).
///
/// Lets the user choose the widget shape (`card`, `pill`, `square`, `circle`),
/// drag the widget directly in 2D on a true-to-device lock-screen preview, adjust
/// its size, switch backdrop / discreet privacy mode, and fine-tune X/Y via
/// accessible sliders.
class LockScreenEditorPage extends StatefulWidget {
  const LockScreenEditorPage({super.key, required this.controller});

  final DeepSkyController controller;

  @override
  State<LockScreenEditorPage> createState() => _LockScreenEditorPageState();
}

class _LockScreenEditorPageState extends State<LockScreenEditorPage> {
  late LockScreenCardShape _shape;
  late int _horizontalPercent;
  late int _verticalPercent;
  late int _scalePercent;
  late LockScreenBackdropMode _backdropMode;
  late bool _showFullDetails;
  late bool _countdownEnabled;
  late bool _drawingEnabled;
  late LockScreenCardShape _drawingShape;
  late int _drawingScalePercent;
  late int _drawingHorizontalPercent;
  late int _drawingVerticalPercent;
  bool _showFineTune = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final LocalSceneViewState local = widget.controller.localSceneViewState;
    final WidgetCapabilities caps = widget.controller.widgetCapabilities;
    _shape = local.lockScreenCardShape;
    _horizontalPercent = local.lockScreenHorizontalOffsetPercent;
    _verticalPercent = local.lockScreenVerticalOffsetPercent;
    _scalePercent = local.lockScreenScalePercent;
    _backdropMode = local.lockScreenBackdropMode;
    _showFullDetails = local.showFullDetailsOnLockScreen;
    _countdownEnabled = caps.lockCountdownEnabled;
    _drawingEnabled = caps.lockDrawingEnabled;
    _drawingShape = caps.drawingShape == LockScreenCardShape.cardless
        ? LockScreenCardShape.cardless
        : LockScreenCardShape.card;
    _drawingScalePercent = caps.drawingScalePercent;
    _drawingHorizontalPercent = caps.drawingHorizontalOffsetPercent;
    _drawingVerticalPercent = caps.drawingVerticalOffsetPercent;
  }

  void _resetDefaults() {
    setState(() {
      _shape = LockScreenCardShape.card;
      _horizontalPercent = LockScreenLayoutCalculator.defaultHorizontalPercent;
      _verticalPercent = LockScreenLayoutCalculator.defaultVerticalPercent;
      _scalePercent = LockScreenLayoutCalculator.defaultScalePercent;
    });
  }

  void _centerHorizontally() {
    setState(() {
      _horizontalPercent = LockScreenLayoutCalculator.defaultHorizontalPercent;
    });
  }

  Future<void> _pickPhoto() async {
    await widget.controller.pickLockScreenBasePhoto();
    if (!mounted) {
      return;
    }
    if (widget.controller.lockScreenBasePhotoPreview != null ||
        widget.controller.widgetCapabilities.hasLockScreenBasePhoto) {
      setState(() => _backdropMode = LockScreenBackdropMode.photo);
    }
  }

  Future<void> _saveAndClose() async {
    if (_saving) {
      return;
    }
    setState(() => _saving = true);
    try {
      final bool ok = await widget.controller.updateLockScreenLayout(
        backdropMode: _backdropMode,
        cardShape: _shape,
        horizontalOffsetPercent: _horizontalPercent,
        verticalOffsetPercent: _verticalPercent,
        scalePercent: _scalePercent,
        showFullDetailsOnLockScreen: _showFullDetails,
        countdownEnabled: _countdownEnabled,
        drawingEnabled: _drawingEnabled,
        drawingShape: _drawingShape,
        drawingScalePercent: _drawingScalePercent,
        drawingHorizontalOffsetPercent: _drawingHorizontalPercent,
        drawingVerticalOffsetPercent: _drawingVerticalPercent,
      );
      if (mounted && ok) {
        Navigator.of(context).pop(true);
      }
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  IconData _shapeIcon(LockScreenCardShape shape) {
    switch (shape) {
      case LockScreenCardShape.card:
        return Icons.crop_16_9_rounded;
      case LockScreenCardShape.cardless:
        return Icons.favorite_border_rounded;
      case LockScreenCardShape.pill:
        return Icons.view_stream_rounded;
      case LockScreenCardShape.square:
        return Icons.crop_square_rounded;
      case LockScreenCardShape.circle:
        return Icons.circle_outlined;
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (BuildContext context, Widget? child) {
        final DeepSkyController c = widget.controller;
        final DeepSkyStrings s = DeepSkyStrings(c.languageCode);
        final DeepSkyTokens tokens = DeepSkyTheme.tokensOf(context);
        final bool wallpaperEnabled =
            c.localSceneViewState.lockScreenWallpaperEnabled;
        final bool busy = _saving || c.widgetBusy;

        return Scaffold(
          key: const Key('lock-screen-editor-page'),
          appBar: AppBar(
            leading: IconButton(
              key: const Key('lock-editor-back-button'),
              tooltip: MaterialLocalizations.of(context).backButtonTooltip,
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              onPressed: busy ? null : () => Navigator.of(context).maybePop(),
              icon: const Icon(Icons.arrow_back_rounded),
            ),
            title: Text(s.lockEditorTitle),
            actions: <Widget>[
              IconButton(
                key: const Key('lock-editor-reset-button'),
                tooltip: s.lockEditorResetTooltip,
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                onPressed: busy ? null : _resetDefaults,
                icon: const Icon(Icons.restart_alt_rounded),
              ),
            ],
          ),
          body: SafeArea(
            child: LayoutBuilder(
              builder: (BuildContext context, BoxConstraints constraints) {
                final double maxPreviewHeight = (constraints.maxHeight * 0.48)
                    .clamp(180.0, 440.0);

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                      child: Column(
                        children: <Widget>[
                          SizedBox(
                            height: maxPreviewHeight,
                            child: Center(
                              child: Semantics(
                                label: s.settingsLockPreviewCaption,
                                child: LockScreenPreviewCanvas(
                                  key: const Key('lock-editor-preview-canvas'),
                                  controller: c,
                                  strings: s,
                                  tokens: tokens,
                                  horizontalOffsetPercent: _horizontalPercent,
                                  verticalOffsetPercent: _verticalPercent,
                                  cardShape: _shape,
                                  scalePercent: _scalePercent,
                                  backdropMode: _backdropMode,
                                  showFullDetails: _showFullDetails,
                                  basePhotoPreview:
                                      c.lockScreenBasePhotoPreview,
                                  interactive: true,
                                  borderRadius: 26,
                                  onPositionChanged: (int xPct, int yPct) {
                                    setState(() {
                                      _horizontalPercent = xPct;
                                      _verticalPercent = yPct;
                                    });
                                  },
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            s.lockEditorDragHint,
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(color: tokens.mutedInk),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                    Expanded(
                      child: Material(
                        color: tokens.surfaceHigh.withValues(alpha: 0.92),
                        shape: RoundedRectangleBorder(
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(24),
                          ),
                          side: BorderSide(
                            color: tokens.cardBorder.withValues(alpha: 0.35),
                          ),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: ListView(
                          padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
                          children: <Widget>[
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: <Widget>[
                                FilterChip(
                                  key: const Key('lock-editor-countdown-chip'),
                                  avatar: const Icon(
                                    Icons.event_rounded,
                                    size: 16,
                                  ),
                                  label: Text(s.lockEditorShowCountdown),
                                  selected: _countdownEnabled,
                                  onSelected: busy
                                      ? null
                                      : (bool v) => setState(
                                          () => _countdownEnabled = v,
                                        ),
                                ),
                                FilterChip(
                                  key: const Key('lock-editor-drawing-chip'),
                                  avatar: const Icon(
                                    Icons.brush_rounded,
                                    size: 16,
                                  ),
                                  label: Text(s.lockEditorShowDrawing),
                                  selected: _drawingEnabled,
                                  onSelected: busy
                                      ? null
                                      : (bool v) => setState(
                                          () => _drawingEnabled = v,
                                        ),
                                ),
                              ],
                            ),
                            if (_drawingEnabled) ...<Widget>[
                              const SizedBox(height: 10),
                              Text(
                                s.lockEditorDrawingLayer,
                                style: Theme.of(context).textTheme.labelLarge,
                              ),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 8,
                                children: <LockScreenCardShape>[
                                  LockScreenCardShape.card,
                                  LockScreenCardShape.cardless,
                                ]
                                    .map((LockScreenCardShape shape) {
                                      return ChoiceChip(
                                        key: Key(
                                          'lock-drawing-shape-${shape.storageValue}-chip',
                                        ),
                                        avatar: Icon(
                                          _shapeIcon(shape),
                                          size: 16,
                                        ),
                                        label: Text(
                                          s.lockShapeLabel(shape.storageValue),
                                        ),
                                        selected: _drawingShape == shape,
                                        onSelected: busy
                                            ? null
                                            : (_) => setState(
                                                () => _drawingShape = shape,
                                              ),
                                      );
                                    })
                                    .toList(growable: false),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                s.lockEditorSizeLabel(_drawingScalePercent),
                                style: Theme.of(context).textTheme.labelMedium,
                              ),
                              Slider(
                                key: const Key(
                                  'lock-editor-drawing-scale-slider',
                                ),
                                min: LockScreenLayoutCalculator.minScalePercent
                                    .toDouble(),
                                max: LockScreenLayoutCalculator.maxScalePercent
                                    .toDouble(),
                                divisions:
                                    LockScreenLayoutCalculator.maxScalePercent -
                                    LockScreenLayoutCalculator.minScalePercent,
                                value: _drawingScalePercent.toDouble(),
                                onChanged: busy
                                    ? null
                                    : (double v) => setState(
                                        () => _drawingScalePercent = v.round(),
                                      ),
                              ),
                              Text(
                                s.lockEditorHorizontalLabel(
                                  _drawingHorizontalPercent,
                                ),
                                style: Theme.of(context).textTheme.labelMedium,
                              ),
                              Slider(
                                key: const Key('lock-editor-drawing-x-slider'),
                                min: 0,
                                max: 100,
                                value: _drawingHorizontalPercent.toDouble(),
                                onChanged: busy
                                    ? null
                                    : (double v) => setState(
                                        () => _drawingHorizontalPercent = v
                                            .round(),
                                      ),
                              ),
                              Text(
                                s.lockEditorVerticalLabel(
                                  _drawingVerticalPercent,
                                ),
                                style: Theme.of(context).textTheme.labelMedium,
                              ),
                              Slider(
                                key: const Key('lock-editor-drawing-y-slider'),
                                min: 0,
                                max: 100,
                                value: _drawingVerticalPercent.toDouble(),
                                onChanged: busy
                                    ? null
                                    : (double v) => setState(
                                        () =>
                                            _drawingVerticalPercent = v.round(),
                                      ),
                              ),
                              const Divider(height: 18),
                            ],
                            Row(
                              children: <Widget>[
                                Expanded(
                                  child: Text(
                                    s.lockEditorShapeLabel,
                                    style: Theme.of(context)
                                        .textTheme
                                        .labelLarge,
                                  ),
                                ),
                                TextButton.icon(
                                  key: const Key('lock-editor-center-button'),
                                  onPressed: busy ? null : _centerHorizontally,
                                  icon: const Icon(
                                    Icons.align_horizontal_center_rounded,
                                    size: 16,
                                  ),
                                  label: Text(s.lockEditorCenterButton),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: LockScreenCardShape.values
                                  .map((LockScreenCardShape shape) {
                                    return ChoiceChip(
                                      key: Key(
                                        'lock-shape-${shape.storageValue}-chip',
                                      ),
                                      avatar: Icon(_shapeIcon(shape), size: 16),
                                      label: Text(
                                        s.lockShapeLabel(shape.storageValue),
                                      ),
                                      selected: _shape == shape,
                                      onSelected: busy
                                          ? null
                                          : (_) =>
                                                setState(() => _shape = shape),
                                    );
                                  })
                                  .toList(growable: false),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              s.lockEditorSizeLabel(_scalePercent),
                              style: Theme.of(context).textTheme.labelMedium,
                            ),
                            Slider(
                              key: const Key('lock-editor-scale-slider'),
                              min: LockScreenLayoutCalculator.minScalePercent
                                  .toDouble(),
                              max: LockScreenLayoutCalculator.maxScalePercent
                                  .toDouble(),
                              divisions:
                                  LockScreenLayoutCalculator.maxScalePercent -
                                  LockScreenLayoutCalculator.minScalePercent,
                              value: _scalePercent.toDouble(),
                              label: '$_scalePercent%',
                              onChanged: busy
                                  ? null
                                  : (double v) {
                                      setState(() => _scalePercent = v.round());
                                    },
                            ),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: <Widget>[
                                ChoiceChip(
                                  key: const Key('lock-editor-sky-chip'),
                                  label: Text(s.settingsLockBackdropSky),
                                  selected:
                                      _backdropMode ==
                                      LockScreenBackdropMode.sky,
                                  onSelected: busy
                                      ? null
                                      : (_) => setState(
                                          () => _backdropMode =
                                              LockScreenBackdropMode.sky,
                                        ),
                                ),
                                ChoiceChip(
                                  key: const Key('lock-editor-photo-chip'),
                                  label: Text(s.settingsLockBackdropPhoto),
                                  selected:
                                      _backdropMode ==
                                      LockScreenBackdropMode.photo,
                                  onSelected: busy
                                      ? null
                                      : (_) => setState(
                                          () => _backdropMode =
                                              LockScreenBackdropMode.photo,
                                        ),
                                ),
                                OutlinedButton.icon(
                                  key: const Key('lock-editor-pick-photo-btn'),
                                  onPressed: busy ? null : _pickPhoto,
                                  icon: const Icon(
                                    Icons.photo_library_outlined,
                                    size: 16,
                                  ),
                                  label: Text(
                                    c.lockScreenBasePhotoPreview != null ||
                                            c
                                                .widgetCapabilities
                                                .hasLockScreenBasePhoto
                                        ? s.settingsLockChangePhotoButton
                                        : s.settingsLockChoosePhotoButton,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            SwitchListTile(
                              key: const Key('lock-editor-full-details-switch'),
                              contentPadding: EdgeInsets.zero,
                              title: Text(s.settingsWidgetsLockFullTitle),
                              value: _showFullDetails,
                              onChanged: busy
                                  ? null
                                  : (bool v) =>
                                        setState(() => _showFullDetails = v),
                            ),
                            const SizedBox(height: 4),
                            Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: TextButton.icon(
                                key: const Key('lock-editor-finetune-toggle'),
                                onPressed: () {
                                  setState(
                                    () => _showFineTune = !_showFineTune,
                                  );
                                },
                                icon: Icon(
                                  _showFineTune
                                      ? Icons.expand_less_rounded
                                      : Icons.tune_rounded,
                                  size: 18,
                                ),
                                label: Text(s.lockEditorFineTuneLabel),
                              ),
                            ),
                            if (_showFineTune) ...<Widget>[
                              Text(
                                s.lockEditorHorizontalLabel(_horizontalPercent),
                                style: Theme.of(context).textTheme.labelMedium,
                              ),
                              Slider(
                                key: const Key('lock-editor-x-slider'),
                                min: LockScreenLayoutCalculator.minOffsetPercent
                                    .toDouble(),
                                max: LockScreenLayoutCalculator.maxOffsetPercent
                                    .toDouble(),
                                divisions:
                                    LockScreenLayoutCalculator
                                        .maxOffsetPercent -
                                    LockScreenLayoutCalculator.minOffsetPercent,
                                value: _horizontalPercent.toDouble(),
                                label: '$_horizontalPercent%',
                                onChanged: busy
                                    ? null
                                    : (double v) {
                                        setState(
                                          () => _horizontalPercent = v.round(),
                                        );
                                      },
                              ),
                              Text(
                                s.lockEditorVerticalLabel(_verticalPercent),
                                style: Theme.of(context).textTheme.labelMedium,
                              ),
                              Slider(
                                key: const Key('lock-editor-y-slider'),
                                min: LockScreenLayoutCalculator.minOffsetPercent
                                    .toDouble(),
                                max: LockScreenLayoutCalculator.maxOffsetPercent
                                    .toDouble(),
                                divisions:
                                    LockScreenLayoutCalculator
                                        .maxOffsetPercent -
                                    LockScreenLayoutCalculator.minOffsetPercent,
                                value: _verticalPercent.toDouble(),
                                label: '$_verticalPercent%',
                                onChanged: busy
                                    ? null
                                    : (double v) {
                                        setState(
                                          () => _verticalPercent = v.round(),
                                        );
                                      },
                              ),
                            ],
                            if (c.widgetFeedback != null &&
                                c.widgetFeedbackIsError) ...<Widget>[
                              const SizedBox(height: 6),
                              Text(
                                c.widgetFeedback!,
                                key: const Key('lock-editor-error-text'),
                                style: Theme.of(context).textTheme.bodySmall
                                    ?.copyWith(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .error,
                                    ),
                              ),
                            ],
                            const SizedBox(height: 12),
                            FilledButton.icon(
                              key: const Key('lock-editor-apply-button'),
                              onPressed: busy ? null : _saveAndClose,
                              icon: const Icon(Icons.check_rounded),
                              label: Text(
                                wallpaperEnabled
                                    ? s.lockEditorApplyButton
                                    : s.lockEditorSaveButton,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        );
      },
    );
  }
}
