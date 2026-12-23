import 'package:deep_sky/domain/update/apk_update_models.dart';
import 'package:deep_sky/presentation/deep_sky_controller.dart';
import 'package:deep_sky/presentation/l10n/deep_sky_strings.dart';
import 'package:deep_sky/presentation/screens/settings/settings_section_scaffold.dart';
import 'package:deep_sky/presentation/theme/deep_sky_theme.dart';
import 'package:material_ui/material_ui.dart';

/// Focused Settings sub-page for signed APK updates and home graphics packs (`F-19`, `N-10`, `ADR-0007`, `ADR-0008`).
class SettingsUpdatesPage extends StatefulWidget {
  const SettingsUpdatesPage({super.key, required this.controller});

  final DeepSkyController controller;

  @override
  State<SettingsUpdatesPage> createState() => _SettingsUpdatesPageState();
}

class _SettingsUpdatesPageState extends State<SettingsUpdatesPage> {
  late final TextEditingController _updateSourceController =
      TextEditingController(text: widget.controller.defaultUpdateSource);
  late final TextEditingController _updateKeyController = TextEditingController(
    text: widget.controller.trustedUpdatePublicKeyB64,
  );

  @override
  void dispose() {
    _updateSourceController.dispose();
    _updateKeyController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SettingsSectionScaffold(
      pageKey: const Key('settings-updates-page'),
      controller: widget.controller,
      titleBuilder: (DeepSkyStrings s) => s.settingsSectionUpdatesTitle,
      bodyBuilder:
          (
            BuildContext context,
            DeepSkyController c,
            DeepSkyStrings s,
            DeepSkyTokens tokens,
          ) {
            final ApkReleaseManifest? manifest = c.availableUpdate;
            return <Widget>[
              Card(
                key: const Key('settings-graphics-card'),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Text(
                        s.settingsGraphicsTitle,
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        s.settingsGraphicsActiveVersion(
                          c.activePackVersion,
                          c.activePackIsFileSystem,
                        ),
                        key: const Key('active-graphics-pack-version'),
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                      const SizedBox(height: 10),
                      FilledButton.tonalIcon(
                        key: const Key('force-update-graphics-button'),
                        onPressed:
                            c.busy ||
                                c.contentPackUpdating ||
                                c.isOffline ||
                                c.isDeviceRevoked
                            ? null
                            : c.forceUpdateContentPack,
                        icon: const Icon(Icons.auto_awesome_outlined),
                        label: Text(s.settingsGraphicsUpdateButton),
                      ),
                      if (c.contentPackUpdating) ...<Widget>[
                        const SizedBox(height: 8),
                        const LinearProgressIndicator(),
                      ],
                      if (c.contentPackFeedback != null) ...<Widget>[
                        const SizedBox(height: 8),
                        Text(
                          c.contentPackFeedback!,
                          key: const Key('graphics-update-feedback'),
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: tokens.calmAccent),
                        ),
                      ],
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
                        s.settingsUpdatesTitle,
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        s.settingsVersionLine(
                          c.capabilities.versionName,
                          c.capabilities.versionCode,
                        ),
                      ),
                      const SizedBox(height: 10),
                      DropdownButtonFormField<UpdateChannel>(
                        key: const Key('update-channel-selector'),
                        initialValue: c.updateChannel,
                        isExpanded: true,
                        decoration: InputDecoration(
                          labelText: s.updateChannelLabel,
                          border: const OutlineInputBorder(),
                        ),
                        items: <DropdownMenuItem<UpdateChannel>>[
                          for (final UpdateChannel ch in UpdateChannel.values)
                            DropdownMenuItem<UpdateChannel>(
                              value: ch,
                              child: Text(
                                ch.localizedLabel(c.languageCode),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: c.busy
                            ? null
                            : (UpdateChannel? ch) {
                                if (ch != null) {
                                  c.setUpdateChannel(ch);
                                }
                              },
                      ),
                      const SizedBox(height: 8),
                      ExpansionTile(
                        key: const Key('advanced-update-options-tile'),
                        tilePadding: EdgeInsets.zero,
                        childrenPadding: const EdgeInsets.only(
                          top: 8,
                          bottom: 8,
                        ),
                        title: Text(
                          s.advancedUpdateOptionsLabel,
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                        children: <Widget>[
                          SwitchListTile(
                            key: const Key('allow-custom-update-anchor-switch'),
                            contentPadding: EdgeInsets.zero,
                            title: Text(s.allowCustomUpdateAnchorLabel),
                            subtitle: Text(s.allowCustomUpdateAnchorHint),
                            value: c.allowCustomUpdateTrustAnchor,
                            onChanged: c.busy
                                ? null
                                : c.setAllowCustomUpdateTrustAnchor,
                          ),
                          const SizedBox(height: 8),
                          TextField(
                            controller: _updateSourceController,
                            enabled: c.allowCustomUpdateTrustAnchor && !c.busy,
                            decoration: InputDecoration(
                              labelText: s.updateSourceFieldLabel,
                              border: const OutlineInputBorder(),
                            ),
                          ),
                          const SizedBox(height: 8),
                          TextField(
                            controller: _updateKeyController,
                            enabled: c.allowCustomUpdateTrustAnchor && !c.busy,
                            decoration: InputDecoration(
                              labelText: s.updatePublicKeyFieldLabel,
                              border: const OutlineInputBorder(),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      FilledButton.tonalIcon(
                        onPressed: c.busy
                            ? null
                            : () => c.checkForUpdates(
                                source: _updateSourceController.text,
                                trustedKeyB64: _updateKeyController.text,
                              ),
                        icon: const Icon(Icons.system_update_outlined),
                        label: Text(s.checkUpdatesButton),
                      ),
                      if (manifest != null) ...<Widget>[
                        const SizedBox(height: 8),
                        FilledButton.icon(
                          onPressed: c.busy
                              ? null
                              : () => c.downloadAndInstallUpdate(
                                  source: _updateSourceController.text,
                                ),
                          icon: const Icon(Icons.download_outlined),
                          label: Text(
                            '${s.installUpdateButton} (${manifest.versionName})',
                          ),
                        ),
                      ],
                      if (c.updateDownloadProgress != null) ...<Widget>[
                        const SizedBox(height: 10),
                        LinearProgressIndicator(
                          value: c.updateDownloadProgress,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          s.updateDownloadProgress(
                            (c.updateDownloadProgress! * 100).round(),
                          ),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                      if (c.updateFeedback != null) ...<Widget>[
                        const SizedBox(height: 8),
                        Text(c.updateFeedback!),
                      ],
                    ],
                  ),
                ),
              ),
            ];
          },
    );
  }
}
