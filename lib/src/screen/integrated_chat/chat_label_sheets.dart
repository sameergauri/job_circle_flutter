import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:job_circle/src/constants/colors.dart';
import 'package:job_circle/src/model/integrated_chat/chat_conversation_model.dart';
import 'package:job_circle/src/model/integrated_chat/chat_label_model.dart';
import 'package:job_circle/src/provider/integrated_chat/integrated_chat_provider.dart';
import 'package:job_circle/src/services/integrated_chat/integrated_chat_api_service.dart'
    show ChatLabelException;
import 'package:job_circle/src/widgets/text/custom_text.dart';
import 'package:provider/provider.dart';

/// Opens the "New Label" sheet. With [preselectedChats] empty, this is the
/// "+" tab flow (button reads "Add chats", which pushes
/// [LabelChatSelectionScreen] next). With [preselectedChats] non-empty,
/// this is the "Choose label -> + New Label" flow (button reads "Create
/// label" and creates immediately with those chats already attached).
/// Resolves `true` once a label was actually created, all the way back to
/// whichever screen called it.
Future<bool?> showNewLabelSheet(
  BuildContext context, {
  List<ChatConversation> preselectedChats = const [],
}) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => NewLabelSheet(preselectedChats: preselectedChats),
  );
}

/// Opens the "Choose label" sheet for [selectedChats] (1 for a single-chat
/// pick, 2+ for the chat list's multi-select bulk path). Resolves `true`
/// once labels were actually changed.
Future<bool?> showChooseLabelSheet(
  BuildContext context, {
  required List<ChatConversation> selectedChats,
}) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => ChooseLabelSheet(selectedChats: selectedChats),
  );
}

class NewLabelSheet extends StatefulWidget {
  final List<ChatConversation> preselectedChats;

  const NewLabelSheet({super.key, this.preselectedChats = const []});

  @override
  State<NewLabelSheet> createState() => _NewLabelSheetState();
}

class _NewLabelSheetState extends State<NewLabelSheet> {
  final _nameController = TextEditingController();
  final _focusNode = FocusNode();
  bool _showEmojiPicker = false;
  bool _saving = false;
  String? _error;

  bool get _hasPreselected => widget.preselectedChats.isNotEmpty;

  @override
  void dispose() {
    _nameController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _toggleEmojiPicker() {
    setState(() => _showEmojiPicker = !_showEmojiPicker);
    if (_showEmojiPicker) {
      FocusScope.of(context).unfocus();
    } else {
      _focusNode.requestFocus();
    }
  }

  void _insertEmoji(Category? category, Emoji emoji) {
    final text = _nameController.text;
    final selection = _nameController.selection;
    final cursor = selection.start >= 0 ? selection.start : text.length;
    final newText = text.replaceRange(cursor, cursor, emoji.emoji);
    _nameController.value = TextEditingValue(
      text: newText,
      selection: TextSelection.collapsed(offset: cursor + emoji.emoji.length),
    );
    setState(() {});
  }

  int get _currentUserId =>
      context.read<IntegratedChatProvider>().currentUserId ?? 0;

  Future<void> _submit() async {
    final name = _nameController.text.trim();
    if (name.isEmpty || _saving) return;

    if (!_hasPreselected) {
      // "+" tab flow — collect chats next, create once a FAB-checkmark is
      // tapped there.
      final created = await Navigator.push<bool>(
        context,
        MaterialPageRoute(
          builder: (_) => LabelChatSelectionScreen(labelName: name),
        ),
      );
      if (created == true && mounted) Navigator.of(context).pop(true);
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await context.read<IntegratedChatProvider>().createLabel(
        name: name,
        conversationIds: widget.preselectedChats.map((c) => c.id).toList(),
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      setState(() {
        _error = e is ChatLabelException ? e.toString() : 'Could not create label';
      });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final currentUserId = _currentUserId;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        decoration: BoxDecoration(
          color: colors.bottomsheetbgColor,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
        ),
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: customText(
                    title: 'New Label',
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: colors.headingColor,
                  ),
                ),
                IconButton(
                  icon: Icon(Icons.close, color: colors.headingColor),
                  onPressed: () => Navigator.of(context).pop(false),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: TextField(
                    controller: _nameController,
                    focusNode: _focusNode,
                    autofocus: !_showEmojiPicker,
                    maxLength: 60,
                    maxLines: 1,
                    style: TextStyle(color: colors.headingColor),
                    inputFormatters: [FilteringTextInputFormatter.deny('\n')],
                    onTap: () {
                      if (_showEmojiPicker) setState(() => _showEmojiPicker = false);
                    },
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      hintText: 'Example: Work, Friends',
                      hintStyle: TextStyle(color: colors.subTitleColor),
                      counterText: '',
                      filled: true,
                      fillColor: colors.bottomsheerCard1Color,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  icon: Icon(
                    _showEmojiPicker ? Icons.keyboard_rounded : Icons.emoji_emotions_outlined,
                    color: colors.chatIconColor,
                  ),
                  onPressed: _toggleEmojiPicker,
                ),
              ],
            ),
            const SizedBox(height: 6),
            customText(
              title:
                  'Any label you create becomes a filter at the top of the chats page.',
              fontSize: 12,
              color: colors.subTitleColor,
            ),
            if (_hasPreselected) ...[
              const SizedBox(height: 14),
              SizedBox(
                height: 64,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: widget.preselectedChats.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 10),
                  itemBuilder: (context, index) {
                    final chat = widget.preselectedChats[index];
                    final title = chat.displayTitle(currentUserId);
                    final avatar = chat.displayAvatar(currentUserId);
                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CircleAvatar(
                          radius: 20,
                          backgroundColor: chatAvatarColorFor(
                            chat.id,
                          ).withValues(alpha: 0.18),
                          backgroundImage: (avatar != null && avatar.isNotEmpty)
                              ? NetworkImage(avatar)
                              : null,
                          child: (avatar == null || avatar.isEmpty)
                              ? customText(
                                  title: title.isNotEmpty ? title[0].toUpperCase() : '?',
                                  color: chatAvatarColorFor(chat.id),
                                  fontWeight: FontWeight.bold,
                                )
                              : null,
                        ),
                        const SizedBox(height: 4),
                        SizedBox(
                          width: 56,
                          child: customText(
                            title: title,
                            fontSize: 10,
                            color: colors.subTitleColor,
                            textAlign: TextAlign.center,
                            maxlines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 10),
              customText(title: _error!, color: Colors.redAccent, fontSize: 12),
            ],
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: (_nameController.text.trim().isEmpty || _saving)
                    ? null
                    : _submit,
                style: ElevatedButton.styleFrom(
                  backgroundColor: colors.selectedNavTabColor,
                  foregroundColor: colors.buttonTextColor,
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  elevation: 0,
                ),
                child: _saving
                    ? SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: colors.buttonTextColor,
                        ),
                      )
                    : Text(_hasPreselected ? 'Create label' : 'Add chats'),
              ),
            ),
            Offstage(
              offstage: !_showEmojiPicker,
              child: SizedBox(
                height: 280,
                child: EmojiPicker(
                  onEmojiSelected: _insertEmoji,
                  config: Config(
                    emojiViewConfig: EmojiViewConfig(
                      backgroundColor: colors.bgColor ?? Colors.transparent,
                    ),
                    categoryViewConfig: CategoryViewConfig(
                      backgroundColor: colors.appbarColor ?? Colors.transparent,
                      indicatorColor: colors.darkBlue ?? Colors.indigo,
                      iconColor: colors.subTitleColor ?? Colors.grey,
                      iconColorSelected: colors.darkBlue ?? Colors.indigo,
                    ),
                    bottomActionBarConfig: const BottomActionBarConfig(enabled: false),
                    searchViewConfig: const SearchViewConfig(
                      backgroundColor: Colors.transparent,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Add chats" step of the "+" tab New Label flow — select any number of
/// active conversations, then tap the FAB checkmark to actually create
/// [labelName] with those `conversationIds`.
class LabelChatSelectionScreen extends StatefulWidget {
  final String labelName;

  const LabelChatSelectionScreen({super.key, required this.labelName});

  @override
  State<LabelChatSelectionScreen> createState() =>
      _LabelChatSelectionScreenState();
}

class _LabelChatSelectionScreenState extends State<LabelChatSelectionScreen> {
  final Set<int> _selectedIds = {};
  bool _saving = false;

  void _toggle(int conversationId) {
    setState(() {
      if (!_selectedIds.remove(conversationId)) {
        _selectedIds.add(conversationId);
      }
    });
  }

  Future<void> _create() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await context.read<IntegratedChatProvider>().createLabel(
        name: widget.labelName,
        conversationIds: _selectedIds.toList(),
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      setState(() => _saving = false);
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Could not create label: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final provider = context.watch<IntegratedChatProvider>();
    final currentUserId = provider.currentUserId ?? 0;
    final selected = provider.conversations
        .where((c) => _selectedIds.contains(c.id))
        .toList();

    return Scaffold(
      backgroundColor: colors.bgColor,
      appBar: AppBar(
        backgroundColor: colors.appbarColor,
        elevation: 0,
        iconTheme: IconThemeData(color: colors.headingColor),
        title: customText(
          title: 'Add chats',
          fontSize: 16,
          fontWeight: FontWeight.bold,
          color: colors.headingColor,
        ),
      ),
      body: Column(
        children: [
          if (selected.isNotEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: SizedBox(
                height: 70,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: selected.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 10),
                  itemBuilder: (context, index) {
                    final chat = selected[index];
                    final title = chat.displayTitle(currentUserId);
                    final avatar = chat.displayAvatar(currentUserId);
                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Stack(
                          clipBehavior: Clip.none,
                          children: [
                            CircleAvatar(
                              radius: 20,
                              backgroundColor: chatAvatarColorFor(
                                chat.id,
                              ).withValues(alpha: 0.18),
                              backgroundImage:
                                  (avatar != null && avatar.isNotEmpty)
                                  ? NetworkImage(avatar)
                                  : null,
                              child: (avatar == null || avatar.isEmpty)
                                  ? customText(
                                      title: title.isNotEmpty
                                          ? title[0].toUpperCase()
                                          : '?',
                                      color: chatAvatarColorFor(chat.id),
                                      fontWeight: FontWeight.bold,
                                    )
                                  : null,
                            ),
                            Positioned(
                              right: -4,
                              top: -4,
                              child: GestureDetector(
                                onTap: () => _toggle(chat.id),
                                child: Container(
                                  padding: const EdgeInsets.all(2),
                                  decoration: BoxDecoration(
                                    color: colors.bgColor,
                                    shape: BoxShape.circle,
                                  ),
                                  child: Icon(
                                    Icons.cancel,
                                    size: 16,
                                    color: colors.subTitleColor,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        SizedBox(
                          width: 56,
                          child: customText(
                            title: title,
                            fontSize: 10,
                            color: colors.subTitleColor,
                            textAlign: TextAlign.center,
                            maxlines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          Expanded(
            child: ListView.builder(
              itemCount: provider.conversations.length,
              itemBuilder: (context, index) {
                final chat = provider.conversations[index];
                final title = chat.displayTitle(currentUserId);
                final avatar = chat.displayAvatar(currentUserId);
                final isSelected = _selectedIds.contains(chat.id);
                return ListTile(
                  leading: CircleAvatar(
                    backgroundColor: chatAvatarColorFor(
                      chat.id,
                    ).withValues(alpha: 0.18),
                    backgroundImage: (avatar != null && avatar.isNotEmpty)
                        ? NetworkImage(avatar)
                        : null,
                    child: (avatar == null || avatar.isEmpty)
                        ? customText(
                            title: title.isNotEmpty ? title[0].toUpperCase() : '?',
                            color: chatAvatarColorFor(chat.id),
                            fontWeight: FontWeight.bold,
                          )
                        : null,
                  ),
                  title: customText(
                    title: title,
                    fontWeight: FontWeight.w600,
                    color: colors.headingColor,
                  ),
                  trailing: Icon(
                    isSelected ? Icons.check_circle : Icons.radio_button_unchecked,
                    color: isSelected ? colors.selectedNavTabColor : colors.subTitleColor,
                  ),
                  onTap: () => _toggle(chat.id),
                );
              },
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        backgroundColor: colors.selectedNavTabColor,
        onPressed: _saving ? null : _create,
        child: _saving
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
              )
            : const Icon(Icons.check, color: Colors.white),
      ),
    );
  }
}

/// "Choose label" sheet — opened from the chat list's long-press selection
/// AppBar (1+ chats) or the detail screen's 3-dot "Add to label".
class ChooseLabelSheet extends StatefulWidget {
  final List<ChatConversation> selectedChats;

  const ChooseLabelSheet({super.key, required this.selectedChats});

  @override
  State<ChooseLabelSheet> createState() => _ChooseLabelSheetState();
}

class _ChooseLabelSheetState extends State<ChooseLabelSheet> {
  /// Keyed by labelId: whether every selected chat already carries that
  /// label — the checkbox's starting state.
  late Map<int, bool> _initialChecked;
  late Map<int, bool> _checked;
  bool _saving = false;
  String? _error;

  bool get _isSingle => widget.selectedChats.length == 1;

  @override
  void initState() {
    super.initState();
    final selectedIds = widget.selectedChats.map((c) => c.id).toSet();
    final labels = context.read<IntegratedChatProvider>().labels;
    _initialChecked = {
      for (final label in labels)
        label.id: selectedIds.every((id) => label.conversationIds.contains(id)),
    };
    _checked = Map.of(_initialChecked);
  }

  Future<void> _openNewLabel() async {
    final created = await showNewLabelSheet(
      context,
      preselectedChats: widget.selectedChats,
    );
    if (created == true && mounted) Navigator.of(context).pop(true);
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final provider = context.read<IntegratedChatProvider>();
    try {
      if (_isSingle) {
        final labelIds = _checked.entries
            .where((e) => e.value)
            .map((e) => e.key)
            .toList();
        await provider.setConversationLabels(
          conversationId: widget.selectedChats.first.id,
          labelIds: labelIds,
        );
      } else {
        final addLabelIds = <int>[];
        final removeLabelIds = <int>[];
        for (final entry in _checked.entries) {
          final was = _initialChecked[entry.key] ?? false;
          if (entry.value && !was) addLabelIds.add(entry.key);
          if (!entry.value && was) removeLabelIds.add(entry.key);
        }
        if (addLabelIds.isNotEmpty || removeLabelIds.isNotEmpty) {
          await provider.bulkAssignLabels(
            conversationIds: widget.selectedChats.map((c) => c.id).toList(),
            addLabelIds: addLabelIds,
            removeLabelIds: removeLabelIds,
          );
        }
      }
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      setState(() {
        _error = e is ChatLabelException ? e.toString() : 'Could not save labels';
      });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final labels = context.watch<IntegratedChatProvider>().labels;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        decoration: BoxDecoration(
          color: colors.bottomsheetbgColor,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
        ),
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.75,
        ),
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: customText(
                    title: 'Choose label',
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: colors.headingColor,
                  ),
                ),
                IconButton(
                  icon: Icon(Icons.close, color: colors.headingColor),
                  onPressed: () => Navigator.of(context).pop(false),
                ),
              ],
            ),
            InkWell(
              onTap: _openNewLabel,
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(
                  children: [
                    Icon(Icons.add, color: colors.darkBlue),
                    const SizedBox(width: 10),
                    customText(
                      title: 'New Label',
                      fontWeight: FontWeight.w600,
                      color: colors.darkBlue,
                    ),
                  ],
                ),
              ),
            ),
            Flexible(
              child: labels.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.symmetric(vertical: 20),
                      child: customText(
                        title: 'No labels yet — create one above',
                        color: colors.subTitleColor,
                      ),
                    )
                  : ListView.builder(
                      shrinkWrap: true,
                      itemCount: labels.length,
                      itemBuilder: (context, index) {
                        final label = labels[index];
                        final checked = _checked[label.id] ?? false;
                        return CheckboxListTile(
                          value: checked,
                          activeColor: colors.darkBlue,
                          controlAffinity: ListTileControlAffinity.leading,
                          contentPadding: EdgeInsets.zero,
                          title: customText(
                            title: label.name,
                            color: colors.headingColor,
                          ),
                          onChanged: (value) {
                            setState(() => _checked[label.id] = value ?? false);
                          },
                        );
                      },
                    ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 6),
              customText(title: _error!, color: Colors.redAccent, fontSize: 12),
            ],
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: _saving ? null : _save,
                style: ElevatedButton.styleFrom(
                  backgroundColor: colors.selectedNavTabColor,
                  foregroundColor: colors.buttonTextColor,
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  elevation: 0,
                ),
                child: _saving
                    ? SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: colors.buttonTextColor,
                        ),
                      )
                    : const Text('Save'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Opens the "Edit Label" sheet for [label] (rename + draft membership
/// changes, committed together on its own ✓ icon) — the AppBar Edit icon
/// on [ManageLabelScreen].
Future<bool?> showEditLabelSheet(BuildContext context, {required ChatLabel label}) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => EditLabelSheet(label: label),
  );
}

/// Pure multi-select chat picker — resolves the chosen conversationIds via
/// `Navigator.pop`, with no side effects of its own. Chats already in
/// [excludeConversationIds] (already in the label/draft) are hidden
/// entirely so they can't be picked again. Shared by [ManageLabelScreen]'s
/// body "Add chats" (commits immediately) and [EditLabelSheet]'s own "Add
/// chats" (only merges into the sheet's local draft, not saved yet).
class ChatMultiPickerScreen extends StatefulWidget {
  final String title;
  final Set<int> excludeConversationIds;

  const ChatMultiPickerScreen({
    super.key,
    required this.title,
    this.excludeConversationIds = const {},
  });

  @override
  State<ChatMultiPickerScreen> createState() => _ChatMultiPickerScreenState();
}

class _ChatMultiPickerScreenState extends State<ChatMultiPickerScreen> {
  final Set<int> _selected = {};

  void _toggle(int conversationId) {
    setState(() {
      if (!_selected.remove(conversationId)) _selected.add(conversationId);
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final provider = context.watch<IntegratedChatProvider>();
    final currentUserId = provider.currentUserId ?? 0;
    final pickable = provider.conversations
        .where((c) => !widget.excludeConversationIds.contains(c.id))
        .toList();

    return Scaffold(
      backgroundColor: colors.bgColor,
      appBar: AppBar(
        backgroundColor: colors.appbarColor,
        elevation: 0,
        iconTheme: IconThemeData(color: colors.headingColor),
        title: customText(
          title: widget.title,
          fontSize: 16,
          fontWeight: FontWeight.bold,
          color: colors.headingColor,
        ),
      ),
      body: pickable.isEmpty
          ? Center(
              child: customText(
                title: 'No more chats to add',
                color: colors.subTitleColor,
              ),
            )
          : ListView.builder(
              itemCount: pickable.length,
              itemBuilder: (context, index) {
                final chat = pickable[index];
                final title = chat.displayTitle(currentUserId);
                final avatar = chat.displayAvatar(currentUserId);
                final selected = _selected.contains(chat.id);
                return ListTile(
                  leading: CircleAvatar(
                    backgroundColor: chatAvatarColorFor(
                      chat.id,
                    ).withValues(alpha: 0.18),
                    backgroundImage: (avatar != null && avatar.isNotEmpty)
                        ? NetworkImage(avatar)
                        : null,
                    child: (avatar == null || avatar.isEmpty)
                        ? customText(
                            title: title.isNotEmpty ? title[0].toUpperCase() : '?',
                            color: chatAvatarColorFor(chat.id),
                            fontWeight: FontWeight.bold,
                          )
                        : null,
                  ),
                  title: customText(
                    title: title,
                    fontWeight: FontWeight.w600,
                    color: colors.headingColor,
                  ),
                  trailing: Icon(
                    selected ? Icons.check_circle : Icons.radio_button_unchecked,
                    color: selected ? colors.selectedNavTabColor : colors.subTitleColor,
                  ),
                  onTap: () => _toggle(chat.id),
                );
              },
            ),
      floatingActionButton: FloatingActionButton(
        backgroundColor: colors.selectedNavTabColor,
        onPressed: _selected.isEmpty
            ? null
            : () => Navigator.pop(context, _selected),
        child: const Icon(Icons.check, color: Colors.white),
      ),
    );
  }
}

/// "Edit Label" sheet (opened from [ManageLabelScreen]'s AppBar Edit
/// icon) — rename + draft add/remove membership changes, all committed
/// together by the top-right ✓ icon.
class EditLabelSheet extends StatefulWidget {
  final ChatLabel label;

  const EditLabelSheet({super.key, required this.label});

  @override
  State<EditLabelSheet> createState() => _EditLabelSheetState();
}

class _EditLabelSheetState extends State<EditLabelSheet> {
  late final TextEditingController _nameController;
  final _focusNode = FocusNode();
  bool _showEmojiPicker = false;
  late Set<int> _draftIds;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.label.name);
    _draftIds = widget.label.conversationIds.toSet();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _toggleEmojiPicker() {
    setState(() => _showEmojiPicker = !_showEmojiPicker);
    if (_showEmojiPicker) {
      FocusScope.of(context).unfocus();
    } else {
      _focusNode.requestFocus();
    }
  }

  void _insertEmoji(Category? category, Emoji emoji) {
    final text = _nameController.text;
    final selection = _nameController.selection;
    final cursor = selection.start >= 0 ? selection.start : text.length;
    final newText = text.replaceRange(cursor, cursor, emoji.emoji);
    _nameController.value = TextEditingValue(
      text: newText,
      selection: TextSelection.collapsed(offset: cursor + emoji.emoji.length),
    );
    setState(() {});
  }

  Future<void> _openAddChats() async {
    final selected = await Navigator.push<Set<int>>(
      context,
      MaterialPageRoute(
        builder: (_) => ChatMultiPickerScreen(
          title: 'Add chats',
          excludeConversationIds: _draftIds,
        ),
      ),
    );
    if (selected == null || selected.isEmpty || !mounted) return;
    setState(() => _draftIds.addAll(selected));
  }

  void _removeDraft(int conversationId) {
    setState(() => _draftIds.remove(conversationId));
  }

  Future<void> _save() async {
    final name = _nameController.text.trim();
    if (name.isEmpty || _saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final original = widget.label.conversationIds.toSet();
    final added = _draftIds.difference(original);
    final removed = original.difference(_draftIds);
    try {
      await context.read<IntegratedChatProvider>().saveLabelEdits(
        labelId: widget.label.id,
        name: name,
        addedConversationIds: added,
        removedConversationIds: removed,
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      setState(() {
        _error = e is ChatLabelException ? e.toString() : 'Could not save changes';
      });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final provider = context.watch<IntegratedChatProvider>();
    final currentUserId = provider.currentUserId ?? 0;
    final draftChats = provider.conversations
        .where((c) => _draftIds.contains(c.id))
        .toList();

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        decoration: BoxDecoration(
          color: colors.bottomsheetbgColor,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
        ),
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.85,
        ),
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                IconButton(
                  icon: Icon(Icons.close, color: colors.headingColor),
                  onPressed: () => Navigator.of(context).pop(false),
                ),
                Expanded(
                  child: customText(
                    title: 'Edit Label',
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: colors.headingColor,
                    textAlign: TextAlign.center,
                  ),
                ),
                IconButton(
                  icon: _saving
                      ? SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: colors.darkBlue,
                          ),
                        )
                      : Icon(Icons.check, color: colors.darkBlue),
                  onPressed: _saving ? null : _save,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: TextField(
                    controller: _nameController,
                    focusNode: _focusNode,
                    autofocus: !_showEmojiPicker,
                    maxLength: 60,
                    maxLines: 1,
                    style: TextStyle(color: colors.headingColor),
                    inputFormatters: [FilteringTextInputFormatter.deny('\n')],
                    onTap: () {
                      if (_showEmojiPicker) setState(() => _showEmojiPicker = false);
                    },
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      hintText: 'Example: Work, Friends',
                      hintStyle: TextStyle(color: colors.subTitleColor),
                      counterText: '',
                      filled: true,
                      fillColor: colors.bottomsheerCard1Color,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  icon: Icon(
                    _showEmojiPicker ? Icons.keyboard_rounded : Icons.emoji_emotions_outlined,
                    color: colors.chatIconColor,
                  ),
                  onPressed: _toggleEmojiPicker,
                ),
              ],
            ),
            const SizedBox(height: 10),
            InkWell(
              onTap: _openAddChats,
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(
                  children: [
                    Icon(Icons.add, color: colors.darkBlue),
                    const SizedBox(width: 10),
                    customText(
                      title: 'Add chats',
                      fontWeight: FontWeight.w600,
                      color: colors.darkBlue,
                    ),
                  ],
                ),
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 6),
              customText(title: _error!, color: Colors.redAccent, fontSize: 12),
            ],
            const SizedBox(height: 6),
            Flexible(
              child: draftChats.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      child: customText(
                        title: 'No chats in this label yet',
                        color: colors.subTitleColor,
                      ),
                    )
                  : ListView.builder(
                      shrinkWrap: true,
                      itemCount: draftChats.length,
                      itemBuilder: (context, index) {
                        final chat = draftChats[index];
                        final title = chat.displayTitle(currentUserId);
                        final avatar = chat.displayAvatar(currentUserId);
                        return ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: CircleAvatar(
                            backgroundColor: chatAvatarColorFor(
                              chat.id,
                            ).withValues(alpha: 0.18),
                            backgroundImage: (avatar != null && avatar.isNotEmpty)
                                ? NetworkImage(avatar)
                                : null,
                            child: (avatar == null || avatar.isEmpty)
                                ? customText(
                                    title: title.isNotEmpty
                                        ? title[0].toUpperCase()
                                        : '?',
                                    color: chatAvatarColorFor(chat.id),
                                    fontWeight: FontWeight.bold,
                                  )
                                : null,
                          ),
                          title: customText(
                            title: title,
                            color: colors.headingColor,
                            fontWeight: FontWeight.w600,
                          ),
                          trailing: IconButton(
                            icon: Icon(
                              Icons.close,
                              size: 20,
                              color: colors.subTitleColor,
                            ),
                            onPressed: () => _removeDraft(chat.id),
                          ),
                        );
                      },
                    ),
            ),
            Offstage(
              offstage: !_showEmojiPicker,
              child: SizedBox(
                height: 280,
                child: EmojiPicker(
                  onEmojiSelected: _insertEmoji,
                  config: Config(
                    emojiViewConfig: EmojiViewConfig(
                      backgroundColor: colors.bgColor ?? Colors.transparent,
                    ),
                    categoryViewConfig: CategoryViewConfig(
                      backgroundColor: colors.appbarColor ?? Colors.transparent,
                      indicatorColor: colors.darkBlue ?? Colors.indigo,
                      iconColor: colors.subTitleColor ?? Colors.grey,
                      iconColorSelected: colors.darkBlue ?? Colors.indigo,
                    ),
                    bottomActionBarConfig: const BottomActionBarConfig(enabled: false),
                    searchViewConfig: const SearchViewConfig(
                      backgroundColor: Colors.transparent,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
