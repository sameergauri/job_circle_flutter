import 'package:job_circle/src/model/integrated_chat/chat_request_model.dart';
import 'package:job_circle/src/model/integrated_chat/synced_contact_model.dart';

/// Normalizes the overlapping profile fields of [SyncedContact] (My
/// Circle) and [IncomingChatRequest] (chat requests) into one shape for
/// [ConnectionProfileScreen] — both models already carry the same field
/// set (profileHeadline, latestExperience, latestEducation, city, state,
/// connectionCount, mutualConnectionCount, gender) under different names,
/// so the profile screen only ever needs to know this one shape.
class ConnectionProfileSummary {
  final String name;
  final String? profileImageUrl;
  final String? gender;
  final String? role;
  final String? companyName;
  final String? city;
  final String? state;
  final String? profileHeadline;
  final int connectionCount;
  final int mutualConnectionCount;

  const ConnectionProfileSummary({
    required this.name,
    this.profileImageUrl,
    this.gender,
    this.role,
    this.companyName,
    this.city,
    this.state,
    this.profileHeadline,
    this.connectionCount = 0,
    this.mutualConnectionCount = 0,
  });

  factory ConnectionProfileSummary.fromSyncedContact(SyncedContact contact) =>
      ConnectionProfileSummary(
        name: contact.label,
        profileImageUrl: contact.profileImageUrl,
        gender: contact.gender,
        role: contact.latestExperience?.role,
        companyName: contact.latestExperience?.companyName,
        city: contact.city,
        state: contact.state,
        profileHeadline: contact.profileHeadline,
        connectionCount: contact.connectionCount,
        mutualConnectionCount: contact.mutualConnectionCount,
      );

  factory ConnectionProfileSummary.fromIncomingRequest(
    IncomingChatRequest request,
  ) => ConnectionProfileSummary(
    name: request.senderName,
    profileImageUrl: request.senderProfileImageUrl,
    gender: request.gender,
    role: request.latestExperience?.role,
    companyName: request.latestExperience?.companyName,
    city: request.city,
    state: request.state,
    profileHeadline: request.profileHeadline,
    connectionCount: request.connectionCount,
    mutualConnectionCount: request.mutualConnectionCount,
  );
}
