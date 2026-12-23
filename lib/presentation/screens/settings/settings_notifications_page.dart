import 'dart:io' show Platform;

import 'package:deep_sky/domain/push_models.dart';
import 'package:deep_sky/presentation/deep_sky_controller.dart';
import 'package:deep_sky/presentation/l10n/deep_sky_strings.dart';
import 'package:deep_sky/presentation/screens/settings/settings_section_scaffold.dart';
import 'package:deep_sky/presentation/theme/deep_sky_theme.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';

/// Focused Settings sub-page for quiet runtime FCM notifications and quiet hours (`F-16`, `S-02`, `ADR-0006`).
class SettingsNotificationsPage extends StatelessWidget {
  const SettingsNotificationsPage({super.key, required this.controller});

  final DeepSkyController controller;

  Future<void> _pickQuietHourTime(
    BuildContext context,
    DeepSkyController c, {
    required bool isStart,
  }) async {
    final int currentMinutes = isStart
        ? c.localSceneViewState.quietHoursStartMinutes
        : c.localSceneViewState.quietHoursEndMinutes;
    final TimeOfDay? picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
        hour: currentMinutes ~/ 60,
        minute: currentMinutes % 60,
      ),
    );
    if (picked == null) {
      return;
    }
    final int nextMinutes = picked.hour * 60 + picked.minute;
    if (isStart) {
      await c.setQuietHours(startMinutes: nextMinutes);
    } else {
      await c.setQuietHours(endMinutes: nextMinutes);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SettingsSectionScaffold(
      pageKey: const Key('settings-notifications-page'),
      controller: controller,
      titleBuilder: (DeepSkyStrings s) => s.settingsSectionNotificationsTitle,
      bodyBuilder:
          (
            BuildContext context,
            DeepSkyController c,
            DeepSkyStrings s,
            DeepSkyTokens tokens,
          ) {
            final NativePushStatus? push = c.pushStatus;
            return <Widget>[
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Text(
                        s.settingsPushTitle,
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        push != null && push.firebaseInitialized
                            ? s.settingsPushActiveCount(push.receivedCount)
                            : s.settingsPushInactive,
                      ),
                      if (push != null) ...<Widget>[
                        const SizedBox(height: 4),
                        Text(
                          push.hasNotificationPermission
                              ? s.settingsPushPermissionGranted
                              : s.settingsPushPermissionMissing,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                color: push.hasNotificationPermission
                                    ? tokens.mutedInk
                                    : Theme.of(context).colorScheme.error,
                              ),
                        ),
                      ],
                      const SizedBox(height: 10),
                      FilledButton.tonalIcon(
                        key: const Key('enable-push-button'),
                        onPressed: c.busy || c.isOffline || c.isDeviceRevoked
                            ? null
                            : c.enableRuntimePush,
                        icon: const Icon(Icons.notifications_active_outlined),
                        label: Text(s.settingsPushEnableButton),
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        key: const Key('open-notification-settings-button'),
                        onPressed: c.busy ? null : c.openNotificationSettings,
                        icon: const Icon(Icons.settings_applications_outlined),
                        label: Text(s.settingsOpenNotificationSettingsButton),
                      ),
                      if (!kIsWeb && Platform.isWindows) ...<Widget>[
                        const SizedBox(height: 8),
                        Text(
                          s.windowsNotifSettingsNote,
                          key: const Key('windows-notif-settings-note'),
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: tokens.mutedInk),
                        ),
                      ],
                      if (c.busy) ...<Widget>[
                        const SizedBox(height: 8),
                        const LinearProgressIndicator(),
                      ],
                      if (c.pushFeedback != null) ...<Widget>[
                        const SizedBox(height: 8),
                        Text(
                          c.pushFeedback!,
                          key: const Key('push-feedback-text'),
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                color: c.pushFeedbackIsError
                                    ? Theme.of(context).colorScheme.error
                                    : tokens.calmAccent,
                              ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Card(
                key: const Key('settings-quiet-hours-section'),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      SwitchListTile(
                        key: const Key('quiet-hours-switch'),
                        contentPadding: EdgeInsets.zero,
                        title: Text(s.settingsQuietHoursTitle),
                        subtitle: Text(
                          s.settingsQuietHoursSubtitle,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: tokens.mutedInk),
                        ),
                        value: c.localSceneViewState.quietHoursEnabled,
                        onChanged: c.busy
                            ? null
                            : (bool enabled) =>
                                  c.setQuietHours(enabled: enabled),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: <Widget>[
                          OutlinedButton.icon(
                            key: const Key('quiet-hours-start-button'),
                            onPressed: c.busy
                                ? null
                                : () => _pickQuietHourTime(
                                    context,
                                    c,
                                    isStart: true,
                                  ),
                            icon: const Icon(Icons.bedtime_outlined, size: 18),
                            label: Text(
                              '${s.settingsQuietHoursStartLabel}: '
                              '${formatSettingsMinutes(c.localSceneViewState.quietHoursStartMinutes)}',
                            ),
                          ),
                          OutlinedButton.icon(
                            key: const Key('quiet-hours-end-button'),
                            onPressed: c.busy
                                ? null
                                : () => _pickQuietHourTime(
                                    context,
                                    c,
                                    isStart: false,
                                  ),
                            icon: const Icon(Icons.wb_sunny_outlined, size: 18),
                            label: Text(
                              '${s.settingsQuietHoursEndLabel}: '
                              '${formatSettingsMinutes(c.localSceneViewState.quietHoursEndMinutes)}',
                            ),
                          ),
                        ],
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
