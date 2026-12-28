import 'package:flutter/material.dart';
import 'package:job_circle/custom_icon_url.dart';
import 'package:job_circle/src/constants/colors.dart';
import 'package:job_circle/src/model/dropdown_with_fallback_model.dart';
import 'package:job_circle/src/provider/career_preference_provider.dart';
import 'package:job_circle/src/widgets/button/custom_full_size_button.dart';
import 'package:job_circle/src/widgets/list_tile/custom_list_tile_faq.dart';
import 'package:job_circle/src/widgets/text/custom_text.dart';
import 'package:job_circle/src/widgets/text_field/custom_text_fielld_for_all.dart';
import 'package:provider/provider.dart';

/// Bottom-sheet multi-select for a `*DropdownWithFallback` field (Job Role,
/// Functional Area, Industry, or Skills — all share the exact same backend
/// contract and UX). A dedicated sibling of the generic
/// `CustomMultiSelectField` (left fully untouched — it's still used as-is
/// for Preferred City, which has no fallback endpoint) because these four
/// fields need genuinely different behavior: debounced server-side search,
/// a "showing suggested options" hint when the backend falls back, and
/// persisting previously selected items (including ones sourced from MOM
/// and not present in the live dropdown) across searches and sheet
/// reopens. All of that state/logic lives in [CareerPreferenceProvider];
/// this widget is parameterized with small getter/callback functions that
/// bind it to whichever field's state it should render.
class FallbackDropdownMultiSelectField extends StatelessWidget {
  /// Heading shown at the top of the bottom sheet (e.g. "Role").
  final String sheetTitle;

  /// One-line description shown under [sheetTitle] in the sheet.
  final String sheetSubtitle;

  /// Placeholder text shown in the field when nothing is selected yet.
  final String hintText;

  final int maxSelection;
  final String maxSelectionMessage;

  final List<String> Function(CareerPreferenceProvider provider) selectedOf;
  final void Function(CareerPreferenceProvider provider, List<String> value)
  onChanged;
  final List<DropdownOption> Function(CareerPreferenceProvider provider)
  optionsOf;
  final bool Function(CareerPreferenceProvider provider) isLoadingOf;
  final String? Function(CareerPreferenceProvider provider) errorOf;
  final bool Function(CareerPreferenceProvider provider) fallbackUsedOf;
  final void Function(CareerPreferenceProvider provider, {String? q}) fetchOf;
  final void Function(CareerPreferenceProvider provider, String query)
  searchOf;

  const FallbackDropdownMultiSelectField({
    super.key,
    required this.sheetTitle,
    required this.sheetSubtitle,
    required this.hintText,
    required this.maxSelection,
    required this.maxSelectionMessage,
    required this.selectedOf,
    required this.onChanged,
    required this.optionsOf,
    required this.isLoadingOf,
    required this.errorOf,
    required this.fallbackUsedOf,
    required this.fetchOf,
    required this.searchOf,
  });

  void _removeItem(BuildContext context, String item) {
    final provider = context.read<CareerPreferenceProvider>();
    final updated = List<String>.from(selectedOf(provider))
      ..removeWhere((s) => s.toLowerCase() == item.toLowerCase());
    onChanged(provider, updated);
  }

  Future<void> _openSheet(BuildContext context) async {
    final colors = context.appColors;
    final provider = context.read<CareerPreferenceProvider>();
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
      builder: (_) => _FallbackDropdownSheetBody(
        sheetTitle: sheetTitle,
        sheetSubtitle: sheetSubtitle,
        maxSelection: maxSelection,
        maxSelectionMessage: maxSelectionMessage,
        initiallySelected: selectedOf(provider),
        optionsOf: optionsOf,
        isLoadingOf: isLoadingOf,
        errorOf: errorOf,
        fallbackUsedOf: fallbackUsedOf,
        fetchOf: fetchOf,
        searchOf: searchOf,
      ),
    );
    if (result != null) {
      onChanged(provider, result);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Consumer<CareerPreferenceProvider>(
      builder: (context, provider, _) {
        final selectedItems = selectedOf(provider);

        if (selectedItems.isEmpty) {
          return InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () => _openSheet(context),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 10,
              ),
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

        final atCap = selectedItems.length >= maxSelection;
        return Wrap(
          spacing: 0,
          runSpacing: 0,
          children: [
            ...selectedItems.map(
              (item) => CustomToggleButton(
                isSelect: true,
                title: item,
                onTap: () => _removeItem(context, item),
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
      },
    );
  }
}

class _FallbackDropdownSheetBody extends StatefulWidget {
  final String sheetTitle;
  final String sheetSubtitle;
  final int maxSelection;
  final String maxSelectionMessage;
  final List<String> initiallySelected;
  final List<DropdownOption> Function(CareerPreferenceProvider provider)
  optionsOf;
  final bool Function(CareerPreferenceProvider provider) isLoadingOf;
  final String? Function(CareerPreferenceProvider provider) errorOf;
  final bool Function(CareerPreferenceProvider provider) fallbackUsedOf;
  final void Function(CareerPreferenceProvider provider, {String? q}) fetchOf;
  final void Function(CareerPreferenceProvider provider, String query)
  searchOf;

  const _FallbackDropdownSheetBody({
    required this.sheetTitle,
    required this.sheetSubtitle,
    required this.maxSelection,
    required this.maxSelectionMessage,
    required this.initiallySelected,
    required this.optionsOf,
    required this.isLoadingOf,
    required this.errorOf,
    required this.fallbackUsedOf,
    required this.fetchOf,
    required this.searchOf,
  });

  @override
  State<_FallbackDropdownSheetBody> createState() =>
      _FallbackDropdownSheetBodyState();
}

class _FallbackDropdownSheetBodyState
    extends State<_FallbackDropdownSheetBody> {
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  late List<String> _selected;
  String? _limitMessage;
  int _limitMessageToken = 0;

  @override
  void initState() {
    super.initState();
    _selected = List.from(widget.initiallySelected);
    // Always fetch the default list fresh on open (no q) — the provider
    // merges in whatever's already selected (incl. MOM-sourced items).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      widget.fetchOf(context.read<CareerPreferenceProvider>());
      // Auto-focus the search field so the keyboard opens the instant the
      // sheet appears, letting the user type straight away.
      FocusScope.of(context).requestFocus(_searchFocusNode);
    });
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
    if (_selected.length >= widget.maxSelection) {
      _showLimitMessage(widget.maxSelectionMessage);
      return;
    }
    setState(() => _selected.add(normalized));
  }

  /// Shows the cap-reached message inline inside the sheet (a snackbar would
  /// surface underneath the sheet and go unnoticed) — auto-clears itself
  /// after a couple seconds unless a newer message replaces it first.
  void _showLimitMessage(String message) {
    final token = ++_limitMessageToken;
    setState(() => _limitMessage = message);
    Future.delayed(const Duration(seconds: 2), () {
      if (!mounted || _limitMessageToken != token) return;
      setState(() => _limitMessage = null);
    });
  }

  void _onSearchChanged(String value) {
    setState(() {});
    widget.searchOf(context.read<CareerPreferenceProvider>(), value);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Consumer<CareerPreferenceProvider>(
      builder: (context, provider, _) {
        // Already merged with the field's selected items provider-side, so
        // previously selected items (incl. MOM ones) stay visible+checked
        // here as-is.
        final options = widget.optionsOf(provider);
        final isLoading = widget.isLoadingOf(provider);
        final error = widget.errorOf(provider);
        final fallbackUsed = widget.fallbackUsedOf(provider);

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
                            title: widget.sheetTitle,
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: colors.headingColor,
                          ),
                          customText(
                            title: widget.sheetSubtitle,
                            fontSize: 11,
                            color: colors.subTitleColor,
                          ),
                        ],
                      ),
                    ),
                    Container(
                      margin: const EdgeInsets.only(right: 8),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: (colors.darkBlue ?? Constants.darkBlue)
                            .withValues(alpha: 0.1),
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
                      border: Border.all(
                        color: Colors.red.withValues(alpha: 0.3),
                      ),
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
                  onChanged: _onSearchChanged,
                ),
                if (fallbackUsed && options.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  customText(
                    title: 'Showing suggested options',
                    fontSize: 11,
                    fontStyle: FontStyle.italic,
                    color: colors.subTitleColor,
                  ),
                ],
                const SizedBox(height: 14),
                Expanded(
                  child: isLoading
                      ? const Center(
                          child: CircularProgressIndicator(
                            color: Constants.darkBlue,
                          ),
                        )
                      : error != null
                      ? Center(
                          child: customText(
                            title: error,
                            fontSize: 12,
                            color: colors.subTitleColor,
                          ),
                        )
                      : options.isEmpty
                      ? Center(
                          child: customText(
                            title: 'No items found',
                            fontSize: 12,
                            color: colors.subTitleColor,
                          ),
                        )
                      : ListView.builder(
                          itemCount: options.length,
                          itemBuilder: (context, index) {
                            final option = options[index];
                            final selected = _isSelected(option.value);
                            final backgroundColor = index % 2 == 0
                                ? colors.bottomsheerCard1Color
                                : colors.bottomsheerCard2Color;
                            return Container(
                              padding: const EdgeInsets.only(
                                left: 6,
                                right: 10,
                              ),
                              margin: const EdgeInsets.symmetric(vertical: 2),
                              decoration: BoxDecoration(
                                color: backgroundColor,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: CustomListTile(
                                splashColor: Colors.transparent,
                                onTap: () => _toggle(option.value),
                                title: customText(
                                  title: option.label,
                                  fontSize: 13,
                                  color: colors.headingColor,
                                ),
                                trailing: selected
                                    ? Image.asset(
                                        CustomAssetUrl.doublecheckicon,
                                        height: 18,
                                        color:
                                            colors.darkBlue ??
                                            Constants.darkBlue,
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
      },
    );
  }
}
