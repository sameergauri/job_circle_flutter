import 'package:flutter/material.dart';
import 'package:job_circle/custom_icon_url.dart';
import 'package:job_circle/src/constants/colors.dart';
import 'package:job_circle/src/widgets/button/custom_full_size_button.dart';
import 'package:job_circle/src/widgets/list_tile/custom_list_tile_faq.dart';
import 'package:job_circle/src/widgets/text/custom_text.dart';
import 'package:job_circle/src/widgets/text_field/custom_text_fielld_for_all.dart';

/// Generic bottom-sheet-driven multi-select picker.
///
/// Replaces an inline typeahead textfield with: a tappable "dropdown"
/// placeholder when nothing is selected yet, selected items shown as
/// removable chips once something has been picked, and a trailing "+ Add"
/// chip to reopen the picker for more. Tapping either opens a bottom sheet
/// with a heading, a search box, a checkable list (double-check icon on the
/// selected rows, pre-populated from whatever is already selected), and a
/// "Done" button that commits the final selection back to the form.
///
/// Deliberately built as a brand-new, self-contained widget instead of
/// changing [CustomTextFieldForCareerPreference] / [CustomTextFieldForSkills]
/// — those are reused elsewhere in the app and must keep behaving exactly as
/// before; this widget is only wired up where a bottom-sheet picker is
/// explicitly wanted.
class CustomMultiSelectField extends StatelessWidget {
  /// Heading shown at the top of the bottom sheet (e.g. "Select Job Role").
  final String title;

  /// Placeholder text shown in the field when nothing is selected yet.
  final String hintText;

  /// Currently selected items — the single source of truth; this widget
  /// holds no internal copy, so it always reflects whatever the parent
  /// (provider) currently has.
  final List<String> selectedItems;

  /// Fetches the full option list once per bottom-sheet open; search
  /// filtering happens locally against this list (same contract the old
  /// per-field textfields already used — the backend endpoints don't take a
  /// search term, so there's nothing lost by filtering client-side).
  final Future<List<String>> Function() fetchAllOptions;

  /// Called with the final list once "Done" is pressed, or immediately when
  /// a chip is removed from the form directly.
  final ValueChanged<List<String>> onChanged;

  /// Optional cap on how many items can be selected.
  final int? maxSelection;

  /// Shown when [maxSelection] is reached and the user tries to select one
  /// more.
  final String? maxSelectionMessage;
  final String? subtitle;

  const CustomMultiSelectField({
    super.key,
    required this.title,
    required this.hintText,
    required this.selectedItems,
    required this.fetchAllOptions,
    required this.onChanged,
    this.maxSelection,
    this.maxSelectionMessage,
    this.subtitle,
  });

  void _removeItem(String item) {
    final updated = List<String>.from(selectedItems)
      ..removeWhere((s) => s.toLowerCase() == item.toLowerCase());
    onChanged(updated);
  }

  Future<void> _openSheet(BuildContext context) async {
    final colors = context.appColors;
    final result = await showModalBottomSheet<List<String>>(
      context: context,
      elevation: 0,
      isScrollControlled: true,
      isDismissible: true,
      backgroundColor: colors.bottomsheetbgColor,
      barrierColor: Colors.black.withValues(alpha: 0.3),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) => _MultiSelectBottomSheetBody(
        title: title,
        initiallySelected: selectedItems,
        fetchAllOptions: fetchAllOptions,
        maxSelection: maxSelection,
        maxSelectionMessage: maxSelectionMessage,
        subtitle: subtitle,
      ),
    );
    if (result != null) {
      onChanged(result);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;

    if (selectedItems.isEmpty) {
      return InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => _openSheet(context),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: colors.bottomsheerCard1Color ?? Colors.grey,
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: customText(
                  title: hintText,
                  fontSize: 12,
                  color: colors.subTitleColor,
                ),
              ),
              Icon(
                Icons.keyboard_arrow_down_rounded,
                color: colors.subTitleColor,
              ),
            ],
          ),
        ),
      );
    }

    final atCap = maxSelection != null && selectedItems.length >= maxSelection!;

    return Wrap(
      spacing: 0,
      runSpacing: 0,
      children: [
        ...selectedItems.map(
          (item) => CustomToggleButton(
            isSelect: true,
            title: item,
            onTap: () => _removeItem(item),
          ),
        ),
        // Hidden once the cap is reached — reappears automatically the
        // moment a chip above is removed and the count drops below
        // maxSelection again.
        if (!atCap)
          CustomToggleButton(
            isSelect: false,
            title: '+ Add',
            onTap: () => _openSheet(context),
          ),
      ],
    );
  }
}

class _MultiSelectBottomSheetBody extends StatefulWidget {
  final String title;
  final List<String> initiallySelected;
  final Future<List<String>> Function() fetchAllOptions;
  final int? maxSelection;
  final String? maxSelectionMessage;
  final String? subtitle;

  const _MultiSelectBottomSheetBody({
    required this.title,
    required this.initiallySelected,
    required this.fetchAllOptions,
    required this.maxSelection,
    required this.maxSelectionMessage,
    required this.subtitle,
  });

  @override
  State<_MultiSelectBottomSheetBody> createState() =>
      _MultiSelectBottomSheetBodyState();
}

class _MultiSelectBottomSheetBodyState
    extends State<_MultiSelectBottomSheetBody> {
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  late List<String> _selected;
  List<String> _allOptions = [];
  bool _isLoading = true;
  bool _hasError = false;
  String? _limitMessage;
  int _limitMessageToken = 0;

  @override
  void initState() {
    super.initState();
    _selected = List.from(widget.initiallySelected);
    _load();
    // Auto-focus the search field so the keyboard opens the instant the
    // sheet appears, letting the user type straight away.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      FocusScope.of(context).requestFocus(_searchFocusNode);
    });
  }

  Future<void> _load() async {
    try {
      final options = await widget.fetchAllOptions();
      if (!mounted) return;
      setState(() {
        _allOptions = options;
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _hasError = true;
        _isLoading = false;
      });
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  bool _isSelected(String item) =>
      _selected.any((s) => s.toLowerCase() == item.toLowerCase());

  void _toggle(String item) {
    final normalized = item.trim();
    if (normalized.isEmpty) return;
    if (_isSelected(normalized)) {
      setState(() {
        _selected.removeWhere(
          (s) => s.toLowerCase() == normalized.toLowerCase(),
        );
      });
      return;
    }
    if (widget.maxSelection != null &&
        _selected.length >= widget.maxSelection!) {
      _showLimitMessage(
        widget.maxSelectionMessage ??
            'You can select a maximum of ${widget.maxSelection} items.',
      );
      return;
    }
    setState(() => _selected.add(normalized));
  }

  /// Shows the cap-reached message inline inside the sheet (a snackbar would
  /// surface underneath the sheet and go unnoticed) — auto-clears itself
  /// after a couple seconds unless a newer message replaces it first (the
  /// token guards against a stale timer clearing a message it didn't show).
  void _showLimitMessage(String message) {
    final token = ++_limitMessageToken;
    setState(() => _limitMessage = message);
    Future.delayed(const Duration(seconds: 2), () {
      if (!mounted || _limitMessageToken != token) return;
      setState(() => _limitMessage = null);
    });
  }

  List<String> get _filteredOptions {
    final query = _searchController.text.trim().toLowerCase();
    if (query.isEmpty) return _allOptions;
    return _allOptions.where((o) => o.toLowerCase().contains(query)).toList();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final filtered = _filteredOptions;

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Container(
        height: MediaQuery.of(context).size.height / 1.3,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        child: Column(
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 14),
                decoration: BoxDecoration(
                  color: (colors.subTitleColor ?? Colors.grey).withValues(
                    alpha: 0.4,
                  ),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      customText(
                        title: widget.title,
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: colors.headingColor,
                      ),
                      if (widget.subtitle != null &&
                          widget.subtitle!.isNotEmpty)
                        customText(
                          title: widget.subtitle!,
                          fontSize: 11,
                          color: colors.subTitleColor,
                        ),
                    ],
                  ),
                ),
                if (widget.maxSelection != null)
                  Container(
                    margin: const EdgeInsets.only(right: 8),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: (colors.darkBlue ?? Constants.darkBlue).withValues(
                        alpha: 0.1,
                      ),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: customText(
                      title: '${_selected.length}/${widget.maxSelection}',
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: colors.darkBlue ?? Constants.darkBlue,
                    ),
                  ),
                InkWell(
                  borderRadius: BorderRadius.circular(20),
                  onTap: () => Navigator.of(context).pop(_selected),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: colors.darkBlue ?? Constants.darkBlue,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: customText(
                      title: 'Done',
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ),
                /*  const SizedBox(width: 10),
                InkWell(
                  onTap: () => Navigator.of(context).pop(),
                  child: Icon(Icons.close, color: colors.headingColor),
                ), */
              ],
            ),
            if (_limitMessage != null) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: Colors.red.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.red.withValues(alpha: 0.3)),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.error_outline_rounded,
                      color: Colors.red,
                      size: 16,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: customText(
                        title: _limitMessage!,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: Colors.red,
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 14),
            CustomTextFieldforAll(
              controller: _searchController,
              focusNode: _searchFocusNode,
              hint: 'Search',
              isSearch: true,
              isSearchBar: true,
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 14),
            Expanded(
              child: _isLoading
                  ? const Center(
                      child: CircularProgressIndicator(
                        color: Constants.darkBlue,
                      ),
                    )
                  : _hasError
                  ? Center(
                      child: customText(
                        title: 'Failed to load options. Please try again.',
                        fontSize: 12,
                        color: colors.subTitleColor,
                      ),
                    )
                  : filtered.isEmpty
                  ? Center(
                      child: customText(
                        title: 'No items found',
                        fontSize: 12,
                        color: colors.subTitleColor,
                      ),
                    )
                  : ListView.builder(
                      itemCount: filtered.length,
                      itemBuilder: (context, index) {
                        final item = filtered[index];
                        final selected = _isSelected(item);
                        final backgroundColor = index % 2 == 0
                            ? colors.bottomsheerCard1Color
                            : colors.bottomsheerCard2Color;
                        return Container(
                          padding: EdgeInsets.only(left: 6, right: 10),
                          margin: const EdgeInsets.symmetric(vertical: 2),
                          decoration: BoxDecoration(
                            color: backgroundColor,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: CustomListTile(
                            splashColor: Colors.transparent,
                            onTap: () => _toggle(item),
                            title: customText(
                              title: item,
                              fontSize: 13,
                              color: colors.headingColor,
                            ),
                            trailing: selected
                                ? Image.asset(
                                    CustomAssetUrl.doublecheckicon,
                                    height: 18,
                                    color:
                                        colors.darkBlue ?? Constants.darkBlue,
                                  )
                                : null,
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
