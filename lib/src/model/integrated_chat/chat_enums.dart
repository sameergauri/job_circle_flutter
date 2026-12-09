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
