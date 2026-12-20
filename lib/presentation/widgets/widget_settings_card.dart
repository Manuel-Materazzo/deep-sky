import 'dart:io' show Platform;
import 'dart:typed_data';

import 'package:deep_sky/domain/countdown/countdown_models.dart';
import 'package:deep_sky/domain/widget/widget_projection.dart';
import 'package:deep_sky/presentation/deep_sky_controller.dart';
import 'package:deep_sky/presentation/l10n/deep_sky_strings.dart';
import 'package:deep_sky/presentation/theme/deep_sky_theme.dart';
import 'package:deep_sky/scene/local_scene_view_state.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';

/// Settings card for Android Home/Lock widgets and the opt-in `FLAG_LOCK`
/// lock-screen wallpaper composer (`S5b-D02`, `S5b-APP-01`, `S-02`, `P-07`, `ADR-0015`).
class WidgetSettingsCard extends StatefulWidget {
  const WidgetSettingsCard({super.key, required this.controller});

  final DeepSkyController controller;

  @override
  State<WidgetSettingsCard> createState() => _WidgetSettingsCardState();
}

class _WidgetSettingsCardState extends State<WidgetSettingsCard> {
  double? _draggingOffset;

  @override
  Widget build(BuildContext context) {
    final DeepSkyController c = widget.controller;
    final DeepSkyStrings s = DeepSkyStrings(c.languageCode);
    final DeepSkyTokens tokens = DeepSkyTheme.tokensOf(context);
    final LocalSceneViewState local = c.localSceneViewState;
    final WidgetCapabilities caps = c.widgetCapabilities;
    final int activeOffset =
        (_draggingOffset?.round() ?? local.lockScreenVerticalOffsetPercent)
            .clamp(
              LocalSceneViewState.minLockScreenOffsetPercent,
              LocalSceneViewState.maxLockScreenOffsetPercent,
            );
    final bool isDesktopHost = !kIsWeb && !Platform.isAndroid;

    return Card(
      key: const Key('settings-widgets-card'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              s.settingsWidgetsTitle,
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 4),
            Text(
              s.settingsWidgetsSubtitle,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: tokens.mutedInk),
            ),
            if (isDesktopHost && !caps.supported) ...<Widget>[
              const SizedBox(height: 8),
              Text(
                s.settingsWidgetsDesktopNote,
                key: const Key('widgets-desktop-note'),
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: tokens.mutedInk),
              ),
            ],
            const SizedBox(height: 10),
            Text(
              caps.activeWidgetCount > 0
                  ? s.settingsWidgetsActiveCount(caps.activeWidgetCount)
                  : s.settingsWidgetsNoneActive,
              key: const Key('widgets-active-count-text'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 10),
            FilledButton.tonalIcon(
              key: const Key('pin-countdown-widget-button'),
              onPressed: c.widgetBusy ? null : c.requestPinCountdownWidget,
              icon: const Icon(Icons.widgets_outlined),
              label: Text(s.settingsWidgetsAddButton),
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              key: const Key('discreet-home-widgets-switch'),
              contentPadding: EdgeInsets.zero,
              title: Text(s.settingsWidgetsDiscreetHomeTitle),
              subtitle: Text(
                s.settingsWidgetsDiscreetHomeSubtitle,
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: tokens.mutedInk),
              ),
              value: local.discreetHomeWidgets,
              onChanged: c.widgetBusy ? null : c.setDiscreetHomeWidgets,
            ),
            SwitchListTile(
              key: const Key('lock-screen-full-details-switch'),
              contentPadding: EdgeInsets.zero,
              title: Text(s.settingsWidgetsLockFullTitle),
              subtitle: Text(
                s.settingsWidgetsLockFullSubtitle,
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: tokens.mutedInk),
              ),
              value: local.showFullDetailsOnLockScreen,
              onChanged: c.widgetBusy ? null : c.setShowFullDetailsOnLockScreen,
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.only(top: 12),
              decoration: BoxDecoration(
                border: Border(
                  top: BorderSide(
                    color: tokens.cardBorder.withValues(alpha: 0.28),
                  ),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  SwitchListTile(
                    key: const Key('lock-screen-wallpaper-switch'),
                    contentPadding: EdgeInsets.zero,
                    title: Text(s.settingsLockWallpaperTitle),
                    subtitle: Text(
                      s.settingsLockWallpaperSubtitle,
                      style: Theme.of(context).textTheme.bodySmall
                          ?.copyWith(color: tokens.mutedInk),
                    ),
                    value: local.lockScreenWallpaperEnabled,
                    onChanged: c.widgetBusy
                        ? null
                        : c.setLockScreenWallpaperEnabled,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    s.settingsLockBackdropLabel,
                    style: Theme.of(context).textTheme.labelMedium,
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: <Widget>[
                      ChoiceChip(
                        key: const Key('lock-backdrop-sky-chip'),
                        label: Text(s.settingsLockBackdropSky),
                        selected:
                            local.lockScreenBackdropMode ==
                            LockScreenBackdropMode.sky,
                        onSelected: c.widgetBusy
                            ? null
                            : (_) => c.setLockScreenBackdropMode(
                                LockScreenBackdropMode.sky,
                              ),
                      ),
                      ChoiceChip(
                        key: const Key('lock-backdrop-photo-chip'),
                        label: Text(s.settingsLockBackdropPhoto),
                        selected:
                            local.lockScreenBackdropMode ==
                            LockScreenBackdropMode.photo,
                        onSelected: c.widgetBusy
                            ? null
                            : (_) => c.setLockScreenBackdropMode(
                                LockScreenBackdropMode.photo,
                              ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    key: const Key('lock-screen-pick-photo-button'),
                    onPressed: c.widgetBusy ? null : c.pickLockScreenBasePhoto,
                    icon: const Icon(Icons.photo_library_outlined),
                    label: Text(
                      c.lockScreenBasePhotoPreview != null ||
                              caps.hasLockScreenBasePhoto
                          ? s.settingsLockChangePhotoButton
                          : s.settingsLockChoosePhotoButton,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    s.settingsLockOffsetLabel(activeOffset),
                    style: Theme.of(context).textTheme.labelMedium,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    s.settingsLockOffsetHint,
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: tokens.mutedInk),
                  ),
                  Slider(
                    key: const Key('lock-screen-offset-slider'),
                    min: LocalSceneViewState.minLockScreenOffsetPercent
                        .toDouble(),
                    max: LocalSceneViewState.maxLockScreenOffsetPercent
                        .toDouble(),
                    divisions:
                        LocalSceneViewState.maxLockScreenOffsetPercent -
                        LocalSceneViewState.minLockScreenOffsetPercent,
                    value: activeOffset.toDouble(),
                    label: '$activeOffset%',
                    onChanged: c.widgetBusy
                        ? null
                        : (double v) {
                            setState(() => _draggingOffset = v);
                          },
                    onChangeEnd: c.widgetBusy
                        ? null
                        : (double v) async {
                            final int next = v.round();
                            setState(() => _draggingOffset = null);
                            await c.setLockScreenVerticalOffsetPercent(next);
                          },
                  ),
                  const SizedBox(height: 8),
                  Center(
                    child: Semantics(
                      label: s.settingsLockPreviewCaption,
                      child: _LockScreenMiniPreview(
                        controller: c,
                        strings: s,
                        tokens: tokens,
                        offsetPercent: activeOffset,
                        backdropMode: local.lockScreenBackdropMode,
                        showFullDetails: local.showFullDetailsOnLockScreen,
                        basePhotoPreview: c.lockScreenBasePhotoPreview,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    key: const Key('lock-screen-clear-button'),
                    onPressed:
                        c.widgetBusy ||
                            (!local.lockScreenWallpaperEnabled &&
                                !caps.lockScreenWallpaperEnabled)
                        ? null
                        : () => c.clearLockScreenWallpaper(
                            deleteBasePhoto: false,
                          ),
                    icon: const Icon(Icons.layers_clear_outlined),
                    label: Text(s.settingsLockClearButton),
                  ),
                ],
              ),
            ),
            if (c.widgetBusy) ...<Widget>[
              const SizedBox(height: 8),
              const LinearProgressIndicator(),
            ],
            if (c.widgetFeedback != null) ...<Widget>[
              const SizedBox(height: 8),
              Text(
                c.widgetFeedback!,
                key: const Key('widget-settings-feedback'),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: c.widgetFeedbackIsError
                      ? Theme.of(context).colorScheme.error
                      : tokens.calmAccent,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _LockScreenMiniPreview extends StatelessWidget {
  const _LockScreenMiniPreview({
    required this.controller,
    required this.strings,
    required this.tokens,
    required this.offsetPercent,
    required this.backdropMode,
    required this.showFullDetails,
    required this.basePhotoPreview,
  });

  final DeepSkyController controller;
  final DeepSkyStrings strings;
  final DeepSkyTokens tokens;
  final int offsetPercent;
  final LockScreenBackdropMode backdropMode;
  final bool showFullDetails;
  final Uint8List? basePhotoPreview;

  @override
  Widget build(BuildContext context) {
    final SharedCountdown? active = controller.sceneState.homeCountdown;
    final bool celebratory = controller.sceneState.homeCountdownCelebratory;
    final String remainingText = active == null
        ? ''
        : (celebratory
              ? strings.countdownCelebratoryBadge
              : strings.formatCountdownRemaining(
                  active.targetAtUtc.difference(controller.nowUtc),
                ));
    final double normalizedTop = ((offsetPercent - 15) / 75).clamp(0.18, 0.78);

    return Container(
      key: const Key('lock-screen-wallpaper-preview'),
      width: 156,
      height: 278,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: tokens.cardBorder.withValues(alpha: 0.65),
          width: 1.5,
        ),
        gradient: tokens.wallGradientFor(controller.sceneState.skyPeriod),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            if (backdropMode == LockScreenBackdropMode.photo &&
                basePhotoPreview != null)
              Image.memory(
                basePhotoPreview!,
                fit: BoxFit.cover,
                excludeFromSemantics: true,
              ),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: <Color>[
                    Color(0x4413091E),
                    Color(0x1A190F24),
                    Color(0x6613091E),
                  ],
                ),
              ),
            ),
            const Positioned(
              top: 18,
              left: 0,
              right: 0,
              child: Column(
                children: <Widget>[
                  Icon(
                    Icons.lock_outline_rounded,
                    size: 13,
                    color: Colors.white70,
                  ),
                  SizedBox(height: 2),
                  Text(
                    '21:42',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 22,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            Align(
              alignment: Alignment(0.0, (normalizedTop * 2.0) - 1.0),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: _buildPreviewCard(active, remainingText),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPreviewCard(SharedCountdown? active, String remainingText) {
    final bool discreet = !showFullDetails;
    if (active == null) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: const Color(0xB8251B31),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.white.withValues(alpha: 0.22)),
        ),
        child: Text(
          strings.widgetEmptyPreviewTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 10,
            fontWeight: FontWeight.w600,
          ),
        ),
      );
    }

    if (discreet) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: const Color(0xC4251B31),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.white.withValues(alpha: 0.22)),
        ),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    '✨ ${strings.widgetDiscreetPreviewTitle}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    strings.widgetDiscreetPreviewSubtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white70, fontSize: 8),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 4),
            Text(
              remainingText,
              maxLines: 1,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 9,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        color: const Color(0xD9190F24),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: tokens.calmAccent.withValues(alpha: 0.5)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            '${active.emoji} ${active.title}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 10,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            remainingText,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: tokens.amberSoft,
              fontSize: 9,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}
