import 'dart:async';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:job_circle/custom_icon_url.dart';
import 'package:job_circle/src/constants/colors.dart';
import 'package:job_circle/src/constants/custom_snackbar.dart';
import 'package:job_circle/src/constants/enum.dart';
import 'package:job_circle/src/model/integrated_chat/chat_enums.dart';
import 'package:job_circle/src/model/integrated_chat/chat_message_metadata.dart';
import 'package:job_circle/src/model/integrated_chat/chat_message_model.dart';
import 'package:job_circle/src/model/integrated_chat/quick_reply_model.dart';
import 'package:job_circle/src/provider/integrated_chat/integrated_chat_provider.dart';
import 'package:job_circle/src/screen/integrated_chat/chat_avatar.dart';
import 'package:job_circle/src/screen/integrated_chat/chat_label_sheets.dart';
import 'package:job_circle/src/screen/integrated_chat/connection_profile_screen.dart';
import 'package:job_circle/src/screen/integrated_chat/contact_picker_screen.dart';
import 'package:job_circle/src/screen/integrated_chat/forward_message_screen.dart';
import 'package:job_circle/src/screen/integrated_chat/location_picker_screen.dart';
import 'package:job_circle/src/services/integrated_chat/integrated_chat_api_service.dart';
import 'package:job_circle/src/utils/shared_preference/shared_preference.dart';
import 'package:job_circle/src/widgets/custom_network_image.dart';
import 'package:job_circle/src/widgets/text/custom_text.dart';
import 'package:open_file/open_file.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:record/record.dart';
import 'package:url_launcher/url_launcher.dart';

// ═══════════════════════════════════════════════════════
// Clickable links / phone numbers inside message text — shared by the
// composer-sent text bubble and media captions.
// ═══════════════════════════════════════════════════════

final RegExp _urlPattern = RegExp(
  r'((?:https?:\/\/|www\.)[^\s]+)',
  caseSensitive: false,
);
final RegExp _emailPattern = RegExp(
  r'[a-zA-Z0-9._%+\-]+@[a-zA-Z0-9.\-]+\.[a-zA-Z]{2,}',
);
final RegExp _phonePattern = RegExp(r'(\+?\d[\d\-\s]{7,}\d)');

enum _LinkType { url, phone, email }

class _LinkMatch {
  final int start;
  final int end;
  final _LinkType type;
  const _LinkMatch(this.start, this.end, this.type);
}

Future<void> _openLink(String raw, _LinkType type) async {
  if (type == _LinkType.phone) {
    final digits = raw.replaceAll(RegExp(r'[^0-9+]'), '');
    await launchUrl(Uri(scheme: 'tel', path: digits));
    return;
  }
  if (type == _LinkType.email) {
    await launchUrl(Uri(scheme: 'mailto', path: raw));
    return;
  }
  var url = raw;
  if (!url.startsWith('http://') && !url.startsWith('https://')) {
    url = 'https://$url';
  }
  await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
}

/// URLs/phone numbers/email addresses inside [text] become tappable bold
/// blue spans; everything else stays plain. Pure text detection — no
/// regard for [highlightQuery].
List<InlineSpan> _linkifyText(String text, {required TextStyle style}) {
  final matches = <_LinkMatch>[];
  for (final m in _urlPattern.allMatches(text)) {
    matches.add(_LinkMatch(m.start, m.end, _LinkType.url));
  }
  for (final m in _emailPattern.allMatches(text)) {
    final overlaps = matches.any((e) => m.start < e.end && m.end > e.start);
    if (!overlaps) matches.add(_LinkMatch(m.start, m.end, _LinkType.email));
  }
  for (final m in _phonePattern.allMatches(text)) {
    final overlaps = matches.any((e) => m.start < e.end && m.end > e.start);
    if (!overlaps) matches.add(_LinkMatch(m.start, m.end, _LinkType.phone));
  }
  matches.sort((a, b) => a.start.compareTo(b.start));

  if (matches.isEmpty) return [TextSpan(text: text, style: style)];

  final spans = <InlineSpan>[];
  var cursor = 0;
  for (final match in matches) {
    if (match.start > cursor) {
      spans.add(
        TextSpan(text: text.substring(cursor, match.start), style: style),
      );
    }
    final raw = text.substring(match.start, match.end);
    spans.add(
      TextSpan(
        text: raw,
        style: style.copyWith(color: Colors.blue, fontWeight: FontWeight.bold),
        recognizer: TapGestureRecognizer()
          ..onTap = () => _openLink(raw, match.type),
      ),
    );
    cursor = match.end;
  }
  if (cursor < text.length) {
    spans.add(TextSpan(text: text.substring(cursor), style: style));
  }
  return spans;
}

/// Same as [_linkifyText] but highlights every case-insensitive occurrence
/// of [highlightQuery] first — used while the in-chat search bar is open.
List<InlineSpan> _buildMessageSpans(
  String text,
  TextStyle style, {
  String? highlightQuery,
}) {
  if (highlightQuery == null || highlightQuery.isEmpty) {
    return _linkifyText(text, style: style);
  }
  final lower = text.toLowerCase();
  final q = highlightQuery.toLowerCase();
  final spans = <InlineSpan>[];
  var cursor = 0;
  var idx = lower.indexOf(q, cursor);
  while (idx != -1) {
    if (idx > cursor) {
      spans.addAll(_linkifyText(text.substring(cursor, idx), style: style));
    }
    spans.add(
      TextSpan(
        text: text.substring(idx, idx + q.length),
        style: style.copyWith(
          backgroundColor: Colors.yellow,
          color: Colors.black,
        ),
      ),
    );
    cursor = idx + q.length;
    idx = lower.indexOf(q, cursor);
  }
  if (cursor < text.length) {
    spans.addAll(_linkifyText(text.substring(cursor), style: style));
  }
  return spans;
}

// ═══════════════════════════════════════════════════════
// Emoji-only message detection — WhatsApp renders a message that's
// nothing but emoji (no other text) much larger than normal, with a
// single emoji dropping the bubble background entirely.
// ═══════════════════════════════════════════════════════

bool _isEmojiCodePoint(int cp) {
  return (cp >= 0x1F300 && cp <= 0x1FAFF) ||
      (cp >= 0x2600 && cp <= 0x27BF) ||
      (cp >= 0x2190 && cp <= 0x21FF) ||
      (cp >= 0x2B00 && cp <= 0x2BFF) ||
      (cp >= 0x1F1E6 && cp <= 0x1F1FF) || // regional indicator (flags)
      cp == 0x200D || // zero-width joiner
      cp == 0xFE0F || // variation selector-16
      (cp >= 0x1F3FB && cp <= 0x1F3FF); // skin tone modifier
}

/// Number of emoji in [text] (joiners/modifiers/variation selectors don't
/// count on their own) if it's made up of nothing but emoji and
/// whitespace, else null.
int? _emojiOnlyCount(String text) {
  final stripped = text.replaceAll(RegExp(r'\s+'), '');
  if (stripped.isEmpty) return null;
  var count = 0;
  for (final rune in stripped.runes) {
    if (!_isEmojiCodePoint(rune)) return null;
    final isModifier =
        rune == 0x200D ||
        rune == 0xFE0F ||
        (rune >= 0x1F3FB && rune <= 0x1F3FF);
    if (!isModifier) count++;
  }
  return count == 0 ? null : count;
}

// ═══════════════════════════════════════════════════════
// WhatsApp-style message text formatting — block-level (code fences,
// block quotes, bullet/numbered lists) and inline (*bold*, _italic_,
// ~strike~, `code`) markdown-ish markers. Raw text (DB/edit/copy) never
// changes — only how it's rendered here. Escaping a marker with a
// backslash (\*, \_, \~, \`, \>, \-) renders it as a literal character
// instead of applying that formatting, and an unclosed marker is simply
// left as a literal character rather than breaking rendering.
// ═══════════════════════════════════════════════════════

enum _InlineStyle { plain, bold, italic, strike, code }

class _InlineToken {
  final String text;
  final _InlineStyle style;
  const _InlineToken(this.text, this.style);
}

/// Single-pass (non-nested) inline tokenizer for one line of text.
List<_InlineToken> _tokenizeInline(String line) {
  const markers = '*_~`>-';
  final tokens = <_InlineToken>[];
  final buffer = StringBuffer();
  var i = 0;
  final n = line.length;

  void flushPlain() {
    if (buffer.isNotEmpty) {
      tokens.add(_InlineToken(buffer.toString(), _InlineStyle.plain));
      buffer.clear();
    }
  }

  bool tryEmitMarked(String marker, _InlineStyle style) {
    final closeIdx = line.indexOf(marker, i + 1);
    // No closing marker, or an empty `**`/`__`/`~~`/` `` ` pair — leave the
    // opening marker as a literal character instead.
    if (closeIdx == -1 || closeIdx == i + 1) return false;
    flushPlain();
    tokens.add(_InlineToken(line.substring(i + 1, closeIdx), style));
    i = closeIdx + 1;
    return true;
  }

  while (i < n) {
    final ch = line[i];
    if (ch == '\\' && i + 1 < n && markers.contains(line[i + 1])) {
      buffer.write(line[i + 1]);
      i += 2;
      continue;
    }
    switch (ch) {
      case '*':
        if (tryEmitMarked('*', _InlineStyle.bold)) continue;
      case '_':
        if (tryEmitMarked('_', _InlineStyle.italic)) continue;
      case '~':
        if (tryEmitMarked('~', _InlineStyle.strike)) continue;
      case '`':
        if (tryEmitMarked('`', _InlineStyle.code)) continue;
    }
    buffer.write(ch);
    i++;
  }
  flushPlain();
  return tokens;
}

/// One line's worth of spans: inline markers resolved, with highlight +
/// linkify (unchanged from [_buildMessageSpans]) applied within every
/// plain/bold/italic/strike run. Inline code stays fully literal — no
/// highlight/linkify inside it, matching WhatsApp.
List<InlineSpan> _buildLineSpans(
  String line,
  TextStyle baseStyle, {
  String? highlightQuery,
}) {
  if (line.isEmpty) return const [];
  final spans = <InlineSpan>[];
  for (final token in _tokenizeInline(line)) {
    switch (token.style) {
      case _InlineStyle.code:
        final chipColor = (baseStyle.color ?? Colors.black).withValues(
          alpha: 0.12,
        );
        spans.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
              decoration: BoxDecoration(
                color: chipColor,
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                token.text,
                style: baseStyle.copyWith(
                  fontFamily: 'monospace',
                  fontSize: (baseStyle.fontSize ?? 13) - 1,
                ),
              ),
            ),
          ),
        );
      case _InlineStyle.bold:
        spans.addAll(
          _buildMessageSpans(
            token.text,
            baseStyle.merge(const TextStyle(fontWeight: FontWeight.bold)),
            highlightQuery: highlightQuery,
          ),
        );
      case _InlineStyle.italic:
        spans.addAll(
          _buildMessageSpans(
            token.text,
            baseStyle.merge(const TextStyle(fontStyle: FontStyle.italic)),
            highlightQuery: highlightQuery,
          ),
        );
      case _InlineStyle.strike:
        spans.addAll(
          _buildMessageSpans(
            token.text,
            baseStyle.merge(
              const TextStyle(decoration: TextDecoration.lineThrough),
            ),
            highlightQuery: highlightQuery,
          ),
        );
      case _InlineStyle.plain:
        spans.addAll(
          _buildMessageSpans(
            token.text,
            baseStyle,
            highlightQuery: highlightQuery,
          ),
        );
    }
  }
  return spans;
}

/// [lines] joined back with real line breaks, each line independently
/// inline-formatted.
List<InlineSpan> _buildMultilineSpans(
  List<String> lines,
  TextStyle baseStyle,
  String? highlightQuery,
) {
  final spans = <InlineSpan>[];
  for (var i = 0; i < lines.length; i++) {
    if (i > 0) spans.add(const TextSpan(text: '\n'));
    spans.addAll(
      _buildLineSpans(lines[i], baseStyle, highlightQuery: highlightQuery),
    );
  }
  return spans;
}

enum _BlockType { paragraph, codeBlock, quote, bullet, numbered }

class _MessageBlock {
  final _BlockType type;
  final List<String> lines;
  final List<int>? numbers;
  const _MessageBlock(this.type, this.lines, {this.numbers});
}

final RegExp _numberedListPattern = RegExp(r'^(\d+)\.\s+(.*)$');

/// Splits [text] into block-level pieces — a run of ``` ... ``` lines is
/// one [_BlockType.codeBlock] (left unclosed if there's no matching ```,
/// rather than consuming/hiding the rest of the message), a run of "> "
/// lines is one [_BlockType.quote], a run of "- " lines is one
/// [_BlockType.bullet], a run of "`<n>`. " lines is one
/// [_BlockType.numbered], and everything else collects into
/// [_BlockType.paragraph] runs. A line escaped with "\\> " or "\\- " is
/// deliberately NOT treated as a block marker here — it falls through to
/// a plain paragraph line, and the backslash is resolved to a literal
/// character later by [_tokenizeInline].
List<_MessageBlock> _parseMessageBlocks(String text) {
  final rawLines = text.split('\n');
  final blocks = <_MessageBlock>[];
  var i = 0;
  while (i < rawLines.length) {
    final trimmed = rawLines[i].trimLeft();

    if (trimmed.startsWith('```')) {
      final codeLines = <String>[];
      var j = i + 1;
      while (j < rawLines.length && !rawLines[j].trimLeft().startsWith('```')) {
        codeLines.add(rawLines[j]);
        j++;
      }
      blocks.add(_MessageBlock(_BlockType.codeBlock, codeLines));
      i = j < rawLines.length ? j + 1 : j;
      continue;
    }

    if (!trimmed.startsWith(r'\> ') && trimmed.startsWith('> ')) {
      final quoteLines = <String>[];
      while (i < rawLines.length) {
        final t = rawLines[i].trimLeft();
        if (t.startsWith(r'\> ') || !t.startsWith('> ')) break;
        quoteLines.add(t.substring(2));
        i++;
      }
      blocks.add(_MessageBlock(_BlockType.quote, quoteLines));
      continue;
    }

    if (!trimmed.startsWith(r'\- ') &&
        (trimmed.startsWith('- ') || trimmed.startsWith('• '))) {
      final bulletLines = <String>[];
      while (i < rawLines.length) {
        final t = rawLines[i].trimLeft();
        if (t.startsWith(r'\- ') ||
            !(t.startsWith('- ') || t.startsWith('• '))) {
          break;
        }
        bulletLines.add(t.substring(2));
        i++;
      }
      blocks.add(_MessageBlock(_BlockType.bullet, bulletLines));
      continue;
    }

    if (_numberedListPattern.hasMatch(trimmed)) {
      final numbers = <int>[];
      final numberedLines = <String>[];
      while (i < rawLines.length) {
        final m = _numberedListPattern.firstMatch(rawLines[i].trimLeft());
        if (m == null) break;
        numbers.add(int.parse(m.group(1)!));
        numberedLines.add(m.group(2)!);
        i++;
      }
      blocks.add(
        _MessageBlock(_BlockType.numbered, numberedLines, numbers: numbers),
      );
      continue;
    }

    final paraLines = <String>[];
    while (i < rawLines.length) {
      final t = rawLines[i].trimLeft();
      if (t.startsWith('```') ||
          (!t.startsWith(r'\> ') && t.startsWith('> ')) ||
          (!t.startsWith(r'\- ') &&
              (t.startsWith('- ') || t.startsWith('• '))) ||
          _numberedListPattern.hasMatch(t)) {
        break;
      }
      paraLines.add(rawLines[i]);
      i++;
    }
    blocks.add(_MessageBlock(_BlockType.paragraph, paraLines));
  }
  return blocks;
}

Widget _codeBlockWidget(List<String> lines, Color textColor) {
  final bg = textColor.computeLuminance() > 0.5
      ? Colors.black.withValues(alpha: 0.08)
      : Colors.white.withValues(alpha: 0.14);
  return Container(
    margin: const EdgeInsets.symmetric(vertical: 2),
    padding: const EdgeInsets.all(8),
    decoration: BoxDecoration(
      color: bg,
      borderRadius: BorderRadius.circular(6),
    ),
    child: Text(
      lines.join('\n'),
      style: TextStyle(
        color: textColor,
        fontSize: 12.5,
        fontFamily: 'monospace',
      ),
    ),
  );
}

Widget _quoteBlockWidget(
  List<String> lines,
  TextStyle baseStyle,
  Color textColor,
  Color accentColor,
  String? highlightQuery,
) {
  final tint = textColor.computeLuminance() > 0.5
      ? Colors.black.withValues(alpha: 0.05)
      : Colors.white.withValues(alpha: 0.09);
  return Container(
    margin: const EdgeInsets.symmetric(vertical: 2),
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(
      color: tint,
      border: Border(left: BorderSide(color: accentColor, width: 3)),
    ),
    child: Text.rich(
      TextSpan(
        children: _buildMultilineSpans(lines, baseStyle, highlightQuery),
      ),
    ),
  );
}

Widget _bulletItemWidget(
  String prefix,
  String line,
  TextStyle baseStyle,
  String? highlightQuery,
) {
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 1),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.only(right: 6),
          child: Text(prefix, style: baseStyle),
        ),
        Flexible(
          child: Text.rich(
            TextSpan(
              children: _buildLineSpans(
                line,
                baseStyle,
                highlightQuery: highlightQuery,
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

/// Full message/caption text, formatted block-by-block. Falls back to a
/// single plain(ish) block when there's no block-level marker in use at
/// all — same visual output as before this feature for ordinary messages.
Widget buildFormattedMessageText(
  String text,
  TextStyle baseStyle, {
  String? highlightQuery,
  required Color textColor,
  required Color accentColor,
}) {
  final blocks = _parseMessageBlocks(text);
  final children = <Widget>[];
  for (final block in blocks) {
    switch (block.type) {
      case _BlockType.codeBlock:
        children.add(_codeBlockWidget(block.lines, textColor));
      case _BlockType.quote:
        children.add(
          _quoteBlockWidget(
            block.lines,
            baseStyle,
            textColor,
            accentColor,
            highlightQuery,
          ),
        );
      case _BlockType.bullet:
        for (final line in block.lines) {
          children.add(_bulletItemWidget('•', line, baseStyle, highlightQuery));
        }
      case _BlockType.numbered:
        for (var k = 0; k < block.lines.length; k++) {
          children.add(
            _bulletItemWidget(
              '${block.numbers![k]}.',
              block.lines[k],
              baseStyle,
              highlightQuery,
            ),
          );
        }
      case _BlockType.paragraph:
        if (block.lines.isEmpty) continue;
        children.add(
          Text.rich(
            TextSpan(
              children: _buildMultilineSpans(
                block.lines,
                baseStyle,
                highlightQuery,
              ),
            ),
          ),
        );
    }
  }
  if (children.isEmpty) {
    return Text.rich(
      TextSpan(
        children: _buildLineSpans(
          text,
          baseStyle,
          highlightQuery: highlightQuery,
        ),
      ),
    );
  }
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: children,
  );
}

// ═══════════════════════════════════════════════════════
// Composer live-preview — *bold*/_italic_/~strike~/`code` markers get
// dimmed and the enclosed text gets the real style right inside the
// message TextField as you type, same as WhatsApp's own input box. The
// underlying text (what actually gets sent) is untouched — only the
// rendered span styling changes. Also: pressing Enter at the end of a
// "N. " numbered-list line auto-continues with "N+1. " on the new line.
// ═══════════════════════════════════════════════════════

const _composerMarkers = '*_~`';

TextStyle _composerMarkerContentStyle(String marker, TextStyle baseStyle) {
  switch (marker) {
    case '*':
      return baseStyle.merge(const TextStyle(fontWeight: FontWeight.bold));
    case '_':
      return baseStyle.merge(const TextStyle(fontStyle: FontStyle.italic));
    case '~':
      return baseStyle.merge(
        const TextStyle(decoration: TextDecoration.lineThrough),
      );
    default:
      return baseStyle.merge(const TextStyle(fontFamily: 'monospace'));
  }
}

/// One line's worth of spans with every character preserved (required for
/// [TextEditingController.buildTextSpan]) — marker characters are dimmed,
/// the text between a matched pair gets the real style.
List<InlineSpan> _buildComposerLineSpans(
  String line,
  TextStyle baseStyle,
  TextStyle dimStyle,
) {
  if (line.isEmpty) return const [];
  final spans = <InlineSpan>[];
  final buffer = StringBuffer();
  var i = 0;
  final n = line.length;

  void flushPlain() {
    if (buffer.isNotEmpty) {
      spans.add(TextSpan(text: buffer.toString(), style: baseStyle));
      buffer.clear();
    }
  }

  bool tryEmitMarked(String marker) {
    final closeIdx = line.indexOf(marker, i + 1);
    if (closeIdx == -1 || closeIdx == i + 1) return false;
    flushPlain();
    spans.add(TextSpan(text: marker, style: dimStyle));
    spans.add(
      TextSpan(
        text: line.substring(i + 1, closeIdx),
        style: _composerMarkerContentStyle(marker, baseStyle),
      ),
    );
    spans.add(TextSpan(text: marker, style: dimStyle));
    i = closeIdx + 1;
    return true;
  }

  while (i < n) {
    final ch = line[i];
    if (ch == '\\' && i + 1 < n && _composerMarkers.contains(line[i + 1])) {
      buffer.write(ch);
      buffer.write(line[i + 1]);
      i += 2;
      continue;
    }
    if (_composerMarkers.contains(ch) && tryEmitMarked(ch)) continue;
    buffer.write(ch);
    i++;
  }
  flushPlain();
  return spans;
}

List<InlineSpan> _buildComposerPreviewSpans(String text, TextStyle baseStyle) {
  final dimStyle = baseStyle.merge(
    TextStyle(color: baseStyle.color?.withValues(alpha: 0.38)),
  );
  final lines = text.split('\n');
  final spans = <InlineSpan>[];
  for (var i = 0; i < lines.length; i++) {
    if (i > 0) spans.add(TextSpan(text: '\n', style: baseStyle));
    spans.addAll(_buildComposerLineSpans(lines[i], baseStyle, dimStyle));
  }
  return spans;
}

class _FormattingTextEditingController extends TextEditingController {
  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    return TextSpan(
      children: _buildComposerPreviewSpans(text, style ?? const TextStyle()),
    );
  }
}

/// The moment you type the space right after a line-starting "-" (and it
/// isn't the "\- " escape), swaps that "-" for a real bullet glyph "•" —
/// so what's on screen while typing already looks like the bullet the
/// sent message will render as, instead of a literal dash.
class _BulletAutoConvertFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final cursor = newValue.selection.baseOffset;
    final isSingleSpaceInsertion =
        newValue.selection.isCollapsed &&
        cursor > 0 &&
        newValue.text.length == oldValue.text.length + 1 &&
        newValue.text[cursor - 1] == ' ';
    if (!isSingleSpaceInsertion) return newValue;

    final dashIndex = cursor - 2;
    if (dashIndex < 0 || newValue.text[dashIndex] != '-') return newValue;
    final lineStart = dashIndex == 0
        ? 0
        : newValue.text.lastIndexOf('\n', dashIndex - 1) + 1;
    if (dashIndex != lineStart) return newValue;
    if (dashIndex > 0 && newValue.text[dashIndex - 1] == '\\') return newValue;

    final newText =
        '${newValue.text.substring(0, dashIndex)}•'
        '${newValue.text.substring(dashIndex + 1)}';
    return TextEditingValue(
      text: newText,
      selection: TextSelection.collapsed(offset: cursor),
    );
  }
}

/// Pressing Enter right after a non-empty "N. " or "- " list line
/// continues the list with "N+1. " or "- " on the new line; pressing
/// Enter on an already-empty list-prefix line instead removes that empty
/// prefix and ends the list — otherwise there'd be no way to stop a
/// numbered list from incrementing forever (bullets don't have that
/// specific problem, but ending the same way keeps both consistent).
class _NumberedListContinuationFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final cursor = newValue.selection.baseOffset;
    final isSingleNewlineInsertion =
        newValue.selection.isCollapsed &&
        cursor > 0 &&
        newValue.text.length == oldValue.text.length + 1 &&
        newValue.text[cursor - 1] == '\n';
    if (!isSingleNewlineInsertion) return newValue;

    final beforeNewline = newValue.text.substring(0, cursor - 1);
    final lastLineBreak = beforeNewline.lastIndexOf('\n');
    final previousLine = beforeNewline.substring(lastLineBreak + 1);

    String? nextPrefix;
    String content;
    final numberedMatch = _numberedListPattern.firstMatch(previousLine);
    if (numberedMatch != null) {
      content = numberedMatch.group(2) ?? '';
      nextPrefix = '${int.parse(numberedMatch.group(1)!) + 1}. ';
    } else if ((previousLine.startsWith('- ') ||
            previousLine.startsWith('• ')) &&
        !previousLine.startsWith(r'\- ')) {
      content = previousLine.substring(2);
      nextPrefix = previousLine.startsWith('• ') ? '• ' : '- ';
    } else {
      return newValue;
    }

    if (content.trim().isEmpty) {
      final newText =
          newValue.text.substring(0, lastLineBreak + 1) +
          newValue.text.substring(cursor);
      return TextEditingValue(
        text: newText,
        selection: TextSelection.collapsed(offset: lastLineBreak + 1),
      );
    }

    final newText =
        newValue.text.substring(0, cursor) +
        nextPrefix +
        newValue.text.substring(cursor);
    return TextEditingValue(
      text: newText,
      selection: TextSelection.collapsed(offset: cursor + nextPrefix.length),
    );
  }
}

// ═══════════════════════════════════════════════════════
// Retryable chat image — fixes the "flashes a broken-image icon before
// the real image appears" issue: a transient load/decode error gets a
// short backoff retry (new image fetch, not just redrawing the same
// failed state) before finally giving up.
// ═══════════════════════════════════════════════════════

class RetryableChatImage extends StatefulWidget {
  final String url;
  final double width;
  final double? height;
  final BoxFit fit;

  const RetryableChatImage({
    super.key,
    required this.url,
    required this.width,
    this.height,
    this.fit = BoxFit.cover,
  });

  @override
  State<RetryableChatImage> createState() => _RetryableChatImageState();
}

class _RetryableChatImageState extends State<RetryableChatImage> {
  static const _maxRetries = 3;
  int _attempt = 0;
  bool _retryScheduled = false;

  void _scheduleRetry() {
    if (_attempt >= _maxRetries || _retryScheduled) return;
    _retryScheduled = true;
    Future.delayed(Duration(milliseconds: 500 * (_attempt + 1)), () {
      if (!mounted) return;
      setState(() {
        _attempt++;
        _retryScheduled = false;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final placeholderHeight = widget.height ?? widget.width;
    return Image.network(
      // A changing key forces a brand-new Image element (and therefore a
      // fresh network fetch) on each retry instead of Flutter just
      // redrawing the same already-failed ImageStream.
      widget.url,
      key: ValueKey('${widget.url}_$_attempt'),
      width: widget.width,
      height: widget.height,
      fit: widget.fit,
      headers: IntegratedChatApiService.authHeadersForMedia(),
      loadingBuilder: (context, child, progress) {
        if (progress == null) return child;
        return SizedBox(
          width: widget.width,
          height: placeholderHeight,
          child: const Center(child: CircularProgressIndicator(strokeWidth: 2)),
        );
      },
      errorBuilder: (context, error, stackTrace) {
        if (_attempt < _maxRetries) {
          _scheduleRetry();
          return SizedBox(
            width: widget.width,
            height: placeholderHeight,
            child: const Center(
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          );
        }
        return SizedBox(
          width: widget.width,
          height: placeholderHeight,
          child: const Icon(Icons.broken_image_outlined),
        );
      },
    );
  }
}

// ═══════════════════════════════════════════════════════
// Swipe-right-to-reply wrapper — WhatsApp-style: drag a bubble right past
// a threshold to start replying to it, snaps back either way.
// ═══════════════════════════════════════════════════════

class _SwipeToReply extends StatefulWidget {
  final Widget child;
  final VoidCallback onReply;

  /// False while in message-selection mode — a competing horizontal-drag
  /// recognizer has no business being in the gesture arena then, and
  /// removing it guarantees a tap on an already-selected message always
  /// reaches that tap (to unselect it) instead of occasionally being
  /// claimed by this drag detector.
  final bool enabled;

  const _SwipeToReply({
    required this.child,
    required this.onReply,
    this.enabled = true,
  });

  @override
  State<_SwipeToReply> createState() => _SwipeToReplyState();
}

class _SwipeToReplyState extends State<_SwipeToReply> {
  static const double _threshold = 60;
  double _dx = 0;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onHorizontalDragUpdate: !widget.enabled
          ? null
          : (details) {
              if (details.delta.dx <= 0 && _dx <= 0) return;
              setState(() => _dx = (_dx + details.delta.dx).clamp(0.0, 70.0));
            },
      onHorizontalDragEnd: !widget.enabled
          ? null
          : (_) {
              if (_dx > _threshold) widget.onReply();
              setState(() => _dx = 0);
            },
      child: Stack(
        children: [
          if (_dx > 8)
            Positioned(
              left: 6,
              top: 0,
              bottom: 0,
              child: Opacity(
                opacity: (_dx / _threshold).clamp(0.0, 1.0),
                child: const CustomNetworkImage(
                  imageUrl: CustomIconUrl.chatReplyIcon,
                  defaultIcon: Icons.reply_rounded,
                  height: 20,
                  width: 20,
                  color: Colors.grey,
                ),
              ),
            ),
          Transform.translate(offset: Offset(_dx, 0), child: widget.child),
        ],
      ),
    );
  }
}

/// Three dots bouncing in sequence — the WhatsApp-style typing indicator
/// shown inline in the message list (see `_buildTypingBubbleRow`).
class _TypingDots extends StatefulWidget {
  final Color dotColor;

  const _TypingDots({required this.dotColor});

  @override
  State<_TypingDots> createState() => _TypingDotsState();
}

class _TypingDotsState extends State<_TypingDots>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: List.generate(3, (i) {
            final delay = i * 0.2;
            final t = (_controller.value - delay) % 1.0;
            final bounce = t < 0.5 ? t * 2 : (1 - t) * 2;
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Transform.translate(
                offset: Offset(0, -4 * bounce),
                child: Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: widget.dotColor,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            );
          }),
        );
      },
    );
  }
}

class IntegratedChatDetailScreen extends StatefulWidget {
  final int conversationId;
  final String title;
  final String? avatarUrl;
  final String? gender;
  final int receiverId;
  final int? jobId;

  /// Set when opened from the Starred Messages screen's jump button —
  /// scrolls to and centers this message once the thread's first page has
  /// loaded. A no-op if the message isn't among what loads (very old
  /// messages beyond the first page), same as the existing in-chat
  /// search's jump already degrades for an off-screen match.
  final ChatMessage? jumpToMessage;

  const IntegratedChatDetailScreen({
    super.key,
    required this.conversationId,
    required this.title,
    required this.receiverId,
    this.avatarUrl,
    this.gender,
    this.jobId,
    this.jumpToMessage,
  });

  @override
  State<IntegratedChatDetailScreen> createState() =>
      _IntegratedChatDetailScreenState();
}

class _IntegratedChatDetailScreenState
    extends State<IntegratedChatDetailScreen> {
  final TextEditingController _controller = _FormattingTextEditingController();
  final FocusNode _composerFocusNode = FocusNode();
  final ScrollController _scrollController = ScrollController();
  final Set<String> _downloadingMessageIds = {};
  Timer? _typingStopTimer;
  Timer? _typingPingTimer;
  bool _typingSent = false;
  bool _showEmojiPicker = false;
  bool _hasText = false;
  late final IntegratedChatProvider _provider;

  // ---- Reply ----
  ChatMessage? _replyingTo;
  final Map<String, GlobalKey> _messageKeys = {};

  // ---- Starred messages: multi-select ----
  final Set<int> _selectedMessageIds = {};
  bool get _isSelectingMessages => _selectedMessageIds.isNotEmpty;

  void _toggleMessageSelection(int? messageId) {
    if (messageId == null) return;
    setState(() {
      if (!_selectedMessageIds.remove(messageId)) {
        _selectedMessageIds.add(messageId);
      }
    });
  }

  void _clearMessageSelection() => setState(() => _selectedMessageIds.clear());

  Future<void> _toggleStarSelected() async {
    final selected = _provider
        .messagesFor(widget.conversationId)
        .where((m) => m.id != null && _selectedMessageIds.contains(m.id))
        .toList();
    if (selected.isEmpty) {
      _clearMessageSelection();
      return;
    }
    final shouldStar = !selected.every((m) => m.starred);
    final ids = selected.map((m) => m.id!).toList();
    _clearMessageSelection();
    try {
      await _provider.toggleStarMessages(ids, starred: shouldStar);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              shouldStar
                  ? (ids.length == 1
                        ? 'Message starred'
                        : '${ids.length} messages starred')
                  : (ids.length == 1
                        ? 'Message unstarred'
                        : '${ids.length} messages unstarred'),
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not update starred messages: $e')),
        );
      }
    }
  }

  /// Only ever present when exactly one message is selected.
  ChatMessage? get _singleSelectedMessage {
    if (_selectedMessageIds.length != 1) return null;
    final id = _selectedMessageIds.first;
    for (final m in _provider.messagesFor(widget.conversationId)) {
      if (m.id == id) return m;
    }
    return null;
  }

  void _copySelected() {
    final selected = _provider
        .messagesFor(widget.conversationId)
        .where((m) => m.id != null && _selectedMessageIds.contains(m.id))
        .toList();
    _clearMessageSelection();
    final texts = selected
        .map((m) => m.messageType == MessageType.text ? m.content : m.caption)
        .whereType<String>()
        .where((t) => t.isNotEmpty)
        .toList();
    if (texts.isEmpty) return;
    Clipboard.setData(ClipboardData(text: texts.join('\n')));
  }

  // ---- Pin (selection AppBar — single message only) ----

  Future<void> _togglePinSelected(ChatMessage message) async {
    _clearMessageSelection();
    if (message.pinned) {
      try {
        await _provider.unpinMessage(message);
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Could not unpin message: $e')),
          );
        }
      }
      return;
    }
    final duration = await _showPinDurationDialog();
    if (duration == null || !mounted) return;
    await _pinMessageWithDuration(message, duration);
  }

  Future<PinDuration?> _showPinDurationDialog() {
    var selected = PinDuration.days7;
    return showDialog<PinDuration>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 4),
          contentPadding: const EdgeInsets.fromLTRB(10, 4, 10, 4),
          title: customText(
            title: 'Choose how long your pin lasts',
            fontSize: 17,
            fontWeight: FontWeight.bold,
            color: Colors.black87,
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 4, 10, 8),
                child: customText(
                  title: 'You can unpin at any time.',
                  fontSize: 13,
                  color: Colors.black54,
                ),
              ),
              ...PinDuration.values.map(
                (d) => RadioListTile<PinDuration>(
                  value: d,
                  groupValue: selected,
                  activeColor: Constants.darkBlue,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 10),
                  title: customText(
                    title: d.label,
                    fontSize: 15,
                    color: Colors.black87,
                  ),
                  onChanged: (value) {
                    if (value == null) return;
                    setDialogState(() => selected = value);
                  },
                ),
              ),
            ],
          ),
          actionsPadding: const EdgeInsets.fromLTRB(16, 0, 20, 16),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, null),
              child: customText(
                title: 'Cancel',
                color: Constants.darkBlue,
                fontWeight: FontWeight.w600,
              ),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(dialogContext, selected),
              style: ElevatedButton.styleFrom(
                backgroundColor: Constants.darkBlue,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                ),
                elevation: 0,
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 10,
                ),
              ),
              child: customText(
                title: 'Pin',
                color: Colors.white,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _pinMessageWithDuration(
    ChatMessage message,
    PinDuration duration, {
    bool replaceOldestIfFull = false,
  }) async {
    try {
      await _provider.pinMessage(
        message: message,
        duration: duration,
        replaceOldestIfFull: replaceOldestIfFull,
      );
    } on ChatMessagePinLimitExceededException {
      if (!mounted) return;
      final replace = await _showPinLimitDialog();
      if (replace == true && mounted) {
        await _pinMessageWithDuration(
          message,
          duration,
          replaceOldestIfFull: true,
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Could not pin message: $e')));
      }
    }
  }

  Future<bool?> _showPinLimitDialog() {
    final colors = context.appColors;
    return showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: colors.bottomsheetbgColor,
        title: customText(
          title: 'Pin limit reached',
          color: colors.headingColor,
        ),
        content: customText(
          title:
              'You can pin up to 4 messages only. Replace the oldest pinned message with this one?',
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
              title: 'Replace',
              color: colors.headingColor,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  // ---- Forward (text messages only for now — see ForwardMessageScreen) ----

  bool get _canForwardSelected {
    final selected = _provider
        .messagesFor(widget.conversationId)
        .where((m) => m.id != null && _selectedMessageIds.contains(m.id))
        .toList();
    if (selected.isEmpty) return false;
    return selected.every(
      (m) => m.messageType == MessageType.text && !m.isDeleted,
    );
  }

  void _forwardSelected() {
    final selected = _provider
        .messagesFor(widget.conversationId)
        .where((m) => m.id != null && _selectedMessageIds.contains(m.id))
        .toList();
    if (selected.isEmpty) return;
    _clearMessageSelection();
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ForwardMessageScreen(messages: selected),
      ),
    );
  }

  // ---- Edit ----
  ChatMessage? _editingMessage;

  // ---- In-chat search ----
  bool _isSearchingMessages = false;
  final TextEditingController _messageSearchController =
      TextEditingController();
  String _messageSearchQuery = '';
  int _currentMatchIndex = 0;

  // ---- Jump-to-message flash highlight (pinned banner / search nav) ----
  String? _flashMessageId;
  Timer? _flashTimer;

  // ---- Pinned-messages banner cycling (WhatsApp-style tap-to-advance) ----
  int _pinnedBannerIndex = 0;

  // ---- Voice recording (WhatsApp-style tap-to-record, pause/resume) ----
  final AudioRecorder _audioRecorder = AudioRecorder();
  bool _isRecording = false;
  bool _isPaused = false;
  String? _currentRecordingPath;
  Duration _recordDuration = Duration.zero;
  Timer? _recordTicker;
  // Dedicated player for the "listen back before sending" preview while
  // paused — kept separate from [_audioPlayer] (which plays already-sent
  // voice messages in the chat) so previewing the in-progress recording
  // can never collide with that player's own position/state tracking.
  final AudioPlayer _recordingPreviewPlayer = AudioPlayer();
  bool _isPreviewPlaying = false;
  Duration _previewPosition = Duration.zero;
  StreamSubscription<Duration>? _previewPositionSub;
  StreamSubscription<void>? _previewCompleteSub;

  // ---- Voice message playback (WhatsApp-style in-chat player) ----
  // A single shared player: only one voice message plays at a time, and
  // starting another one naturally stops whichever was playing.
  final AudioPlayer _audioPlayer = AudioPlayer();
  String? _playingMessageId; // clientMessageId this player is loaded with
  PlayerState _playerState = PlayerState.stopped;
  Duration _playbackPosition = Duration.zero;
  Duration _playbackDuration = Duration.zero;
  final Set<String> _preparingAudioIds = {};

  @override
  void initState() {
    super.initState();
    // Was previously assigned in didChangeDependencies(), which Flutter
    // can call more than once on the same State (observed with Android's
    // predictive back gesture on the hardware back button, which doesn't
    // happen with a plain Navigator.pop() from the AppBar) — a second call
    // threw on this being `late final` and already set. initState() is
    // guaranteed to run exactly once, so it can't double-assign.
    _provider = context.read<IntegratedChatProvider>();
    _provider.addListener(_popIfConversationDeleted);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      unawaited(_provider.loadQuickReplies());
      unawaited(_provider.loadPinnedMessages(widget.conversationId));
      await context.read<IntegratedChatProvider>().openConversation(
        widget.conversationId,
        partnerId: widget.receiverId,
      );
      final jumpTarget = widget.jumpToMessage;
      if (jumpTarget != null && mounted) {
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => _jumpToMessage(jumpTarget),
        );
      }
    });
    _controller.addListener(_onTextChanged);
    _scrollController.addListener(_onScroll);
    _messageSearchController.addListener(() {
      setState(() {
        _messageSearchQuery = _messageSearchController.text;
        _currentMatchIndex = 0;
      });
    });

    _audioPlayer.onPlayerStateChanged.listen((state) {
      if (!mounted) return;
      setState(() => _playerState = state);
    });
    _audioPlayer.onPositionChanged.listen((position) {
      if (!mounted) return;
      setState(() => _playbackPosition = position);
    });
    _audioPlayer.onDurationChanged.listen((duration) {
      if (!mounted) return;
      setState(() => _playbackDuration = duration);
    });
    _audioPlayer.onPlayerComplete.listen((_) {
      if (!mounted) return;
      setState(() {
        _playerState = PlayerState.stopped;
        _playbackPosition = Duration.zero;
      });
    });
  }

  void _onTextChanged() {
    final hasText = _controller.text.trim().isNotEmpty;
    if (hasText != _hasText) {
      setState(() => _hasText = hasText);
    }
    if (hasText) {
      if (!_typingSent) {
        _typingSent = true;
        _provider.sendTyping(
          conversationId: widget.conversationId,
          isTyping: true,
        );
        // Keep re-asserting "typing" every 2s for as long as the user keeps
        // typing, instead of a single ping at the start of the burst — a
        // long message shouldn't make the indicator time out on the other
        // end partway through.
        _typingPingTimer ??= Timer.periodic(const Duration(seconds: 2), (_) {
          _provider.sendTyping(
            conversationId: widget.conversationId,
            isTyping: true,
          );
        });
      }
    }
    _typingStopTimer?.cancel();
    _typingStopTimer = Timer(const Duration(milliseconds: 2500), () {
      if (!mounted) return;
      _stopTyping();
    });
  }

  void _stopTyping() {
    _typingSent = false;
    _typingPingTimer?.cancel();
    _typingPingTimer = null;
    _provider.sendTyping(
      conversationId: widget.conversationId,
      isTyping: false,
    );
  }

  void _onScroll() {
    // Reversed list: scrolling toward maxScrollExtent means the user is
    // approaching the (visually top, chronologically oldest) end.
    if (_scrollController.position.pixels >=
        _scrollController.position.maxScrollExtent - 200) {
      _provider.loadMoreMessages(widget.conversationId);
    }
    _scheduleStickyDateUpdate();
  }

  // ---- WhatsApp-style sticky date header ----

  final GlobalKey _messagesViewportKey = GlobalKey();
  String? _stickyDateLabel;
  bool _stickyUpdateScheduled = false;

  /// At most one [_updateStickyDateLabel] walk per frame, however many
  /// scroll notifications fire in between — that walk touches every
  /// currently-built message's `RenderBox`, so running it unthrottled on
  /// every scroll notification during a fling would be real jank.
  void _scheduleStickyDateUpdate() {
    if (_stickyUpdateScheduled) return;
    _stickyUpdateScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _stickyUpdateScheduled = false;
      _updateStickyDateLabel();
    });
  }

  /// Finds whichever message currently sits at (or just above) the top of
  /// the message list's own viewport and shows that message's day as the
  /// floating sticky label — exactly the message that's scrolled under the
  /// sticky bar decides what it shows, same as WhatsApp.
  void _updateStickyDateLabel() {
    if (!mounted) return;
    final viewportBox =
        _messagesViewportKey.currentContext?.findRenderObject() as RenderBox?;
    if (viewportBox == null) return;
    final topY = viewportBox.localToGlobal(Offset.zero).dy;

    final messages = _provider.messagesFor(widget.conversationId);
    String? label;
    for (final message in messages) {
      final box =
          _messageKeys[message.clientMessageId]?.currentContext
                  ?.findRenderObject()
              as RenderBox?;
      if (box == null) continue;
      final y = box.localToGlobal(Offset.zero).dy;
      if (y - topY > 1) break; // this message, and every newer one after it
      // (messages is oldest-first, and newer messages always render lower),
      // is still below the sticky bar.
      label = IntegratedChatProvider.formatDateSeparator(message.createdAt);
    }
    if (label != _stickyDateLabel && mounted) {
      setState(() => _stickyDateLabel = label);
    }
  }

  /// This conversation just got cleared from the inbox (by this user
  /// deleting it, or a `CONVERSATION_DELETED` push from another of their
  /// own devices) while this screen was open on it — nothing left to show,
  /// so back out automatically instead of leaving a dead chat on screen.
  void _popIfConversationDeleted() {
    if (!mounted) return;
    if (_provider.lastDeletedConversationId == widget.conversationId) {
      Navigator.of(context).maybePop();
    }
  }

  @override
  void dispose() {
    _provider.removeListener(_popIfConversationDeleted);
    _typingStopTimer?.cancel();
    _typingPingTimer?.cancel();
    _flashTimer?.cancel();
    _recordTicker?.cancel();
    _previewPositionSub?.cancel();
    _previewCompleteSub?.cancel();
    if (_isRecording) _audioRecorder.cancel();
    _audioRecorder.dispose();
    _audioPlayer.dispose();
    _recordingPreviewPlayer.dispose();
    _controller.dispose();
    _composerFocusNode.dispose();
    _scrollController.dispose();
    _messageSearchController.dispose();
    _provider.closeConversation(
      widget.conversationId,
      partnerId: widget.receiverId,
    );
    super.dispose();
  }

  // ---- Reply ----

  void _startReply(ChatMessage message) {
    FocusScope.of(context).requestFocus(FocusNode());
    setState(() {
      _editingMessage = null;
      _replyingTo = message;
    });
  }

  void _cancelReply() => setState(() => _replyingTo = null);

  // ---- Edit (reuses the main composer instead of a separate dialog) ----

  void _startEdit(ChatMessage message) {
    final isCaption = message.messageType != MessageType.text;
    final text = isCaption ? (message.caption ?? '') : (message.content ?? '');
    _controller.text = text;
    _controller.selection = TextSelection.collapsed(offset: text.length);
    FocusScope.of(context).requestFocus(FocusNode());
    setState(() {
      _replyingTo = null;
      _editingMessage = message;
    });
  }

  void _cancelEdit() {
    setState(() {
      _editingMessage = null;
      _controller.clear();
    });
  }

  Future<void> _submitEdit(ChatMessage message, String newText) async {
    try {
      await _provider.editMessage(message: message, newText: newText);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Could not edit message: $e')));
      }
    }
  }

  // ---- In-chat search ----

  List<ChatMessage> get _searchMatches {
    final q = _messageSearchQuery.trim().toLowerCase();
    if (q.isEmpty) return const [];
    return _provider.messagesFor(widget.conversationId).where((m) {
      if (m.isDeleted) return false;
      final text = m.messageType == MessageType.text
          ? (m.content ?? '')
          : (m.caption ?? '');
      return text.toLowerCase().contains(q);
    }).toList();
  }

  /// Tapping a bubble's quoted reply box jumps to the original message by
  /// server id (the quote preview only carries that, not a clientMessageId).
  // ---- Message reactions ----

  /// Always just POSTs [emoji] — the backend decides ADDED/UPDATED/REMOVED
  /// (tapping the same emoji again toggles it off), so this also doubles
  /// as the reaction-pill tap handler.
  Future<void> _sendQuickReaction(ChatMessage message, String emoji) async {
    if (_isSelectingMessages) _clearMessageSelection();
    try {
      await _provider.reactToMessage(message: message, emoji: emoji);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not react to message: $e')),
        );
      }
    }
  }

  void _openFullEmojiPicker(ChatMessage message) {
    final colors = context.appColors;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        return SafeArea(
          top: false,
          child: Container(
            height: 360,
            decoration: BoxDecoration(
              color: colors.bottomsheetbgColor,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(20),
              ),
            ),
            child: EmojiPicker(
              onEmojiSelected: (category, emoji) {
                Navigator.pop(sheetContext);
                _sendQuickReaction(message, emoji.emoji);
              },
              config: Config(
                emojiViewConfig: EmojiViewConfig(
                  backgroundColor: colors.bgColor ?? Colors.transparent,
                ),
                categoryViewConfig: CategoryViewConfig(
                  backgroundColor: colors.appbarColor ?? Colors.transparent,
                  indicatorColor: colors.chatIconColor ?? Colors.indigo,
                  iconColor: colors.subTitleColor ?? Colors.grey,
                  iconColorSelected: colors.chatIconColor ?? Colors.indigo,
                ),
                bottomActionBarConfig: BottomActionBarConfig(
                  backgroundColor: colors.appbarColor ?? Colors.transparent,
                  buttonColor: colors.chatIconColor ?? Colors.indigo,
                  showSearchViewButton: false,
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  /// Floating capsule shown just below the AppBar/pinned banner, only
  /// while exactly one message is selected (WhatsApp-style quick-reaction
  /// bar) — disappears the instant a second message is selected or the
  /// selection is cleared.
  Widget _buildQuickReactionBar(AppColors colors) {
    final message = _singleSelectedMessage;
    if (message == null) return const SizedBox.shrink();
    // If I already reacted to this message, that emoji leads the bar and
    // gets a highlighted background — same tap behavior as any other
    // quick-reaction emoji (toggles it off if tapped again).
    String? myReaction;
    for (final r in message.reactions) {
      if (r.reactedByMe) {
        myReaction = r.emoji;
        break;
      }
    }
    final orderedEmojis = <String>[
      ?myReaction,
      ..._provider.quickReactionEmojis.where((e) => e != myReaction),
    ];
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: colors.bottomsheetbgColor,
        borderRadius: BorderRadius.circular(30),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.12),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final emoji in orderedEmojis)
              InkWell(
                borderRadius: BorderRadius.circular(20),
                onTap: () => _sendQuickReaction(message, emoji),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 6,
                  ),
                  decoration: emoji == myReaction
                      ? BoxDecoration(
                          color: colors.selectedNavTabColor?.withValues(
                            alpha: 0.15,
                          ),
                          shape: BoxShape.circle,
                        )
                      : null,
                  child: Text(emoji, style: const TextStyle(fontSize: 22)),
                ),
              ),
            InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: () => _openFullEmojiPicker(message),
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: Icon(
                  Icons.add_circle_outline,
                  color: colors.subTitleColor,
                  size: 22,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _jumpToReplyOriginal(int messageId) {
    ChatMessage? match;
    for (final m in _provider.messagesFor(widget.conversationId)) {
      if (m.id == messageId) {
        match = m;
        break;
      }
    }
    if (match != null) {
      _jumpToMessage(match);
    } else if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Original message not found')),
      );
    }
  }

  void _jumpToMessage(ChatMessage message) {
    _flashHighlight(message);
    final context_ = _messageKeys[message.clientMessageId]?.currentContext;
    if (context_ != null) {
      Scrollable.ensureVisible(
        context_,
        duration: const Duration(milliseconds: 300),
        alignment: 0.5,
      );
      return;
    }
    // Not currently built (scrolled far away) — jump close by an estimated
    // position first, then let a retry on the next frame fine-tune it.
    final reversed = _provider
        .messagesFor(widget.conversationId)
        .reversed
        .toList();
    final index = reversed.indexWhere(
      (m) => m.clientMessageId == message.clientMessageId,
    );
    if (index == -1 || !_scrollController.hasClients) return;
    const estimatedExtent = 70.0;
    final target = (index * estimatedExtent).clamp(
      0.0,
      _scrollController.position.maxScrollExtent,
    );
    _scrollController.jumpTo(target);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final retryContext =
          _messageKeys[message.clientMessageId]?.currentContext;
      if (retryContext != null) {
        Scrollable.ensureVisible(
          retryContext,
          duration: const Duration(milliseconds: 200),
          alignment: 0.5,
        );
      }
    });
  }

  /// Briefly tints the jumped-to message's background (pinned banner tap,
  /// search match navigation) so it's easy to spot once scrolled into view.
  void _flashHighlight(ChatMessage message) {
    _flashTimer?.cancel();
    setState(() => _flashMessageId = message.clientMessageId);
    _flashTimer = Timer(const Duration(milliseconds: 1200), () {
      if (mounted) setState(() => _flashMessageId = null);
    });
  }

  // ---- Long-press selects directly; tap edits own recent text messages ----

  bool _canEditMessage(ChatMessage message, bool isMe) {
    return isMe &&
        message.id != null &&
        message.messageType == MessageType.text &&
        !message.isDeleted &&
        DateTime.now().difference(message.createdAt) <=
            const Duration(minutes: 15);
  }

  Future<void> _showEditOnlySheet(ChatMessage message) async {
    final colors = context.appColors;
    await showModalBottomSheet(
      context: context,
      backgroundColor: colors.bottomsheetbgColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (sheetContext) {
        return SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: Icon(Icons.edit_outlined, color: colors.headingColor),
                title: customText(title: 'Edit', color: colors.headingColor),
                onTap: () {
                  Navigator.pop(sheetContext);
                  _startEdit(message);
                },
              ),
            ],
          ),
        );
      },
    );
  }

  /// Delete action for the selection AppBar — works for one or many
  /// selected messages. "Delete for everyone" is offered only when every
  /// selected message was sent by the current user within the last 2
  /// hours; otherwise this skips straight to a plain confirmation dialog
  /// for "Delete for me".
  Future<void> _deleteSelectedDialog() async {
    final colors = context.appColors;
    final currentUserId = _provider.currentUserId;
    final selected = _provider
        .messagesFor(widget.conversationId)
        .where((m) => m.id != null && _selectedMessageIds.contains(m.id))
        .toList();
    if (selected.isEmpty) {
      _clearMessageSelection();
      return;
    }
    final canDeleteForEveryone = selected.every(
      (m) =>
          !m.isDeleted &&
          m.senderId == currentUserId &&
          DateTime.now().difference(m.createdAt) <= const Duration(hours: 2),
    );

    String? choice;
    if (!canDeleteForEveryone) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          backgroundColor: colors.bottomsheetbgColor,
          title: customText(
            title: selected.length == 1
                ? 'Delete message?'
                : 'Delete ${selected.length} messages?',
            color: colors.headingColor,
            fontSize: 17,
            fontWeight: FontWeight.bold,
          ),
          content: customText(
            title:
                'This will delete the selected message${selected.length == 1 ? '' : 's'} for you.',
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
      choice = confirmed == true ? 'me' : null;
    } else {
      choice = await showDialog<String>(
        context: context,
        builder: (dialogContext) {
          String choiceValue = 'me';
          return StatefulBuilder(
            builder: (context, setDialogState) => AlertDialog(
              backgroundColor: colors.bottomsheetbgColor,
              title: customText(
                title: selected.length == 1
                    ? 'Delete message?'
                    : 'Delete ${selected.length} messages?',
                color: colors.headingColor,
                fontSize: 17,
                fontWeight: FontWeight.bold,
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  RadioListTile<String>(
                    contentPadding: EdgeInsets.zero,
                    value: 'me',
                    groupValue: choiceValue,
                    activeColor: Constants.darkBlue,
                    title: customText(
                      title: 'Delete for me',
                      color: colors.headingColor,
                    ),
                    onChanged: (value) =>
                        setDialogState(() => choiceValue = value!),
                  ),
                  RadioListTile<String>(
                    contentPadding: EdgeInsets.zero,
                    value: 'all',
                    groupValue: choiceValue,
                    activeColor: Constants.darkBlue,
                    title: customText(
                      title: 'Delete for everyone',
                      color: colors.headingColor,
                    ),
                    onChanged: (value) =>
                        setDialogState(() => choiceValue = value!),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext, null),
                  child: customText(
                    title: 'Cancel',
                    color: colors.subTitleColor,
                  ),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext, choiceValue),
                  child: customText(
                    title: 'OK',
                    color: Constants.darkBlue,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          );
        },
      );
    }

    if (choice == null || !mounted) return;
    _clearMessageSelection();
    var failures = 0;
    for (final message in selected) {
      try {
        await _provider.deleteMessage(
          message: message,
          forEveryone: choice == 'all',
        );
      } catch (_) {
        failures++;
      }
    }
    if (failures > 0 && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            failures == selected.length
                ? 'Could not delete the selected message${selected.length == 1 ? '' : 's'}'
                : 'Deleted ${selected.length - failures} of ${selected.length} messages',
          ),
        ),
      );
    }
  }

  Future<void> _startRecording() async {
    if (_isRecording) return;
    final hasPermission = await _audioRecorder.hasPermission();
    if (!hasPermission) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Microphone permission is needed to record voice messages.',
            ),
          ),
        );
      }
      return;
    }

    final dir = await getTemporaryDirectory();
    final path =
        '${dir.path}/voice_${DateTime.now().millisecondsSinceEpoch}.m4a';
    await _audioRecorder.start(
      const RecordConfig(encoder: AudioEncoder.aacLc, numChannels: 1),
      path: path,
    );
    if (!mounted) return;

    _recordTicker?.cancel();
    _recordTicker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => _recordDuration += const Duration(seconds: 1));
    });
    setState(() {
      _isRecording = true;
      _isPaused = false;
      _currentRecordingPath = path;
      _recordDuration = Duration.zero;
    });
  }

  Future<void> _pauseRecording() async {
    if (!_isRecording || _isPaused) return;
    await _audioRecorder.pause();
    _recordTicker?.cancel();
    _recordTicker = null;
    if (!mounted) return;
    setState(() => _isPaused = true);
  }

  Future<void> _resumeRecording() async {
    if (!_isRecording || !_isPaused) return;
    await _stopPreviewPlayback();
    await _audioRecorder.resume();
    if (!mounted) return;
    _recordTicker?.cancel();
    _recordTicker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => _recordDuration += const Duration(seconds: 1));
    });
    setState(() => _isPaused = false);
  }

  Future<void> _togglePreviewPlayback() async {
    final path = _currentRecordingPath;
    if (path == null) return;
    if (_isPreviewPlaying) {
      await _recordingPreviewPlayer.pause();
      if (mounted) setState(() => _isPreviewPlaying = false);
      return;
    }
    await _previewPositionSub?.cancel();
    await _previewCompleteSub?.cancel();
    _previewPositionSub = _recordingPreviewPlayer.onPositionChanged.listen((
      position,
    ) {
      if (!mounted) return;
      setState(() => _previewPosition = position);
    });
    _previewCompleteSub = _recordingPreviewPlayer.onPlayerComplete.listen(
      (_) {
        if (!mounted) return;
        setState(() {
          _isPreviewPlaying = false;
          _previewPosition = Duration.zero;
        });
      },
      // A merely-paused (not finalized) recording's .m4a container has no
      // valid trailer yet on some platforms (notably Android's stock
      // MediaPlayer) — audioplayers reports that failure as an error on
      // this stream (not as a thrown exception from play()), so it has to
      // be caught here or it surfaces as an unhandled platform exception.
      onError: (Object error, [StackTrace? stackTrace]) =>
          _handlePreviewPlaybackFailure(),
    );
    try {
      await _recordingPreviewPlayer.play(DeviceFileSource(path));
    } catch (_) {
      _handlePreviewPlaybackFailure();
      return;
    }
    if (!mounted) return;
    setState(() => _isPreviewPlaying = true);
  }

  void _handlePreviewPlaybackFailure() {
    unawaited(_previewPositionSub?.cancel());
    _previewPositionSub = null;
    unawaited(_previewCompleteSub?.cancel());
    _previewCompleteSub = null;
    if (!mounted) return;
    setState(() => _isPreviewPlaying = false);
    CustomSnackbar.show(
      "Can't preview yet — resume and finish the recording, then play it from the chat.",
      true,
    );
  }

  Future<void> _stopPreviewPlayback() async {
    await _previewPositionSub?.cancel();
    _previewPositionSub = null;
    await _previewCompleteSub?.cancel();
    _previewCompleteSub = null;
    if (_isPreviewPlaying) await _recordingPreviewPlayer.stop();
    if (mounted) {
      setState(() {
        _isPreviewPlaying = false;
        _previewPosition = Duration.zero;
      });
    }
  }

  Future<void> _finishRecording({required bool send}) async {
    if (!_isRecording) return;
    await _stopPreviewPlayback();
    _recordTicker?.cancel();
    _recordTicker = null;
    final duration = _recordDuration;
    final path = await _audioRecorder.stop();
    if (mounted) {
      setState(() {
        _isRecording = false;
        _isPaused = false;
        _currentRecordingPath = null;
        _recordDuration = Duration.zero;
      });
    }

    // A near-zero-length recording is almost always an accidental tap, not
    // an intentional voice message — discard it like WhatsApp does.
    if (!send || path == null || duration.inSeconds < 1) {
      if (path != null) {
        final file = File(path);
        if (await file.exists()) await file.delete();
      }
      return;
    }

    await _provider.sendAttachment(
      conversationId: widget.conversationId,
      receiverId: widget.receiverId,
      file: File(path),
      fileName: 'voice_${DateTime.now().millisecondsSinceEpoch}.m4a',
      messageType: MessageType.audio,
      durationSeconds: duration.inSeconds,
    );
  }

  String _formatRecordDuration(Duration d) {
    final minutes = d.inMinutes.toString().padLeft(2, '0');
    final seconds = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  void _send() {
    final text = _controller.text;
    if (text.trim().isEmpty) return;
    _controller.clear();
    _typingStopTimer?.cancel();
    _stopTyping();

    if (_editingMessage != null) {
      // Edits the original message in place — never sends a new one.
      final editing = _editingMessage!;
      setState(() => _editingMessage = null);
      _submitEdit(editing, text);
      return;
    }

    _provider.sendTextMessage(
      conversationId: widget.conversationId,
      text: text,
      receiverId: widget.receiverId,
      replyTo: _replyingTo,
    );
    if (_replyingTo != null) setState(() => _replyingTo = null);
  }

  void _toggleEmojiPicker() {
    setState(() => _showEmojiPicker = !_showEmojiPicker);
    if (_showEmojiPicker) FocusScope.of(context).unfocus();
  }

  void _insertEmoji(Category? category, Emoji emoji) {
    final text = _controller.text;
    final selection = _controller.selection;
    final cursor = selection.start >= 0 ? selection.start : text.length;
    final newText = text.replaceRange(
      cursor,
      selection.end >= 0 ? selection.end : cursor,
      emoji.emoji,
    );
    _controller.value = TextEditingValue(
      text: newText,
      selection: TextSelection.collapsed(offset: cursor + emoji.emoji.length),
    );
  }

  Future<void> _pickAndSend(MessageType type) async {
    final FileType pickerType = switch (type) {
      MessageType.image => FileType.image,
      MessageType.video => FileType.video,
      MessageType.audio => FileType.audio,
      MessageType.apk => FileType.custom,
      _ => FileType.custom,
    };
    final List<String>? allowedExtensions = switch (type) {
      MessageType.apk => const ['apk'],
      MessageType.document => const [
        'pdf',
        'doc',
        'docx',
        'xls',
        'xlsx',
        'csv',
        'txt',
        'zip',
        'ppt',
        'pptx',
      ],
      _ => null,
    };

    final files = await FilePicker.pickFiles(
      type: pickerType,
      allowedExtensions: allowedExtensions,
    );
    if (files.isEmpty || files.first.path == null) return;
    if (!mounted) return;

    final picked = files.first;
    final file = File(picked.path!);
    final caption = await _showCaptionSheet(file: file, type: type);
    if (caption == null || !mounted) return; // user cancelled the sheet

    try {
      await _provider.sendAttachment(
        conversationId: widget.conversationId,
        receiverId: widget.receiverId,
        file: file,
        fileName: picked.name,
        messageType: type,
        caption: caption.isEmpty ? null : caption,
        replyTo: _replyingTo,
      );
    } on ChatFileTooLargeException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.toString())));
      }
      return;
    }
    if (_replyingTo != null) setState(() => _replyingTo = null);
  }

  Future<void> _captureAndSendPhoto() async {
    final XFile? picked = await ImagePicker().pickImage(
      source: ImageSource.camera,
    );
    if (picked == null || !mounted) return;

    final file = File(picked.path);
    final caption = await _showCaptionSheet(
      file: file,
      type: MessageType.image,
    );
    if (caption == null || !mounted) return; // user cancelled the sheet

    try {
      await _provider.sendAttachment(
        conversationId: widget.conversationId,
        receiverId: widget.receiverId,
        file: file,
        fileName: picked.name,
        messageType: MessageType.image,
        caption: caption.isEmpty ? null : caption,
        replyTo: _replyingTo,
      );
    } on ChatFileTooLargeException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.toString())));
      }
      return;
    }
    if (_replyingTo != null) setState(() => _replyingTo = null);
  }

  /// Preview + optional caption sheet shown before an image/file upload,
  /// WhatsApp-style. Returns the caption text (possibly empty) on Send, or
  /// null if the user backed out without sending.
  Future<String?> _showCaptionSheet({
    required File file,
    required MessageType type,
  }) async {
    final colors = context.appColors;
    final captionController = TextEditingController();
    final result = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: colors.bottomsheetbgColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (sheetContext) {
        return Padding(
          padding: EdgeInsets.only(
            left: 16,
            right: 16,
            top: 16,
            bottom: 16 + MediaQuery.of(sheetContext).viewInsets.bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: type == MessageType.image
                    ? Image.file(file, height: 220, fit: BoxFit.cover)
                    : Container(
                        height: 100,
                        color: colors.bottomsheerCard1Color,
                        child: Center(
                          child: Icon(
                            type == MessageType.video
                                ? Icons.videocam_rounded
                                : type == MessageType.audio
                                ? Icons.audiotrack_rounded
                                : type == MessageType.apk
                                ? Icons.android_rounded
                                : Icons.insert_drive_file_rounded,
                            size: 40,
                            color: colors.chatIconColor,
                          ),
                        ),
                      ),
              ),
              const SizedBox(height: 6),
              customText(
                title: file.path.split(Platform.pathSeparator).last,
                fontSize: 11,
                color: colors.subTitleColor,
                maxlines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: captionController,
                      style: TextStyle(color: colors.headingColor),
                      decoration: InputDecoration(
                        hintText: 'Add a caption...',
                        hintStyle: TextStyle(color: colors.subTitleColor),
                        filled: true,
                        fillColor: colors.bottomsheerCard1Color,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(24),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  CircleAvatar(
                    backgroundColor: colors.selectedNavTabColor,
                    child: IconButton(
                      icon: const Icon(Icons.send_rounded, color: Colors.white),
                      onPressed: () => Navigator.pop(
                        sheetContext,
                        captionController.text.trim(),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
    captionController.dispose();
    return result;
  }

  /// Opens the quick-reply panel the same way typing "/" as the first
  /// character does, from inside the attachment sheet.
  void _openQuickReplyFromAttachmentSheet() {
    _controller.text = '/';
    _controller.selection = const TextSelection.collapsed(offset: 1);
    _composerFocusNode.requestFocus();
  }

  void _openAttachmentPicker() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        final colors = context.appColors;
        Widget optionTile(
          IconData icon,
          String label,
          Color color,
          VoidCallback onTap,
        ) {
          return InkWell(
            onTap: () {
              Navigator.pop(sheetContext);
              onTap();
            },
            borderRadius: BorderRadius.circular(14),
            child: Container(
              width: 72,
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Column(
                children: [
                  CircleAvatar(
                    radius: 24,
                    backgroundColor: color.withValues(alpha: 0.15),
                    child: Icon(icon, color: color),
                  ),
                  const SizedBox(height: 6),
                  customText(
                    title: label,
                    fontSize: 11,
                    color: colors.headingColor,
                  ),
                ],
              ),
            ),
          );
        }

        final tiles = <Widget>[
          optionTile(
            Icons.image_rounded,
            'Photo',
            const Color(0xFFAD1457),
            () => _pickAndSend(MessageType.image),
          ),
          optionTile(
            Icons.mic_rounded,
            'Audio',
            const Color(0xFFF57C00),
            () => _pickAndSend(MessageType.audio),
          ),
          optionTile(
            Icons.insert_drive_file_rounded,
            'Document',
            const Color(0xFF1976D2),
            () => _pickAndSend(MessageType.document),
          ),
          optionTile(
            Icons.location_on_rounded,
            'Location',
            const Color(0xFF00897B),
            _shareLocation,
          ),
          optionTile(
            Icons.person_rounded,
            'Contact',
            const Color.fromARGB(255, 39, 4, 108),
            _shareContact,
          ),
          optionTile(
            Icons.bolt_rounded,
            'Quick Reply',
            const Color(0xFFFFA000),
            _openQuickReplyFromAttachmentSheet,
          ),
        ];
        final rows = <Widget>[];
        for (var i = 0; i < tiles.length; i += 3) {
          if (rows.isNotEmpty) rows.add(const SizedBox(height: 12));
          rows.add(
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: tiles.sublist(
                i,
                i + 3 > tiles.length ? tiles.length : i + 3,
              ),
            ),
          );
        }

        return Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: colors.bottomsheetbgColor,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
          ),
          child: SafeArea(
            top: false,
            child: Column(mainAxisSize: MainAxisSize.min, children: rows),
          ),
        );
      },
    );
  }

  /// Telegram/WhatsApp-style "/" trigger: typing "/" as the first character
  /// of the composer, or anywhere right after a space (e.g. "Hello /"),
  /// shows the quick-reply panel right above the input (see
  /// [_buildQuickReplyPanel]); whatever's typed after that "/" live-filters
  /// the list. Tapping an item replaces from that "/" onward (so text typed
  /// before it is kept) with the reply's full text and dismisses the panel.
  int _quickReplyTriggerIndex(String text) {
    for (var i = text.length - 1; i >= 0; i--) {
      if (text[i] != '/') continue;
      if (i == 0 || text[i - 1] == ' ') return i;
    }
    return -1;
  }

  void _selectQuickReply(QuickReplyModel reply, int triggerIndex) {
    final prefix = _controller.text.substring(0, triggerIndex);
    final newText = '$prefix${reply.replyText}';
    _controller.text = newText;
    _controller.selection = TextSelection.collapsed(offset: newText.length);
    _composerFocusNode.requestFocus();
  }

  Widget _buildQuickReplyPanel(AppColors colors) {
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: _controller,
      builder: (context, value, _) {
        final triggerIndex = _quickReplyTriggerIndex(value.text);
        if (triggerIndex == -1) return const SizedBox.shrink();
        final query = value.text.substring(triggerIndex + 1);
        return Consumer<IntegratedChatProvider>(
          builder: (context, provider, _) {
            final items = provider.searchQuickReplies(query);
            return Container(
              constraints: const BoxConstraints(maxHeight: 220),
              margin: const EdgeInsets.fromLTRB(8, 6, 8, 0),
              decoration: BoxDecoration(
                color: colors.bottomsheetbgColor,
                borderRadius: BorderRadius.circular(12),
              ),
              child:
                  provider.isLoadingQuickReplies &&
                      provider.quickReplies.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.all(16),
                      child: Center(
                        child: SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      ),
                    )
                  : items.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.all(16),
                      child: customText(
                        title: 'No quick replies found',
                        color: colors.subTitleColor,
                      ),
                    )
                  : ListView.builder(
                      shrinkWrap: true,
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      itemCount: items.length,
                      itemBuilder: (context, index) {
                        final item = items[index];
                        return ListTile(
                          dense: true,
                          title: customText(
                            title: item.title,
                            fontWeight: FontWeight.w600,
                            color: colors.headingColor,
                          ),
                          subtitle: customText(
                            title: item.replyText.replaceAll('\n', ' ').trim(),
                            color: colors.subTitleColor,
                            maxlines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          onTap: () => _selectQuickReply(item, triggerIndex),
                        );
                      },
                    ),
            );
          },
        );
      },
    );
  }

  Future<void> _shareLocation() async {
    final location = await Navigator.push<LocationMetadata>(
      context,
      MaterialPageRoute(builder: (_) => const LocationPickerScreen()),
    );
    if (location == null || !mounted) return;
    await _provider.sendLocationMessage(
      conversationId: widget.conversationId,
      receiverId: widget.receiverId,
      latitude: location.latitude,
      longitude: location.longitude,
      placeName: location.placeName,
      address: location.address,
      replyTo: _replyingTo,
    );
    if (_replyingTo != null) setState(() => _replyingTo = null);
  }

  Future<void> _shareContact() async {
    final contact = await Navigator.push<ContactMetadata>(
      context,
      MaterialPageRoute(builder: (_) => const ContactPickerScreen()),
    );
    if (contact == null || !mounted) return;
    await _provider.sendContactMessage(
      conversationId: widget.conversationId,
      receiverId: widget.receiverId,
      fullName: contact.fullName,
      phone: contact.phone,
      phones: contact.phones,
      email: contact.email,
      organization: contact.organization,
      replyTo: _replyingTo,
    );
    if (_replyingTo != null) setState(() => _replyingTo = null);
  }

  /// Distinguishes a still-uploading optimistic message (mediaUrl is a real
  /// path on THIS device) from a server-issued mediaUrl. Can't just check
  /// for an "http" prefix — the backend sometimes returns a path relative
  /// to its own host (e.g. "/api/v1/chat/files/1/xyz.jpg"), which also
  /// doesn't start with "http" but is just as much a remote value. Whether
  /// the string is actually a file sitting on this device right now is the
  /// one check that can't misclassify either case.
  bool _isLocalFile(String path) {
    if (path.startsWith('http://') || path.startsWith('https://')) return false;
    return File(path).existsSync();
  }

  Future<void> _openAttachment(ChatMessage message) async {
    final mediaUrl = message.mediaUrl;
    if (mediaUrl == null) return;

    if (_isLocalFile(mediaUrl)) {
      await OpenFile.open(mediaUrl);
      return;
    }

    if (_downloadingMessageIds.contains(message.clientMessageId)) return;
    setState(() => _downloadingMessageIds.add(message.clientMessageId));

    try {
      final resolvedUrl = IntegratedChatApiService.resolveMediaUrl(mediaUrl);
      final dir = await getTemporaryDirectory();
      final fileName = message.fileName ?? resolvedUrl.split('/').last;
      final savePath = '${dir.path}/$fileName';
      final file = await IntegratedChatApiService.downloadFile(
        mediaUrl: resolvedUrl,
        savePath: savePath,
      );
      await OpenFile.open(file.path);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Could not open file: $e')));
      }
    } finally {
      if (mounted) {
        setState(() => _downloadingMessageIds.remove(message.clientMessageId));
      }
    }
  }

  Future<void> _openLocation(ChatMessage message) async {
    final location = message.locationMetadata;
    if (location == null) return;
    final uri = Uri.parse(
      'https://www.google.com/maps/search/?api=1&query=${location.latitude},${location.longitude}',
    );
    final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!launched && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Could not open maps')));
    }
  }

  Future<void> _showContactDetailsSheet(ContactMetadata? contact) async {
    if (contact == null) return;
    final colors = context.appColors;
    await showModalBottomSheet(
      context: context,
      backgroundColor: colors.bottomsheetbgColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (sheetContext) {
        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    CircleAvatar(
                      radius: 28,
                      backgroundColor: colors.chatIconColor?.withValues(
                        alpha: 0.15,
                      ),
                      child: Text(
                        contact.fullName.isNotEmpty
                            ? contact.fullName[0].toUpperCase()
                            : '?',
                        style: TextStyle(
                          color: colors.chatIconColor,
                          fontSize: 22,
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: customText(
                        title: contact.fullName,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: colors.headingColor,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                for (final phone
                    in contact.phones.isNotEmpty
                        ? contact.phones
                        : [contact.phone])
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        Icon(
                          Icons.phone,
                          size: 18,
                          color: colors.chatIconColor,
                        ),
                        const SizedBox(width: 10),
                        customText(title: phone, color: colors.headingColor),
                      ],
                    ),
                  ),
                if (contact.email != null && contact.email!.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        Icon(
                          Icons.email_outlined,
                          size: 18,
                          color: colors.chatIconColor,
                        ),
                        const SizedBox(width: 10),
                        customText(
                          title: contact.email!,
                          color: colors.headingColor,
                        ),
                      ],
                    ),
                  ),
                if (contact.organization != null &&
                    contact.organization!.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        Icon(
                          Icons.business_outlined,
                          size: 18,
                          color: colors.chatIconColor,
                        ),
                        const SizedBox(width: 10),
                        customText(
                          title: contact.organization!,
                          color: colors.headingColor,
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: () async {
                      final saved = await _provider.saveSharedContactToDevice(
                        contact,
                      );
                      if (!sheetContext.mounted) return;
                      Navigator.pop(sheetContext);
                      if (!mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            saved
                                ? 'Saved to phone contacts'
                                : 'Could not save contact',
                          ),
                        ),
                      );
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: colors.selectedNavTabColor,
                      foregroundColor: colors.buttonTextColor,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                      elevation: 0,
                    ),
                    child: const Text('Save Contact'),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// Play/pause a voice message in-app, WhatsApp style — never hands audio
  /// off to another app. `audioplayers`'s native players can't attach the
  /// Authorization header this backend's files need (no headers param on
  /// UrlSource), so a remote voice note is downloaded once via the already
  /// authenticated [IntegratedChatApiService.downloadFile] (same as other
  /// attachments) and cached locally, then played from that local file.
  Future<void> _toggleAudioPlayback(ChatMessage message) async {
    final isLoaded = _playingMessageId == message.clientMessageId;
    if (isLoaded && _playerState == PlayerState.playing) {
      await _audioPlayer.pause();
      return;
    }
    if (isLoaded && _playerState == PlayerState.paused) {
      await _audioPlayer.resume();
      return;
    }

    final mediaUrl = message.mediaUrl;
    if (mediaUrl == null) return;

    String? localPath;
    if (_isLocalFile(mediaUrl)) {
      localPath = mediaUrl;
    } else {
      if (_preparingAudioIds.contains(message.clientMessageId)) return;
      setState(() => _preparingAudioIds.add(message.clientMessageId));
      try {
        final dir = await getTemporaryDirectory();
        final savePath = '${dir.path}/voice_${message.clientMessageId}.m4a';
        final cached = File(savePath);
        if (await cached.exists()) {
          localPath = savePath;
        } else {
          final resolvedUrl = IntegratedChatApiService.resolveMediaUrl(
            mediaUrl,
          );
          final file = await IntegratedChatApiService.downloadFile(
            mediaUrl: resolvedUrl,
            savePath: savePath,
          );
          localPath = file.path;
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Could not play voice message: $e')),
          );
        }
      } finally {
        if (mounted) {
          setState(() => _preparingAudioIds.remove(message.clientMessageId));
        }
      }
    }

    if (localPath == null || !mounted) return;
    setState(() {
      _playingMessageId = message.clientMessageId;
      _playbackPosition = Duration.zero;
      _playbackDuration = Duration(seconds: message.durationSeconds ?? 0);
    });
    await _audioPlayer.play(DeviceFileSource(localPath));
  }

  /// AppBar name/avatar tap — opens the other participant's connection
  /// profile, same read-only view as from Chat Requests / My Circle, minus
  /// any accept/reject/connect action since there's nothing to act on for
  /// someone you're already chatting with.
  void _openConnectionProfile() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ConnectionProfileScreen(
          userId: widget.receiverId,
          anotherUserId: SharedPrefsHelper.getInt(ESharedPreferences.user_id),
        ),
      ),
    );
  }

  void _openImagePreview(String url) {
    showDialog(
      context: context,
      builder: (_) => Dialog(
        backgroundColor: Colors.black,
        insetPadding: const EdgeInsets.all(8),
        child: InteractiveViewer(
          child: Image.network(
            url,
            headers: IntegratedChatApiService.authHeadersForMedia(),
          ),
        ),
      ),
    );
  }

  String _timeLabel(DateTime dt) {
    final hour = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
    final minute = dt.minute.toString().padLeft(2, '0');
    return '$hour:$minute ${dt.hour >= 12 ? 'PM' : 'AM'}';
  }

  Widget _buildLiveRecordingRow(AppColors colors) {
    return Row(
      children: [
        Container(
          width: 10,
          height: 10,
          margin: const EdgeInsets.only(right: 8),
          decoration: const BoxDecoration(
            color: Colors.redAccent,
            shape: BoxShape.circle,
          ),
        ),
        customText(
          title: _formatRecordDuration(_recordDuration),
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: colors.headingColor,
        ),
        const SizedBox(width: 12),
        Expanded(child: _staticWaveformBars(colors)),
      ],
    );
  }

  /// Purely decorative — not tied to real microphone amplitude.
  Widget _staticWaveformBars(AppColors colors) {
    const heights = [
      6.0,
      12.0,
      18.0,
      10.0,
      16.0,
      8.0,
      14.0,
      20.0,
      9.0,
      15.0,
      7.0,
      13.0,
      18.0,
      11.0,
      6.0,
      17.0,
      10.0,
      14.0,
      8.0,
      12.0,
    ];
    final barColor = (colors.subTitleColor ?? Colors.grey).withValues(
      alpha: 0.6,
    );
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: heights
          .map(
            (h) => Container(
              width: 2.5,
              height: h,
              decoration: BoxDecoration(
                color: barColor,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          )
          .toList(),
    );
  }

  Widget _buildPreviewRow(AppColors colors) {
    final totalMs = _recordDuration.inMilliseconds == 0
        ? 1
        : _recordDuration.inMilliseconds;
    final progress = (_previewPosition.inMilliseconds / totalMs).clamp(
      0.0,
      1.0,
    );
    return Row(
      children: [
        InkWell(
          onTap: _togglePreviewPlayback,
          child: Icon(
            _isPreviewPlaying
                ? Icons.pause_circle_filled_rounded
                : Icons.play_circle_fill_rounded,
            color: colors.darkBlue,
            size: 28,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 2,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
            ),
            child: Slider(
              value: progress,
              activeColor: colors.darkBlue,
              inactiveColor: (colors.subTitleColor ?? Colors.grey).withValues(
                alpha: 0.3,
              ),
              onChanged: (value) {
                final target = Duration(
                  milliseconds: (value * totalMs).round(),
                );
                setState(() => _previewPosition = target);
                unawaited(_recordingPreviewPlayer.seek(target));
              },
            ),
          ),
        ),
        const SizedBox(width: 4),
        customText(
          title: _formatRecordDuration(_recordDuration),
          fontSize: 12,
          color: colors.headingColor,
        ),
      ],
    );
  }

  /// Replaces the whole composer row while recording — a tap starts
  /// recording directly into this control bar (no press-and-hold or
  /// slide-to-cancel/lock gesture to get wrong); Delete discards, the
  /// middle pill toggles pause/resume (and lets you preview what's been
  /// recorded so far while paused), Send finishes and sends.
  Widget _buildRecordingControls(AppColors colors) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: colors.bottomsheetbgColor,
            borderRadius: BorderRadius.circular(20),
          ),
          child: _isPaused
              ? _buildPreviewRow(colors)
              : _buildLiveRecordingRow(colors),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            IconButton(
              icon: const Icon(
                Icons.delete_outline_rounded,
                color: Colors.redAccent,
              ),
              onPressed: () => _finishRecording(send: false),
            ),
            Expanded(
              child: InkWell(
                onTap: _isPaused ? _resumeRecording : _pauseRecording,
                borderRadius: BorderRadius.circular(24),
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  decoration: BoxDecoration(
                    color: colors.bottomsheerCard1Color,
                    borderRadius: BorderRadius.circular(24),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        _isPaused ? Icons.mic_rounded : Icons.pause_rounded,
                        size: 18,
                        color: colors.darkBlue,
                      ),
                      const SizedBox(width: 6),
                      customText(
                        title: _isPaused ? 'Resume' : 'Pause',
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: colors.headingColor,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 6),
            InkWell(
              onTap: () => _finishRecording(send: true),
              child: CircleAvatar(
                backgroundColor: colors.bottomsheetbgColor,
                child: Icon(Icons.send_rounded, color: colors.darkBlue),
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// WhatsApp-style animated typing bubble — same shape/placement as an
  /// incoming message bubble, left-aligned, three dots bouncing in
  /// sequence instead of text.
  Widget _buildTypingBubbleRow(AppColors colors) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 3),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: colors.bottomsheerCard1Color ?? Colors.grey.shade200,
          borderRadius: BorderRadius.circular(14),
        ),
        child: _TypingDots(dotColor: colors.subTitleColor ?? Colors.grey),
      ),
    );
  }

  /// Not-recording trailing slot — Send once there's text, otherwise a
  /// plain tap-to-record mic (recording itself is handled by
  /// [_buildRecordingControls], which replaces this whole row).
  Widget _buildTrailingSlot(AppColors colors) {
    if (_hasText) {
      return InkWell(
        onTap: () {
          _send();
        },
        child: CircleAvatar(
          backgroundColor: colors.bottomsheetbgColor,
          child: Icon(Icons.send_rounded, color: colors.darkBlue),
        ),
      );
    }
    return InkWell(
      onTap: _startRecording,
      customBorder: const CircleBorder(),
      child: CircleAvatar(
        backgroundColor: colors.bottomsheetbgColor,
        child: Icon(Icons.mic_rounded, color: colors.darkBlue),
      ),
    );
  }

  /// Replaces the whole composer (input box, attach/camera, emoji, quick
  /// replies, edit/reply banners) once either side has disconnected —
  /// messages stay fully visible/scrollable above this, only sending is
  /// blocked.
  Widget _buildDisconnectedBanner(AppColors colors, String? message) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: colors.bottomsheetbgColor,
        border: Border(
          top: BorderSide(
            color: colors.bottomsheerCard1Color ?? Colors.grey.shade300,
          ),
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.link_off_rounded, size: 16, color: colors.subTitleColor),
          const SizedBox(width: 8),
          Flexible(
            child: customText(
              title: message ?? 'No more connection with the user',
              fontSize: 13,
              color: colors.subTitleColor,
              textAlign: TextAlign.center,
              maxlines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEditBanner(AppColors colors) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: colors.bottomsheerCard1Color,
        border: Border(
          left: BorderSide(color: colors.darkBlue ?? Colors.indigo, width: 3),
        ),
      ),
      child: Row(
        children: [
          Icon(Icons.edit_outlined, size: 16, color: colors.darkBlue),
          const SizedBox(width: 8),
          Expanded(
            child: customText(
              title: 'Editing message',
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: colors.darkBlue,
            ),
          ),
          IconButton(
            icon: Icon(Icons.close, size: 18, color: colors.subTitleColor),
            onPressed: _cancelEdit,
          ),
        ],
      ),
    );
  }

  Widget _buildReplyBanner(AppColors colors) {
    final reply = _replyingTo!;
    final isMe = reply.senderId == _provider.currentUserId;
    final previewText = reply.isDeleted
        ? 'This message was deleted'
        : reply.previewText;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: colors.bottomsheerCard1Color,
        border: Border(left: BorderSide(color: Constants.darkBlue, width: 3)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                customText(
                  title: isMe ? 'You' : widget.title,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: Constants.darkBlue,
                ),
                customText(
                  title: previewText,
                  fontSize: 12,
                  color: colors.subTitleColor,
                  maxlines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          IconButton(
            icon: Icon(Icons.close, size: 18, color: colors.subTitleColor),
            onPressed: _cancelReply,
          ),
        ],
      ),
    );
  }

  /// Replaces the AppBar's name/presence title while [_isSearchingMessages]
  /// is true — the close (X) action lives in the AppBar's `actions` instead.
  Widget _buildInlineSearchTitle(AppColors colors) {
    final matches = _searchMatches;
    return Row(
      children: [
        Expanded(
          child: TextField(
            controller: _messageSearchController,
            autofocus: true,
            style: TextStyle(color: colors.headingColor),
            decoration: InputDecoration(
              hintText: 'Search in chat',
              hintStyle: TextStyle(color: colors.subTitleColor),
              border: InputBorder.none,
            ),
          ),
        ),
        if (_messageSearchQuery.trim().isNotEmpty)
          customText(
            title: matches.isEmpty
                ? '0/0'
                : '${_currentMatchIndex + 1}/${matches.length}',
            fontSize: 12,
            color: colors.subTitleColor,
          ),
        IconButton(
          icon: Icon(Icons.keyboard_arrow_up, color: colors.headingColor),
          onPressed: matches.isEmpty
              ? null
              : () {
                  setState(
                    () => _currentMatchIndex =
                        (_currentMatchIndex - 1 + matches.length) %
                        matches.length,
                  );
                  _jumpToMessage(matches[_currentMatchIndex]);
                },
        ),
        IconButton(
          icon: Icon(Icons.keyboard_arrow_down, color: colors.headingColor),
          onPressed: matches.isEmpty
              ? null
              : () {
                  setState(
                    () => _currentMatchIndex =
                        (_currentMatchIndex + 1) % matches.length,
                  );
                  _jumpToMessage(matches[_currentMatchIndex]);
                },
        ),
      ],
    );
  }

  /// WhatsApp-style banner shown directly beneath the AppBar whenever the
  /// conversation has at least one active pinned message — tapping it
  /// scrolls to and briefly highlights the most recently pinned one.
  Widget _buildPinnedBanner(AppColors colors) {
    return Consumer<IntegratedChatProvider>(
      builder: (context, provider, _) {
        final pinned = provider.pinnedMessagesFor(widget.conversationId);
        if (pinned.isEmpty) return const SizedBox.shrink();
        final index = _pinnedBannerIndex % pinned.length;
        final current = pinned[index];
        return InkWell(
          onTap: () {
            _jumpToMessage(current);
            setState(() => _pinnedBannerIndex = (index + 1) % pinned.length);
          },
          child: Container(
            decoration: BoxDecoration(
              color: colors.appbarColor,
              border: const Border(
                top: BorderSide(color: Color(0xFFD3D3D3), width: 1),
              ),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              children: [
                const CustomNetworkImage(
                  imageUrl: CustomIconUrl.chatPinIcon,
                  defaultIcon: Icons.push_pin,
                  height: 16,
                  width: 16,
                  color: Constants.darkBlue,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: customText(
                    title: current.isDeleted
                        ? 'This message was deleted'
                        : current.previewText,
                    color: colors.headingColor,
                    maxlines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (pinned.length > 1)
                  customText(
                    title: '${index + 1}/${pinned.length}',
                    fontSize: 11,
                    color: colors.subTitleColor,
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// 3-dot menu in the detail AppBar — hidden automatically during message
  /// selection since the whole AppBar swaps to [_buildSelectionAppBar] then.
  Widget _buildDetailOverflowMenu(AppColors colors) {
    return Consumer<IntegratedChatProvider>(
      builder: (menuContext, provider, _) {
        final conversation = provider.conversationById(widget.conversationId);
        return PopupMenuButton<String>(
          tooltip: 'More options',
          icon: Icon(Icons.more_vert, color: colors.headingColor),
          color: colors.bottomsheetbgColor,
          elevation: 4,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          onSelected: (value) async {
            switch (value) {
              case 'favorite':
                if (conversation == null) return;
                await provider.setFavorite(
                  conversationId: conversation.id,
                  favorite: !conversation.favorite,
                );
                break;
              case 'pin_chat':
                if (conversation == null) return;
                try {
                  await provider.setPin(
                    conversationId: conversation.id,
                    pin: !conversation.pinned,
                  );
                } on ChatPinLimitExceededException catch (e) {
                  if (mounted) {
                    ScaffoldMessenger.of(
                      context,
                    ).showSnackBar(SnackBar(content: Text(e.toString())));
                  }
                }
                break;
              case 'clear_chat':
                final confirmed = await showDialog<bool>(
                  context: context,
                  builder: (dialogContext) => AlertDialog(
                    backgroundColor: colors.bottomsheetbgColor,
                    title: customText(
                      title: 'Clear chat?',
                      color: colors.headingColor,
                    ),
                    content: customText(
                      title:
                          'This will clear messages in this chat. The chat will stay in your inbox.',
                      color: colors.subTitleColor,
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(dialogContext, false),
                        child: customText(
                          title: 'Cancel',
                          color: colors.subTitleColor,
                        ),
                      ),
                      TextButton(
                        onPressed: () => Navigator.pop(dialogContext, true),
                        child: customText(
                          title: 'Clear',
                          color: Colors.redAccent,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                );
                if (confirmed == true) {
                  try {
                    await provider.clearChat(widget.conversationId);
                  } catch (e) {
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('Could not clear chat: $e')),
                      );
                    }
                  }
                }
                break;
              case 'add_to_label':
                if (conversation != null) {
                  showChooseLabelSheet(context, selectedChats: [conversation]);
                }
                break;
            }
          },
          itemBuilder: (context) => [
            PopupMenuItem(
              value: 'favorite',
              child: customText(
                title: (conversation?.favorite ?? false)
                    ? 'Remove from favourite'
                    : 'Add to favourite',
                color: colors.headingColor,
              ),
            ),
            PopupMenuItem(
              value: 'pin_chat',
              child: customText(
                title: (conversation?.pinned ?? false)
                    ? 'Unpin Chat'
                    : 'Pin Chat',
                color: colors.headingColor,
              ),
            ),
            PopupMenuItem(
              value: 'clear_chat',
              child: customText(
                title: 'Clear Chat',
                color: colors.headingColor,
              ),
            ),
            PopupMenuItem(
              value: 'add_to_label',
              child: customText(
                title: 'Add to label',
                color: colors.headingColor,
              ),
            ),
          ],
        );
      },
    );
  }

  AppBar _buildSelectionAppBar(AppColors colors) {
    final selected = _provider
        .messagesFor(widget.conversationId)
        .where((m) => m.id != null && _selectedMessageIds.contains(m.id));
    final allStarred = selected.isNotEmpty && selected.every((m) => m.starred);
    final singleSelected = _singleSelectedMessage;
    final canForward = _canForwardSelected;
    // A deleted-for-everyone message is just a placeholder — only Delete
    // (to remove it from your own view) makes sense on it.
    final hasDeletedSelected = selected.any((m) => m.isDeleted);
    final canEdit =
        singleSelected != null &&
        _canEditMessage(
          singleSelected,
          singleSelected.senderId == _provider.currentUserId,
        );
    return AppBar(
      backgroundColor: colors.appbarColor,
      elevation: 0,
      iconTheme: IconThemeData(color: colors.headingColor),
      leading: IconButton(
        icon: Icon(Icons.close, color: colors.headingColor),
        onPressed: _clearMessageSelection,
      ),
      titleSpacing: 0,
      title: customText(
        title: '${_selectedMessageIds.length}',
        color: colors.headingColor,
        fontWeight: FontWeight.bold,
        fontSize: 16,
      ),
      actions: [
        if (singleSelected != null && !hasDeletedSelected)
          IconButton(
            tooltip: 'Reply',
            padding: const EdgeInsets.symmetric(horizontal: 6),
            icon: CustomNetworkImage(
              imageUrl: CustomIconUrl.replyicon,
              defaultIcon: Icons.reply_rounded,
              height: 22,
              width: 22,
              color: colors.headingColor,
            ),
            onPressed: () {
              _clearMessageSelection();
              _startReply(singleSelected);
            },
          ),
        if (singleSelected != null && !hasDeletedSelected)
          IconButton(
            tooltip: singleSelected.pinned ? 'Unpin' : 'Pin',
            padding: const EdgeInsets.symmetric(horizontal: 6),
            icon: CustomNetworkImage(
              imageUrl: singleSelected.pinned
                  ? CustomIconUrl.chatPinIcon
                  : CustomIconUrl.chatUnpinIcon,
              defaultIcon: Icons.push_pin,
              height: 22,
              width: 22,
              color: singleSelected.pinned
                  ? Constants.darkBlue
                  : colors.headingColor,
            ),
            onPressed: () => _togglePinSelected(singleSelected),
          ),
        if (!hasDeletedSelected)
          IconButton(
            tooltip: 'Copy',
            padding: const EdgeInsets.symmetric(horizontal: 6),
            icon: CustomNetworkImage(
              imageUrl: CustomIconUrl.chatcopyicon,
              defaultIcon: Icons.copy_outlined,
              height: 22,
              width: 22,
              color: colors.headingColor,
            ),
            onPressed: _copySelected,
          ),
        if (!hasDeletedSelected)
          IconButton(
            tooltip: allStarred ? 'Unstar' : 'Star',
            padding: const EdgeInsets.symmetric(horizontal: 6),
            icon: CustomNetworkImage(
              imageUrl: allStarred
                  ? CustomIconUrl.chatStarIcon
                  : CustomIconUrl.chatUnstarIcon,
              defaultIcon: Icons.star,
              height: 22,
              width: 22,
              color: allStarred ? Constants.darkBlue : colors.headingColor,
            ),
            onPressed: _toggleStarSelected,
          ),
        IconButton(
          tooltip: 'Delete',
          padding: const EdgeInsets.symmetric(horizontal: 6),
          icon: CustomNetworkImage(
            imageUrl: CustomIconUrl.chatDeleteIcon,
            defaultIcon: Icons.delete_outline,
            height: 22,
            width: 22,
            color: colors.headingColor,
          ),
          onPressed: _deleteSelectedDialog,
        ),
        if (canEdit)
          IconButton(
            tooltip: 'Edit',
            padding: const EdgeInsets.symmetric(horizontal: 6),
            icon: CustomNetworkImage(
              imageUrl: CustomIconUrl.chatediticon,
              defaultIcon: Icons.edit,
              height: 22,
              width: 22,
              color: colors.headingColor,
            ),
            onPressed: () {
              final message = singleSelected;
              _clearMessageSelection();
              _startEdit(message);
            },
          ),
        if (canForward)
          IconButton(
            tooltip: 'Forward',
            padding: const EdgeInsets.symmetric(horizontal: 6),
            icon: Image.asset(
              CustomAssetUrl.forward,
              height: 22,
              width: 22,
              color: colors.headingColor,
            ),
            onPressed: _forwardSelected,
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final conversation = context
        .watch<IntegratedChatProvider>()
        .conversationById(widget.conversationId);
    // Unknown/unavailable peer (FLUTTER_UNKNOWN_USER_CONTRACT): only ever
    // true for a DIRECT chat whose peer is confirmed unavailable — a
    // missing/null value (older payloads, GROUP chats) never counts.
    final isDirectUnavailable = conversation?.isDirectUnavailable ?? false;
    final canViewProfile =
        (conversation?.canViewProfile ?? true) && !isDirectUnavailable;
    final isDisconnected =
        conversation != null &&
        (!conversation.canSendMessage ||
            conversation.connected == false ||
            conversation.connectionStatus == 'DISCONNECTED' ||
            isDirectUnavailable);
    // Falls back to the title/avatar/gender passed in at navigation time
    // for every normal case (unchanged) — only overridden once the peer is
    // confirmed unavailable, so a real-time delete/block while this screen
    // is already open still swaps the header to "Unknown User" with no
    // avatar/gender fallback instead of keeping whatever was passed in.
    final headerTitle = isDirectUnavailable
        ? (conversation?.otherUserName ?? 'Unknown User')
        : widget.title;
    final headerAvatarUrl = isDirectUnavailable ? null : widget.avatarUrl;
    final headerGender = isDirectUnavailable ? null : widget.gender;

    return Scaffold(
      backgroundColor: colors.bgColor,
      appBar: _isSelectingMessages
          ? _buildSelectionAppBar(colors)
          : AppBar(
              backgroundColor: colors.appbarColor,
              elevation: 0,
              iconTheme: IconThemeData(color: colors.headingColor),
              titleSpacing: 0,
              title: _isSearchingMessages
                  ? _buildInlineSearchTitle(colors)
                  : GestureDetector(
                      onTap: canViewProfile ? _openConnectionProfile : null,
                      behavior: HitTestBehavior.opaque,
                      child: Row(
                        children: [
                          ChatAvatar(
                            radius: 18,
                            avatarUrl: headerAvatarUrl,
                            gender: headerGender,
                            title: headerTitle,
                            colorSeed: widget.conversationId,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Consumer<IntegratedChatProvider>(
                              builder: (context, provider, _) {
                                // No presence/typing for an unavailable peer
                                // — there's nothing live to report, and for
                                // a BLOCKED (still-existing) account it
                                // would otherwise leak their real status.
                                final typing =
                                    !isDirectUnavailable &&
                                    provider.isOtherPartyTyping(
                                      widget.conversationId,
                                    );
                                final presence = isDirectUnavailable
                                    ? null
                                    : provider.presenceFor(widget.receiverId);
                                final presenceLabel = presence != null
                                    ? IntegratedChatProvider.formatPresence(
                                        presence,
                                        isTyping: typing,
                                      )
                                    : (typing ? 'typing...' : '');
                                return Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    customText(
                                      title: headerTitle,
                                      fontSize: 15,
                                      fontWeight: FontWeight.bold,
                                      color: colors.headingColor,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    if (presenceLabel.isNotEmpty)
                                      customText(
                                        title: presenceLabel,
                                        fontSize: 11,
                                        color: typing
                                            ? colors.chatIconColor
                                            : colors.subTitleColor,
                                      ),
                                  ],
                                );
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
              actions: _isSearchingMessages
                  ? [
                      IconButton(
                        tooltip: 'Close search',
                        icon: Icon(Icons.close, color: colors.headingColor),
                        onPressed: () {
                          setState(() {
                            _isSearchingMessages = false;
                            _messageSearchController.clear();
                            _messageSearchQuery = '';
                          });
                        },
                      ),
                    ]
                  : [
                      IconButton(
                        tooltip: 'Search in chat',
                        icon: CustomNetworkImage(
                          imageUrl: CustomIconUrl.searchicon,
                          defaultIcon: Icons.search_rounded,
                          height: 22,
                          width: 22,
                          color: colors.headingColor,
                        ),
                        onPressed: () =>
                            setState(() => _isSearchingMessages = true),
                      ),
                      _buildDetailOverflowMenu(colors),
                    ],
            ),
      body: Container(
        decoration: BoxDecoration(
          image: DecorationImage(
            image: AssetImage(
              Theme.of(context).brightness == Brightness.dark
                  ? CustomAssetUrl.chatbgdark
                  : CustomAssetUrl.chatbglight,
            ),
            fit: BoxFit.cover,
          ),
        ),
        child: Column(
          children: [
            _buildPinnedBanner(colors),
            Expanded(
              child: Consumer<IntegratedChatProvider>(
                builder: (context, provider, _) {
                  final messages = provider.messagesFor(widget.conversationId);
                  if (messages.isEmpty &&
                      provider.isLoadingMessages(widget.conversationId)) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (messages.isEmpty) {
                    return Center(
                      child: customText(
                        title: 'Say hello 👋',
                        color: colors.subTitleColor,
                      ),
                    );
                  }

                  final reversed = messages.reversed.toList();
                  final highlightQuery =
                      _isSearchingMessages &&
                          _messageSearchQuery.trim().isNotEmpty
                      ? _messageSearchQuery
                      : null;
                  // Reversed list: a visually "below the last message"
                  // WhatsApp-style typing bubble is list index 0.
                  final showTyping = provider.isOtherPartyTyping(
                    widget.conversationId,
                  );
                  _scheduleStickyDateUpdate();
                  return Stack(
                    children: [
                      KeyedSubtree(
                        key: _messagesViewportKey,
                        child: ListView.builder(
                          controller: _scrollController,
                          reverse: true,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          itemCount: reversed.length + (showTyping ? 1 : 0),
                          itemBuilder: (context, index) {
                            if (showTyping && index == 0) {
                              return _buildTypingBubbleRow(colors);
                            }
                            final messageIndex = showTyping ? index - 1 : index;
                            final message = reversed[messageIndex];
                            final isMe =
                                message.senderId == provider.currentUserId;
                            final key = _messageKeys.putIfAbsent(
                              message.clientMessageId,
                              () => GlobalKey(),
                            );

                            final isNewDay =
                                messageIndex == reversed.length - 1 ||
                                IntegratedChatProvider.formatDateSeparator(
                                      reversed[messageIndex + 1].createdAt,
                                    ) !=
                                    IntegratedChatProvider.formatDateSeparator(
                                      message.createdAt,
                                    );

                            final isSelected =
                                message.id != null &&
                                _selectedMessageIds.contains(message.id);

                            return Column(
                              key: key,
                              children: [
                                if (isNewDay)
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 10,
                                    ),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 4,
                                      ),
                                      decoration: BoxDecoration(
                                        color: colors.bottomsheerCard1Color,
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: customText(
                                        title:
                                            IntegratedChatProvider.formatDateSeparator(
                                              message.createdAt,
                                            ),
                                        fontSize: 11,
                                        color: colors.subTitleColor,
                                      ),
                                    ),
                                  ),
                                if (isSelected &&
                                    _selectedMessageIds.length == 1 &&
                                    !message.isDeleted)
                                  _buildQuickReactionBar(colors),
                                Container(
                                  color: isSelected
                                      ? colors.selectedNavTabColor?.withValues(
                                          alpha: 0.15,
                                        )
                                      : (message.clientMessageId ==
                                                _flashMessageId
                                            // selectedNavTabColor resolves to
                                            // a near-black card color in dark
                                            // mode, making this flash
                                            // invisible there — darkBlue is
                                            // the same vivid blue in both
                                            // themes, so it stays visible.
                                            ? colors.darkBlue?.withValues(
                                                alpha: 0.15,
                                              )
                                            : null),
                                  child: _SwipeToReply(
                                    onReply: () => _startReply(message),
                                    enabled:
                                        !_isSelectingMessages &&
                                        !message.isDeleted,
                                    child: GestureDetector(
                                      onTap: _isSelectingMessages
                                          ? () => _toggleMessageSelection(
                                              message.id,
                                            )
                                          : (_canEditMessage(message, isMe)
                                                ? () => _showEditOnlySheet(
                                                    message,
                                                  )
                                                : null),
                                      onLongPress: () =>
                                          _toggleMessageSelection(message.id),
                                      child: _MessageBubble(
                                        message: message,
                                        isMe: isMe,
                                        isDownloading: _downloadingMessageIds
                                            .contains(message.clientMessageId),
                                        onTapAttachment: () =>
                                            _openAttachment(message),
                                        onTapImage: (url) =>
                                            _openImagePreview(url),
                                        onTapLocation: () =>
                                            _openLocation(message),
                                        onTapContact: () =>
                                            _showContactDetailsSheet(
                                              message.contactMetadata,
                                            ),
                                        onRetry: () => _provider.retrySend(
                                          conversationId: widget.conversationId,
                                          clientMessageId:
                                              message.clientMessageId,
                                          receiverId: widget.receiverId,
                                        ),
                                        timeLabel: _timeLabel(
                                          message.createdAt,
                                        ),
                                        highlightQuery: highlightQuery,
                                        isAudioLoaded:
                                            _playingMessageId ==
                                            message.clientMessageId,
                                        isAudioPlaying:
                                            _playingMessageId ==
                                                message.clientMessageId &&
                                            _playerState == PlayerState.playing,
                                        isAudioPreparing: _preparingAudioIds
                                            .contains(message.clientMessageId),
                                        audioPosition:
                                            _playingMessageId ==
                                                message.clientMessageId
                                            ? _playbackPosition
                                            : Duration.zero,
                                        audioDuration:
                                            _playingMessageId ==
                                                    message.clientMessageId &&
                                                _playbackDuration >
                                                    Duration.zero
                                            ? _playbackDuration
                                            : Duration(
                                                seconds:
                                                    message.durationSeconds ??
                                                    0,
                                              ),
                                        onToggleAudioPlay: () =>
                                            _toggleAudioPlayback(message),
                                        onSeekAudio: (position) =>
                                            _audioPlayer.seek(position),
                                        currentUserId: _provider.currentUserId,
                                        onTapReply: _jumpToReplyOriginal,
                                        onTapReaction: (emoji) =>
                                            _sendQuickReaction(message, emoji),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                      ),
                      if (_stickyDateLabel != null)
                        Positioned(
                          top: 10,
                          left: 0,
                          right: 0,
                          child: Center(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: colors.bottomsheerCard1Color,
                                borderRadius: BorderRadius.circular(10),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.15),
                                    blurRadius: 4,
                                    offset: const Offset(0, 1),
                                  ),
                                ],
                              ),
                              child: customText(
                                title: _stickyDateLabel!,
                                fontSize: 11,
                                color: colors.subTitleColor,
                              ),
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
            if (isDisconnected)
              SafeArea(
                top: false,
                child: _buildDisconnectedBanner(
                  colors,
                  conversation.unavailableReason ??
                      conversation.connectionStatusMessage,
                ),
              )
            else
              SafeArea(
                top: false,
                child: Container(
                  // color: colors.appbarColor,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_editingMessage != null)
                        _buildEditBanner(colors)
                      else if (_replyingTo != null)
                        _buildReplyBanner(colors),
                      _buildQuickReplyPanel(colors),
                      Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 6,
                            ),
                            child: _isRecording
                                ? _buildRecordingControls(colors)
                                : Row(
                                    children: [
                                      Expanded(
                                        child: TextField(
                                          controller: _controller,
                                          focusNode: _composerFocusNode,
                                          textCapitalization:
                                              TextCapitalization.sentences,
                                          inputFormatters: [
                                            _BulletAutoConvertFormatter(),
                                            _NumberedListContinuationFormatter(),
                                          ],
                                          minLines: 1,
                                          maxLines: 5,
                                          onTap: () {
                                            if (_showEmojiPicker) {
                                              setState(
                                                () => _showEmojiPicker = false,
                                              );
                                            }
                                          },
                                          decoration: InputDecoration(
                                            hintText: 'Message',
                                            filled: true,
                                            fillColor:
                                                colors.bottomsheetbgColor,
                                            contentPadding:
                                                const EdgeInsets.symmetric(
                                                  horizontal: 4,
                                                  vertical: 10,
                                                ),
                                            prefixIcon: IconButton(
                                              icon: _showEmojiPicker
                                                  ? Icon(
                                                      Icons.keyboard_rounded,
                                                      color:
                                                          colors.chatIconColor,
                                                    )
                                                  : CustomNetworkImage(
                                                      imageUrl: CustomIconUrl
                                                          .chatEmojiIcon,
                                                      defaultIcon: Icons
                                                          .emoji_emotions_outlined,
                                                      height: 24,
                                                      width: 24,
                                                      // color: colors.chatIconColor,
                                                    ),
                                              onPressed: _toggleEmojiPicker,
                                            ),
                                            suffixIcon: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                IconButton(
                                                  icon: Icon(
                                                    Icons.attach_file_rounded,
                                                    color: colors.darkBlue,
                                                  ),
                                                  onPressed:
                                                      _openAttachmentPicker,
                                                ),
                                                IconButton(
                                                  icon: Icon(
                                                    Icons.camera_alt_rounded,
                                                    color: colors.darkBlue,
                                                  ),
                                                  onPressed:
                                                      _captureAndSendPhoto,
                                                ),
                                              ],
                                            ),
                                            border: OutlineInputBorder(
                                              borderRadius:
                                                  BorderRadius.circular(24),
                                              borderSide: BorderSide.none,
                                            ),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      _buildTrailingSlot(colors),
                                    ],
                                  ),
                          ),
                        ],
                      ),
                    ],
                  ),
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
                    bottomActionBarConfig: BottomActionBarConfig(
                      enabled: false,
                    ),
                    searchViewConfig: SearchViewConfig(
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

class _MessageBubble extends StatelessWidget {
  final ChatMessage message;
  final bool isMe;
  final bool isDownloading;
  final VoidCallback onTapAttachment;
  final ValueChanged<String> onTapImage;
  final VoidCallback onTapLocation;
  final VoidCallback onTapContact;
  final VoidCallback onRetry;
  final String timeLabel;
  final String? highlightQuery;
  final bool isAudioLoaded;
  final bool isAudioPlaying;
  final bool isAudioPreparing;
  final Duration audioPosition;
  final Duration audioDuration;
  final VoidCallback onToggleAudioPlay;
  final ValueChanged<Duration> onSeekAudio;
  final int? currentUserId;
  final ValueChanged<int>? onTapReply;
  final ValueChanged<String>? onTapReaction;

  const _MessageBubble({
    required this.message,
    required this.isMe,
    required this.isDownloading,
    required this.onTapAttachment,
    required this.onTapImage,
    required this.onTapLocation,
    required this.onTapContact,
    required this.onRetry,
    required this.timeLabel,
    this.highlightQuery,
    required this.isAudioLoaded,
    required this.isAudioPlaying,
    required this.isAudioPreparing,
    required this.audioPosition,
    required this.audioDuration,
    required this.onToggleAudioPlay,
    required this.onSeekAudio,
    this.currentUserId,
    this.onTapReply,
    this.onTapReaction,
  });

  String _formatDuration(Duration d) {
    final minutes = d.inMinutes.toString().padLeft(2, '0');
    final seconds = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  Color _bubbleColor(AppColors colors) => isMe
      ? (colors.appbarColor ?? const Color(0xFFDCF4D4))
      : (colors.bottomsheerCard1Color ?? Colors.grey.shade200);

  /// WhatsApp-style: text/icon color on a bubble is derived from how light
  /// or dark that bubble's own background actually is, not just from
  /// [isMe] — a pale sent bubble needs dark text just like the (already
  /// theme-driven) received bubble can, in principle, end up either light
  /// or dark depending on theme.
  Color _textColorFor(Color bubbleColor) => bubbleColor.computeLuminance() > 0.5
      ? const Color(0xFF111B21)
      : Colors.white;

  IconData _fileIcon() {
    switch (message.messageType) {
      case MessageType.video:
        return Icons.videocam_rounded;
      case MessageType.audio:
        return Icons.audiotrack_rounded;
      case MessageType.apk:
        return Icons.android_rounded;
      case MessageType.document:
      default:
        return Icons.insert_drive_file_rounded;
    }
  }

  /// "119 MB · APK" — matches the size+type line WhatsApp shows under a
  /// document/APK attachment's filename.
  String _attachmentSubtitle() {
    final name = message.fileName ?? '';
    final dotIndex = name.lastIndexOf('.');
    final ext = dotIndex != -1 && dotIndex < name.length - 1
        ? name.substring(dotIndex + 1).toUpperCase()
        : message.messageType.apiValue;

    final bytes = message.fileSizeBytes;
    if (bytes == null || bytes <= 0) return ext;
    final mb = bytes / (1024 * 1024);
    final sizeLabel = mb >= 1
        ? '${mb.toStringAsFixed(mb >= 10 ? 0 : 1)} MB'
        : '${(bytes / 1024).toStringAsFixed(0)} KB';
    return '$sizeLabel · $ext';
  }

  Widget _statusIcon(Color textColor) {
    final tickColor = textColor.withValues(alpha: 0.7);
    switch (message.status) {
      case MessageStatus.sending:
        return SizedBox(
          width: 10,
          height: 10,
          child: CircularProgressIndicator(strokeWidth: 1.5, color: tickColor),
        );
      case MessageStatus.sent:
        return Icon(Icons.check, size: 14, color: tickColor);
      case MessageStatus.delivered:
        return Icon(Icons.done_all, size: 14, color: tickColor);
      case MessageStatus.read:
        return const Icon(Icons.done_all, size: 14, color: Color(0xFF53BDEB));
      case MessageStatus.failed:
        return GestureDetector(
          onTap: onRetry,
          child: const Icon(
            Icons.error_outline,
            size: 14,
            color: Colors.redAccent,
          ),
        );
    }
  }

  /// Second line of the quoted box: emoji-prefixed text for location/
  /// contact (matching the inbox preview convention), a small icon + name
  /// for media/document attachments, plain text otherwise.
  Widget _replyPreviewLine(ChatReplyPreview reply, Color textColor) {
    final previewColor = textColor.withValues(alpha: 0.85);
    if (reply.deleted) {
      return customText(
        title: 'This message was deleted',
        fontSize: 11,
        color: previewColor,
        maxlines: 1,
        overflow: TextOverflow.ellipsis,
      );
    }
    final rawPreview = reply.previewText?.trim() ?? '';

    String? emojiLabel;
    IconData? icon;
    String label = rawPreview;
    switch (reply.messageType) {
      case MessageType.location:
        emojiLabel = '📍 ${rawPreview.isNotEmpty ? rawPreview : 'Location'}';
        break;
      case MessageType.contact:
        emojiLabel = '👤 ${rawPreview.isNotEmpty ? rawPreview : 'Contact'}';
        break;
      case MessageType.image:
        icon = Icons.image_rounded;
        label = rawPreview.isNotEmpty ? rawPreview : 'Photo';
        break;
      case MessageType.video:
        icon = Icons.videocam_rounded;
        label = rawPreview.isNotEmpty ? rawPreview : 'Video';
        break;
      case MessageType.audio:
        icon = Icons.audiotrack_rounded;
        label = rawPreview.isNotEmpty ? rawPreview : 'Audio';
        break;
      case MessageType.apk:
        icon = Icons.android_rounded;
        label = rawPreview.isNotEmpty ? rawPreview : 'App';
        break;
      case MessageType.document:
        icon = Icons.insert_drive_file_rounded;
        label = rawPreview.isNotEmpty ? rawPreview : 'Document';
        break;
      case MessageType.text:
      case MessageType.system:
        break;
    }

    if (emojiLabel != null) {
      return customText(
        title: emojiLabel,
        fontSize: 11,
        color: previewColor,
        maxlines: 1,
        overflow: TextOverflow.ellipsis,
      );
    }
    if (icon != null) {
      return Row(
        children: [
          Icon(icon, size: 12, color: previewColor),
          const SizedBox(width: 4),
          Expanded(
            child: customText(
              title: label,
              fontSize: 11,
              color: previewColor,
              maxlines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      );
    }
    return customText(
      title: label,
      fontSize: 11,
      color: previewColor,
      maxlines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }

  Widget _replyQuoteBlock(BuildContext context, Color textColor) {
    final reply = message.replyTo;
    if (reply == null) return const SizedBox.shrink();
    final accent = Constants.darkBlue;
    final senderLabel = reply.senderId == currentUserId
        ? 'You'
        : (reply.senderName.isNotEmpty ? reply.senderName : 'Message');

    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTapReply == null ? null : () => onTapReply!(reply.messageId),
      child: Container(
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(
          // Noticeably darker/lighter than the bubble it sits on (not the
          // same faint 8% tint as the rest of the bubble's own overlays)
          // so the quoted box reads as a distinct surface at a glance.
          color: textColor.computeLuminance() > 0.5
              ? Colors.black.withValues(alpha: 0.44)
              : Colors.white.withValues(alpha: 0.48),
          borderRadius: BorderRadius.circular(10),
          border: Border(left: BorderSide(color: accent, width: 4)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            customText(
              title: senderLabel,
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: accent,
            ),
            const SizedBox(height: 2),
            _replyPreviewLine(reply, textColor),
          ],
        ),
      ),
    );
  }

  Widget _captionText(Color textColor, Color accentColor) {
    if (message.caption == null || message.caption!.isEmpty) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: buildFormattedMessageText(
        message.caption!,
        TextStyle(color: textColor, fontSize: 15),
        highlightQuery: highlightQuery,
        textColor: textColor,
        accentColor: accentColor,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final bubbleColor = _bubbleColor(colors);
    final textColor = _textColorFor(bubbleColor);
    final cardOverlayColor = bubbleColor.computeLuminance() > 0.5
        ? Colors.black.withValues(alpha: 0.06)
        : Colors.white.withValues(alpha: 0.12);
    final accentColor = colors.chatAccentColor ?? const Color(0xFF2BA84A);
    final emojiOnlyCount =
        (!message.isDeleted &&
            message.messageType == MessageType.text &&
            (highlightQuery?.trim().isEmpty ?? true))
        ? _emojiOnlyCount(message.content ?? '')
        : null;
    final isSingleEmojiMessage = emojiOnlyCount == 1;
    final floatingCaptionColor = colors.subTitleColor ?? Colors.grey;
    final footerTextColor = isSingleEmojiMessage
        ? floatingCaptionColor
        : textColor;

    Widget content;
    if (message.isDeleted) {
      content = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.block, size: 14, color: textColor.withValues(alpha: 0.6)),
          const SizedBox(width: 6),
          customText(
            title: message.deletedByUserId == currentUserId
                ? 'You deleted this message'
                : 'This message was deleted',
            fontSize: 12,
            color: textColor.withValues(alpha: 0.75),
            fontStyle: FontStyle.italic,
          ),
        ],
      );
    } else if (message.messageType == MessageType.image) {
      final url = message.mediaUrl;
      // Not just an "http" prefix check: the backend sometimes returns a
      // mediaUrl relative to its own host (e.g. "/api/v1/chat/files/1/x.jpg"),
      // which also fails that check but is just as much a remote value as
      // an absolute one — whether it's an actual file on this device is
      // the only thing that reliably tells "still uploading" apart from
      // "server URL".
      final isLocal =
          url != null &&
          !url.startsWith('http://') &&
          !url.startsWith('https://') &&
          File(url).existsSync();
      final resolvedUrl = (url != null && !isLocal)
          ? IntegratedChatApiService.resolveMediaUrl(url)
          : null;
      content = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          GestureDetector(
            onTap: resolvedUrl != null ? () => onTapImage(resolvedUrl) : null,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: url == null
                  ? const SizedBox(
                      width: 160,
                      height: 160,
                      child: Center(child: CircularProgressIndicator()),
                    )
                  : isLocal
                  ? Image.file(File(url), width: 200, fit: BoxFit.cover)
                  : RetryableChatImage(url: resolvedUrl!, width: 200),
            ),
          ),
          _captionText(textColor, accentColor),
        ],
      );
    } else if (message.messageType == MessageType.audio) {
      final total = audioDuration > Duration.zero
          ? audioDuration
          : Duration(seconds: message.durationSeconds ?? 0);
      final sliderMax = total.inMilliseconds > 0
          ? total.inMilliseconds.toDouble()
          : 1.0;
      final sliderValue = isAudioLoaded
          ? audioPosition.inMilliseconds.clamp(0, sliderMax.toInt()).toDouble()
          : 0.0;
      content = SizedBox(
        width: 220,
        child: Row(
          children: [
            isAudioPreparing
                ? Padding(
                    padding: const EdgeInsets.all(8),
                    child: SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: textColor,
                      ),
                    ),
                  )
                : IconButton(
                    padding: EdgeInsets.zero,
                    icon: Icon(
                      isAudioPlaying
                          ? Icons.pause_circle_filled_rounded
                          : Icons.play_circle_fill_rounded,
                      size: 36,
                      color: textColor,
                    ),
                    onPressed: onToggleAudioPlay,
                  ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      trackHeight: 2,
                      thumbShape: const RoundSliderThumbShape(
                        enabledThumbRadius: 5,
                      ),
                      overlayShape: SliderComponentShape.noOverlay,
                    ),
                    child: Slider(
                      value: sliderValue,
                      max: sliderMax,
                      activeColor: textColor,
                      inactiveColor: textColor.withValues(alpha: 0.3),
                      onChanged: isAudioLoaded
                          ? (value) => onSeekAudio(
                              Duration(milliseconds: value.toInt()),
                            )
                          : null,
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: customText(
                      title: _formatDuration(
                        isAudioLoaded ? audioPosition : total,
                      ),
                      fontSize: 10,
                      color: textColor.withValues(alpha: 0.8),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    } else if (message.messageType == MessageType.location) {
      final location = message.locationMetadata;
      content = InkWell(
        onTap: onTapLocation,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          width: 220,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: cardOverlayColor,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Icon(Icons.location_on, color: textColor),
                  const SizedBox(width: 8),
                  Expanded(
                    child: customText(
                      title: location?.placeName ?? 'Location',
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: textColor,
                      maxlines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              if (location?.address != null) ...[
                const SizedBox(height: 4),
                customText(
                  title: location!.address!,
                  fontSize: 11,
                  color: textColor.withValues(alpha: 0.85),
                  maxlines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ],
          ),
        ),
      );
    } else if (message.messageType == MessageType.contact) {
      final contact = message.contactMetadata;
      content = InkWell(
        onTap: onTapContact,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          width: 220,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: cardOverlayColor,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            children: [
              CircleAvatar(
                backgroundColor: textColor.withValues(alpha: 0.2),
                child: Text(
                  (contact?.fullName.isNotEmpty ?? false)
                      ? contact!.fullName[0].toUpperCase()
                      : '?',
                  style: TextStyle(color: textColor),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    customText(
                      title: contact?.fullName ?? 'Contact',
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: textColor,
                      maxlines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    customText(
                      title: contact?.phone ?? '',
                      fontSize: 11,
                      color: textColor.withValues(alpha: 0.85),
                      maxlines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              if ((contact?.phones.length ?? 0) > 1)
                Icon(
                  Icons.contact_phone_outlined,
                  size: 16,
                  color: textColor.withValues(alpha: 0.7),
                ),
            ],
          ),
        ),
      );
    } else if (message.messageType.isMedia) {
      content = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            onTap: onTapAttachment,
            borderRadius: BorderRadius.circular(10),
            child: Container(
              width: 220,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: cardOverlayColor,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: textColor.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: isDownloading
                        ? SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: textColor,
                            ),
                          )
                        : Icon(_fileIcon(), color: textColor, size: 20),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        customText(
                          title: message.fileName ?? 'Attachment',
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: textColor,
                          maxlines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        customText(
                          title: _attachmentSubtitle(),
                          fontSize: 11,
                          color: textColor.withValues(alpha: 0.75),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          _captionText(textColor, accentColor),
        ],
      );
    } else if (emojiOnlyCount != null) {
      content = Text(
        (message.content ?? '').trim(),
        style: TextStyle(fontSize: emojiOnlyCount == 1 ? 48 : 32),
      );
    } else {
      content = buildFormattedMessageText(
        message.content ?? '',
        TextStyle(color: textColor, fontSize: 15),
        highlightQuery: highlightQuery,
        textColor: textColor,
        accentColor: accentColor,
      );
    }

    final hasReactions = !message.isDeleted && message.reactions.isNotEmpty;
    return Align(
      alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            margin: EdgeInsets.only(top: 3, bottom: hasReactions ? 11 : 3),
            padding: isSingleEmojiMessage
                ? const EdgeInsets.symmetric(horizontal: 4, vertical: 2)
                : const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            constraints: BoxConstraints(
              maxWidth: MediaQuery.of(context).size.width * 0.78,
            ),
            decoration: BoxDecoration(
              color: isSingleEmojiMessage ? Colors.transparent : bubbleColor,
              borderRadius: BorderRadius.circular(14),
            ),
            child: IntrinsicWidth(
              child: Column(
                // `stretch` + `IntrinsicWidth` gives every child the exact
                // same width (the bubble's own natural content width, same
                // as before — this doesn't force the bubble wider) instead
                // of each shrink-wrapping independently; within that fixed
                // width, content/the reply quote render at their own
                // natural left-start, and only the footer row below
                // explicitly right-aligns its own content.
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!message.isDeleted) _replyQuoteBlock(context, textColor),
                  content,
                  const SizedBox(height: 2),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      if (message.edited && !message.isDeleted) ...[
                        customText(
                          title: 'Edited',
                          fontSize: 9,
                          color: footerTextColor.withValues(alpha: 0.6),
                          fontStyle: FontStyle.italic,
                        ),
                        const SizedBox(width: 4),
                      ],
                      if (message.starred && !message.isDeleted) ...[
                        const CustomNetworkImage(
                          imageUrl: CustomIconUrl.chatStarIcon,
                          defaultIcon: Icons.star,
                          height: 10,
                          width: 10,
                          color: Constants.darkBlue,
                        ),
                        const SizedBox(width: 4),
                      ],
                      if (message.isPinnedActive && !message.isDeleted) ...[
                        const CustomNetworkImage(
                          imageUrl: CustomIconUrl.chatPinIcon,
                          defaultIcon: Icons.push_pin,
                          height: 10,
                          width: 10,
                          color: Constants.darkBlue,
                        ),
                        const SizedBox(width: 4),
                      ],
                      customText(
                        title: timeLabel,
                        fontSize: 9,
                        color: footerTextColor.withValues(alpha: 0.7),
                      ),
                      if (isMe && !message.isDeleted) ...[
                        const SizedBox(width: 4),
                        _statusIcon(footerTextColor),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ),
          if (hasReactions)
            Positioned(
              bottom: 0,
              right: isMe ? 6 : null,
              left: isMe ? null : 6,
              child: _reactionChipsRow(context),
            ),
        ],
      ),
    );
  }

  Widget _reactionChipsRow(BuildContext context) {
    final colors = context.appColors;
    final accent = Constants.darkBlue;
    return Wrap(
      spacing: 3,
      children: message.reactions.map((r) {
        final highlighted = r.reactedByMe;
        return InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTapReaction == null ? null : () => onTapReaction!(r.emoji),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 1),
            decoration: BoxDecoration(
              color: highlighted
                  ? accent.withValues(alpha: 0.18)
                  : (colors.bottomsheerCard1Color ?? Colors.grey.shade200),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: highlighted
                    ? accent
                    : (colors.bgColor ?? Colors.transparent),
                width: 1,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(r.emoji, style: const TextStyle(fontSize: 14)),
                if (r.count > 1) ...[
                  const SizedBox(width: 2),
                  customText(
                    title: '${r.count}',
                    fontSize: 10,
                    color: colors.headingColor,
                    fontWeight: FontWeight.w600,
                  ),
                ],
              ],
            ),
          ),
        );
      }).toList(),
    );
  }
}
