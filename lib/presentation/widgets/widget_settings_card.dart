import 'dart:io' show Platform;

import 'package:deep_sky/domain/widget/widget_projection.dart';
import 'package:deep_sky/presentation/deep_sky_controller.dart';
import 'package:deep_sky/presentation/l10n/deep_sky_strings.dart';
import 'package:deep_sky/presentation/screens/lock_screen_editor_page.dart';
import 'package:deep_sky/presentation/theme/deep_sky_theme.dart';
import 'package:deep_sky/presentation/widgets/home_widget_gallery_sheet.dart';
import 'package:deep_sky/presentation/widgets/lock_screen_preview_canvas.dart';
import 'package:deep_sky/scene/local_scene_view_state.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';

/// Calm, scalable Settings view for Android Home widgets, the opt-in `FLAG_LOCK`
/// lock-screen wallpaper, and per-surface discreet privacy controls
/// (`F-13`, `S-02`, `P-07`, `P-09`, `V-02`, `V-07`, `V-08`, `ADR-0015`, `ADR-0016`).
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

  String _buildLockScreenSummary(DeepSkyStrings s, LocalSceneViewState local) {
    final List<String> layers = <String>[
      if (local.lockCountdownEnabled) s.lockEditorCountdownLayer,
      if (local.lockDrawingEnabled) s.lockEditorDrawingLayer,
    ];
    final String layerSummary = layers.isEmpty
        ? s.lockEditorBackgroundOnlySummary
        : layers.join(', ');
    final String backdropSummary =
        local.lockScreenBackdropMode == LockScreenBackdropMode.photo
        ? s.settingsLockBackdropPhoto
        : s.settingsLockBackdropSky;
    return '$layerSummary · $backdropSummary';
  }

  @override
  Widget build(BuildContext context) {
    final DeepSkyController c = controller;
    final DeepSkyStrings s = DeepSkyStrings(c.languageCode);
    final DeepSkyTokens tokens = DeepSkyTheme.tokensOf(context);
    final LocalSceneViewState local = c.localSceneViewState;
    final WidgetCapabilities caps = c.widgetCapabilities;
    final bool isDesktopHost = !kIsWeb && !Platform.isAndroid;
    final bool wallpaperActive =
        local.lockScreenWallpaperEnabled || caps.lockScreenWallpaperEnabled;

    return Column(
      key: const Key('settings-widgets-card'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // 1. Home screen widgets (scalable single-entry gallery)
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
                const SizedBox(height: 12),
                FilledButton.tonalIcon(
                  key: const Key('add-home-widget-button'),
                  onPressed: c.widgetBusy
                      ? null
                      : () => showHomeWidgetGallerySheet(
                          context: context,
                          controller: c,
                        ),
                  icon: const Icon(Icons.widgets_outlined),
                  label: Text(s.settingsWidgetsAddCta),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        // 2. Lock screen (button-based action + single preview entry to unified editor)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        s.settingsLockScreenCardTitle,
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      key: const Key('lock-screen-status-pill'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: wallpaperActive
                            ? tokens.calmAccent.withValues(alpha: 0.16)
                            : tokens.surfaceHigh,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: wallpaperActive
                              ? tokens.calmAccent.withValues(alpha: 0.45)
                              : tokens.cardBorder.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Text(
                        wallpaperActive
                            ? s.settingsLockStatusActive
                            : s.settingsLockStatusInactive,
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: wallpaperActive
                              ? tokens.calmAccent
                              : tokens.mutedInk,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  s.settingsLockWallpaperSubtitle,
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: tokens.mutedInk),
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
                              countdownEnabled: local.lockCountdownEnabled,
                              drawingEnabled: local.lockDrawingEnabled,
                              drawingShape: local.lockDrawingShape,
                              drawingScalePercent:
                                  local.lockDrawingScalePercent,
                              drawingHorizontalOffsetPercent:
                                  local.lockDrawingHorizontalOffsetPercent,
                              drawingVerticalOffsetPercent:
                                  local.lockDrawingVerticalOffsetPercent,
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
                                    color: const Color(0xD913091E),
                                    borderRadius: BorderRadius.circular(999),
                                    border: Border.all(
                                      color: Colors.white.withValues(
                                        alpha: 0.28,
                                      ),
                                    ),
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 5,
                                    ),
                                    child: MediaQuery.withNoTextScaling(
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: <Widget>[
                                          const Icon(
                                            Icons.tune_rounded,
                                            size: 13,
                                            color: Colors.white,
                                          ),
                                          const SizedBox(width: 5),
                                          Flexible(
                                            child: Text(
                                              s.settingsLockPreviewTapHint,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontSize: 11,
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
                  _buildLockScreenSummary(s, local),
                  key: const Key('lock-screen-layout-summary'),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: tokens.mutedInk),
                ),
                const SizedBox(height: 12),
                if (wallpaperActive)
                  OutlinedButton.icon(
                    key: const Key('lock-screen-action-button'),
                    onPressed: c.widgetBusy
                        ? null
                        : () => c.setLockScreenWallpaperEnabled(false),
                    icon: const Icon(Icons.layers_clear_outlined),
                    label: Text(s.settingsLockRemoveButton),
                  )
                else
                  FilledButton.tonalIcon(
                    key: const Key('lock-screen-action-button'),
                    onPressed: c.widgetBusy
                        ? null
                        : () => c.setLockScreenWallpaperEnabled(true),
                    icon: const Icon(Icons.wallpaper_rounded),
                    label: Text(s.settingsLockApplyButton),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        // 3. Privacy (discreet toggles live exclusively on this overview page, `S-02`)
        Card(
          key: const Key('settings-widgets-privacy-card'),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(
                  s.settingsPrivacyCardTitle,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 4),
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
                Divider(
                  height: 12,
                  color: tokens.cardBorder.withValues(alpha: 0.24),
                ),
                SwitchListTile(
                  key: const Key('discreet-lock-screen-switch'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(s.settingsWidgetsDiscreetLockTitle),
                  subtitle: Text(
                    s.settingsWidgetsDiscreetLockSubtitle,
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: tokens.mutedInk),
                  ),
                  value: !local.showFullDetailsOnLockScreen,
                  onChanged: c.widgetBusy
                      ? null
                      : (bool discreet) =>
                            c.setShowFullDetailsOnLockScreen(!discreet),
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
