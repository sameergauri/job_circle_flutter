/// Conversation kind — DIRECT is 1:1 (Jobseeker<->Recruiter or
/// Jobseeker<->Jobseeker), GROUP is reserved for future group chats.
enum ConversationType {
  direct,
  group;

  String get apiValue => name.toUpperCase();

  static ConversationType fromApi(String? value) {
    switch ((value ?? '').toUpperCase()) {
      case 'GROUP':
        return ConversationType.group;
      case 'DIRECT':
      default:
        return ConversationType.direct;
    }
  }
}

/// What a message's payload actually is.
enum MessageType {
  text,
  image,
  video,
  audio,
  document,
  apk,
  location,
  contact,
  system;

  String get apiValue => name.toUpperCase();

  static MessageType fromApi(String? value) {
    switch ((value ?? '').toUpperCase()) {
      case 'IMAGE':
        return MessageType.image;
      case 'VIDEO':
        return MessageType.video;
      case 'AUDIO':
        return MessageType.audio;
      case 'DOCUMENT':
        return MessageType.document;
      case 'APK':
        return MessageType.apk;
      case 'LOCATION':
        return MessageType.location;
      case 'CONTACT':
        return MessageType.contact;
      case 'SYSTEM':
        return MessageType.system;
      case 'TEXT':
      default:
        return MessageType.text;
    }
  }

  bool get isMedia =>
      this == MessageType.image ||
      this == MessageType.video ||
      this == MessageType.audio ||
      this == MessageType.document ||
      this == MessageType.apk;
}

/// Delivery lifecycle of a single message, driven by optimistic sending +
/// server/socket ACKs.
enum MessageStatus {
  sending,
  sent,
  delivered,
  read,
  failed;

  String get apiValue => name.toUpperCase();

  static MessageStatus fromApi(String? value) {
    switch ((value ?? '').toUpperCase()) {
      case 'SENT':
        return MessageStatus.sent;
      case 'DELIVERED':
        return MessageStatus.delivered;
      case 'READ':
        return MessageStatus.read;
      case 'FAILED':
        return MessageStatus.failed;
      case 'SENDING':
      default:
        return MessageStatus.sending;
    }
  }
}

/// How long a pinned message stays pinned before it auto-expires.
/// `always` never expires (`pinExpiresAt` stays null).
enum PinDuration {
  hours24,
  days7,
  always;

  String get apiValue {
    switch (this) {
      case PinDuration.hours24:
        return 'HOURS_24';
      case PinDuration.days7:
        return 'DAYS_7';
      case PinDuration.always:
        return 'ALWAYS';
    }
  }

  String get label {
    switch (this) {
      case PinDuration.hours24:
        return '24 hours';
      case PinDuration.days7:
        return '7 days';
      case PinDuration.always:
        return 'Always';
    }
  }

  static PinDuration fromApi(String? value) {
    switch ((value ?? '').toUpperCase()) {
      case 'HOURS_24':
        return PinDuration.hours24;
      case 'DAYS_7':
        return PinDuration.days7;
      case 'ALWAYS':
      default:
        return PinDuration.always;
    }
  }
}

/// Maps a picked file's extension to the [MessageType] the backend expects.
MessageType messageTypeForExtension(String extension) {
  final ext = extension.toLowerCase().replaceAll('.', '');
  const imageExts = {'jpg', 'jpeg', 'png', 'gif', 'webp', 'bmp', 'heic'};
  const videoExts = {'mp4', 'mov', 'avi', 'mkv', 'webm', '3gp'};
  const audioExts = {'mp3', 'wav', 'm4a', 'aac', 'ogg', 'opus'};
  const documentExts = {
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
  };

  if (imageExts.contains(ext)) return MessageType.image;
  if (videoExts.contains(ext)) return MessageType.video;
  if (audioExts.contains(ext)) return MessageType.audio;
  if (ext == 'apk') return MessageType.apk;
  if (documentExts.contains(ext)) return MessageType.document;
  return MessageType.document;
}

/// Some backend responses send the literal text "null" instead of a real
/// JSON null for an absent URL (e.g. a missing profile picture) — feeding
/// that straight to NetworkImage/Image.network crashes with
/// "No host specified in URI file:///null", since "null" the string isn't
/// empty and isn't a valid absolute URL. Every nullable URL field parsed
/// from the chat API goes through this so "missing" always means null.
String? cleanNullableUrl(dynamic value) {
  if (value == null) return null;
  final text = value.toString().trim();
  if (text.isEmpty || text.toLowerCase() == 'null') return null;
  return text;
}

/// Every chat timestamp field (createdAt, editedAt, pinnedAt, starredAt,
/// reactedAt, lastSeenAt, etc.) the backend sends is UTC ISO-8601, meant to
/// carry a trailing 'Z' (`yyyy-MM-dd'T'HH:mm:ss.SSS'Z'`). Always goes
/// through this instead of a bare `DateTime.tryParse` so every message
/// bubble/timestamp shows the actual local send/receive time, not the raw
/// UTC clock time.
///
/// If a particular response ever omits that trailing 'Z'/offset,
/// `DateTime.tryParse` silently treats the value as already-local instead
/// of UTC, and `.toLocal()` on that becomes a no-op — which is exactly how
/// a raw UTC wall-clock value (e.g. "6:47 AM" shown for a message sent at
/// the real local time of "12:17 PM") leaks straight through. Since the
/// contract for every one of these fields is UTC regardless, re-interpret
/// the parsed wall-clock components as UTC whenever the string itself
/// didn't already mark them as such, before converting to local.
DateTime? parseUtcTimestamp(dynamic value) {
  if (value == null) return null;
  final text = value.toString();
  if (text.isEmpty) return null;
  final parsed = DateTime.tryParse(text);
  if (parsed == null) return null;
  final utc = parsed.isUtc
      ? parsed
      : DateTime.utc(
          parsed.year,
          parsed.month,
          parsed.day,
          parsed.hour,
          parsed.minute,
          parsed.second,
          parsed.millisecond,
          parsed.microsecond,
        );
  return utc.toLocal();
}
