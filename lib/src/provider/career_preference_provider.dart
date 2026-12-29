// ignore_for_file: avoid_print, prefer_final_fields, use_build_context_synchronously, curly_braces_in_flow_control_structures

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:job_circle/global.dart';
import 'package:job_circle/src/constants/enum.dart';
import 'package:job_circle/src/model/career_preference_model.dart';
import 'package:job_circle/src/model/dropdown_with_fallback_model.dart';
import 'package:job_circle/src/services/career_preference/career_preference_services.dart';
import 'package:job_circle/src/utils/shared_preference/shared_preference.dart';

/// Per-field state for one `*DropdownWithFallback` dropdown (Job Role,
/// Functional Area, Industry, or Skills) — kept private so each field gets
/// its own isolated options/loading/error/fallback/debounce state without
/// 4x copy-pasted top-level fields on [CareerPreferenceProvider].
class _FallbackDropdownState {
  List<DropdownOption> options = [];
  bool isLoading = false;
  String? error;
  bool fallbackUsed = false;
  Timer? debounce;

  void cancelDebounce() => debounce?.cancel();
}

class CareerPreferenceProvider extends ChangeNotifier {
  final formKey = GlobalKey<FormState>();
  CareerPreferenceModel _model = CareerPreferenceModel();

  bool _isLoading = false;
  bool _jobPrefEnable = false;

  final TextEditingController jobRoleController = TextEditingController();
  final TextEditingController functionalAreaController =
      TextEditingController();
  final TextEditingController preferredLocationController =
      TextEditingController();
  final TextEditingController noticePeriodController = TextEditingController();
  final TextEditingController industriesController = TextEditingController();
  final TextEditingController skillsController = TextEditingController();

  FocusNode jobRoleFocusNode = FocusNode();
  FocusNode preferredLocationFocusNode = FocusNode();
  FocusNode noticePeriodFocusNode = FocusNode();
  FocusNode industriesFocusNode = FocusNode();
  FocusNode functionalAreaFocusNode = FocusNode();

  List<String> selectedIndustries = [];
  List<String> selectedJobRole = [];
  List<String> preferredLocations = [];
  List<String> selectedSkills = [];
  List<String> selectedFunctionalAreas = [];

  // ---- Dropdown-with-fallback state (Job Role / Functional Area /
  // Industry / Skills) ----
  // Only each field's own bottom sheet reads these; selectedJobRole /
  // selectedFunctionalAreas / selectedIndustries / selectedSkills above
  // stay the single source of truth for the save payload, unchanged.
  final _FallbackDropdownState _roleDropdown = _FallbackDropdownState();
  final _FallbackDropdownState _functionalAreaDropdown =
      _FallbackDropdownState();
  final _FallbackDropdownState _industryDropdown = _FallbackDropdownState();
  final _FallbackDropdownState _skillDropdown = _FallbackDropdownState();

  List<DropdownOption> get jobRoleOptions => _roleDropdown.options;
  bool get isLoadingRoles => _roleDropdown.isLoading;
  String? get rolesError => _roleDropdown.error;
  bool get rolesFallbackUsed => _roleDropdown.fallbackUsed;

  List<DropdownOption> get functionalAreaOptions =>
      _functionalAreaDropdown.options;
  bool get isLoadingFunctionalAreas => _functionalAreaDropdown.isLoading;
  String? get functionalAreaError => _functionalAreaDropdown.error;
  bool get functionalAreaFallbackUsed => _functionalAreaDropdown.fallbackUsed;

  List<DropdownOption> get industryOptions => _industryDropdown.options;
  bool get isLoadingIndustries => _industryDropdown.isLoading;
  String? get industryError => _industryDropdown.error;
  bool get industryFallbackUsed => _industryDropdown.fallbackUsed;

  List<DropdownOption> get skillOptions => _skillDropdown.options;
  bool get isLoadingSkills => _skillDropdown.isLoading;
  String? get skillError => _skillDropdown.error;
  bool get skillFallbackUsed => _skillDropdown.fallbackUsed;

  bool _day = false, _night = false, _rotational = false, _flexible = false;

  RangeValues salaryRange = const RangeValues(0, 0);

  bool openToRelocation = false;
  bool immediateJoiner = false;

  bool fullTime = false;
  bool partTime = false;
  bool contractJob = false;
  bool freelance = false;
  bool internship = false;
  bool flexible = false;

  bool fifteenDays = false;
  bool thirtyDays = false;
  bool fortyFiveDays = false;
  bool sixtyDays = false;
  bool ninetyDays = false;

  bool workFromOffice = false;
  bool workFromHome = false;
  bool hybrid = false;

  bool hasExistingData = false; // 👈 IMPORTANT FLAG

  String? _shiftTime;

  //Getter

  bool get isLoading => _isLoading;
  CareerPreferenceModel get model => _model;
  bool get jobPrefEnable => _jobPrefEnable;

  bool? get day => _day;
  bool? get night => _night;
  bool? get rotational => _rotational;
  bool? get flexibleShift => _flexible;
  String? get shiftTime => _shiftTime;

  FocusNode get getJobRoleFocusNode => jobRoleFocusNode;
  FocusNode get getPreferredLocationFocusNode => preferredLocationFocusNode;
  FocusNode get getNoticePeriodFocusNode => noticePeriodFocusNode;
  FocusNode get getIndustriesFocusNode => industriesFocusNode;
  FocusNode get getFunctionalAreaFocusNode => functionalAreaFocusNode;

  List<String> get initialSkills => selectedSkills;

  //----------------------------
  // UPDATE FUNCTIONS
  //----------------------------
  void setShiftTime(String value) {
    _day = value == "day";
    _night = value == "night";
    _rotational = value == "rotational";
    _flexible = value == "flexible";
    if (_day)
      _shiftTime = "day";
    else if (_night)
      _shiftTime = "night";
    else if (_rotational)
      _shiftTime = "rotational";
    else if (_flexible)
      _shiftTime = "flexible";
    notifyListeners();
  }

  void updateJobPrefEnable(bool value) {
    _jobPrefEnable = value;
    notifyListeners();
  }

  void setLoading(bool value) {
    _isLoading = value;
    notifyListeners();
  }

  void updateIndustry(List<String> skills) {
    selectedIndustries = skills;
    notifyListeners();
  }

  void updateJobRole(List<String> skills) {
    selectedJobRole = skills;
    notifyListeners();
  }

  void updateFunctionalAreas(List<String> skills) {
    selectedFunctionalAreas = skills;
    notifyListeners();
  }

  void updatePreferredLocation(List<String> skills) {
    preferredLocations = skills;
    notifyListeners();
  }

  void onSkillsChanged(List<String> skills) {
    selectedSkills = skills;
    notifyListeners();
  }

  void updateSalaryRange(RangeValues values) {
    salaryRange = values;
    notifyListeners();
  }

  void updateRelocation(bool value) {
    openToRelocation = value;
    notifyListeners();
  }

  /* void updateImmediateJoiner(bool value) {
    immediateJoiner = value;
    if (value) {
      fifteenDays = false;
      thirtyDays = false;
      fortyFiveDays = false;
      sixtyDays = false;
      ninetyDays = false;
    }
    notifyListeners();
  } */

  // Select only one employment type at a time
  void selectEmploymentType(String type) {
    fullTime = type == "fullTime";
    partTime = type == "partTime";
    contractJob = type == "contract";
    freelance = type == "freelance";
    internship = type == "internship";
    flexible = type == "flexible";
    notifyListeners();
  }

  void selectNoticePeriod(String type) {
    immediateJoiner = type == "immediate";
    fifteenDays = type == "fifteenDays";
    thirtyDays = type == "thirtyDays";
    fortyFiveDays = type == "fortyFiveDays";
    sixtyDays = type == "sixtyDays";
    ninetyDays = type == "ninetyDays";
    notifyListeners();
  }

  // Multiple selection allowed for work mode
  void toggleWorkMode(String mode) {
    if (mode == "office") workFromOffice = !workFromOffice;
    if (mode == "home") workFromHome = !workFromHome;
    if (mode == "hybrid") hybrid = !hybrid;
    notifyListeners();
  }

  //----------------------------
  // DROPDOWN WITH FALLBACK (Job Role / Functional Area / Industry / Skills)
  //----------------------------

  /// Shared fetch logic for any one `*DropdownWithFallback` field: fetches
  /// (optionally filtered by [q]) and always merges in whatever is
  /// currently selected — including items sourced from MOM and not in the
  /// live JOBS/fallback list — so previously selected items never disappear
  /// or get unchecked, whether the sheet was just reopened or the user is
  /// mid-search.
  Future<void> _fetchDropdownOptions({
    required _FallbackDropdownState state,
    required String endpointUrl,
    required List<String> Function() selectedItemsGetter,
    String? q,
  }) async {
    final trimmed = (q ?? '').trim();
    final capped = trimmed.length > 100 ? trimmed.substring(0, 100) : trimmed;

    state.isLoading = true;
    state.error = null;
    notifyListeners();

    try {
      final response = await CareerPreferenceService.fetchDropdownWithFallback(
        endpointUrl,
        q: capped.isEmpty ? null : capped,
        limit: 50,
      );
      state.fallbackUsed = response.fallbackUsed;

      final merged = <DropdownOption>[...response.items];
      for (final selected in selectedItemsGetter()) {
        final normalized = selected.trim().toLowerCase();
        final alreadyPresent = merged.any(
          (o) => o.value.trim().toLowerCase() == normalized,
        );
        if (!alreadyPresent) {
          merged.add(
            DropdownOption(value: selected, label: selected, source: 'MOM'),
          );
        }
      }
      state.options = merged;
    } catch (_) {
      state.error = 'Could not load options';
    } finally {
      state.isLoading = false;
      notifyListeners();
    }
  }

  /// Debounced (350ms) search entry point shared by every
  /// `*DropdownWithFallback` field's bottom sheet search box — avoids
  /// firing a request on every keystroke.
  void _searchDropdownOptions({
    required _FallbackDropdownState state,
    required String endpointUrl,
    required List<String> Function() selectedItemsGetter,
    required String query,
  }) {
    state.cancelDebounce();
    state.debounce = Timer(const Duration(milliseconds: 350), () {
      _fetchDropdownOptions(
        state: state,
        endpointUrl: endpointUrl,
        selectedItemsGetter: selectedItemsGetter,
        q: query,
      );
    });
  }

  Future<void> fetchJobRoleOptions({String? q}) => _fetchDropdownOptions(
    state: _roleDropdown,
    endpointUrl: GlobalConstants.getJobRolesDropdownWithFallback,
    selectedItemsGetter: () => selectedJobRole,
    q: q,
  );

  void searchJobRoles(String query) => _searchDropdownOptions(
    state: _roleDropdown,
    endpointUrl: GlobalConstants.getJobRolesDropdownWithFallback,
    selectedItemsGetter: () => selectedJobRole,
    query: query,
  );

  Future<void> fetchFunctionalAreaOptions({String? q}) =>
      _fetchDropdownOptions(
        state: _functionalAreaDropdown,
        endpointUrl: GlobalConstants.getFunctionalAreaDropdownWithFallback,
        selectedItemsGetter: () => selectedFunctionalAreas,
        q: q,
      );

  void searchFunctionalAreas(String query) => _searchDropdownOptions(
    state: _functionalAreaDropdown,
    endpointUrl: GlobalConstants.getFunctionalAreaDropdownWithFallback,
    selectedItemsGetter: () => selectedFunctionalAreas,
    query: query,
  );

  Future<void> fetchIndustryOptionsWithFallback({String? q}) =>
      _fetchDropdownOptions(
        state: _industryDropdown,
        endpointUrl: GlobalConstants.getIndustryDropdownWithFallback,
        selectedItemsGetter: () => selectedIndustries,
        q: q,
      );

  void searchIndustries(String query) => _searchDropdownOptions(
    state: _industryDropdown,
    endpointUrl: GlobalConstants.getIndustryDropdownWithFallback,
    selectedItemsGetter: () => selectedIndustries,
    query: query,
  );

  Future<void> fetchSkillOptionsWithFallback({String? q}) =>
      _fetchDropdownOptions(
        state: _skillDropdown,
        endpointUrl: GlobalConstants.getSkillsDropdownWithFallback,
        selectedItemsGetter: () => selectedSkills,
        q: q,
      );

  void searchSkills(String query) => _searchDropdownOptions(
    state: _skillDropdown,
    endpointUrl: GlobalConstants.getSkillsDropdownWithFallback,
    selectedItemsGetter: () => selectedSkills,
    query: query,
  );

  //----------------------------
  // FETCH API
  //----------------------------

  // ----------------------------
  // FETCH DATA
  // ----------------------------
  Future<void> fetchCareerPreference(bool isFromDrawer) async {
    setLoading(true);

    int userId = SharedPrefsHelper.getInt(ESharedPreferences.user_id);
    CareerPreferenceModel? data =
        await CareerPreferenceService.fetchCareerPreference(userId);

    if (data != null) {
      _model = data;
      hasExistingData = true;

      // noticePeriodController.text = _model.noticePeriod ?? "";
      selectedIndustries = _model.industry ?? [];
      selectedJobRole = _model.role ?? [];
      selectedFunctionalAreas = _model.functionalArea ?? [];
      preferredLocations = _model.location ?? [];
      selectedSkills = _model.skills ?? [];
      // Always sync from backend truth, regardless of which screen
      // triggered this fetch — gating this on isFromDrawer left the
      // toggle stale whenever a non-drawer fetch (profile tab, missing-
      // info card, etc.) ran without a drawer fetch resyncing it after.
      _jobPrefEnable = _model.enable ?? false;
      // Clamped to the RangeSlider's own [0, 5000000] bounds (UI shows this
      // as 0-50 LPA) so a bad/out-of-range value already sitting on the
      // backend — from any prior client bug, bad input, etc. — can never
      // crash the RangeSlider's own assertion when this screen loads.
      final rawStart = double.tryParse(_model.startSalary ?? "0") ?? 0;
      final rawEnd = double.tryParse(_model.endSalary ?? "0") ?? 0;
      final clampedStart = rawStart.clamp(0.0, 5000000.0);
      final clampedEnd = rawEnd.clamp(0.0, 5000000.0);
      salaryRange = RangeValues(
        clampedStart > clampedEnd ? clampedEnd : clampedStart,
        clampedEnd,
      );

      openToRelocation = _model.openToRelocate ?? false;
      // immediateJoiner = _model.immediateJoiner ?? false;

      _applyEmploymentType(_model.empType);
      _applyWorkModes(_model.workMode);
      _applyNoticePeriod(_model.noticePeriod);
      _applyShitTime(_model.shiftTime);

      notifyListeners();
    } else {
      hasExistingData = false;
      _model = CareerPreferenceModel();
      clearAll();
    }
    setLoading(false);
  }

  // ----------------------------
  // SAVE OR UPDATE DATA
  // ----------------------------
  Future<void> savePreferences(
    BuildContext context, {
    required bool isFromDrawer,
  }) async {
    // if (!formKey.currentState!.validate()) return;

    setLoading(true);

    CareerPreferenceModel model = CareerPreferenceModel(
      enable: _jobPrefEnable,
      id: hasExistingData ? _model.id : null,
      industry: selectedIndustries,
      role: selectedJobRole,
      functionalArea: selectedFunctionalAreas,
      location: preferredLocations,
      skills: selectedSkills,
      startSalary: salaryRange.start.toString(),
      endSalary: salaryRange.end.toString(),
      // noticePeriod: noticePeriodController.text,
      openToRelocate: openToRelocation,
      // immediateJoiner: immediateJoiner,
      noticePeriod: _selectedNoticePeriod(),
      empType: _selectedEmploymentType(),
      workMode: _selectedWorkModes(),
      shiftTime: _shiftTime,
      userId: SharedPrefsHelper.getInt(ESharedPreferences.user_id),
    );

    bool success = hasExistingData
        ? await CareerPreferenceService.updateJobPreference(model)
        : await CareerPreferenceService.saveJobPreference(model);

    setLoading(false);

    if (success) {
      // fetchCareerPreference already resyncs _jobPrefEnable from the
      // backend unconditionally, so no extra re-set is needed here.
      await fetchCareerPreference(isFromDrawer);
    }
  }

  // ----------------------------
  // DELETE
  // ----------------------------
  Future<bool> deletePreference() async {
    if (!hasExistingData || _model.id == null) {
      print("No existing data to delete.");
      return false;
    } else {
      var done = await CareerPreferenceService.deleteJobPreference(_model.id!);
      if (done) {
        clearAll();
        hasExistingData = false;
        updateJobPrefEnable(false);
        _model = CareerPreferenceModel();
        notifyListeners();
        return true;
      }
    }
    return false;
  }

  //----------------------------
  // HELPER FUNCTIONS
  //----------------------------
  String _selectedEmploymentType() {
    if (fullTime) return "fullTime";
    if (partTime) return "partTime";
    if (contractJob) return "contract";
    if (freelance) return "freelance";
    if (internship) return "internship";
    if (flexible) return "flexible";
    return "";
  }

  String _selectedNoticePeriod() {
    if (immediateJoiner) return "immediate";
    if (fifteenDays) return "fifteenDays";
    if (thirtyDays) return "thirtyDays";
    if (fortyFiveDays) return "fortyFiveDays";
    if (sixtyDays) return "sixtyDays";
    if (ninetyDays) return "ninetyDays";
    return "";
  }

  void _applyEmploymentType(String? type) {
    fullTime = type == "fullTime";
    partTime = type == "partTime";
    contractJob = type == "contract";
    freelance = type == "freelance";
    internship = type == "internship";
    flexible = type == "flexible";
  }

  void _applyShitTime(String? type) {
    _day = type == "day";
    _night = type == "night";
    _rotational = type == "rotational";
    _flexible = type == "flexible";
    if (_day)
      _shiftTime = "day";
    else if (_night)
      _shiftTime = "night";
    else if (_rotational)
      _shiftTime = "rotational";
    else if (_flexible)
      _shiftTime = "flexible";
  }

  void _applyNoticePeriod(String? period) {
    immediateJoiner = period == "immediate";
    fifteenDays = period == "fifteenDays";
    thirtyDays = period == "thirtyDays";
    fortyFiveDays = period == "fortyFiveDays";
    sixtyDays = period == "sixtyDays";
    ninetyDays = period == "ninetyDays";
  }

  List<String> _selectedWorkModes() {
    List<String> list = [];
    if (workFromOffice) list.add("office");
    if (workFromHome) list.add("home");
    if (hybrid) list.add("hybrid");
    return list;
  }

  void _applyWorkModes(List<String>? modes) {
    workFromOffice = modes?.contains("office") ?? false;
    workFromHome = modes?.contains("home") ?? false;
    hybrid = modes?.contains("hybrid") ?? false;
  }

  void clearAll() {
    jobRoleController.clear();
    functionalAreaController.clear();
    preferredLocationController.clear();
    noticePeriodController.clear();
    industriesController.clear();
    skillsController.clear();
    selectedIndustries.clear();
    selectedJobRole.clear();
    selectedFunctionalAreas.clear();
    preferredLocations.clear();
    selectedSkills.clear();
    for (final state in [
      _roleDropdown,
      _functionalAreaDropdown,
      _industryDropdown,
      _skillDropdown,
    ]) {
      state.options.clear();
      state.isLoading = false;
      state.error = null;
      state.fallbackUsed = false;
    }
    salaryRange = const RangeValues(0, 0);
    openToRelocation = false;
    immediateJoiner = false;
    fifteenDays = false;
    thirtyDays = false;
    fortyFiveDays = false;
    sixtyDays = false;
    ninetyDays = false;
    fullTime = false;
    flexible = false;
    partTime = false;
    contractJob = false;
    freelance = false;
    internship = false;
    workFromOffice = false;
    workFromHome = false;
    hybrid = false;
    hasExistingData = false;
    _day = false;
    _night = false;
    _rotational = false;
    _flexible = false;
    _shiftTime = null;
    _jobPrefEnable = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _roleDropdown.cancelDebounce();
    _functionalAreaDropdown.cancelDebounce();
    _industryDropdown.cancelDebounce();
    _skillDropdown.cancelDebounce();
    jobRoleController.dispose();
    functionalAreaController.dispose();
    preferredLocationController.dispose();
    noticePeriodController.dispose();
    industriesController.dispose();
    skillsController.dispose();
    jobRoleFocusNode.dispose();
    preferredLocationFocusNode.dispose();
    noticePeriodFocusNode.dispose();
    industriesFocusNode.dispose();
    functionalAreaFocusNode.dispose();
    hasExistingData = false;

    super.dispose();
  }
}
