import 'dart:async';

import 'package:deep_sky/domain/mood/mood_emoji_utils.dart';
import 'package:deep_sky/domain/mood/mood_preset.dart';
import 'package:deep_sky/presentation/l10n/deep_sky_strings.dart';
import 'package:deep_sky/presentation/theme/deep_sky_theme.dart';
import 'package:deep_sky/scene/couple_room_snapshot.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Opens the S3-4 Mood of the day modal bottom sheet (`F-04`, `S4-D01`, `P-01`, `V-07`).
Future<void> showMoodComposerSheet({
  required BuildContext context,
  required SharedMoodArtifact? myTodayMood,
  required SharedMoodArtifact? partnerTodayMood,
  required String partnerName,
  required DateTime nowUtc,
  required bool canWrite,
  required bool reduceMotion,
  required DeepSkyStrings strings,
  required Future<bool> Function({
    MoodPreset? preset,
    String? customEmoji,
    String? customLabel,
  })
  onSave,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (BuildContext sheetContext) {
      return MoodComposerSheet(
        myTodayMood: myTodayMood,
        partnerTodayMood: partnerTodayMood,
        partnerName: partnerName,
        nowUtc: nowUtc,
        canWrite: canWrite,
        reduceMotion: reduceMotion,
        strings: strings,
        onSave: onSave,
      );
    },
  );
}

class MoodComposerSheet extends StatefulWidget {
  const MoodComposerSheet({
    super.key,
    required this.myTodayMood,
    required this.partnerTodayMood,
    required this.partnerName,
    required this.nowUtc,
    required this.canWrite,
    required this.reduceMotion,
    required this.strings,
    required this.onSave,
  });

  final SharedMoodArtifact? myTodayMood;
  final SharedMoodArtifact? partnerTodayMood;
  final String partnerName;
  final DateTime nowUtc;
  final bool canWrite;
  final bool reduceMotion;
  final DeepSkyStrings strings;
  final Future<bool> Function({
    MoodPreset? preset,
    String? customEmoji,
    String? customLabel,
  })
  onSave;

  @override
  State<MoodComposerSheet> createState() => _MoodComposerSheetState();
}

class _MoodComposerSheetState extends State<MoodComposerSheet> {
  late final TextEditingController _customController;
  late final FocusNode _customFocusNode;
  late final TextEditingController _emojiController;
  late final FocusNode _emojiFocusNode;
  MoodPreset? _selectedPreset;
  bool _customSelected = false;
  String _customEmoji = MoodPreset.customEmojiOptions.first;
  bool _showEmojiPalette = false;
  bool _saving = false;
  bool _savedCelebration = false;

  @override
  void initState() {
    super.initState();
    final SharedMoodArtifact? existing = widget.myTodayMood;
    String initialCustomText = '';
    if (existing != null) {
      if (existing.isCustom) {
        _customSelected = true;
        _customEmoji = MoodPreset.normalizeCustomEmoji(existing.emoji);
        initialCustomText = MoodPreset.clampCustomLabel(
          existing.customLabel ?? '',
        );
      } else {
        _selectedPreset = existing.preset;
      }
    }
    _customController = TextEditingController(text: initialCustomText);
    _customFocusNode = FocusNode()..addListener(_handleCustomFocusChanged);
    _emojiController = TextEditingController(text: _customEmoji);
    _emojiFocusNode = FocusNode()..addListener(_handleEmojiFocusChanged);
  }

  void _handleCustomFocusChanged() {
    if (_customFocusNode.hasFocus && !_customSelected && mounted) {
      setState(() {
        _customSelected = true;
        _selectedPreset = null;
      });
    }
  }

  void _handleEmojiFocusChanged() {
    if (!mounted) {
      return;
    }
    if (_emojiFocusNode.hasFocus) {
      setState(() {
        _customSelected = true;
        _selectedPreset = null;
        _showEmojiPalette = true;
      });
    } else if (_emojiController.text.trim().isEmpty) {
      _emojiController.value = TextEditingValue(
        text: _customEmoji,
        selection: TextSelection.collapsed(offset: _customEmoji.length),
      );
    }
  }

  @override
  void dispose() {
    _customFocusNode.removeListener(_handleCustomFocusChanged);
    _customFocusNode.dispose();
    _customController.dispose();
    _emojiFocusNode.removeListener(_handleEmojiFocusChanged);
    _emojiFocusNode.dispose();
    _emojiController.dispose();
    super.dispose();
  }

  bool get _hasValidSelection {
    if (_selectedPreset != null) {
      return true;
    }
    if (_customSelected) {
      return MoodPreset.clampCustomLabel(_customController.text).isNotEmpty;
    }
    return false;
  }

  void _selectPreset(MoodPreset preset) {
    if (!widget.canWrite || _saving) {
      return;
    }
    _customFocusNode.unfocus();
    _emojiFocusNode.unfocus();
    setState(() {
      _selectedPreset = preset;
      _customSelected = false;
      _showEmojiPalette = false;
    });
  }

  void _selectCustom({bool togglePalette = false}) {
    if (!widget.canWrite || _saving) {
      return;
    }
    setState(() {
      _customSelected = true;
      _selectedPreset = null;
      if (togglePalette) {
        _showEmojiPalette = !_showEmojiPalette;
      }
    });
  }

  Future<void> _submit() async {
    if (!widget.canWrite || _saving || !_hasValidSelection) {
      return;
    }
    setState(() => _saving = true);
    final bool ok = await widget.onSave(
      preset: _customSelected ? null : _selectedPreset,
      customEmoji: _customSelected ? _customEmoji : null,
      customLabel: _customSelected ? _customController.text : null,
    );
    if (!mounted) {
      return;
    }
    if (!ok) {
      setState(() => _saving = false);
      return;
    }
    final bool skipDelay =
        widget.reduceMotion || MediaQuery.disableAnimationsOf(context);
    if (skipDelay) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _saving = false;
      _savedCelebration = true;
    });
    await Future<void>.delayed(const Duration(milliseconds: 350));
    if (mounted) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final DeepSkyTokens tokens = DeepSkyTheme.tokensOf(context);
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final DeepSkyStrings s = widget.strings;
    final double maxHeight = MediaQuery.sizeOf(context).height * 0.88;
    final double bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    const List<MoodPreset> presets = MoodPreset.values;

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Material(
          key: const Key('mood-composer-sheet'),
          color: tokens.elevatedSurface,
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Center(
                child: Padding(
                  padding: const EdgeInsets.only(top: 10, bottom: 4),
                  child: Container(
                    width: 40,
                    height: 5,
                    decoration: BoxDecoration(
                      color: tokens.cardBorder.withValues(alpha: 0.7),
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 8, 6),
                child: Row(
                  children: <Widget>[
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: scheme.primaryContainer,
                        boxShadow: <BoxShadow>[
                          BoxShadow(
                            color: scheme.primaryContainer.withValues(
                              alpha: 0.45,
                            ),
                            blurRadius: 10,
                            spreadRadius: 2,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        s.moodSheetTitle,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                    IconButton(
                      key: const Key('close-mood-composer-button'),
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
              ),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 2, 16, 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Row(
                          children: <Widget>[
                            Icon(
                              Icons.spa_rounded,
                              size: 20,
                              color: scheme.primaryContainer,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                s.moodSheetHeadline,
                                style: Theme.of(context)
                                    .textTheme
                                    .headlineSmall,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 8,
                          runSpacing: 2,
                          children: <Widget>[
                            Text(
                              s.moodSectionEyebrow,
                              style: Theme.of(context).textTheme.labelMedium
                                  ?.copyWith(
                                    color: tokens.accentText,
                                    letterSpacing: 0.8,
                                    fontWeight: FontWeight.w600,
                                  ),
                            ),
                            Text(
                              s.moodSectionTapHint,
                              style: Theme.of(context).textTheme.labelSmall
                                  ?.copyWith(color: tokens.mutedInk),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                      for (
                        int row = 0;
                        row < presets.length;
                        row += 2
                      ) ...<Widget>[
                        IntrinsicHeight(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: <Widget>[
                              Expanded(
                                child: _buildPresetCard(
                                  context: context,
                                  tokens: tokens,
                                  scheme: scheme,
                                  preset: presets[row],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: _buildPresetCard(
                                  context: context,
                                  tokens: tokens,
                                  scheme: scheme,
                                  preset: presets[row + 1],
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (row + 2 < presets.length) const SizedBox(height: 8),
                      ],
                      const SizedBox(height: 12),
                      _buildCustomMoodCard(context, tokens, scheme, s),
                      if (widget.partnerTodayMood != null) ...<Widget>[
                        const SizedBox(height: 10),
                        _buildPartnerEchoCard(
                          context,
                          tokens,
                          scheme,
                          s,
                          widget.partnerTodayMood!,
                        ),
                      ],
                      if (!widget.canWrite) ...<Widget>[
                        const SizedBox(height: 10),
                        Text(
                          s.moodOfflineHint,
                          key: const Key('mood-composer-offline-hint'),
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: tokens.offlineBannerInk),
                        ),
                      ],
                      const SizedBox(height: 14),
                      FilledButton(
                        key: const Key('mood-save-button'),
                        onPressed:
                            widget.canWrite &&
                                !_saving &&
                                !_savedCelebration &&
                                _hasValidSelection
                            ? _submit
                            : null,
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(double.infinity, 52),
                        ),
                        child: _saving
                            ? SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: scheme.onPrimary,
                                ),
                              )
                            : Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  Flexible(
                                    child: Text(
                                      _savedCelebration
                                          ? s.moodSaveConfirmLabel
                                          : s.moodSaveButton,
                                      textAlign: TextAlign.center,
                                    ),
                                  ),
                                  if (!_savedCelebration) ...<Widget>[
                                    const SizedBox(width: 8),
                                    const Icon(Icons.auto_awesome, size: 18),
                                  ],
                                ],
                              ),
                      ),
                      const SizedBox(height: 6),
                      TextButton(
                        key: const Key('mood-skip-button'),
                        onPressed: _saving
                            ? null
                            : () => Navigator.of(context).pop(),
                        style: TextButton.styleFrom(
                          minimumSize: const Size(double.infinity, 48),
                          foregroundColor: tokens.mutedInk,
                        ),
                        child: Text(
                          s.moodSkipButton,
                          textAlign: TextAlign.center,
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
    );
  }

  Widget _buildPresetCard({
    required BuildContext context,
    required DeepSkyTokens tokens,
    required ColorScheme scheme,
    required MoodPreset preset,
  }) {
    final bool selected = !_customSelected && _selectedPreset == preset;
    final String lang = widget.strings.languageCode;
    return Semantics(
      button: true,
      selected: selected,
      label:
          '${preset.localizedEmojiSemantics(lang)}, ${preset.localizedLabel(lang)}, ${preset.localizedSubtitle(lang)}',
      child: Material(
        color: selected ? tokens.surfaceHigh : tokens.cardSurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(DeepSkyTheme.radiusLg),
          side: BorderSide(
            color: selected
                ? scheme.primaryContainer.withValues(alpha: 0.85)
                : tokens.cardBorder.withValues(alpha: 0.25),
            width: selected ? 2 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: Key('mood-preset-${preset.wireKey}'),
          onTap: widget.canWrite && !_saving
              ? () => _selectPreset(preset)
              : null,
          child: Container(
            constraints: const BoxConstraints(minHeight: 92),
            padding: const EdgeInsets.all(12),
            decoration: selected
                ? BoxDecoration(
                    boxShadow: <BoxShadow>[
                      BoxShadow(
                        color: scheme.primaryContainer.withValues(alpha: 0.16),
                        blurRadius: 16,
                      ),
                    ],
                  )
                : null,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: <Widget>[
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: <Widget>[
                    ExcludeSemantics(
                      child: Text(
                        preset.emoji,
                        style: const TextStyle(fontSize: 22),
                      ),
                    ),
                    AnimatedOpacity(
                      opacity: selected ? 1.0 : 0.0,
                      duration: widget.reduceMotion
                          ? Duration.zero
                          : const Duration(milliseconds: 200),
                      child: Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: scheme.primaryContainer,
                          boxShadow: <BoxShadow>[
                            BoxShadow(
                              color: scheme.primaryContainer.withValues(
                                alpha: 0.65,
                              ),
                              blurRadius: 8,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      preset.localizedLabel(lang),
                      style: Theme.of(context).textTheme.titleSmall
                          ?.copyWith(fontSize: 15, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      preset.localizedSubtitle(lang),
                      style: Theme.of(context).textTheme.bodySmall
                          ?.copyWith(color: tokens.mutedInk),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCustomMoodCard(
    BuildContext context,
    DeepSkyTokens tokens,
    ColorScheme scheme,
    DeepSkyStrings s,
  ) {
    final int charCount = _customController.text.characters.length;
    return Material(
      key: const Key('mood-custom-card'),
      color: _customSelected ? tokens.surfaceHigh : tokens.cardSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(DeepSkyTheme.radiusXl),
        side: BorderSide(
          color: _customSelected
              ? scheme.primaryContainer.withValues(alpha: 0.85)
              : tokens.cardBorder.withValues(alpha: 0.25),
          width: _customSelected ? 2 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: widget.canWrite && !_saving ? () => _selectCustom() : null,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Icon(Icons.tune_rounded, size: 18, color: tokens.amberGlow),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      s.moodCustomCardTitle,
                      style: Theme.of(context).textTheme.titleSmall
                          ?.copyWith(fontSize: 16, fontWeight: FontWeight.w600),
                    ),
                  ),
                  Text(
                    s.moodCustomMaxHint,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: tokens.mutedInk,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                  const SizedBox(width: 8),
                  AnimatedOpacity(
                    opacity: _customSelected ? 1.0 : 0.0,
                    duration: widget.reduceMotion
                        ? Duration.zero
                        : const Duration(milliseconds: 200),
                    child: Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: scheme.primaryContainer,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                decoration: BoxDecoration(
                  color: tokens.surfaceLowest.withValues(alpha: 0.72),
                  borderRadius: BorderRadius.circular(DeepSkyTheme.radiusLg),
                  border: Border.all(
                    color: _customSelected
                        ? scheme.primaryContainer.withValues(alpha: 0.5)
                        : tokens.cardBorder.withValues(alpha: 0.35),
                  ),
                ),
                child: Row(
                  children: <Widget>[
                    Semantics(
                      textField: true,
                      label: s.moodCustomEmojiTooltip,
                      child: Container(
                        key: const Key('mood-custom-emoji-button'),
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          color: tokens.cardSurface,
                          borderRadius: BorderRadius.circular(
                            DeepSkyTheme.radiusMd,
                          ),
                          border: Border.all(
                            color: _emojiFocusNode.hasFocus
                                ? scheme.primaryContainer
                                : Colors.transparent,
                          ),
                        ),
                        alignment: Alignment.center,
                        child: TextField(
                          key: const Key('mood-custom-emoji-input'),
                          controller: _emojiController,
                          focusNode: _emojiFocusNode,
                          enabled: widget.canWrite && !_saving,
                          textAlign: TextAlign.center,
                          textAlignVertical: TextAlignVertical.center,
                          showCursor: false,
                          enableInteractiveSelection: false,
                          inputFormatters: const <TextInputFormatter>[
                            SingleEmojiTextInputFormatter(),
                          ],
                          style: const TextStyle(fontSize: 22, height: 1.1),
                          decoration: InputDecoration(
                            hintText: _customEmoji,
                            hintStyle: const TextStyle(
                              fontSize: 22,
                              height: 1.1,
                            ),
                            filled: false,
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            disabledBorder: InputBorder.none,
                            isDense: true,
                            contentPadding: EdgeInsets.zero,
                          ),
                          onChanged: (String value) {
                            final String? extracted =
                                MoodEmojiUtils.extractSingleEmoji(value);
                            setState(() {
                              _customSelected = true;
                              _selectedPreset = null;
                              if (extracted != null) {
                                _customEmoji = extracted;
                              }
                            });
                          },
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        key: const Key('mood-custom-input'),
                        controller: _customController,
                        focusNode: _customFocusNode,
                        enabled: widget.canWrite && !_saving,
                        maxLength: MoodPreset.maxCustomLabelLength,
                        maxLengthEnforcement: MaxLengthEnforcement.enforced,
                        inputFormatters: const <TextInputFormatter>[
                          NoEmojiTextInputFormatter(),
                        ],
                        textInputAction: TextInputAction.done,
                        onChanged: (_) => setState(() {
                          _customSelected = true;
                          _selectedPreset = null;
                        }),
                        decoration: InputDecoration(
                          hintText: s.moodCustomInputHint,
                          counterText: '',
                          filled: false,
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          disabledBorder: InputBorder.none,
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 10,
                          ),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Text(
                        '$charCount/${MoodPreset.maxCustomLabelLength}',
                        key: const Key('mood-custom-char-count'),
                        style: Theme.of(context).textTheme.labelSmall
                            ?.copyWith(color: tokens.mutedInk),
                      ),
                    ),
                  ],
                ),
              ),
              if (_showEmojiPalette) ...<Widget>[
                const SizedBox(height: 10),
                Text(
                  s.moodCustomEmojiKeyboardHint,
                  style: Theme.of(context).textTheme.labelSmall
                      ?.copyWith(color: tokens.mutedInk),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: <Widget>[
                    for (
                      int i = 0;
                      i < MoodPreset.customEmojiOptions.length;
                      i++
                    )
                      InkWell(
                        key: Key('mood-emoji-option-$i'),
                        borderRadius: BorderRadius.circular(
                          DeepSkyTheme.radiusMd,
                        ),
                        onTap: widget.canWrite && !_saving
                            ? () {
                                final String picked =
                                    MoodPreset.customEmojiOptions[i];
                                _emojiFocusNode.unfocus();
                                _emojiController.value = TextEditingValue(
                                  text: picked,
                                  selection: TextSelection.collapsed(
                                    offset: picked.length,
                                  ),
                                );
                                setState(() {
                                  _customSelected = true;
                                  _selectedPreset = null;
                                  _customEmoji = picked;
                                  _showEmojiPalette = false;
                                });
                              }
                            : null,
                        child: Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            color:
                                _customEmoji == MoodPreset.customEmojiOptions[i]
                                ? scheme.primaryContainer.withValues(
                                    alpha: 0.25,
                                  )
                                : tokens.surfaceLow,
                            borderRadius: BorderRadius.circular(
                              DeepSkyTheme.radiusMd,
                            ),
                            border: Border.all(
                              color:
                                  _customEmoji ==
                                      MoodPreset.customEmojiOptions[i]
                                  ? scheme.primaryContainer
                                  : tokens.cardBorder.withValues(alpha: 0.25),
                            ),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            MoodPreset.customEmojiOptions[i],
                            style: const TextStyle(fontSize: 20),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPartnerEchoCard(
    BuildContext context,
    DeepSkyTokens tokens,
    ColorScheme scheme,
    DeepSkyStrings s,
    SharedMoodArtifact partnerMood,
  ) {
    final String cleanPartner = widget.partnerName.trim().isNotEmpty
        ? widget.partnerName.trim()
        : s.partnerFallbackName;
    final String initial = cleanPartner.substring(0, 1).toUpperCase();
    final Duration elapsed = widget.nowUtc.difference(
      partnerMood.createdAtUtc.toUtc(),
    );

    return Container(
      key: const Key('mood-partner-echo-card'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: tokens.cardSurface.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(DeepSkyTheme.radiusLg),
        border: Border.all(color: tokens.cardBorder.withValues(alpha: 0.22)),
      ),
      child: Row(
        children: <Widget>[
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.bottomLeft,
                end: Alignment.topRight,
                colors: <Color>[scheme.secondaryContainer, scheme.primary],
              ),
            ),
            alignment: Alignment.center,
            child: Text(
              initial,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                color: scheme.onPrimary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              s.moodPartnerEchoLabel(
                cleanPartner,
                partnerMood.resolvedLabel(s.languageCode),
                partnerMood.emoji,
              ),
              style: Theme.of(context).textTheme.labelLarge
                  ?.copyWith(color: tokens.blushPetal),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            s.moodRelativeTime(elapsed),
            style: Theme.of(context).textTheme.labelSmall
                ?.copyWith(color: tokens.mutedInk),
          ),
        ],
      ),
    );
  }
}
