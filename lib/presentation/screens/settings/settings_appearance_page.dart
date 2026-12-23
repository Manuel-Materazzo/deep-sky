import 'package:deep_sky/presentation/deep_sky_controller.dart';
import 'package:deep_sky/presentation/l10n/deep_sky_strings.dart';
import 'package:deep_sky/presentation/screens/settings/settings_section_scaffold.dart';
import 'package:deep_sky/presentation/theme/deep_sky_theme.dart';
import 'package:deep_sky/scene/local_scene_view_state.dart';
import 'package:material_ui/material_ui.dart';

/// Focused Settings sub-page for room atmosphere, theme, motion, and language (`V-06`, `V-07`, `N-07`).
class SettingsAppearancePage extends StatelessWidget {
  const SettingsAppearancePage({super.key, required this.controller});

  final DeepSkyController controller;

  @override
  Widget build(BuildContext context) {
    return SettingsSectionScaffold(
      pageKey: const Key('settings-appearance-page'),
      controller: controller,
      titleBuilder: (DeepSkyStrings s) => s.settingsSectionAppearanceTitle,
      bodyBuilder:
          (
            BuildContext context,
            DeepSkyController c,
            DeepSkyStrings s,
            DeepSkyTokens tokens,
          ) {
            return <Widget>[
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        s.settingsAppearanceRoomCardTitle,
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<SkyTimePreference>(
                        key: const Key('sky-preference-selector'),
                        initialValue: c.localSceneViewState.skyPreference,
                        isExpanded: true,
                        decoration: InputDecoration(
                          labelText: s.skyPreferenceLabel,
                          border: const OutlineInputBorder(),
                        ),
                        items: <DropdownMenuItem<SkyTimePreference>>[
                          for (final SkyTimePreference pref
                              in SkyTimePreference.values)
                            DropdownMenuItem<SkyTimePreference>(
                              value: pref,
                              child: Text(
                                pref.localizedLabel(c.languageCode),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: (SkyTimePreference? pref) {
                          if (pref != null) {
                            c.setSkyPreference(pref);
                          }
                        },
                      ),
                      const SizedBox(height: 8),
                      SwitchListTile(
                        key: const Key('settings-night-mode-switch'),
                        contentPadding: EdgeInsets.zero,
                        title: Text(s.settingsNightMode),
                        value: c.isNight,
                        onChanged: (_) => c.toggleNightMode(),
                      ),
                      SwitchListTile(
                        key: const Key('settings-reduce-motion-switch'),
                        contentPadding: EdgeInsets.zero,
                        title: Text(s.settingsReduceMotion),
                        value: c.reduceMotion,
                        onChanged: (_) => c.toggleReduceMotion(),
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
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        s.settingsAppearanceLanguageCardTitle,
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        key: const Key('settings-language-selector'),
                        initialValue: c.languageCode,
                        isExpanded: true,
                        decoration: InputDecoration(
                          labelText: s.settingsLanguageLabel,
                          border: const OutlineInputBorder(),
                        ),
                        items: const <DropdownMenuItem<String>>[
                          DropdownMenuItem<String>(
                            value: 'it',
                            child: Text('Italiano'),
                          ),
                          DropdownMenuItem<String>(
                            value: 'en',
                            child: Text('English'),
                          ),
                        ],
                        onChanged: (String? v) {
                          if (v != null) {
                            c.setLanguageCode(v);
                          }
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ];
          },
    );
  }
}
