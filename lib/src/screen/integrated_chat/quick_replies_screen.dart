import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:job_circle/custom_icon_url.dart';
import 'package:job_circle/src/constants/colors.dart';
import 'package:job_circle/src/model/integrated_chat/quick_reply_model.dart';
import 'package:job_circle/src/provider/integrated_chat/integrated_chat_provider.dart';
import 'package:job_circle/src/services/integrated_chat/integrated_chat_api_service.dart'
    show ChatQuickReplyLimitExceededException;
import 'package:job_circle/src/widgets/custom_network_image.dart';
import 'package:job_circle/src/widgets/text/custom_text.dart';
import 'package:provider/provider.dart';

/// Capitalizes the first character the user types, regardless of keyboard
/// capitalization hints (which some keyboards/hardware keyboards ignore).
class _CapitalizeFirstLetterFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final text = newValue.text;
    if (text.isEmpty) return newValue;
    final capitalized = text[0].toUpperCase() + text.substring(1);
    if (capitalized == text) return newValue;
    final lengthDiff = capitalized.length - text.length;
    return newValue.copyWith(
      text: capitalized,
      selection: newValue.selection.copyWith(
        baseOffset: newValue.selection.baseOffset + lengthDiff,
        extentOffset: newValue.selection.extentOffset + lengthDiff,
      ),
    );
  }
}

/// Shared by the list screen's delete action and the edit sheet's own
/// Delete button — same confirmation either way.
Future<bool?> showDeleteQuickReplyDialog(
  BuildContext context,
  QuickReplyModel item,
) {
  final colors = context.appColors;
  return showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      backgroundColor: colors.bottomsheetbgColor,
      title: customText(
        title: 'Delete "${item.title}"?',
        color: colors.headingColor,
      ),
      content: customText(
        title: 'This quick reply will be removed permanently.',
        color: colors.subTitleColor,
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: customText(title: 'Cancel', color: colors.subTitleColor),
        ),
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, true),
          child: customText(
            title: 'Delete',
            color: Colors.redAccent,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    ),
  );
}

/// Manage saved canned replies (create/edit/delete, search) — opened from
/// the chat inbox's 3-dot menu.
class QuickRepliesScreen extends StatefulWidget {
  const QuickRepliesScreen({super.key});

  @override
  State<QuickRepliesScreen> createState() => _QuickRepliesScreenState();
}

class _QuickRepliesScreenState extends State<QuickRepliesScreen> {
  final _searchController = TextEditingController();
  bool _isSearching = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<IntegratedChatProvider>().loadQuickReplies();
    });
    _searchController.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _toggleSearch() {
    setState(() {
      _isSearching = !_isSearching;
      if (!_isSearching) _searchController.clear();
    });
  }

  Future<void> _openAddEditSheet({QuickReplyModel? existing}) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _QuickReplyFormSheet(existing: existing),
    );
  }

  Future<void> _confirmDelete(QuickReplyModel item) async {
    final confirmed = await showDeleteQuickReplyDialog(context, item);
    if (confirmed != true || !mounted) return;
    try {
      await context.read<IntegratedChatProvider>().deleteQuickReply(item.id);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not delete quick reply: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final provider = context.watch<IntegratedChatProvider>();
    final items = _isSearching
        ? provider.searchQuickReplies(_searchController.text)
        : provider.quickReplies;

    return Scaffold(
      backgroundColor: colors.bgColor,
      appBar: AppBar(
        backgroundColor: colors.appbarColor,
        elevation: 0,
        iconTheme: IconThemeData(color: colors.headingColor),
        titleSpacing: _isSearching ? 0 : null,
        title: _isSearching
            ? TextField(
                controller: _searchController,
                autofocus: true,
                style: TextStyle(color: colors.headingColor),
                decoration: InputDecoration(
                  hintText: 'Search quick replies...',
                  hintStyle: TextStyle(color: colors.subTitleColor),
                  border: InputBorder.none,
                ),
              )
            : customText(
                title: 'Quick Replies',
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: colors.headingColor,
              ),
        actions: [
          IconButton(
            tooltip: _isSearching ? 'Close search' : 'Search',
            icon: CustomNetworkImage(
              imageUrl: _isSearching
                  ? CustomIconUrl.cancelicon
                  : CustomIconUrl.searchicon,
              defaultIcon: Icons.search_rounded,
              height: 22,
              width: 22,
              color: colors.headingColor,
            ),
            /* Icon(
              _isSearching ? Icons.close : Icons.search,
              color: colors.headingColor,
            ), */
            onPressed: _toggleSearch,
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        backgroundColor: colors.selectedNavTabColor,
        onPressed: () => _openAddEditSheet(),
        child: const Icon(Icons.add, color: Colors.white),
      ),
      body: provider.isLoadingQuickReplies && provider.quickReplies.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : items.isEmpty
          ? _buildEmptyState(colors, isSearchResult: _isSearching)
          : ListView.builder(
              padding: const EdgeInsets.all(12),
              itemCount: items.length,
              itemBuilder: (context, index) {
                final item = items[index];
                return _QuickReplyCard(
                  item: item,
                  onEdit: () => _openAddEditSheet(existing: item),
                  onDelete: () => _confirmDelete(item),
                );
              },
            ),
    );
  }

  Widget _buildEmptyState(AppColors colors, {required bool isSearchResult}) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.bolt_outlined, size: 48, color: colors.darkBlue),
            const SizedBox(height: 12),
            customText(
              title: isSearchResult
                  ? 'No quick replies match your search'
                  : 'No quick replies yet — tap + to create your first one',
              color: colors.subTitleColor,
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

class _QuickReplyCard extends StatelessWidget {
  final QuickReplyModel item;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  const _QuickReplyCard({
    required this.item,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: colors.bottomsheerCard1Color,
        borderRadius: BorderRadius.circular(8),
      ),
      child: ListTile(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        onTap: onEdit,
        leading: Icon(Icons.bolt_outlined, size: 20, color: colors.darkBlue),
        title: customText(
          title: item.title,
          fontWeight: FontWeight.bold,
          fontSize: 14,
          color: colors.headingColor,
        ),
        subtitle: customText(
          title: item.replyText,
          color: colors.subTitleColor,
          maxlines: 3,
          overflow: TextOverflow.ellipsis,
        ),
        /* trailing: IconButton(
          tooltip: 'Delete',
          icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
          onPressed: onDelete,
        ), */
      ),
    );
  }
}

class _QuickReplyFormSheet extends StatefulWidget {
  final QuickReplyModel? existing;

  const _QuickReplyFormSheet({this.existing});

  @override
  State<_QuickReplyFormSheet> createState() => _QuickReplyFormSheetState();
}

class _QuickReplyFormSheetState extends State<_QuickReplyFormSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _titleController;
  late final TextEditingController _replyController;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(
      text: widget.existing?.title ?? '',
    );
    _replyController = TextEditingController(
      text: widget.existing?.replyText ?? '',
    );
  }

  @override
  void dispose() {
    _titleController.dispose();
    _replyController.dispose();
    super.dispose();
  }

  String? _validateTitle(String? value) {
    final trimmed = (value ?? '').trim();
    if (trimmed.isEmpty) return 'Heading is required';
    if (trimmed.contains('\n')) return 'Heading must be a single line';
    if (trimmed.characters.length > 100) {
      return 'Heading must be 100 characters or fewer';
    }
    return null;
  }

  String? _validateReplyText(String? value) {
    final text = value ?? '';
    if (text.trim().isEmpty) return 'Reply text is required';
    if (text.characters.length > 2000) {
      return 'Reply text must be 2000 characters or fewer';
    }
    return null;
  }

  Future<void> _deleteExisting() async {
    final existing = widget.existing;
    if (existing == null) return;
    final confirmed = await showDeleteQuickReplyDialog(context, existing);
    if (confirmed != true || !mounted) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await context.read<IntegratedChatProvider>().deleteQuickReply(
        existing.id,
      );
      if (mounted) Navigator.pop(context);
    } catch (e) {
      setState(() {
        _error = 'Could not delete quick reply';
        _saving = false;
      });
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final provider = context.read<IntegratedChatProvider>();
    try {
      if (widget.existing != null) {
        await provider.updateQuickReply(
          id: widget.existing!.id,
          title: _titleController.text.trim(),
          replyText: _replyController.text,
        );
      } else {
        await provider.createQuickReply(
          title: _titleController.text.trim(),
          replyText: _replyController.text,
        );
      }
      if (mounted) Navigator.pop(context);
    } catch (e) {
      setState(() {
        _error = e is ChatQuickReplyLimitExceededException
            ? e.toString()
            : 'Could not save quick reply';
      });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Container(
        decoration: BoxDecoration(
          color: colors.bottomsheetbgColor,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
        ),
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              customText(
                title: widget.existing != null
                    ? 'Edit Quick Reply'
                    : 'New Quick Reply',
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: colors.headingColor,
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _titleController,
                maxLength: 100,
                maxLines: 1,
                style: TextStyle(color: colors.headingColor),
                validator: _validateTitle,
                inputFormatters: [
                  FilteringTextInputFormatter.deny('\n'),
                  _CapitalizeFirstLetterFormatter(),
                ],
                decoration: InputDecoration(
                  labelText: 'Heading / Title',
                  labelStyle: TextStyle(color: colors.subTitleColor),
                  filled: true,
                  fillColor: colors.bottomsheerCard1Color,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _replyController,
                minLines: 5,
                maxLines: 8,
                maxLength: 2000,
                keyboardType: TextInputType.multiline,
                style: TextStyle(color: colors.headingColor),
                validator: _validateReplyText,
                inputFormatters: [_CapitalizeFirstLetterFormatter()],
                decoration: InputDecoration(
                  labelText: 'Reply Text',
                  alignLabelWithHint: true,
                  labelStyle: TextStyle(color: colors.subTitleColor),
                  filled: true,
                  fillColor: colors.bottomsheerCard1Color,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                customText(
                  title: _error!,
                  color: Colors.redAccent,
                  fontSize: 12,
                ),
              ],
              const SizedBox(height: 16),
              Row(
                children: [
                  if (widget.existing != null) ...[
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _saving ? null : _deleteExisting,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.redAccent,
                          side: const BorderSide(color: Colors.redAccent),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        child: const Text('Delete'),
                      ),
                    ),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: ElevatedButton(
                      onPressed: _saving ? null : _save,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: colors.selectedNavTabColor,
                        foregroundColor: colors.buttonTextColor,
                        padding: const EdgeInsets.symmetric(vertical: 12),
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
            ],
          ),
        ),
      ),
    );
  }
}
