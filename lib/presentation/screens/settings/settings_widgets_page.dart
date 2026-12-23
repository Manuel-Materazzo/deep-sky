import 'dart:async' show unawaited;

import 'package:deep_sky/presentation/deep_sky_controller.dart';
import 'package:deep_sky/presentation/l10n/deep_sky_strings.dart';
import 'package:deep_sky/presentation/screens/settings/settings_section_scaffold.dart';
import 'package:deep_sky/presentation/theme/deep_sky_theme.dart';
import 'package:deep_sky/presentation/widgets/widget_settings_card.dart';
import 'package:material_ui/material_ui.dart';

/// Focused Settings sub-page for Android Home widgets and lock-screen wallpaper (`F-13`, `S-02`, `ADR-0015`).
class SettingsWidgetsPage extends StatefulWidget {
  const SettingsWidgetsPage({super.key, required this.controller});

  final DeepSkyController controller;

  @override
  State<SettingsWidgetsPage> createState() => _SettingsWidgetsPageState();
}

class _SettingsWidgetsPageState extends State<SettingsWidgetsPage> {
  @override
  void initState() {
    super.initState();
    unawaited(widget.controller.refreshWidgetCapabilities());
  }

  @override
  Widget build(BuildContext context) {
    return SettingsSectionScaffold(
      pageKey: const Key('settings-widgets-page'),
      controller: widget.controller,
      titleBuilder: (DeepSkyStrings s) => s.settingsWidgetsTitle,
      bodyBuilder:
          (
            BuildContext context,
            DeepSkyController c,
            DeepSkyStrings s,
            DeepSkyTokens tokens,
          ) {
            return <Widget>[WidgetSettingsCard(controller: c)];
          },
    );
  }
}
