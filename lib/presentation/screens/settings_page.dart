import 'dart:async' show unawaited;
import 'dart:io' show Platform;

import 'package:deep_sky/domain/push_models.dart';
import 'package:deep_sky/domain/update/apk_update_models.dart';
import 'package:deep_sky/presentation/deep_sky_controller.dart';
import 'package:deep_sky/presentation/l10n/deep_sky_strings.dart';
import 'package:deep_sky/presentation/theme/deep_sky_theme.dart';
import 'package:deep_sky/presentation/widgets/widget_settings_card.dart';
import 'package:deep_sky/scene/local_scene_view_state.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';

/// Dedicated Settings screen reachable from the single top-right header action (`S2-D05`, `S2-D09`).
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, required this.controller});

  final DeepSkyController controller;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late final TextEditingController _deviceLabelController =
      TextEditingController(
        text:
            widget.controller.identity?.deviceLabel ??
            widget.controller.deviceLabel,
      );
  late final TextEditingController _updateSourceController =
      TextEditingController(text: widget.controller.defaultUpdateSource);
  late final TextEditingController _updateKeyController = TextEditingController(
    text: widget.controller.trustedUpdatePublicKeyB64,
  );

  @override
  void initState() {
    super.initState();
    unawaited(widget.controller.refreshWidgetCapabilities());
  }

  @override
  void dispose() {
    _deviceLabelController.dispose();
    _updateSourceController.dispose();
    _updateKeyController.dispose();
    super.dispose();
  }

  static String _formatMinutes(int totalMinutes) {
    final int safe = totalMinutes.clamp(0, 1439);
    final String hh = (safe ~/ 60).toString().padLeft(2, '0');
    final String mm = (safe % 60).toString().padLeft(2, '0');
    return '$hh:$mm';
  }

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

  /// Deliberate slot correction (`R34-02`, `IR-02`): chooser, then a plain-language confirmation.
  Future<void> _changeMemberSlot(
    BuildContext context,
    DeepSkyController c,
    DeepSkyStrings s,
  ) async {
    final String? current = c.identity?.memberSlot;
    final String? picked = await showDialog<String>(
      context: context,
      builder: (BuildContext dialogContext) =>
          _MemberSlotChooserDialog(controller: c, current: current),
    );
    if (picked == null || picked == current || !context.mounted) {
      return;
    }
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        key: const Key('member-slot-confirm-dialog'),
        title: Text(s.memberSlotConfirmTitle(c.slotDisplayLabel(picked))),
        content: Text(s.memberSlotConfirmBody),
        actions: <Widget>[
          TextButton(
            key: const Key('member-slot-confirm-cancel'),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(s.cancel),
          ),
          FilledButton(
            key: const Key('member-slot-confirm-button'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(s.memberSlotConfirmButton),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await c.assignOwnMemberSlot(picked);
    }
  }

  Widget _buildMemberSlotRow(
    BuildContext context,
    DeepSkyController c,
    DeepSkyStrings s,
    DeepSkyTokens tokens,
  ) {
    final String mine = c.identity!.memberSlot!;
    final String title = s.settingsMemberSlotTitle(c.slotDisplayLabel(mine));
    return Container(
      key: const Key('settings-member-slot-row'),
      margin: const EdgeInsets.only(top: 16),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: tokens.surfaceHigh.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(DeepSkyTheme.radiusLg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Semantics(
            container: true,
            label: '$title. ${s.settingsMemberSlotSubtitle}',
            excludeSemantics: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(title, style: Theme.of(context).textTheme.titleSmall),
                const SizedBox(height: 4),
                Text(
                  s.settingsMemberSlotSubtitle,
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: tokens.mutedInk),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Semantics(
              button: true,
              label: '${s.settingsMemberSlotChangeButton}. $title',
              excludeSemantics: true,
              child: OutlinedButton(
                key: const Key('settings-member-slot-change-button'),
                onPressed: c.busy || c.isOffline || c.isDeviceRevoked
                    ? null
                    : () => _changeMemberSlot(context, c, s),
                child: Text(s.settingsMemberSlotChangeButton),
              ),
            ),
          ),
        ],
      ),
    );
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
            padding: const EdgeInsets.all(16),
            children: <Widget>[
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Text(
                        s.settingsProfileCardTitle,
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        s.settingsProfileCardSubtitle,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        key: const Key('settings-device-label-field'),
                        controller: _deviceLabelController,
                        maxLength: 64,
                        textCapitalization: TextCapitalization.words,
                        decoration: InputDecoration(
                          labelText: s.spaceSetupInputLabel,
                          counterText: '',
                          border: const OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 10),
                      FilledButton.tonalIcon(
                        key: const Key('settings-save-device-label-button'),
                        onPressed: c.busy || c.isOffline || c.isDeviceRevoked
                            ? null
                            : () => c.updateDeviceLabelFromSettings(
                                _deviceLabelController.text,
                              ),
                        icon: const Icon(Icons.check_rounded, size: 18),
                        label: Text(s.settingsSaveNameButton),
                      ),
                      if (c.canCorrectOwnMemberSlot)
                        _buildMemberSlotRow(context, c, s, tokens),
                      if (c.statusNotice != null) ...<Widget>[
                        const SizedBox(height: 8),
                        Text(
                          c.statusNotice!,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: tokens.calmAccent),
                        ),
                      ],
                      if (c.errorNotice != null) ...<Widget>[
                        const SizedBox(height: 8),
                        Text(
                          c.errorNotice!,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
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
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        s.settingsPrefsTitle,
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
                        contentPadding: EdgeInsets.zero,
                        title: Text(s.settingsNightMode),
                        value: c.isNight,
                        onChanged: (_) => c.toggleNightMode(),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(s.settingsReduceMotion),
                        value: c.reduceMotion,
                        onChanged: (_) => c.toggleReduceMotion(),
                      ),
                      const SizedBox(height: 4),
                      DropdownButtonFormField<String>(
                        key: const Key('settings-language-selector'),
                        initialValue: c.languageCode,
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
              const SizedBox(height: 12),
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
              WidgetSettingsCard(controller: c),
              const SizedBox(height: 12),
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
                      const SizedBox(height: 12),
                      Container(
                        key: const Key('settings-quiet-hours-section'),
                        padding: const EdgeInsets.only(top: 8),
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
                            const SizedBox(height: 4),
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
                                  icon: const Icon(
                                    Icons.bedtime_outlined,
                                    size: 18,
                                  ),
                                  label: Text(
                                    '${s.settingsQuietHoursStartLabel}: '
                                    '${_formatMinutes(c.localSceneViewState.quietHoursStartMinutes)}',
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
                                  icon: const Icon(
                                    Icons.wb_sunny_outlined,
                                    size: 18,
                                  ),
                                  label: Text(
                                    '${s.settingsQuietHoursEndLabel}: '
                                    '${_formatMinutes(c.localSceneViewState.quietHoursEndMinutes)}',
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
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
            ],
          ),
        );
      },
    );
  }
}

class _MemberSlotChooserDialog extends StatefulWidget {
  const _MemberSlotChooserDialog({
    required this.controller,
    required this.current,
  });

  final DeepSkyController controller;
  final String? current;

  @override
  State<_MemberSlotChooserDialog> createState() =>
      _MemberSlotChooserDialogState();
}

class _MemberSlotChooserDialogState extends State<_MemberSlotChooserDialog> {
  late String? _selected = widget.current;

  @override
  Widget build(BuildContext context) {
    final DeepSkyController c = widget.controller;
    final DeepSkyStrings s = DeepSkyStrings(c.languageCode);
    final DeepSkyTokens tokens = DeepSkyTheme.tokensOf(context);
    final String? selected = _selected;
    final String? warningName = selected != null && selected != widget.current
        ? c.slotConflictLabel(selected, c.identity?.deviceLabel ?? '')
        : null;
    return AlertDialog(
      key: const Key('member-slot-chooser-dialog'),
      title: Text(s.memberSlotChooserTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (final String slot in <String>['A', 'B'])
                ChoiceChip(
                  key: Key('member-slot-choice-$slot'),
                  label: Text(
                    s.spaceSetupSlotOption(c.slotDisplayLabel(slot), slot),
                  ),
                  selected: selected == slot,
                  onSelected: (_) => setState(() => _selected = slot),
                ),
            ],
          ),
          if (warningName != null) ...<Widget>[
            const SizedBox(height: 12),
            Semantics(
              liveRegion: true,
              child: Text(
                s.memberSlotConflictWarning(warningName),
                key: const Key('member-slot-conflict-warning'),
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: tokens.mutedInk),
              ),
            ),
          ],
        ],
      ),
      actions: <Widget>[
        TextButton(
          key: const Key('member-slot-chooser-cancel'),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(s.cancel),
        ),
        FilledButton(
          key: const Key('member-slot-chooser-continue'),
          onPressed: selected == null || selected == widget.current
              ? null
              : () => Navigator.of(context).pop(selected),
          child: Text(s.memberSlotChooserContinue),
        ),
      ],
    );
  }
}
