import 'package:deep_sky/domain/widget/lock_screen_layout.dart';
import 'package:deep_sky/domain/widget/widget_projection.dart';
import 'package:deep_sky/presentation/deep_sky_controller.dart';
import 'package:deep_sky/presentation/l10n/deep_sky_strings.dart';
import 'package:deep_sky/presentation/theme/deep_sky_theme.dart';
import 'package:deep_sky/presentation/widgets/lock_screen_preview_canvas.dart';
import 'package:deep_sky/scene/local_scene_view_state.dart';
import 'package:material_ui/material_ui.dart';

enum _EditorSectionTab { widgets, background }

/// Unified interactive WYSIWYG personalization editor for the opt-in `FLAG_LOCK`
/// lock-screen wallpaper (`F-13`, `P-07`, `S-02`, `N-07`, `V-02`, `V-07`, `ADR-0015`, `ADR-0016`).
///
/// Consolidates ALL lock-screen personalization (widget layers, shapes, 2D drag,
/// size, X/Y fine-tune, and base backdrop / personal photo) in one calm place,
/// while privacy (discreet mode) lives exclusively on the overview Settings page.
class LockScreenEditorPage extends StatefulWidget {
  const LockScreenEditorPage({super.key, required this.controller});

  final DeepSkyController controller;

  @override
  State<LockScreenEditorPage> createState() => _LockScreenEditorPageState();
}

class _LockScreenEditorPageState extends State<LockScreenEditorPage> {
  _EditorSectionTab _activeTab = _EditorSectionTab.widgets;
  LockScreenEditableLayer _selectedLayer = LockScreenEditableLayer.countdown;

  late LockScreenCardShape _shape;
  late int _horizontalPercent;
  late int _verticalPercent;
  late int _scalePercent;
  late LockScreenBackdropMode _backdropMode;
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
    _shape = local.lockScreenCardShape;
    _horizontalPercent = local.lockScreenHorizontalOffsetPercent;
    _verticalPercent = local.lockScreenVerticalOffsetPercent;
    _scalePercent = local.lockScreenScalePercent;
    _backdropMode = local.lockScreenBackdropMode;
    _countdownEnabled = local.lockCountdownEnabled;
    _drawingEnabled = local.lockDrawingEnabled;
    _drawingShape = local.lockDrawingShape == LockScreenCardShape.cardless
        ? LockScreenCardShape.cardless
        : LockScreenCardShape.card;
    _drawingScalePercent = local.lockDrawingScalePercent;
    _drawingHorizontalPercent = local.lockDrawingHorizontalOffsetPercent;
    _drawingVerticalPercent = local.lockDrawingVerticalOffsetPercent;

    if (!_countdownEnabled && _drawingEnabled) {
      _selectedLayer = LockScreenEditableLayer.drawing;
    }
  }

  void _resetDefaults() {
    setState(() {
      if (_selectedLayer == LockScreenEditableLayer.drawing) {
        _drawingShape = LockScreenCardShape.card;
        _drawingHorizontalPercent =
            LockScreenLayoutCalculator.defaultHorizontalPercent;
        _drawingVerticalPercent =
            LocalSceneViewState.defaultLockDrawingVerticalOffsetPercent;
        _drawingScalePercent = LockScreenLayoutCalculator.defaultScalePercent;
      } else {
        _shape = LockScreenCardShape.card;
        _horizontalPercent =
            LockScreenLayoutCalculator.defaultHorizontalPercent;
        _verticalPercent = LockScreenLayoutCalculator.defaultVerticalPercent;
        _scalePercent = LockScreenLayoutCalculator.defaultScalePercent;
      }
    });
  }

  void _centerHorizontally() {
    setState(() {
      if (_selectedLayer == LockScreenEditableLayer.drawing) {
        _drawingHorizontalPercent =
            LockScreenLayoutCalculator.defaultHorizontalPercent;
      } else {
        _horizontalPercent =
            LockScreenLayoutCalculator.defaultHorizontalPercent;
      }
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
            c.localSceneViewState.lockScreenWallpaperEnabled ||
            c.widgetCapabilities.lockScreenWallpaperEnabled;
        final bool showFullDetails =
            c.localSceneViewState.showFullDetailsOnLockScreen;
        final bool busy = _saving || c.widgetBusy;
        final bool hasAnyWidget = _countdownEnabled || _drawingEnabled;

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
                final bool compactHeight = constraints.maxHeight < 640;
                final double maxPreviewHeight = compactHeight
                    ? (constraints.maxHeight * 0.30).clamp(110.0, 200.0)
                    : (constraints.maxHeight * 0.40).clamp(160.0, 360.0);

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        16,
                        compactHeight ? 4 : 6,
                        16,
                        4,
                      ),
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
                                  countdownEnabled: _countdownEnabled,
                                  drawingEnabled: _drawingEnabled,
                                  drawingShape: _drawingShape,
                                  drawingScalePercent: _drawingScalePercent,
                                  drawingHorizontalOffsetPercent:
                                      _drawingHorizontalPercent,
                                  drawingVerticalOffsetPercent:
                                      _drawingVerticalPercent,
                                  activeLayer: _selectedLayer,
                                  backdropMode: _backdropMode,
                                  showFullDetails: showFullDetails,
                                  basePhotoPreview:
                                      c.lockScreenBasePhotoPreview,
                                  interactive: hasAnyWidget,
                                  borderRadius: 26,
                                  onActiveLayerChanged:
                                      (LockScreenEditableLayer layer) {
                                        setState(() => _selectedLayer = layer);
                                      },
                                  onPositionChanged: (int xPct, int yPct) {
                                    setState(() {
                                      _horizontalPercent = xPct;
                                      _verticalPercent = yPct;
                                    });
                                  },
                                  onDrawingPositionChanged:
                                      (int xPct, int yPct) {
                                        setState(() {
                                          _drawingHorizontalPercent = xPct;
                                          _drawingVerticalPercent = yPct;
                                        });
                                      },
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            hasAnyWidget
                                ? s.lockEditorDragHint
                                : s.lockEditorNoWidgetsHint,
                            maxLines: compactHeight ? 1 : 2,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(color: tokens.mutedInk),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 4),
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
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            Padding(
                              padding: EdgeInsets.fromLTRB(
                                16,
                                compactHeight ? 8 : 12,
                                16,
                                compactHeight ? 4 : 8,
                              ),
                              child: _EditorTabBar(
                                activeTab: _activeTab,
                                widgetsLabel: s.lockEditorTabWidgets,
                                backgroundLabel: s.lockEditorTabBackground,
                                tokens: tokens,
                                onSelect: (_EditorSectionTab tab) {
                                  setState(() => _activeTab = tab);
                                },
                              ),
                            ),
                            Expanded(
                              child: SingleChildScrollView(
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  4,
                                  16,
                                  16,
                                ),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children:
                                      _activeTab == _EditorSectionTab.widgets
                                      ? _buildWidgetsTab(
                                          context: context,
                                          s: s,
                                          tokens: tokens,
                                          busy: busy,
                                        )
                                      : _buildBackgroundTab(
                                          context: context,
                                          c: c,
                                          s: s,
                                          tokens: tokens,
                                          busy: busy,
                                        ),
                                ),
                              ),
                            ),
                            Padding(
                              padding: EdgeInsets.fromLTRB(
                                16,
                                4,
                                16,
                                compactHeight ? 8 : 14,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  if (c.widgetFeedback != null &&
                                      c.widgetFeedbackIsError) ...<Widget>[
                                    Padding(
                                      padding: const EdgeInsets.only(bottom: 8),
                                      child: Text(
                                        c.widgetFeedback!,
                                        key: const Key(
                                          'lock-editor-error-text',
                                        ),
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall
                                            ?.copyWith(
                                              color: Theme.of(context)
                                                  .colorScheme
                                                  .error,
                                            ),
                                      ),
                                    ),
                                  ],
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

  List<Widget> _buildWidgetsTab({
    required BuildContext context,
    required DeepSkyStrings s,
    required DeepSkyTokens tokens,
    required bool busy,
  }) {
    final bool isDrawing = _selectedLayer == LockScreenEditableLayer.drawing;
    final bool layerEnabled = isDrawing ? _drawingEnabled : _countdownEnabled;
    final List<LockScreenCardShape> shapes = isDrawing
        ? const <LockScreenCardShape>[
            LockScreenCardShape.card,
            LockScreenCardShape.cardless,
          ]
        : LockScreenCardShape.values;
    final LockScreenCardShape activeShape = isDrawing ? _drawingShape : _shape;
    final int activeScale = isDrawing ? _drawingScalePercent : _scalePercent;
    final int activeX = isDrawing
        ? _drawingHorizontalPercent
        : _horizontalPercent;
    final int activeY = isDrawing ? _drawingVerticalPercent : _verticalPercent;

    return <Widget>[
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: <Widget>[
          _LayerPill(
            pillKey: const Key('lock-editor-layer-countdown'),
            icon: Icons.event_rounded,
            label: s.lockEditorCountdownLayer,
            selected: _selectedLayer == LockScreenEditableLayer.countdown,
            activeOnLockScreen: _countdownEnabled,
            tokens: tokens,
            onTap: busy
                ? null
                : () => setState(
                    () => _selectedLayer = LockScreenEditableLayer.countdown,
                  ),
          ),
          _LayerPill(
            pillKey: const Key('lock-editor-layer-drawing'),
            icon: Icons.brush_rounded,
            label: s.lockEditorDrawingLayer,
            selected: _selectedLayer == LockScreenEditableLayer.drawing,
            activeOnLockScreen: _drawingEnabled,
            tokens: tokens,
            onTap: busy
                ? null
                : () => setState(
                    () => _selectedLayer = LockScreenEditableLayer.drawing,
                  ),
          ),
        ],
      ),
      const SizedBox(height: 8),
      SwitchListTile(
        key: const Key('lock-editor-layer-enabled-switch'),
        contentPadding: EdgeInsets.zero,
        title: Text(s.lockEditorEnableLayerLabel),
        value: layerEnabled,
        onChanged: busy
            ? null
            : (bool enabled) {
                setState(() {
                  if (isDrawing) {
                    _drawingEnabled = enabled;
                  } else {
                    _countdownEnabled = enabled;
                  }
                });
              },
      ),
      if (layerEnabled) ...<Widget>[
        const SizedBox(height: 4),
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                s.lockEditorShapeLabel,
                style: Theme.of(context).textTheme.labelLarge,
              ),
            ),
            TextButton.icon(
              key: const Key('lock-editor-center-button'),
              onPressed: busy ? null : _centerHorizontally,
              icon: const Icon(Icons.align_horizontal_center_rounded, size: 16),
              label: Text(s.lockEditorCenterButton),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: shapes
              .map((LockScreenCardShape shape) {
                return ChoiceChip(
                  key: Key(
                    isDrawing
                        ? 'lock-drawing-shape-${shape.storageValue}-chip'
                        : 'lock-shape-${shape.storageValue}-chip',
                  ),
                  avatar: Icon(_shapeIcon(shape), size: 16),
                  label: Text(s.lockShapeLabel(shape.storageValue)),
                  selected: activeShape == shape,
                  onSelected: busy
                      ? null
                      : (_) {
                          setState(() {
                            if (isDrawing) {
                              _drawingShape = shape;
                            } else {
                              _shape = shape;
                            }
                          });
                        },
                );
              })
              .toList(growable: false),
        ),
        const SizedBox(height: 12),
        Text(
          s.lockEditorSizeLabel(activeScale),
          style: Theme.of(context).textTheme.labelMedium,
        ),
        Slider(
          key: Key(
            isDrawing
                ? 'lock-editor-drawing-scale-slider'
                : 'lock-editor-scale-slider',
          ),
          min: LockScreenLayoutCalculator.minScalePercent.toDouble(),
          max: LockScreenLayoutCalculator.maxScalePercent.toDouble(),
          divisions:
              LockScreenLayoutCalculator.maxScalePercent -
              LockScreenLayoutCalculator.minScalePercent,
          value: activeScale.toDouble(),
          label: '$activeScale%',
          onChanged: busy
              ? null
              : (double v) {
                  setState(() {
                    if (isDrawing) {
                      _drawingScalePercent = v.round();
                    } else {
                      _scalePercent = v.round();
                    }
                  });
                },
        ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            key: const Key('lock-editor-finetune-toggle'),
            onPressed: () {
              setState(() => _showFineTune = !_showFineTune);
            },
            icon: Icon(
              _showFineTune ? Icons.expand_less_rounded : Icons.tune_rounded,
              size: 18,
            ),
            label: Text(s.lockEditorFineTuneLabel),
          ),
        ),
        if (_showFineTune) ...<Widget>[
          Text(
            s.lockEditorHorizontalLabel(activeX),
            style: Theme.of(context).textTheme.labelMedium,
          ),
          Slider(
            key: Key(
              isDrawing
                  ? 'lock-editor-drawing-x-slider'
                  : 'lock-editor-x-slider',
            ),
            min: LockScreenLayoutCalculator.minOffsetPercent.toDouble(),
            max: LockScreenLayoutCalculator.maxOffsetPercent.toDouble(),
            divisions:
                LockScreenLayoutCalculator.maxOffsetPercent -
                LockScreenLayoutCalculator.minOffsetPercent,
            value: activeX.toDouble(),
            label: '$activeX%',
            onChanged: busy
                ? null
                : (double v) {
                    setState(() {
                      if (isDrawing) {
                        _drawingHorizontalPercent = v.round();
                      } else {
                        _horizontalPercent = v.round();
                      }
                    });
                  },
          ),
          Text(
            s.lockEditorVerticalLabel(activeY),
            style: Theme.of(context).textTheme.labelMedium,
          ),
          Slider(
            key: Key(
              isDrawing
                  ? 'lock-editor-drawing-y-slider'
                  : 'lock-editor-y-slider',
            ),
            min: LockScreenLayoutCalculator.minOffsetPercent.toDouble(),
            max: LockScreenLayoutCalculator.maxOffsetPercent.toDouble(),
            divisions:
                LockScreenLayoutCalculator.maxOffsetPercent -
                LockScreenLayoutCalculator.minOffsetPercent,
            value: activeY.toDouble(),
            label: '$activeY%',
            onChanged: busy
                ? null
                : (double v) {
                    setState(() {
                      if (isDrawing) {
                        _drawingVerticalPercent = v.round();
                      } else {
                        _verticalPercent = v.round();
                      }
                    });
                  },
          ),
        ],
      ],
    ];
  }

  List<Widget> _buildBackgroundTab({
    required BuildContext context,
    required DeepSkyController c,
    required DeepSkyStrings s,
    required DeepSkyTokens tokens,
    required bool busy,
  }) {
    final bool hasPhoto =
        c.lockScreenBasePhotoPreview != null ||
        c.widgetCapabilities.hasLockScreenBasePhoto;

    return <Widget>[
      Text(
        s.settingsLockBackdropLabel,
        style: Theme.of(context).textTheme.labelLarge,
      ),
      const SizedBox(height: 10),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: <Widget>[
          ChoiceChip(
            key: const Key('lock-editor-sky-chip'),
            avatar: const Icon(Icons.nights_stay_outlined, size: 16),
            label: Text(s.settingsLockBackdropSky),
            selected: _backdropMode == LockScreenBackdropMode.sky,
            onSelected: busy
                ? null
                : (_) => setState(
                    () => _backdropMode = LockScreenBackdropMode.sky,
                  ),
          ),
          ChoiceChip(
            key: const Key('lock-editor-photo-chip'),
            avatar: const Icon(Icons.photo_outlined, size: 16),
            label: Text(s.settingsLockBackdropPhoto),
            selected: _backdropMode == LockScreenBackdropMode.photo,
            onSelected: busy
                ? null
                : (_) => setState(
                    () => _backdropMode = LockScreenBackdropMode.photo,
                  ),
          ),
        ],
      ),
      const SizedBox(height: 14),
      OutlinedButton.icon(
        key: const Key('lock-editor-pick-photo-btn'),
        onPressed: busy ? null : _pickPhoto,
        icon: const Icon(Icons.photo_library_outlined, size: 18),
        label: Text(
          hasPhoto
              ? s.settingsLockChangePhotoButton
              : s.settingsLockChoosePhotoButton,
        ),
      ),
      const SizedBox(height: 8),
      Text(
        s.lockEditorPhotoHint,
        style: Theme.of(context).textTheme.bodySmall
            ?.copyWith(color: tokens.mutedInk),
      ),
    ];
  }
}

class _EditorTabBar extends StatelessWidget {
  const _EditorTabBar({
    required this.activeTab,
    required this.widgetsLabel,
    required this.backgroundLabel,
    required this.tokens,
    required this.onSelect,
  });

  final _EditorSectionTab activeTab;
  final String widgetsLabel;
  final String backgroundLabel;
  final DeepSkyTokens tokens;
  final ValueChanged<_EditorSectionTab> onSelect;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: tokens.cardSurface,
        borderRadius: BorderRadius.circular(DeepSkyTheme.radiusFull),
        border: Border.all(color: tokens.cardBorder.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: _TabPill(
              pillKey: const Key('lock-editor-tab-widgets'),
              icon: Icons.widgets_outlined,
              label: widgetsLabel,
              selected: activeTab == _EditorSectionTab.widgets,
              tokens: tokens,
              onTap: () => onSelect(_EditorSectionTab.widgets),
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: _TabPill(
              pillKey: const Key('lock-editor-tab-background'),
              icon: Icons.wallpaper_rounded,
              label: backgroundLabel,
              selected: activeTab == _EditorSectionTab.background,
              tokens: tokens,
              onTap: () => onSelect(_EditorSectionTab.background),
            ),
          ),
        ],
      ),
    );
  }
}

class _TabPill extends StatelessWidget {
  const _TabPill({
    required this.pillKey,
    required this.icon,
    required this.label,
    required this.selected,
    required this.tokens,
    required this.onTap,
  });

  final Key pillKey;
  final IconData icon;
  final String label;
  final bool selected;
  final DeepSkyTokens tokens;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: selected
            ? tokens.calmAccent.withValues(alpha: 0.18)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(DeepSkyTheme.radiusFull),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: pillKey,
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 40),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  Icon(
                    icon,
                    size: 16,
                    color: selected ? tokens.calmAccent : tokens.mutedInk,
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: selected ? tokens.calmAccent : tokens.mutedInk,
                        fontWeight: selected
                            ? FontWeight.w700
                            : FontWeight.w500,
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
}

class _LayerPill extends StatelessWidget {
  const _LayerPill({
    required this.pillKey,
    required this.icon,
    required this.label,
    required this.selected,
    required this.activeOnLockScreen,
    required this.tokens,
    required this.onTap,
  });

  final Key pillKey;
  final IconData icon;
  final String label;
  final bool selected;
  final bool activeOnLockScreen;
  final DeepSkyTokens tokens;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: selected
            ? tokens.calmAccent.withValues(alpha: 0.16)
            : tokens.cardSurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(DeepSkyTheme.radiusFull),
          side: BorderSide(
            color: selected
                ? tokens.calmAccent
                : tokens.cardBorder.withValues(alpha: 0.35),
            width: selected ? 1.5 : 1.0,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: pillKey,
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 40),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(
                    icon,
                    size: 16,
                    color: selected ? tokens.calmAccent : tokens.accentText,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    label,
                    style: Theme.of(context).textTheme.labelLarge
                        ?.copyWith(color: selected ? tokens.calmAccent : null),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: activeOnLockScreen
                          ? tokens.calmAccent
                          : tokens.cardBorder.withValues(alpha: 0.5),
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
}
