import 'package:flutter/material.dart';
import 'package:job_circle/src/constants/colors.dart';
import 'package:job_circle/src/constants/custom_snackbar.dart';
import 'package:job_circle/src/model/integrated_chat/chat_label_model.dart';
import 'package:job_circle/src/provider/integrated_chat/integrated_chat_provider.dart';
import 'package:job_circle/src/screen/integrated_chat/chat_label_sheets.dart';
import 'package:job_circle/src/screen/integrated_chat/manage_individual_label_screen.dart';
import 'package:job_circle/src/services/integrated_chat/integrated_chat_api_service.dart'
    show ChatLabelException;
import 'package:job_circle/src/widgets/text/custom_text.dart';
import 'package:provider/provider.dart';

/// Full list of every custom label — opened from "Manage Labels" on
/// [ChatSettingsScreen]. Tapping a row opens [ManageIndividualLabelScreen]
/// for that label (same screen the chat list's own "Manage {label}" footer
/// opens), its 3-dot menu offers "Edit" (the same [EditLabelSheet] as
/// everywhere else), the FAB creates a new label via the same
/// [showNewLabelSheet] flow as the chat list's "+" button, and the
/// AppBar's reorder icon enters a drag-and-drop Reorder Mode that saves via
/// `PUT /api/v1/chat/labels/reorder`.
class ManageLabelsScreen extends StatefulWidget {
  const ManageLabelsScreen({super.key});

  @override
  State<ManageLabelsScreen> createState() => _ManageLabelsScreenState();
}

class _ManageLabelsScreenState extends State<ManageLabelsScreen> {
  bool _reordering = false;
  bool _savingReorder = false;
  List<ChatLabel> _draftLabels = [];

  @override
  void initState() {
    super.initState();
    // No socket event exists for labels — keep this screen's copy fresh on
    // open, same sync rule as the chat list / app resume.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<IntegratedChatProvider>().loadLabels();
    });
  }

  Future<void> _openLabel(ChatLabel label) async {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ManageIndividualLabelScreen(labelId: label.id),
      ),
    );
  }

  Future<void> _openEditSheet(ChatLabel label) async {
    await showEditLabelSheet(context, label: label);
  }

  Future<void> _openNewLabelSheet() async {
    await showNewLabelSheet(context);
  }

  void _enterReorderMode(List<ChatLabel> currentLabels) {
    setState(() {
      _reordering = true;
      _draftLabels = List.of(currentLabels);
    });
  }

  void _cancelReorder() {
    setState(() {
      _reordering = false;
      _draftLabels = [];
    });
  }

  // `onReorderItem` (unlike the deprecated `onReorder`) already adjusts
  // newIndex for the removed item at oldIndex, so no manual -1 here.
  void _handleReorder(int oldIndex, int newIndex) {
    setState(() {
      final item = _draftLabels.removeAt(oldIndex);
      _draftLabels.insert(newIndex, item);
    });
  }

  Future<void> _saveReorder() async {
    if (_savingReorder) return;
    setState(() => _savingReorder = true);
    try {
      await context.read<IntegratedChatProvider>().reorderLabels(
        _draftLabels.map((l) => l.id).toList(),
      );
      if (mounted) {
        setState(() {
          _reordering = false;
          _draftLabels = [];
        });
      }
    } catch (e) {
      if (mounted) {
        CustomSnackbar.show(
          e is ChatLabelException ? e.toString() : 'Could not save label order',
          true,
        );
      }
    } finally {
      if (mounted) setState(() => _savingReorder = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final provider = context.watch<IntegratedChatProvider>();
    final labels = provider.labels;
    final displayLabels = _reordering ? _draftLabels : labels;

    return Scaffold(
      backgroundColor: colors.bgColor,
      appBar: AppBar(
        backgroundColor: colors.appbarColor,
        elevation: 0,
        iconTheme: IconThemeData(color: colors.headingColor),
        title: customText(
          title: _reordering ? 'Reorder Labels' : 'Manage Labels',
          fontSize: 16,
          fontWeight: FontWeight.bold,
          color: colors.headingColor,
        ),
        actions: [
          if (labels.isNotEmpty || _reordering)
            IconButton(
              tooltip: _reordering ? 'Cancel reorder' : 'Reorder labels',
              icon: Icon(
                _reordering ? Icons.close : Icons.reorder,
                color: colors.headingColor,
              ),
              onPressed: _reordering
                  ? _cancelReorder
                  : () => _enterReorderMode(labels),
            ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        backgroundColor: colors.selectedNavTabColor,
        tooltip: _reordering ? 'Save order' : 'New label',
        onPressed: _reordering
            ? (_savingReorder ? null : () => _saveReorder())
            : () => _openNewLabelSheet(),
        child: _savingReorder
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white,
                ),
              )
            : Icon(_reordering ? Icons.check : Icons.add, color: Colors.white),
      ),
      body: displayLabels.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 32),
                child: customText(
                  title: 'No labels yet — tap + to create one',
                  color: colors.subTitleColor,
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : _reordering
          ? ReorderableListView.builder(
              padding: const EdgeInsets.symmetric(vertical: 8),
              buildDefaultDragHandles: false,
              itemCount: displayLabels.length,
              onReorderItem: _handleReorder,
              itemBuilder: (context, index) {
                final label = displayLabels[index];
                final color = chatLabelColorFor(label.id);
                return ListTile(
                  key: ValueKey(label.id),
                  leading: CircleAvatar(
                    backgroundColor: color.withValues(alpha: 0.18),
                    child: Icon(Icons.label, color: color),
                  ),
                  title: customText(
                    title: label.name,
                    fontWeight: FontWeight.w600,
                    color: colors.headingColor,
                    maxlines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: ReorderableDragStartListener(
                    index: index,
                    child: Icon(Icons.drag_handle, color: colors.subTitleColor),
                  ),
                );
              },
            )
          : ListView.separated(
              padding: const EdgeInsets.symmetric(vertical: 8),
              itemCount: displayLabels.length,
              separatorBuilder: (context, index) => Divider(
                height: 1,
                indent: 72,
                color: (colors.subTitleColor ?? Colors.grey).withValues(
                  alpha: 0.15,
                ),
              ),
              itemBuilder: (context, index) {
                final label = displayLabels[index];
                final color = chatLabelColorFor(label.id);
                return ListTile(
                  leading: CircleAvatar(
                    backgroundColor: color.withValues(alpha: 0.18),
                    child: Icon(Icons.label, color: color),
                  ),
                  title: customText(
                    title: label.name,
                    fontWeight: FontWeight.w600,
                    color: colors.headingColor,
                    maxlines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: customText(
                    title: label.conversationCount == 1
                        ? '1 chat'
                        : '${label.conversationCount} chats',
                    fontSize: 12,
                    color: colors.subTitleColor,
                  ),
                  /*   trailing: PopupMenuButton<String>(
                    tooltip: 'More options',
                    icon: Icon(Icons.more_vert, color: colors.subTitleColor),
                    color: colors.bottomsheetbgColor,
                    elevation: 4,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    onSelected: (value) {
                      if (value == 'edit') _openEditSheet(context, label);
                    },
                    itemBuilder: (context) => [
                      PopupMenuItem(
                        value: 'edit',
                        child: customText(
                          title: 'Edit',
                          color: colors.headingColor,
                        ),
                      ),
                    ],
                  ), */
                  onTap: () => _openLabel(label),
                );
              },
            ),
    );
  }
}
