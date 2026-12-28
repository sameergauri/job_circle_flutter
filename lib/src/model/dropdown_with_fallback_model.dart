/// A single option returned by any of the `*DropdownWithFallback` endpoints
/// (Job Role, Functional Area, Industry, Skills — all share this exact
/// shape) — `value` is what gets sent back when saving career preferences
/// (must stay byte-for-byte what the backend gave us), `label` is purely
/// for display, and `source` indicates where it came from (`JOBS`/`MOM`, or
/// a synthetic `MOM` entry we add client-side for a previously selected
/// item that isn't in the current fetched list).
class DropdownOption {
  final String value;
  final String label;
  final String source;

  const DropdownOption({
    required this.value,
    required this.label,
    required this.source,
  });

  factory DropdownOption.fromJson(Map<String, dynamic> json) {
    final value = (json['value'] ?? '').toString();
    final label = (json['label'] ?? value).toString();
    final source = (json['source'] ?? '').toString();
    return DropdownOption(value: value, label: label, source: source);
  }
}

/// Full response shape shared by `getJobRolesDropdownWithFallback`,
/// `getFunctionalAreaDropdownWithFallback`, `getIndustryDropdownWithFallback`,
/// and `getSkillsDropdownWithFallback`.
class DropdownWithFallbackResponse {
  final String source;
  final bool fallbackUsed;
  final String? query;
  final int limit;
  final int count;
  final List<DropdownOption> items;

  const DropdownWithFallbackResponse({
    required this.source,
    required this.fallbackUsed,
    required this.query,
    required this.limit,
    required this.count,
    required this.items,
  });

  factory DropdownWithFallbackResponse.fromJson(Map<String, dynamic> json) {
    final rawItems = json['items'];
    final items = rawItems is List
        ? rawItems
              .whereType<Map>()
              .map(
                (e) => DropdownOption.fromJson(Map<String, dynamic>.from(e)),
              )
              .toList()
        : <DropdownOption>[];
    return DropdownWithFallbackResponse(
      source: (json['source'] ?? '').toString(),
      fallbackUsed: json['fallbackUsed'] == true,
      query: json['query']?.toString(),
      limit: json['limit'] is int
          ? json['limit'] as int
          : int.tryParse('${json['limit']}') ?? 50,
      count: json['count'] is int
          ? json['count'] as int
          : int.tryParse('${json['count']}') ?? items.length,
      items: items,
    );
  }
}
