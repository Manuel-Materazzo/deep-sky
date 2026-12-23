import 'package:deep_sky/presentation/deep_sky_controller.dart';
import 'package:deep_sky/presentation/l10n/deep_sky_strings.dart';
import 'package:deep_sky/presentation/screens/settings/settings_section_scaffold.dart';
import 'package:deep_sky/presentation/theme/deep_sky_theme.dart';
import 'package:material_ui/material_ui.dart';

/// Focused Settings sub-page for profile name and device slot ownership (`R34-02`, `IR-02`, `P-09`).
class SettingsProfilePage extends StatefulWidget {
  const SettingsProfilePage({super.key, required this.controller});

  final DeepSkyController controller;

  @override
  State<SettingsProfilePage> createState() => _SettingsProfilePageState();
}

class _SettingsProfilePageState extends State<SettingsProfilePage> {
  late final TextEditingController _deviceLabelController =
      TextEditingController(
        text:
            widget.controller.identity?.deviceLabel ??
            widget.controller.deviceLabel,
      );

  @override
  void dispose() {
    _deviceLabelController.dispose();
    super.dispose();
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

  Widget _buildMemberSlotCard(
    BuildContext context,
    DeepSkyController c,
    DeepSkyStrings s,
    DeepSkyTokens tokens,
  ) {
    final String mine = c.identity!.memberSlot!;
    final String title = s.settingsMemberSlotTitle(c.slotDisplayLabel(mine));
    return Card(
      key: const Key('settings-member-slot-row'),
      child: Padding(
        padding: const EdgeInsets.all(16),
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
            const SizedBox(height: 12),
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
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SettingsSectionScaffold(
      pageKey: const Key('settings-profile-page'),
      controller: widget.controller,
      titleBuilder: (DeepSkyStrings s) => s.settingsSectionProfileTitle,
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
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Text(
                        s.settingsProfileCardTitle,
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        s.settingsProfileCardSubtitle,
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(color: tokens.mutedInk),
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
              if (c.canCorrectOwnMemberSlot) ...<Widget>[
                const SizedBox(height: 12),
                _buildMemberSlotCard(context, c, s, tokens),
              ],
            ];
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
