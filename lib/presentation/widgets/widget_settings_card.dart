import 'dart:io' show Platform;

import 'package:deep_sky/domain/widget/widget_projection.dart';
import 'package:deep_sky/presentation/deep_sky_controller.dart';
import 'package:deep_sky/presentation/l10n/deep_sky_strings.dart';
import 'package:deep_sky/presentation/screens/lock_screen_editor_page.dart';
import 'package:deep_sky/presentation/theme/deep_sky_theme.dart';
import 'package:deep_sky/presentation/widgets/lock_screen_preview_canvas.dart';
import 'package:deep_sky/scene/local_scene_view_state.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';

/// Settings cards for Android Home widgets and the opt-in `FLAG_LOCK`
/// lock-screen wallpaper composer (`S5b-D02`, `S5b-APP-01`, `S-02`, `P-07`, `ADR-0015`).
class WidgetSettingsCard extends StatelessWidget {
  const WidgetSettingsCard({super.key, required this.controller});

  final DeepSkyController controller;

  Future<void> _openEditor(BuildContext context) async {
    await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (BuildContext routeContext) =>
            LockScreenEditorPage(controller: controller),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final DeepSkyController c = controller;
    final DeepSkyStrings s = DeepSkyStrings(c.languageCode);
    final DeepSkyTokens tokens = DeepSkyTheme.tokensOf(context);
    final LocalSceneViewState local = c.localSceneViewState;
    final WidgetCapabilities caps = c.widgetCapabilities;
    final bool isDesktopHost = !kIsWeb && !Platform.isAndroid;

    return Column(
      key: const Key('settings-widgets-card'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(
                  s.settingsHomeWidgetsCardTitle,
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
                OutlinedButton.icon(
                  key: const Key('pin-cardless-countdown-widget-button'),
                  onPressed: c.widgetBusy
                      ? null
                      : () => c.requestPinCountdownWidget(
                          variant: CountdownWidgetVariant.cardless,
                        ),
                  icon: const Icon(Icons.favorite_border_rounded),
                  label: Text(s.settingsWidgetsAddCardlessButton),
                ),
                const SizedBox(height: 8),
                FilledButton.tonalIcon(
                  key: const Key('pin-drawing-widget-button'),
                  onPressed: c.widgetBusy
                      ? null
                      : () => c.requestPinDrawingWidget(
                          variant: CountdownWidgetVariant.card,
                        ),
                  icon: const Icon(Icons.brush_outlined),
                  label: Text(s.settingsAddDrawingCardWidget),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  key: const Key('pin-cardless-drawing-widget-button'),
                  onPressed: c.widgetBusy
                      ? null
                      : () => c.requestPinDrawingWidget(
                          variant: CountdownWidgetVariant.cardless,
                        ),
                  icon: const Icon(Icons.gesture_rounded),
                  label: Text(s.settingsAddDrawingCardlessWidget),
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
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(
                  s.settingsLockScreenCardTitle,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 8),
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
                  onChanged: c.widgetBusy
                      ? null
                      : c.setShowFullDetailsOnLockScreen,
                ),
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
                const SizedBox(height: 14),
                Center(
                  child: Semantics(
                    button: true,
                    label:
                        '${s.settingsLockPreviewCaption}. ${s.settingsLockPreviewTapHint}',
                    child: InkWell(
                      borderRadius: BorderRadius.circular(22),
                      onTap: c.widgetBusy ? null : () => _openEditor(context),
                      child: SizedBox(
                        key: const Key('lock-screen-wallpaper-preview'),
                        height: 280,
                        child: Stack(
                          alignment: Alignment.center,
                          children: <Widget>[
                            LockScreenPreviewCanvas(
                              controller: c,
                              strings: s,
                              tokens: tokens,
                              horizontalOffsetPercent:
                                  local.lockScreenHorizontalOffsetPercent,
                              verticalOffsetPercent:
                                  local.lockScreenVerticalOffsetPercent,
                              cardShape: local.lockScreenCardShape,
                              scalePercent: local.lockScreenScalePercent,
                              backdropMode: local.lockScreenBackdropMode,
                              showFullDetails:
                                  local.showFullDetailsOnLockScreen,
                              basePhotoPreview: c.lockScreenBasePhotoPreview,
                              interactive: false,
                              borderRadius: 22,
                            ),
                            Positioned(
                              bottom: 10,
                              left: 6,
                              right: 6,
                              child: Center(
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: const Color(0xCC13091E),
                                    borderRadius: BorderRadius.circular(999),
                                    border: Border.all(
                                      color: Colors.white.withValues(
                                        alpha: 0.25,
                                      ),
                                    ),
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 4,
                                    ),
                                    child: MediaQuery.withNoTextScaling(
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: <Widget>[
                                          const Icon(
                                            Icons.open_with_rounded,
                                            size: 12,
                                            color: Colors.white,
                                          ),
                                          const SizedBox(width: 4),
                                          Flexible(
                                            child: Text(
                                              s.settingsLockPreviewTapHint,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontSize: 10,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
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
                const SizedBox(height: 8),
                Text(
                  s.lockEditorSummary(
                    shapeLabel: s.lockShapeLabel(
                      local.lockScreenCardShape.storageValue,
                    ),
                    xPercent: local.lockScreenHorizontalOffsetPercent,
                    yPercent: local.lockScreenVerticalOffsetPercent,
                    scalePercent: local.lockScreenScalePercent,
                  ),
                  key: const Key('lock-screen-layout-summary'),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: tokens.mutedInk),
                ),
                const SizedBox(height: 10),
                FilledButton.tonalIcon(
                  key: const Key('lock-screen-open-editor-button'),
                  onPressed: c.widgetBusy ? null : () => _openEditor(context),
                  icon: const Icon(Icons.tune_rounded),
                  label: Text(s.settingsLockCustomizeButton),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  key: const Key('lock-screen-clear-button'),
                  onPressed:
                      c.widgetBusy ||
                          (!local.lockScreenWallpaperEnabled &&
                              !caps.lockScreenWallpaperEnabled)
                      ? null
                      : () =>
                            c.clearLockScreenWallpaper(deleteBasePhoto: false),
                  icon: const Icon(Icons.layers_clear_outlined),
                  label: Text(s.settingsLockClearButton),
                ),
              ],
            ),
          ),
        ),
        if (c.widgetBusy) ...<Widget>[
          const SizedBox(height: 10),
          const LinearProgressIndicator(),
        ],
        if (c.widgetFeedback != null) ...<Widget>[
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              c.widgetFeedback!,
              key: const Key('widget-settings-feedback'),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: c.widgetFeedbackIsError
                    ? Theme.of(context).colorScheme.error
                    : tokens.calmAccent,
              ),
            ),
          ),
        ],
      ],
    );
  }
}
