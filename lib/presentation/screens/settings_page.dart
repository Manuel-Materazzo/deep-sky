import 'dart:async' show unawaited;

import 'package:deep_sky/domain/push_models.dart';
import 'package:deep_sky/domain/update/apk_update_models.dart';
import 'package:deep_sky/domain/widget/widget_projection.dart';
import 'package:deep_sky/presentation/deep_sky_controller.dart';
import 'package:deep_sky/presentation/l10n/deep_sky_strings.dart';
import 'package:deep_sky/presentation/screens/settings/settings_appearance_page.dart';
import 'package:deep_sky/presentation/screens/settings/settings_notifications_page.dart';
import 'package:deep_sky/presentation/screens/settings/settings_profile_page.dart';
import 'package:deep_sky/presentation/screens/settings/settings_section_scaffold.dart';
import 'package:deep_sky/presentation/screens/settings/settings_updates_page.dart';
import 'package:deep_sky/presentation/screens/settings/settings_widgets_page.dart';
import 'package:deep_sky/presentation/theme/deep_sky_theme.dart';
import 'package:deep_sky/scene/local_scene_view_state.dart';
import 'package:material_ui/material_ui.dart';

/// Dedicated Settings hub reachable from the single top-right header action
/// (`S2-D05`, `S2-D09`, `V-02`, `V-07`, `V-08`, `P-09`).
///
/// Organizes preferences into 5 calm, focused sub-pages grouped under
/// "Your home" and "Device & app", each showing a live summary.
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, required this.controller});

  final DeepSkyController controller;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  @override
  void initState() {
    super.initState();
    unawaited(widget.controller.refreshWidgetCapabilities());
  }

  Future<void> _openSection(BuildContext context, Widget page) async {
    await Navigator.of(context)
        .push<void>(MaterialPageRoute<void>(builder: (_) => page));
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (BuildContext context, Widget? child) {
        final DeepSkyController c = widget.controller;
        final DeepSkyStrings s = DeepSkyStrings(c.languageCode);
        final DeepSkyTokens tokens = DeepSkyTheme.tokensOf(context);
        final NativePushStatus? push = c.pushStatus;
        final ApkReleaseManifest? manifest = c.availableUpdate;
        final LocalSceneViewState local = c.localSceneViewState;
        final WidgetCapabilities widgetCaps = c.widgetCapabilities;

        final String profileName = c.identity?.deviceLabel ?? c.deviceLabel;
        final bool pushActive = push != null && push.firebaseInitialized;

        return Scaffold(
          key: const Key('settings-page'),
          appBar: AppBar(
            leading: IconButton(
              key: const Key('settings-back-button'),
              tooltip: MaterialLocalizations.of(context).backButtonTooltip,
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              onPressed: () => Navigator.of(context).maybePop(),
              icon: const Icon(Icons.arrow_back_rounded),
            ),
            title: Text(s.settingsTab),
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            children: <Widget>[
              _SettingsSectionGroup(
                label: s.settingsGroupHome,
                tokens: tokens,
                children: <Widget>[
                  _SettingsHubTile(
                    tileKey: const Key('settings-section-profile'),
                    icon: Icons.person_outline_rounded,
                    title: s.settingsSectionProfileTitle,
                    subtitle: s.settingsProfileSummary(profileName),
                    tokens: tokens,
                    onTap: () => _openSection(
                      context,
                      SettingsProfilePage(controller: c),
                    ),
                  ),
                  _SettingsHubTile(
                    tileKey: const Key('settings-section-appearance'),
                    icon: Icons.palette_outlined,
                    title: s.settingsSectionAppearanceTitle,
                    subtitle: s.settingsAppearanceSummary(
                      isNight: c.isNight,
                      languageCode: c.languageCode,
                    ),
                    tokens: tokens,
                    onTap: () => _openSection(
                      context,
                      SettingsAppearancePage(controller: c),
                    ),
                  ),
                  _SettingsHubTile(
                    tileKey: const Key('settings-section-widgets'),
                    icon: Icons.widgets_outlined,
                    title: s.settingsWidgetsTitle,
                    subtitle: s.settingsWidgetsSummary(
                      activeWidgetCount: widgetCaps.activeWidgetCount,
                      lockWallpaperEnabled:
                          local.lockScreenWallpaperEnabled ||
                          widgetCaps.lockScreenWallpaperEnabled,
                    ),
                    tokens: tokens,
                    onTap: () => _openSection(
                      context,
                      SettingsWidgetsPage(controller: c),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              _SettingsSectionGroup(
                label: s.settingsGroupDevice,
                tokens: tokens,
                children: <Widget>[
                  _SettingsHubTile(
                    tileKey: const Key('settings-section-notifications'),
                    icon: Icons.notifications_none_rounded,
                    title: s.settingsSectionNotificationsTitle,
                    subtitle: s.settingsNotificationsSummary(
                      pushActive: pushActive,
                      quietHoursEnabled: local.quietHoursEnabled,
                      startTime: formatSettingsMinutes(
                        local.quietHoursStartMinutes,
                      ),
                      endTime: formatSettingsMinutes(
                        local.quietHoursEndMinutes,
                      ),
                    ),
                    tokens: tokens,
                    onTap: () => _openSection(
                      context,
                      SettingsNotificationsPage(controller: c),
                    ),
                  ),
                  _SettingsHubTile(
                    tileKey: const Key('settings-section-updates'),
                    icon: Icons.system_update_outlined,
                    title: s.settingsSectionUpdatesTitle,
                    subtitle: s.settingsUpdatesSummary(
                      appVersion: c.capabilities.versionName,
                      packVersion: c.activePackVersion,
                      availableUpdateVersion: manifest?.versionName,
                    ),
                    highlightSubtitle: manifest != null,
                    tokens: tokens,
                    onTap: () => _openSection(
                      context,
                      SettingsUpdatesPage(controller: c),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _SettingsSectionGroup extends StatelessWidget {
  const _SettingsSectionGroup({
    required this.label,
    required this.tokens,
    required this.children,
  });

  final String label;
  final DeepSkyTokens tokens;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final List<Widget> divided = <Widget>[];
    for (int i = 0; i < children.length; i++) {
      if (i > 0) {
        divided.add(
          Divider(
            height: 1,
            thickness: 1,
            indent: 68,
            endIndent: 16,
            color: tokens.cardBorder.withValues(alpha: 0.24),
          ),
        );
      }
      divided.add(children[i]);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.only(left: 8, bottom: 8),
          child: Semantics(
            header: true,
            child: Text(
              label,
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                color: tokens.mutedInk,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
        Card(
          clipBehavior: Clip.antiAlias,
          margin: EdgeInsets.zero,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: divided,
          ),
        ),
      ],
    );
  }
}

class _SettingsHubTile extends StatelessWidget {
  const _SettingsHubTile({
    required this.tileKey,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.tokens,
    required this.onTap,
    this.highlightSubtitle = false,
  });

  final Key tileKey;
  final IconData icon;
  final String title;
  final String subtitle;
  final DeepSkyTokens tokens;
  final VoidCallback onTap;
  final bool highlightSubtitle;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: '$title. $subtitle',
      excludeSemantics: true,
      child: InkWell(
        key: tileKey,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 68),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(
              children: <Widget>[
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: highlightSubtitle
                        ? tokens.calmAccent.withValues(alpha: 0.16)
                        : tokens.surfaceHigh,
                    borderRadius: BorderRadius.circular(DeepSkyTheme.radiusMd),
                  ),
                  child: Icon(
                    icon,
                    size: 20,
                    color: highlightSubtitle
                        ? tokens.calmAccent
                        : tokens.accentText,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        title,
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: highlightSubtitle
                              ? tokens.calmAccent
                              : tokens.mutedInk,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 22,
                  color: tokens.mutedInk,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
