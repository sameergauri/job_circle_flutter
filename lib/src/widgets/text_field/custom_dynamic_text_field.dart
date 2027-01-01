// ignore_for_file: library_private_types_in_public_api

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:job_circle/src/constants/colors.dart';

class DynamicHintTextField extends StatefulWidget {
  final String hint;
  final bool? isGmail;
  final bool isPrimaryNumber;
  final int? maxLength;
  final bool isNumber;
  final bool? keyboardType;
  final bool isDisabled;
  final int? maxline;
  final bool? isSearchBar;
  final bool? isSearch;
  final FocusNode? focusNode;
  final Function(String)? onChanged;
  final VoidCallback? onEditingComplete;
  final Function(PointerDownEvent)? onTabOutside;
  final Function(String)? onFieldSubmitted;
  final TextEditingController controller;
  final Function? onTab;
  final bool? headline;

  /// Words that rotate through the animated placeholder (e.g. "Search job
  /// by 'Role'"). Defaults to the Jobs home tab's original `["Role",
  /// "Process", "Skills"]` so every existing caller keeps its exact current
  /// wording; pass a different list for a page that searches something
  /// else.
  final List<String>? dynamicHintWords;

  /// Static text shown before the rotating [dynamicHintWords] word.
  /// Defaults to the Jobs home tab's original `"Search job by "`.
  final String? staticHintPrefix;

  const DynamicHintTextField({
    super.key,
    required this.controller,
    required this.hint,
    this.isGmail,
    this.isPrimaryNumber = false,
    this.maxLength,
    this.isNumber = false,
    this.keyboardType,
    this.isDisabled = true,
    this.maxline,
    this.onChanged,
    this.onEditingComplete,
    this.onFieldSubmitted,
    this.onTabOutside,
    this.onTab,
    this.isSearchBar,
    this.isSearch,
    this.headline,
    this.focusNode,
    this.dynamicHintWords,
    this.staticHintPrefix,
  });

  @override
  _DynamicHintTextFieldState createState() => _DynamicHintTextFieldState();
}

class _DynamicHintTextFieldState extends State<DynamicHintTextField>
    with SingleTickerProviderStateMixin {
  late final List<String> dynamicParts;
  int _currentIndex = 0;
  Timer? _timer;

  late final String _staticPrefix;
  String get _currentDynamicHint => dynamicParts[_currentIndex];

  // Honors an externally-supplied FocusNode when the caller passes one —
  // a caller whose own ancestor rebuilds for unrelated reasons (e.g. a
  // TabController being recreated when a tab count changes) needs this
  // field's focus to survive that, which a fresh internal FocusNode every
  // time can't do. Falls back to an internal FocusNode, owned and disposed
  // here, when no caller-supplied one is given — unchanged for every
  // existing caller.
  late final FocusNode focusNode;
  late final bool _ownsFocusNode;

  @override
  void initState() {
    super.initState();
    _ownsFocusNode = widget.focusNode == null;
    focusNode = widget.focusNode ?? FocusNode();
    dynamicParts = widget.dynamicHintWords ?? const ["Role", "Process", "Skills"];
    _staticPrefix = widget.staticHintPrefix ?? "Search job by ";
    _timer = Timer.periodic(const Duration(seconds: 3), (timer) {
      setState(() {
        _currentIndex = (_currentIndex + 1) % dynamicParts.length;
      });
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    if (_ownsFocusNode) focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final customColors = Theme.of(context).extension<AppColors>()!;
    return Stack(
      alignment: Alignment.centerLeft,
      children: [
        SizedBox(
          height: widget.maxline == null
              ? MediaQuery.of(context).size.height / 24
              : null,
          child: TextFormField(
            cursorColor: customColors.headingColor,
            focusNode: focusNode,
            onTap: () {
              widget.onTab != null ? widget.onTab!() : null;
            },
            onChanged: widget.onChanged,
            onFieldSubmitted: widget.onFieldSubmitted,
            onEditingComplete: widget.onEditingComplete,
            onTapOutside: (event) {
              focusNode.unfocus();
            },
            maxLines: widget.maxline,
            enabled: widget.isDisabled,
            controller: widget.controller,
            maxLength: widget.maxLength,
            inputFormatters: widget.isNumber
                ? <TextInputFormatter>[FilteringTextInputFormatter.digitsOnly]
                : (widget.isGmail != null && widget.isGmail!)
                ? <TextInputFormatter>[
                    FilteringTextInputFormatter.singleLineFormatter,
                  ]
                : <TextInputFormatter>[
                    FilteringTextInputFormatter.allow(RegExp(r'[a-zA-Z\s]')),
                  ],
            keyboardType: widget.isNumber
                ? TextInputType.phone
                : TextInputType.name,
            textCapitalization: widget.keyboardType == true
                ? TextCapitalization.none
                : TextCapitalization.sentences,
            style: GoogleFonts.montserrat(
              color: customColors.textfieldTextColor,
              fontSize: 14,
              fontWeight: FontWeight.w500,
            ),
            decoration: InputDecoration(
              filled: widget.isPrimaryNumber
                  ? true
                  : widget.isSearch != null && widget.isSearch!
                  ? true
                  : false,
              fillColor: widget.isPrimaryNumber
                  ? Colors.grey[200]
                  : widget.isSearch != null && widget.isSearch!
                  ? Colors.white
                  : Colors.transparent,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 10,
                vertical: 8,
              ),
              counterText: widget.headline == true ? null : '',
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: const BorderSide(color: Colors.grey),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: const BorderSide(color: Colors.grey),
              ),
              disabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: const BorderSide(color: Colors.grey),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: const BorderSide(color: Colors.grey),
              ),
              // hintText removed since we are manually overlaying
            ),
          ),
        ),

        // 🧠 Manual hint when controller is empty
        if (widget.controller.text.isEmpty)
          InkWell(
            splashColor: Colors.transparent, // Add this
            highlightColor: Colors.transparent, // Add this
            hoverColor: Colors.transparent, // Add this (for web/desktop)
            onTap: () {
              focusNode.requestFocus();
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16.0),
              child: Row(
                children: [
                  Text(
                    _staticPrefix,
                    style: GoogleFonts.montserrat(
                      color: Colors.grey,
                      fontSize: 14,
                    ),
                  ),
                  AnimatedSwitcher(
                    duration: const Duration(
                      milliseconds: 1000,
                    ), // slow fade-slide
                    transitionBuilder:
                        (Widget child, Animation<double> animation) {
                          final slideIn =
                              Tween<Offset>(
                                begin: const Offset(0, -1), // from top
                                end: Offset.zero,
                              ).animate(
                                CurvedAnimation(
                                  parent: animation,
                                  curve: Curves.linear,
                                ),
                              );

                          return SlideTransition(
                            textDirection: TextDirection.rtl,
                            position: slideIn,
                            child: FadeTransition(
                              opacity: animation,
                              child: child,
                            ),
                          );
                        },
                    child: Text(
                      "'$_currentDynamicHint'",
                      key: ValueKey(
                        _currentDynamicHint,
                      ), // must be unique for each hint
                      style: GoogleFonts.merriweather(
                        color: customColors.textfieldTextColor,
                        fontStyle: FontStyle.italic,
                        fontSize: 14,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
