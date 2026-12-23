import 'package:deep_sky/presentation/deep_sky_controller.dart';
import 'package:deep_sky/presentation/l10n/deep_sky_strings.dart';
import 'package:deep_sky/presentation/theme/deep_sky_theme.dart';
import 'package:material_ui/material_ui.dart';

/// Formats a minute-of-day integer (0..1439) as `HH:mm`.
String formatSettingsMinutes(int totalMinutes) {
  final int safe = totalMinutes.clamp(0, 1439);
  final String hh = (safe ~/ 60).toString().padLeft(2, '0');
  final String mm = (safe % 60).toString().padLeft(2, '0');
  return '$hh:$mm';
}

/// Shared scaffold for focused Settings sub-pages (`V-02`, `V-07`, `P-09`).
class SettingsSectionScaffold extends StatelessWidget {
  const SettingsSectionScaffold({
    super.key,
    required this.pageKey,
    required this.controller,
    required this.titleBuilder,
    required this.bodyBuilder,
  });

  final Key pageKey;
  final DeepSkyController controller;
  final String Function(DeepSkyStrings strings) titleBuilder;
  final List<Widget> Function(
    BuildContext context,
    DeepSkyController controller,
    DeepSkyStrings strings,
    DeepSkyTokens tokens,
  )
  bodyBuilder;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (BuildContext context, Widget? child) {
        final DeepSkyStrings strings = DeepSkyStrings(controller.languageCode);
        final DeepSkyTokens tokens = DeepSkyTheme.tokensOf(context);
        return Scaffold(
          key: pageKey,
          appBar: AppBar(
            leading: IconButton(
              key: const Key('settings-subpage-back-button'),
              tooltip: MaterialLocalizations.of(context).backButtonTooltip,
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              onPressed: () => Navigator.of(context).maybePop(),
              icon: const Icon(Icons.arrow_back_rounded),
            ),
            title: Text(titleBuilder(strings)),
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            children: bodyBuilder(context, controller, strings, tokens),
          ),
        );
      },
    );
  }
}
