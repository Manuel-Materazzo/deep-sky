import 'dart:async';

import 'package:deep_sky/domain/countdown/countdown_models.dart';
import 'package:deep_sky/domain/mood/mood_emoji_utils.dart';
import 'package:deep_sky/presentation/l10n/deep_sky_strings.dart';
import 'package:deep_sky/presentation/theme/deep_sky_theme.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Opens the S3-5 Create / Edit Countdown + shared todo bottom sheet (`F-06`, `S5-D02`, `V-07`).
Future<void> showCountdownEditorSheet({
  required BuildContext context,
  SharedCountdown? initialCountdown,
  required DateTime nowLocal,
  required bool canWrite,
  required DeepSkyStrings strings,
  required Future<Uint8List?> Function() onPickCoverPhoto,
  required Future<Uint8List?> Function(EncryptedBlobRef ref) onLoadCoverBytes,
  Uint8List? Function(EncryptedBlobRef? ref)? peekCoverBytes,
  required Future<bool> Function({
    String? existingCountdownId,
    required String title,
    required String emoji,
    String? location,
    required DateTime targetAtUtc,
    EncryptedBlobRef? existingCoverBlob,
    Uint8List? newCoverPhotoBytes,
    bool removeCoverPhoto,
    required List<CountdownTodoItem> todos,
    List<String> deletedTodoIds,
    required bool notifyPartner,
  })
  onSave,
  Future<bool> Function(SharedCountdown countdown)? onDelete,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (BuildContext sheetContext) {
      return CountdownEditorSheet(
        initialCountdown: initialCountdown,
        nowLocal: nowLocal,
        canWrite: canWrite,
        strings: strings,
        onPickCoverPhoto: onPickCoverPhoto,
        onLoadCoverBytes: onLoadCoverBytes,
        peekCoverBytes: peekCoverBytes,
        onSave: onSave,
        onDelete: onDelete,
      );
    },
  );
}

class CountdownEditorSheet extends StatefulWidget {
  const CountdownEditorSheet({
    super.key,
    this.initialCountdown,
    required this.nowLocal,
    required this.canWrite,
    required this.strings,
    required this.onPickCoverPhoto,
    required this.onLoadCoverBytes,
    this.peekCoverBytes,
    required this.onSave,
    this.onDelete,
  });

  final SharedCountdown? initialCountdown;
  final DateTime nowLocal;
  final bool canWrite;
  final DeepSkyStrings strings;
  final Future<Uint8List?> Function() onPickCoverPhoto;
  final Future<Uint8List?> Function(EncryptedBlobRef ref) onLoadCoverBytes;
  final Uint8List? Function(EncryptedBlobRef? ref)? peekCoverBytes;
  final Future<bool> Function({
    String? existingCountdownId,
    required String title,
    required String emoji,
    String? location,
    required DateTime targetAtUtc,
    EncryptedBlobRef? existingCoverBlob,
    Uint8List? newCoverPhotoBytes,
    bool removeCoverPhoto,
    required List<CountdownTodoItem> todos,
    List<String> deletedTodoIds,
    required bool notifyPartner,
  })
  onSave;
  final Future<bool> Function(SharedCountdown countdown)? onDelete;

  @override
  State<CountdownEditorSheet> createState() => _CountdownEditorSheetState();
}

class _CountdownEditorSheetState extends State<CountdownEditorSheet> {
  static const List<String> _quickEmojis = <String>[
    '🚂',
    '✈️',
    '❤️',
    '🏡',
    '🌊',
    '⛰️',
    '🎄',
    '🎂',
    '🌙',
    '✨',
  ];

  late final TextEditingController _titleController;
  late final TextEditingController _locationController;
  late final TextEditingController _emojiController;
  late final TextEditingController _newTodoController;
  late final FocusNode _emojiFocusNode;
  late String _selectedEmoji;
  late DateTime _targetLocal;
  late List<CountdownTodoItem> _todos;
  final Set<String> _removedTodoIds = <String>{};
  Uint8List? _previewPhotoBytes;
  Uint8List? _newPhotoBytes;
  bool _removeCoverPhoto = false;
  bool _showEmojiPicker = false;
  bool _addingTodo = false;
  bool _saving = false;
  bool _savedFeedback = false;
  String? _inlineError;
  int _localTodoSeq = 0;

  bool get _isEditing => widget.initialCountdown != null;

  @override
  void initState() {
    super.initState();
    final SharedCountdown? existing = widget.initialCountdown;
    _titleController = TextEditingController(text: existing?.title ?? '');
    _locationController = TextEditingController(text: existing?.location ?? '');
    _selectedEmoji = existing?.emoji ?? _quickEmojis.first;
    _emojiController = TextEditingController(text: _selectedEmoji);
    _emojiFocusNode = FocusNode();
    _newTodoController = TextEditingController();
    _targetLocal = existing != null
        ? existing.targetAtUtc.toLocal()
        : DateTime(
            widget.nowLocal.year,
            widget.nowLocal.month,
            widget.nowLocal.day,
            18,
            30,
          ).add(const Duration(days: 7));
    _todos = List<CountdownTodoItem>.from(
      existing?.todos ?? const <CountdownTodoItem>[],
    );

    final EncryptedBlobRef? ref = existing?.coverBlob;
    if (ref != null) {
      _previewPhotoBytes = widget.peekCoverBytes?.call(ref);
      if (_previewPhotoBytes == null) {
        widget.onLoadCoverBytes(ref).then((Uint8List? bytes) {
          if (mounted &&
              bytes != null &&
              !_removeCoverPhoto &&
              _newPhotoBytes == null) {
            setState(() {
              _previewPhotoBytes = bytes;
            });
          }
        });
      }
    }
  }

  @override
  void dispose() {
    _titleController.dispose();
    _locationController.dispose();
    _emojiController.dispose();
    _emojiFocusNode.dispose();
    _newTodoController.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    if (!widget.canWrite || _saving) return;
    final DateTime firstDate = DateTime(widget.nowLocal.year - 2);
    final DateTime lastDate = DateTime(widget.nowLocal.year + 10);
    final DateTime initial = _targetLocal.isBefore(firstDate)
        ? firstDate
        : (_targetLocal.isAfter(lastDate) ? lastDate : _targetLocal);
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: firstDate,
      lastDate: lastDate,
    );
    if (picked != null && mounted) {
      setState(() {
        _targetLocal = DateTime(
          picked.year,
          picked.month,
          picked.day,
          _targetLocal.hour,
          _targetLocal.minute,
        );
      });
    }
  }

  Future<void> _pickTime() async {
    if (!widget.canWrite || _saving) return;
    final TimeOfDay? picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_targetLocal),
    );
    if (picked != null && mounted) {
      setState(() {
        _targetLocal = DateTime(
          _targetLocal.year,
          _targetLocal.month,
          _targetLocal.day,
          picked.hour,
          picked.minute,
        );
      });
    }
  }

  Future<void> _pickPhoto() async {
    if (!widget.canWrite || _saving) return;
    try {
      final Uint8List? bytes = await widget.onPickCoverPhoto();
      if (bytes != null && bytes.isNotEmpty && mounted) {
        setState(() {
          _newPhotoBytes = bytes;
          _previewPhotoBytes = bytes;
          _removeCoverPhoto = false;
          _inlineError = null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _inlineError = widget.strings.countdownPhotoInvalidError;
        });
      }
    }
  }

  void _commitNewTodo() {
    final String text = CountdownTodoItem.clampText(_newTodoController.text);
    if (text.isEmpty) {
      setState(() {
        _addingTodo = false;
      });
      return;
    }
    _localTodoSeq++;
    final String id =
        'todo_${DateTime.now().microsecondsSinceEpoch}_$_localTodoSeq';
    setState(() {
      _todos.add(
        CountdownTodoItem(
          id: id,
          text: text,
          done: false,
          updatedAtUtc: DateTime.now().toUtc(),
        ),
      );
      _newTodoController.clear();
      _addingTodo = false;
    });
  }

  void _toggleTodo(int index) {
    if (!widget.canWrite || _saving) return;
    setState(() {
      final CountdownTodoItem item = _todos[index];
      _todos[index] = item.copyWith(
        done: !item.done,
        updatedAtUtc: DateTime.now().toUtc(),
      );
    });
  }

  void _removeTodo(int index) {
    if (!widget.canWrite || _saving) return;
    setState(() {
      final CountdownTodoItem removed = _todos.removeAt(index);
      if (removed.id.isNotEmpty) {
        _removedTodoIds.add(removed.id);
      }
    });
  }

  bool _metadataChangedFromInitial() {
    final SharedCountdown? initial = widget.initialCountdown;
    if (initial == null) return true;
    final String cleanTitle = SharedCountdown.clampTitle(_titleController.text);
    final String? cleanLoc = SharedCountdown.clampLocation(
      _locationController.text,
    );
    return cleanTitle != initial.title ||
        _selectedEmoji != initial.emoji ||
        cleanLoc != initial.location ||
        _targetLocal.toUtc() != initial.targetAtUtc.toUtc() ||
        _newPhotoBytes != null ||
        (_removeCoverPhoto && initial.coverBlob != null);
  }

  Future<void> _handleSave() async {
    if (!widget.canWrite || _saving) return;
    if (_addingTodo && _newTodoController.text.trim().isNotEmpty) {
      _commitNewTodo();
    }
    final String title = SharedCountdown.clampTitle(_titleController.text);
    if (title.isEmpty) {
      setState(() {
        _inlineError = widget.strings.countdownTitleRequiredError;
      });
      return;
    }
    setState(() {
      _saving = true;
      _inlineError = null;
    });
    final bool notifyPartner = _metadataChangedFromInitial();
    final bool ok = await widget.onSave(
      existingCountdownId: widget.initialCountdown?.countdownId,
      title: title,
      emoji: _selectedEmoji,
      location: _locationController.text,
      targetAtUtc: _targetLocal.toUtc(),
      existingCoverBlob: widget.initialCountdown?.coverBlob,
      newCoverPhotoBytes: _newPhotoBytes,
      removeCoverPhoto: _removeCoverPhoto,
      todos: List<CountdownTodoItem>.unmodifiable(_todos),
      deletedTodoIds: List<String>.unmodifiable(_removedTodoIds),
      notifyPartner: notifyPartner,
    );
    if (!mounted) return;
    if (ok) {
      setState(() {
        _saving = false;
        _savedFeedback = true;
      });
      await Future<void>.delayed(const Duration(milliseconds: 550));
      if (mounted) {
        Navigator.of(context).pop();
      }
    } else {
      setState(() {
        _saving = false;
      });
    }
  }

  Future<void> _handleDelete() async {
    final SharedCountdown? existing = widget.initialCountdown;
    if (existing == null ||
        widget.onDelete == null ||
        !widget.canWrite ||
        _saving) {
      return;
    }
    final DeepSkyStrings s = widget.strings;
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) {
        return AlertDialog(
          title: Text(s.countdownDeleteConfirmTitle),
          content: Text(s.countdownDeleteConfirmBody),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(s.cancel),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(
                s.countdownDeleteAction,
                style: TextStyle(color: Theme.of(ctx).colorScheme.error),
              ),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _saving = true;
    });
    final bool ok = await widget.onDelete!(existing);
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop();
    } else {
      setState(() {
        _saving = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final DeepSkyTokens tokens =
        (Theme.of(context).extension<DeepSkyTokens>() ?? DeepSkyTokens.dark);
    final DeepSkyStrings s = widget.strings;
    final double bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final int doneCount = _todos.where((CountdownTodoItem t) => t.done).length;

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: Container(
        key: const Key('countdown-editor-sheet'),
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.92,
        ),
        decoration: BoxDecoration(
          color: tokens.cardSurface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          border: Border(
            top: BorderSide(color: tokens.cardBorder.withValues(alpha: 0.3)),
          ),
        ),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                // Drag handle
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: tokens.cardBorder.withValues(alpha: 0.55),
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                // Header
                Row(
                  children: <Widget>[
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: tokens.calmAccent,
                        boxShadow: <BoxShadow>[
                          BoxShadow(
                            color: tokens.calmAccent.withValues(alpha: 0.6),
                            blurRadius: 8,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _isEditing
                            ? s.countdownSheetEditTitle
                            : s.countdownSheetNewTitle,
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: Theme.of(context).colorScheme.onSurface,
                            ),
                      ),
                    ),
                    IconButton(
                      key: const Key('countdown-editor-close'),
                      tooltip: s.cancel,
                      onPressed: () => Navigator.of(context).pop(),
                      icon: Icon(Icons.close_rounded, color: tokens.mutedInk),
                    ),
                  ],
                ),
                if (!widget.canWrite) ...<Widget>[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: tokens.surfaceLow,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(
                      s.moodOfflineHint,
                      style: Theme.of(context).textTheme.bodySmall
                          ?.copyWith(color: tokens.mutedInk),
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                // Symbol & Title
                Text(
                  s.countdownSymbolTitleLabel,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: tokens.calmAccent,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.6,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: TextField(
                        key: const Key('countdown-title-input'),
                        controller: _titleController,
                        enabled: widget.canWrite && !_saving,
                        maxLength: SharedCountdown.maxTitleLength,
                        textCapitalization: TextCapitalization.sentences,
                        decoration: InputDecoration(
                          hintText: s.countdownTitleHint,
                          counterText: '',
                          filled: true,
                          fillColor: tokens.surfaceLow,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(16),
                            borderSide: BorderSide(
                              color: tokens.cardBorder.withValues(alpha: 0.25),
                            ),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(16),
                            borderSide: BorderSide(
                              color: tokens.cardBorder.withValues(alpha: 0.25),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Tooltip(
                      message: s.countdownEmojiTooltip,
                      child: InkWell(
                        key: const Key('countdown-emoji-btn'),
                        borderRadius: BorderRadius.circular(14),
                        onTap: widget.canWrite && !_saving
                            ? () {
                                setState(() {
                                  _showEmojiPicker = !_showEmojiPicker;
                                });
                              }
                            : null,
                        child: Container(
                          width: 48,
                          height: 48,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: tokens.surfaceLow,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: _showEmojiPicker
                                  ? tokens.calmAccent
                                  : tokens.cardBorder.withValues(alpha: 0.3),
                            ),
                          ),
                          child: Text(
                            _selectedEmoji,
                            style: const TextStyle(fontSize: 22),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                if (_inlineError != null) ...<Widget>[
                  const SizedBox(height: 6),
                  Text(
                    _inlineError!,
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: Theme.of(context).colorScheme.error),
                  ),
                ],
                if (_showEmojiPicker) ...<Widget>[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: tokens.surfaceLow,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: tokens.cardBorder.withValues(alpha: 0.25),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            Expanded(
                              child: TextField(
                                key: const Key(
                                  'countdown-emoji-keyboard-input',
                                ),
                                controller: _emojiController,
                                focusNode: _emojiFocusNode,
                                enabled: widget.canWrite && !_saving,
                                inputFormatters: <TextInputFormatter>[
                                  const SingleEmojiTextInputFormatter(),
                                ],
                                decoration: InputDecoration(
                                  isDense: true,
                                  hintText: s.moodCustomEmojiTooltip,
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                ),
                                onChanged: (String val) {
                                  final String? single =
                                      MoodEmojiUtils.extractSingleEmoji(val);
                                  if (single != null) {
                                    setState(() {
                                      _selectedEmoji = single;
                                    });
                                  }
                                },
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: _quickEmojis
                              .map((String e) {
                                final bool active = e == _selectedEmoji;
                                return InkWell(
                                  borderRadius: BorderRadius.circular(10),
                                  onTap: () {
                                    setState(() {
                                      _selectedEmoji = e;
                                      _emojiController.text = e;
                                      _showEmojiPicker = false;
                                    });
                                  },
                                  child: Container(
                                    width: 40,
                                    height: 40,
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(10),
                                      color: active
                                          ? tokens.calmAccent.withValues(
                                              alpha: 0.2,
                                            )
                                          : Colors.transparent,
                                      border: Border.all(
                                        color: active
                                            ? tokens.calmAccent
                                            : Colors.transparent,
                                      ),
                                    ),
                                    child: Text(
                                      e,
                                      style: const TextStyle(fontSize: 20),
                                    ),
                                  ),
                                );
                              })
                              .toList(growable: false),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                // Location (optional, manual text only, zero GPS S-05)
                Row(
                  children: <Widget>[
                    Text(
                      s.countdownLocationLabel,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: tokens.mutedInk,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.5,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      s.countdownOptionalTag,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: tokens.mutedInk.withValues(alpha: 0.7),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  key: const Key('countdown-location-input'),
                  controller: _locationController,
                  enabled: widget.canWrite && !_saving,
                  maxLength: SharedCountdown.maxLocationLength,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(
                    hintText: s.countdownLocationHint,
                    counterText: '',
                    prefixIcon: Icon(
                      Icons.location_on_outlined,
                      color: tokens.amberGlow,
                      size: 20,
                    ),
                    filled: true,
                    fillColor: tokens.surfaceLow,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: BorderSide(
                        color: tokens.cardBorder.withValues(alpha: 0.25),
                      ),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: BorderSide(
                        color: tokens.cardBorder.withValues(alpha: 0.25),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                // Date & Time
                Text(
                  s.countdownDateTimeLabel,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: tokens.mutedInk,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.5,
                  ),
                ),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: tokens.surfaceLow,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: tokens.cardBorder.withValues(alpha: 0.25),
                    ),
                  ),
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: _DateTimePill(
                          key: const Key('countdown-date-btn'),
                          icon: Icons.calendar_month_rounded,
                          iconColor: tokens.calmAccent,
                          label: s.countdownDayLabel,
                          value: s.formatCountdownDate(_targetLocal),
                          onTap: widget.canWrite && !_saving ? _pickDate : null,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _DateTimePill(
                          key: const Key('countdown-time-btn'),
                          icon: Icons.schedule_rounded,
                          iconColor: tokens.amberGlow,
                          label: s.countdownTimeLabel,
                          value: s.formatCountdownTime(_targetLocal),
                          onTap: widget.canWrite && !_saving ? _pickTime : null,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                // Cover Photo 16:9
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: <Widget>[
                    Text(
                      s.countdownCoverLabel,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: tokens.mutedInk,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.5,
                      ),
                    ),
                    Text(
                      s.countdownCoverAspectHint,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: tokens.mutedInk.withValues(alpha: 0.7),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: AspectRatio(
                    aspectRatio: 16 / 9,
                    child: Stack(
                      fit: StackFit.expand,
                      children: <Widget>[
                        if (_previewPhotoBytes != null && !_removeCoverPhoto)
                          Image(
                            image: ResizeImage(
                              MemoryImage(_previewPhotoBytes!),
                              width: 1280,
                            ),
                            fit: BoxFit.cover,
                          )
                        else
                          Container(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: <Color>[
                                  tokens.surfaceLow,
                                  tokens.calmAccent.withValues(alpha: 0.22),
                                ],
                              ),
                            ),
                            child: Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  Icon(
                                    Icons.photo_outlined,
                                    size: 28,
                                    color: tokens.mutedInk,
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    s.countdownCoverEmptyHint,
                                    style: Theme.of(context).textTheme.bodySmall
                                        ?.copyWith(color: tokens.mutedInk),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        Positioned(
                          right: 10,
                          bottom: 10,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              if (_previewPhotoBytes != null &&
                                  !_removeCoverPhoto &&
                                  widget.canWrite) ...<Widget>[
                                FilledButton.tonal(
                                  key: const Key('countdown-remove-photo-btn'),
                                  onPressed: _saving
                                      ? null
                                      : () {
                                          setState(() {
                                            _newPhotoBytes = null;
                                            _previewPhotoBytes = null;
                                            _removeCoverPhoto = true;
                                          });
                                        },
                                  style: FilledButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 8,
                                    ),
                                  ),
                                  child: Text(s.countdownRemovePhoto),
                                ),
                                const SizedBox(width: 8),
                              ],
                              FilledButton.tonalIcon(
                                key: const Key('countdown-pick-photo-btn'),
                                onPressed: widget.canWrite && !_saving
                                    ? _pickPhoto
                                    : null,
                                icon: const Icon(
                                  Icons.add_photo_alternate_outlined,
                                  size: 16,
                                ),
                                label: Text(
                                  (_previewPhotoBytes != null &&
                                          !_removeCoverPhoto)
                                      ? s.countdownChangePhoto
                                      : s.countdownPickPhoto,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                // Shared Todo Checklist ("Cose da fare insieme")
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: <Widget>[
                    Text(
                      s.countdownTodosLabel,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: tokens.mutedInk,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.5,
                      ),
                    ),
                    if (_todos.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: tokens.calmAccent.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: tokens.cardBorder.withValues(alpha: 0.25),
                          ),
                        ),
                        child: Text(
                          s.countdownTodosCompletedPill(
                            doneCount,
                            _todos.length,
                          ),
                          key: const Key('countdown-todo-progress-pill'),
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(
                                color: tokens.calmAccent,
                                fontWeight: FontWeight.w600,
                              ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: tokens.surfaceLow,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: tokens.cardBorder.withValues(alpha: 0.25),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      for (int i = 0; i < _todos.length; i++) ...<Widget>[
                        _buildTodoRow(context, tokens, i, _todos[i]),
                        const SizedBox(height: 6),
                      ],
                      if (_addingTodo)
                        Row(
                          children: <Widget>[
                            Expanded(
                              child: TextField(
                                key: const Key('countdown-todo-new-input'),
                                controller: _newTodoController,
                                autofocus: true,
                                maxLength: CountdownTodoItem.maxTextLength,
                                textInputAction: TextInputAction.done,
                                onSubmitted: (_) => _commitNewTodo(),
                                decoration: InputDecoration(
                                  isDense: true,
                                  counterText: '',
                                  hintText: s.countdownTodoAddHint,
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            IconButton(
                              key: const Key('countdown-todo-confirm-add'),
                              onPressed: _commitNewTodo,
                              icon: Icon(
                                Icons.check_circle_rounded,
                                color: tokens.calmAccent,
                              ),
                            ),
                          ],
                        )
                      else
                        OutlinedButton.icon(
                          key: const Key('countdown-todo-add-btn'),
                          onPressed: widget.canWrite && !_saving
                              ? () => setState(() => _addingTodo = true)
                              : null,
                          icon: const Icon(Icons.add_rounded, size: 18),
                          label: Align(
                            alignment: Alignment.centerLeft,
                            child: Text(s.countdownTodoAddHint),
                          ),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: tokens.calmAccent,
                            side: BorderSide(
                              color: tokens.cardBorder.withValues(alpha: 0.35),
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                // Primary CTA
                FilledButton(
                  key: const Key('countdown-save-cta'),
                  onPressed: widget.canWrite && !_saving ? _handleSave : null,
                  style: FilledButton.styleFrom(
                    backgroundColor: _savedFeedback
                        ? tokens.amberGlow
                        : tokens.calmAccent,
                    foregroundColor: const Color(0xFF3D0026),
                    padding: const EdgeInsets.symmetric(vertical: 15),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  child: _saving
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(
                          _savedFeedback
                              ? s.countdownSavedFeedback
                              : (_isEditing
                                    ? s.countdownSaveCta
                                    : s.countdownCreateCta),
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 15,
                          ),
                        ),
                ),
                const SizedBox(height: 6),
                TextButton(
                  key: const Key('countdown-cancel-btn'),
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(s.cancel),
                ),
                if (_isEditing && widget.onDelete != null && widget.canWrite)
                  TextButton.icon(
                    key: const Key('countdown-delete-btn'),
                    onPressed: _saving ? null : _handleDelete,
                    icon: Icon(
                      Icons.delete_outline_rounded,
                      size: 18,
                      color: Theme.of(context).colorScheme.error,
                    ),
                    label: Text(
                      s.countdownDeleteAction,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTodoRow(
    BuildContext context,
    DeepSkyTokens tokens,
    int index,
    CountdownTodoItem item,
  ) {
    return Container(
      key: Key('countdown-todo-row-$index'),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: tokens.cardSurface.withValues(alpha: item.done ? 0.65 : 1.0),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: tokens.cardBorder.withValues(alpha: 0.2)),
      ),
      child: Row(
        children: <Widget>[
          InkWell(
            key: Key('countdown-todo-toggle-$index'),
            borderRadius: BorderRadius.circular(8),
            onTap: widget.canWrite && !_saving
                ? () => _toggleTodo(index)
                : null,
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(7),
                  color: item.done ? tokens.calmAccent : Colors.transparent,
                  border: Border.all(
                    color: item.done
                        ? tokens.calmAccent
                        : tokens.cardBorder.withValues(alpha: 0.6),
                  ),
                ),
                child: item.done
                    ? const Icon(
                        Icons.check_rounded,
                        size: 15,
                        color: Color(0xFF3D0026),
                      )
                    : null,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              item.text,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: item.done
                    ? tokens.mutedInk
                    : Theme.of(context).colorScheme.onSurface,
                decoration: item.done ? TextDecoration.lineThrough : null,
              ),
            ),
          ),
          if (item.done)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: Icon(
                Icons.favorite_outline_rounded,
                size: 16,
                color: tokens.mutedInk.withValues(alpha: 0.65),
              ),
            ),
          if (widget.canWrite)
            IconButton(
              key: Key('countdown-todo-remove-$index'),
              constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
              padding: EdgeInsets.zero,
              onPressed: _saving ? null : () => _removeTodo(index),
              icon: Icon(
                Icons.close_rounded,
                size: 16,
                color: tokens.mutedInk.withValues(alpha: 0.7),
              ),
            ),
        ],
      ),
    );
  }
}

class _DateTimePill extends StatelessWidget {
  const _DateTimePill({
    super.key,
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.value,
    this.onTap,
  });

  final IconData icon;
  final Color iconColor;
  final String label;
  final String value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final DeepSkyTokens tokens =
        (Theme.of(context).extension<DeepSkyTokens>() ?? DeepSkyTokens.dark);
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        decoration: BoxDecoration(
          color: tokens.cardSurface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: tokens.cardBorder.withValues(alpha: 0.2)),
        ),
        child: Row(
          children: <Widget>[
            Icon(icon, color: iconColor, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    label,
                    style: Theme.of(context).textTheme.labelSmall
                        ?.copyWith(color: tokens.mutedInk),
                  ),
                  Text(
                    value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      color: Theme.of(context).colorScheme.onSurface,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
