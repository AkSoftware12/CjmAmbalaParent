import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

// TODO: Adjust this path to where your constants.dart (ApiRoutes) lives
import '../../../../constants.dart';

import 'admin_sms_group_screen.dart'; // for kSmsPrimary

/// Full-screen "Create SMS Group" page (Students only).
///
/// Flow:
/// 1. Screen opens -> only classes are loaded.
/// 2. User selects class(es) -> students load (paginated).
/// 3. User selects students (selection is kept across class changes).
/// 4. "Create Group" -> group name + selected students sent to API.
///
/// EDIT MODE: pass [groupId]. Screen loads `group/edit/{id}`, pre-fills
/// name, photo, classes and selected students, and saves to `group/update/{id}`.
class CreateSmsGroupScreen extends StatefulWidget {
  /// null = create new group, non-null = edit this group
  final String? groupId;

  const CreateSmsGroupScreen({super.key, this.groupId});

  @override
  State<CreateSmsGroupScreen> createState() => _CreateSmsGroupScreenState();
}

class _CreateSmsGroupScreenState extends State<CreateSmsGroupScreen> {
  static const Duration _apiTimeout = Duration(seconds: 30);
  static const int _maxGroupNameLength = 50;
  static const int _maxImageBytes = 5 * 1024 * 1024; // 5 MB

  final TextEditingController _groupNameController = TextEditingController();
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _studentScrollController = ScrollController();

  // Loading flags
  bool _isLoadingClasses = false;
  bool _isLoadingStudents = false; // first page
  bool _isLoadingMore = false; // next pages (scroll)
  bool _isSelectingAll = false; // loading every page for "Select All"
  bool _isCreating = false;

  // Group photo (optional) -> sent as "image" in create / update API
  PlatformFile? _groupImage;

  // ---- Edit mode ----
  bool get _isEdit => widget.groupId != null;
  bool _isLoadingGroup = false;
  String? _groupLoadError;
  String _existingImageUrl = ''; // photo already on server
  bool _removeExistingImage = false; // user tapped "Remove Photo"
  String _originalName = '';
  String? _studentError; // shown with a Retry button

  // Data
  List<Map<String, dynamic>> classes = [];
  List<int> selectedClasses = [];
  final List<Map<String, dynamic>> _students = [];
  final Set<String> _loadedStudentIds = {}; // avoids duplicates across pages
  List<Map<String, dynamic>> _filteredStudents = [];

  // Selection: "student_<id>" (same format as Compose Message)
  final Set<String> selectedStudents = {};

  // Name / class lookup (kept even after class filter changes)
  final Map<String, String> _nameById = {};
  final Map<String, String> _infoById = {};
  final Map<String, String> _imageById = {};
  final Map<String, String> _admById = {}; // admission number

  // Pagination
  int _currentPage = 1;
  int _lastPage = 1;
  int _totalCount = 0;

  /// Increases on every new class selection. Responses from an older
  /// request are ignored -> no mixed / wrong data on fast changes.
  int _requestId = 0;

  String? _token;

  bool get _hasMorePages => _currentPage < _lastPage;
  bool get _isBusy =>
      _isLoadingStudents || _isLoadingMore || _isSelectingAll || _isCreating;

  @override
  void initState() {
    super.initState();
    _searchController.addListener(_onSearchChanged);
    _studentScrollController.addListener(_onScroll);
    _fetchClasses();
    if (_isEdit) _loadGroupForEdit();
  }

  @override
  void dispose() {
    _searchController.removeListener(_onSearchChanged);
    _studentScrollController.removeListener(_onScroll);
    _groupNameController.dispose();
    _searchController.dispose();
    _studentScrollController.dispose();
    super.dispose();
  }

  // ───────────────────────── Helpers ─────────────────────────

  static int? _toInt(dynamic v) {
    if (v is int) return v;
    if (v is num) return v.toInt();
    return int.tryParse(v?.toString() ?? '');
  }

  static List<Map<String, dynamic>> _asMapList(dynamic v) {
    if (v is! List) return [];
    return v
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  static String _studentKey(Map<String, dynamic> s) => 'student_${s['id']}';

  static String _studentClass(Map<String, dynamic> s) =>
      (s['class'] ?? s['class_name'] ?? '').toString();

  /// Student photo URL from API (supports common key names)
  static String _studentImage(Map<String, dynamic> s) {
    for (final k in const [
      'photo', // student list API key (can be null)
      'image_url',
      'image',
      'student_image',
      'profile_image',
      'avatar',
    ]) {
      final v = s[k]?.toString().trim() ?? '';
      if (v.isNotEmpty && v != 'null' && v.startsWith('http')) return v;
    }
    return '';
  }

  /// Admission number from API (supports common key names).
  /// NOTE: "student_id" here is admission no (e.g. "CJM3545"), NOT the id.
  static String _studentAdmNo(Map<String, dynamic> s) {
    for (final k in const [
      'adm_no', // student list API key (can be null)
      'admission_no',
      'admission_number',
      'admission_id',
      'student_id',
      'enrollment_no',
    ]) {
      final v = s[k]?.toString().trim() ?? '';
      if (v.isNotEmpty && v != 'null') return v;
    }
    return '';
  }

  static String _classTitle(Map<String, dynamic> item) {
    // Edit API format: {"id": 34, "class": "LKG-C"}
    final plain = item['class'];
    if (plain is String && plain.trim().isNotEmpty) return plain.trim();

    // Teacher subject API format: academic_class.title + section.title
    final cls = item['academic_class'];
    final sec = item['section'];
    final c = cls is Map ? (cls['title'] ?? '').toString() : '';
    final se = sec is Map ? (sec['title'] ?? '').toString() : '';
    return se.isEmpty ? c : '$c ($se)';
  }

  void _showMessage(String msg, {bool error = true}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(msg),
        backgroundColor: error ? Colors.redAccent : Colors.green,
      ));
  }

  Future<String?> _getToken() async {
    if (_token != null) return _token;
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('teachertoken');
    if (token == null || token.isEmpty) {
      _showMessage('Session expired. Please log in again.');
      return null;
    }
    _token = token;
    return token;
  }

  String _errorFromResponse(http.Response r, String fallback) {
    if (r.statusCode == 401) return 'Session expired. Please log in again.';
    try {
      final data = jsonDecode(r.body);
      if (data is Map && data['message'] != null) {
        return data['message'].toString();
      }
    } catch (_) {}
    return '$fallback (${r.statusCode})';
  }

  String _errorFromException(Object e) {
    if (e is TimeoutException) return 'Server is taking too long. Try again.';
    final text = e.toString();
    // Our own API errors: Exception('<message>')
    if (text.startsWith('Exception: ')) return text.substring(11);
    if (text.contains('SocketException') || text.contains('Failed host')) {
      return 'No internet connection.';
    }
    return 'Something went wrong. Try again.';
  }

  // ───────────────────────── Classes API ─────────────────────────

  Future<void> _fetchClasses() async {
    setState(() => _isLoadingClasses = true);
    final token = await _getToken();
    if (token == null) {
      if (mounted) setState(() => _isLoadingClasses = false);
      return;
    }

    try {
      final response = await http.get(
        Uri.parse(ApiRoutes.getTeacherTeacherSubject),
        headers: {
          'Authorization': 'Bearer $token',
          'Accept': 'application/json',
        },
      ).timeout(_apiTimeout);

      if (!mounted) return;

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final list = _asMapList(data is Map ? data['classes'] : null)
            .where((c) => _toInt(c['id']) != null)
            .toList();
        // In edit mode the edit API already gives full class list -> keep it
        if (!(_isEdit && classes.isNotEmpty)) {
          setState(() => classes = list);
        }
      } else {
        _showMessage(_errorFromResponse(response, 'Failed to load classes'));
      }
    } catch (e) {
      debugPrint('Classes error: $e');
      _showMessage(_errorFromException(e));
    } finally {
      if (mounted) setState(() => _isLoadingClasses = false);
    }
  }

  // ───────────────────────── Edit: load existing group ─────────────────────────

  /// GET {base}/group/edit/{id}
  /// {"status":"success","group":{"name","image_url","classes":[{id,class}],
  ///   "members":[...]}}
  Future<void> _loadGroupForEdit() async {
    setState(() {
      _isLoadingGroup = true;
      _groupLoadError = null;
    });

    final token = await _getToken();
    if (token == null) {
      if (mounted) {
        setState(() {
          _isLoadingGroup = false;
          _groupLoadError = 'Session expired. Please log in again.';
        });
      }
      return;
    }

    try {
      final response = await http.get(
        // TODO: Add in ApiRoutes -> '$baseUrl/group/edit/'
        Uri.parse('${ApiRoutes.editGroup}${widget.groupId}'),
        headers: {
          'Authorization': 'Bearer $token',
          'Accept': 'application/json',
        },
      ).timeout(_apiTimeout);

      if (!mounted) return;
      if (response.statusCode != 200) {
        throw Exception(_errorFromResponse(response, 'Failed to load group'));
      }

      final body = jsonDecode(response.body);
      final g = body is Map ? (body['group'] ?? body['data']) : null;
      if (g is! Map) throw Exception('Invalid group data');
      final group = Map<String, dynamic>.from(g);

      List<int> intList(dynamic v) => v is List
          ? v.map(_toInt).whereType<int>().toList()
          : <int>[];

      // ---- Classes ----
      // Prefer top-level "selected_class_ids": [34, 48]
      var classIds = intList(body['selected_class_ids']);
      if (classIds.isEmpty) {
        classIds = _asMapList(group['classes'])
            .map((c) => _toInt(c['id']))
            .whereType<int>()
            .toList();
      }

      // Top-level "classes" = all classes [{id, class}] -> use for filter
      final allClasses = _asMapList(body['classes'])
          .where((c) => _toInt(c['id']) != null)
          .toList();

      // ---- Students ----
      // IMPORTANT: member "id" (1638) is the student id used everywhere.
      // member "student_id" ("CJM3545") is admission no -> NOT used as id.
      final members = _asMapList(group['members']);
      var studentIds = intList(body['selected_student_ids']);
      if (studentIds.isEmpty) {
        studentIds = members
            .map((m) => _toInt(m['id']))
            .whereType<int>()
            .toList();
      }

      setState(() {
        _originalName = (group['name'] ?? '').toString();
        _groupNameController.text = _originalName;
        _existingImageUrl = _studentImage(group); // reads image_url (null -> '')
        _removeExistingImage = false;
        selectedClasses = classIds;
        if (allClasses.isNotEmpty) classes = allClasses;

        // Name / class / photo of existing members (for "View" sheet)
        for (final m in members) {
          final id = _toInt(m['id']);
          if (id == null) continue;
          final key = 'student_$id';
          _nameById[key] =
              (m['student_name'] ?? m['name'] ?? 'Unknown').toString();
          _infoById[key] = _studentClass(m);
          _imageById[key] = _studentImage(m);
          _admById[key] = _studentAdmNo(m);
        }

        // Pre-select existing members
        selectedStudents
          ..clear()
          ..addAll(studentIds.map((id) => 'student_$id'));
      });

      // Load students of the group's classes (selected ones show ticked)
      if (selectedClasses.isNotEmpty) _reloadStudents();
    } catch (e) {
      debugPrint('Load group error: $e');
      if (mounted) setState(() => _groupLoadError = _errorFromException(e));
    } finally {
      if (mounted) setState(() => _isLoadingGroup = false);
    }
  }

  // ───────────────────────── Students API ─────────────────────────

  /// Fetches one page. Returns null if failed or outdated.
  Future<Map<String, dynamic>?> _fetchStudentPage(int page, int reqId) async {
    final token = await _getToken();
    if (token == null) return null;

    final uri = Uri.parse(ApiRoutes.listStudentGroup).replace(
      queryParameters: {
        'page': page.toString(),
        'class_id': selectedClasses.join(','),
      },
    );

    final response = await http.get(uri, headers: {
      'Authorization': 'Bearer $token',
      'Accept': 'application/json',
    }).timeout(_apiTimeout);

    // User changed class meanwhile -> ignore this old response
    if (!mounted || reqId != _requestId) return null;

    if (response.statusCode != 200) {
      throw Exception(_errorFromResponse(response, 'Failed to load students'));
    }

    final data = jsonDecode(response.body);
    if (data is! Map) throw Exception('Invalid response');
    return Map<String, dynamic>.from(data);
  }

  /// Adds a page of students to the list (skips duplicates).
  void _applyStudentPage(Map<String, dynamic> data, int page) {
    final newStudents = _asMapList(data['students']);
    final pagination = data['pagination'];

    for (final s in newStudents) {
      if (s['id'] == null) continue;
      final key = _studentKey(s);
      if (_loadedStudentIds.add(key)) {
        _students.add(s);
        _nameById[key] = (s['student_name'] ?? 'Unknown').toString();
        _infoById[key] = _studentClass(s);
        _imageById[key] = _studentImage(s);
        _admById[key] = _studentAdmNo(s);
      }
    }

    _currentPage = page;
    if (pagination is Map) {
      _lastPage = _toInt(pagination['last_page']) ?? page;
      _totalCount = _toInt(pagination['total']) ?? _students.length;
    } else {
      _lastPage = page;
      _totalCount = _students.length;
    }
    _applyFilter();
  }

  /// Called when class selection changes (resets list, loads page 1).
  Future<void> _reloadStudents() async {
    final reqId = ++_requestId;

    setState(() {
      _students.clear();
      _loadedStudentIds.clear();
      _filteredStudents = [];
      _currentPage = 1;
      _lastPage = 1;
      _totalCount = 0;
      _studentError = null;
      _isLoadingMore = false;
      _isSelectingAll = false;
      _isLoadingStudents = selectedClasses.isNotEmpty;
    });

    if (selectedClasses.isEmpty) return; // nothing to load

    if (_studentScrollController.hasClients) {
      _studentScrollController.jumpTo(0);
    }

    try {
      final data = await _fetchStudentPage(1, reqId);
      if (data == null || !mounted || reqId != _requestId) return;
      setState(() => _applyStudentPage(data, 1));
      _autoFillIfNotScrollable();
    } catch (e) {
      if (!mounted || reqId != _requestId) return;
      setState(() => _studentError = _errorFromException(e));
    } finally {
      if (mounted && reqId == _requestId) {
        setState(() => _isLoadingStudents = false);
      }
    }
  }

  Future<void> _loadMoreStudents() async {
    if (selectedClasses.isEmpty || !_hasMorePages) return;
    if (_isLoadingStudents || _isLoadingMore || _isSelectingAll) return;

    final reqId = _requestId;
    final nextPage = _currentPage + 1;
    setState(() => _isLoadingMore = true);

    try {
      final data = await _fetchStudentPage(nextPage, reqId);
      if (data == null || !mounted || reqId != _requestId) return;
      setState(() => _applyStudentPage(data, nextPage));
      _autoFillIfNotScrollable();
    } catch (e) {
      if (!mounted || reqId != _requestId) return;
      _showMessage(_errorFromException(e));
    } finally {
      if (mounted && reqId == _requestId) {
        setState(() => _isLoadingMore = false);
      }
    }
  }

  /// If first page doesn't fill the screen, scroll can't trigger
  /// "load more" -> load next page automatically.
  void _autoFillIfNotScrollable() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_studentScrollController.hasClients) return;
      if (_searchController.text.isNotEmpty) return;
      if (_studentScrollController.position.maxScrollExtent <= 0 &&
          _hasMorePages) {
        _loadMoreStudents();
      }
    });
  }

  void _onScroll() {
    if (!_studentScrollController.hasClients) return;
    final pos = _studentScrollController.position;
    if (pos.pixels >= pos.maxScrollExtent - 200) _loadMoreStudents();
  }

  // ───────────────────────── Search & Selection ─────────────────────────

  void _onSearchChanged() {
    if (!mounted) return;
    setState(_applyFilter);
  }

  void _applyFilter() {
    final q = _searchController.text.trim().toLowerCase();
    _filteredStudents = q.isEmpty
        ? List.of(_students)
        : _students.where((s) {
      final n = (s['student_name'] ?? '').toString().toLowerCase();
      final c = _studentClass(s).toLowerCase();
      final a = _studentAdmNo(s).toLowerCase();
      return n.contains(q) || c.contains(q) || a.contains(q);
    }).toList();
  }

  bool get _allSelected =>
      _filteredStudents.isNotEmpty &&
          !(_searchController.text.isEmpty && _hasMorePages) &&
          _filteredStudents.every((s) => selectedStudents.contains(_studentKey(s)));

  void _toggle(String id) {
    setState(() {
      if (!selectedStudents.remove(id)) selectedStudents.add(id);
    });
  }

  /// Select All:
  /// - No search: loads ALL pages of selected classes, then selects all.
  /// - With search: selects only matching (loaded) students.
  Future<void> _toggleSelectAll() async {
    if (_isBusy || _filteredStudents.isEmpty) return;

    if (_allSelected) {
      setState(() =>
          selectedStudents.removeAll(_filteredStudents.map(_studentKey)));
      return;
    }

    if (_searchController.text.isEmpty && _hasMorePages) {
      final ok = await _loadAllPages();
      if (!ok || !mounted) return;
    }

    setState(() => selectedStudents.addAll(_filteredStudents.map(_studentKey)));
  }

  Future<bool> _loadAllPages() async {
    final reqId = _requestId;
    setState(() => _isSelectingAll = true);
    try {
      while (_hasMorePages) {
        final next = _currentPage + 1;
        final data = await _fetchStudentPage(next, reqId);
        if (data == null || !mounted || reqId != _requestId) return false;
        setState(() => _applyStudentPage(data, next));
      }
      return true;
    } catch (e) {
      _showMessage(_errorFromException(e));
      return false;
    } finally {
      if (mounted && reqId == _requestId) {
        setState(() => _isSelectingAll = false);
      }
    }
  }

  // ───────────────────────── Group photo ─────────────────────────

  Future<void> _pickGroupImage() async {
    if (_isCreating) return;
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.image,
        allowMultiple: false,
      );
      if (result == null || result.files.isEmpty || !mounted) return;

      final file = result.files.first;
      if (file.path == null) {
        _showMessage('Could not read this image. Try another one.');
        return;
      }
      if (file.size > _maxImageBytes) {
        _showMessage('Image must be smaller than 5 MB');
        return;
      }
      setState(() {
        _groupImage = file;
        _removeExistingImage = false;
      });
    } catch (e) {
      debugPrint('Image pick error: $e');
      _showMessage('Could not open gallery');
    }
  }

  bool get _hasExistingImage =>
      _existingImageUrl.isNotEmpty && !_removeExistingImage;

  void _showImageOptions() {
    if (_groupImage == null && !_hasExistingImage) {
      _pickGroupImage();
      return;
    }
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 8),
            ListTile(
              leading: const Icon(Icons.photo_library, color: kSmsPrimary),
              title: const Text('Change Photo'),
              onTap: () {
                Navigator.pop(sheetContext);
                _pickGroupImage();
              },
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline, color: kSmsPrimary),
              title: const Text('Remove Photo'),
              onTap: () {
                Navigator.pop(sheetContext);
                setState(() {
                  _groupImage = null;
                  if (_existingImageUrl.isNotEmpty) _removeExistingImage = true;
                });
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  Widget _groupImagePicker() {
    final hasNewImage = _groupImage?.path != null;
    final hasImage = hasNewImage || _hasExistingImage;
    return GestureDetector(
      onTap: _showImageOptions,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.red.shade50,
              border: Border.all(color: kSmsPrimary, width: 1.5),
            ),
            child: ClipOval(
              child: hasNewImage
                  ? Image.file(
                File(_groupImage!.path!),
                fit: BoxFit.cover,
                width: 64,
                height: 64,
                cacheWidth: 200,
                errorBuilder: (_, __, ___) =>
                const Icon(Icons.broken_image, color: kSmsPrimary),
              )
                  : _hasExistingImage
                  ? Image.network(
                _existingImageUrl,
                fit: BoxFit.cover,
                width: 64,
                height: 64,
                cacheWidth: 200,
                loadingBuilder: (_, child, p) => p == null
                    ? child
                    : const Icon(Icons.groups,
                    color: kSmsPrimary, size: 30),
                errorBuilder: (_, __, ___) => const Icon(
                    Icons.groups,
                    color: kSmsPrimary,
                    size: 30),
              )
                  : const Icon(Icons.groups, color: kSmsPrimary, size: 30),
            ),
          ),
          Positioned(
            right: -2,
            bottom: -2,
            child: Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: kSmsPrimary,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 2),
              ),
              child: Icon(hasImage ? Icons.edit : Icons.camera_alt,
                  color: Colors.white, size: 14),
            ),
          ),
        ],
      ),
    );
  }

  // ───────────────────────── Create Group API ─────────────────────────

  Future<void> _createGroup() async {
    if (_isCreating) return; // prevents double tap
    FocusScope.of(context).unfocus();

    final name = _groupNameController.text.trim();
    if (name.isEmpty) {
      _showMessage('Please enter group name');
      return;
    }
    if (name.length < 3) {
      _showMessage('Group name must be at least 3 characters');
      return;
    }
    if (selectedStudents.isEmpty) {
      _showMessage('Please select at least one student');
      return;
    }

    // Edit -> "Are you sure?" popup first
    if (_isEdit) {
      final sure = await _confirmUpdate(name);
      if (!sure || !mounted) return;
    }

    final token = await _getToken();
    if (token == null) return;

    final receivers = selectedStudents.toList();
    final studentIds = receivers
        .map((e) => int.tryParse(e.replaceFirst('student_', '')))
        .whereType<int>()
        .toList();

    setState(() => _isCreating = true);
    try {
      // Multipart because group photo ("image") is uploaded with the data
      final request = http.MultipartRequest(
        'POST',
        _isEdit
        // TODO: Add in ApiRoutes -> '$baseUrl/group/update/'
            ? Uri.parse('${ApiRoutes.updateGroup}${widget.groupId}')
            : Uri.parse(ApiRoutes.createGroup),
      );
      request.headers.addAll({
        'Authorization': 'Bearer $token',
        'Accept': 'application/json',
      });

      request.fields['name'] = name;
      // Same format as Compose Message: ["student_45","student_46"]
      request.fields['receivers'] = jsonEncode(receivers);
      // student_ids[0]=45, student_ids[1]=46 ... (array on backend)
      for (var i = 0; i < studentIds.length; i++) {
        request.fields['student_ids[$i]'] = studentIds[i].toString();
      }

      // Edit: user removed old photo and didn't pick a new one
      if (_isEdit && _removeExistingImage && _groupImage == null) {
        request.fields['remove_image'] = '1';
      }

      final imagePath = _groupImage?.path;
      if (imagePath != null) {
        request.files.add(await http.MultipartFile.fromPath(
          'image',
          imagePath,
          filename: _groupImage!.name,
        ));
      }

      debugPrint('Create SMS Group fields: ${request.fields}, '
          'image: ${imagePath != null}');

      // Longer timeout because an image may be uploading
      final streamed =
      await request.send().timeout(const Duration(seconds: 60));
      final response = await http.Response.fromStream(streamed);

      debugPrint('Create SMS Group: ${response.statusCode} ${response.body}');
      if (!mounted) return;

      final failText =
      _isEdit ? 'Failed to update group' : 'Failed to create group';

      if (response.statusCode == 200 || response.statusCode == 201) {
        // 200 but {"status":"error"} -> show server message
        try {
          final d = jsonDecode(response.body);
          if (d is Map &&
              d['status'] != null &&
              d['status'].toString().toLowerCase() != 'success') {
            _showMessage(d['message']?.toString() ?? failText);
            return;
          }
        } catch (_) {}
        // Nothing is saved locally — list screen reloads groups from API
        Navigator.pop(context, true);
      } else {
        _showMessage(_errorFromResponse(response, failText));
      }
    } catch (e) {
      _showMessage(_errorFromException(e));
    } finally {
      if (mounted) setState(() => _isCreating = false);
    }
  }

  /// "Are you sure you want to edit this group?" popup
  Future<bool> _confirmUpdate(String newName) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                height: 64,
                width: 64,
                decoration: BoxDecoration(
                  color: kSmsPrimary.withOpacity(.1),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.help_outline_rounded,
                    color: kSmsPrimary, size: 34),
              ),
              const SizedBox(height: 16),
              const Text('Edit Group?',
                  style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: Colors.black87)),
              const SizedBox(height: 8),
              Text('Are you sure you want to edit this group?',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontSize: 13.5, color: Colors.grey.shade700, height: 1.5)),
              const SizedBox(height: 14),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.red.shade50,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.red.shade100),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _summaryRow(
                      Icons.groups,
                      newName == _originalName
                          ? newName
                          : '$_originalName  →  $newName',
                    ),
                    _summaryRow(Icons.people_outline,
                        '${selectedStudents.length} students selected'),
                    _summaryRow(Icons.class_outlined,
                        '${selectedClasses.length} class${selectedClasses.length == 1 ? '' : 'es'}'),
                    if (_groupImage != null)
                      _summaryRow(Icons.image_outlined, 'New photo')
                    else if (_removeExistingImage)
                      _summaryRow(Icons.hide_image_outlined, 'Photo removed'),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: InkWell(
                      onTap: () => Navigator.pop(ctx, false),
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        decoration: BoxDecoration(
                          color: Colors.grey.shade200,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Center(
                          child: Text('Cancel',
                              style: TextStyle(
                                  fontWeight: FontWeight.w600,
                                  color: Colors.black87)),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: InkWell(
                      onTap: () => Navigator.pop(ctx, true),
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        decoration: BoxDecoration(
                          color: kSmsPrimary,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Center(
                          child: Text('Yes, Update',
                              style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white)),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    return ok == true;
  }

  Widget _summaryRow(IconData icon, String text) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      children: [
        Icon(icon, size: 16, color: kSmsPrimary),
        const SizedBox(width: 8),
        Expanded(
          child: Text(text,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 13, color: Colors.black87)),
        ),
      ],
    ),
  );

  // ───────────────────────── Selected sheet ─────────────────────────

  void _showSelectedSheet() {
    if (selectedStudents.isEmpty) return;
    FocusScope.of(context).unfocus();
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _SelectedSheet(
        studentIds: selectedStudents.toList(),
        nameById: _nameById,
        infoById: _infoById,
        imageById: _imageById,
        admById: _admById,
        onRemove: (id) {
          if (mounted) setState(() => selectedStudents.remove(id));
        },
        onClearAll: () {
          if (mounted) setState(selectedStudents.clear);
        },
      ),
    );
  }

  // ───────────────────────── Class filter dialog ─────────────────────────

  Future<void> _openClassFilter() async {
    if (classes.isEmpty) {
      if (_isLoadingClasses) return;
      _fetchClasses(); // retry if classes failed earlier
      return;
    }
    FocusScope.of(context).unfocus();

    final classSearchCtrl = TextEditingController();
    final result = await showDialog<List<int>>(
      context: context,
      builder: (dialogContext) {
        final temp = <int>{...selectedClasses};
        String classQuery = '';

        return StatefulBuilder(builder: (context, setDialogState) {
          final visible = classQuery.isEmpty
              ? classes
              : classes
              .where((c) =>
              _classTitle(c).toLowerCase().contains(classQuery))
              .toList();
          final visibleIds =
          visible.map((c) => _toInt(c['id'])!).toList(growable: false);
          final allSel =
              visibleIds.isNotEmpty && visibleIds.every(temp.contains);

          return Dialog(
            shape:
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding:
                  const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                  decoration: BoxDecoration(
                    color: Colors.red.shade50,
                    borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(16)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.class_outlined,
                          color: kSmsPrimary, size: 20),
                      const SizedBox(width: 8),
                      const Text('Select Classes',
                          style: TextStyle(
                              fontWeight: FontWeight.w600, fontSize: 16)),
                      const Spacer(),
                      if (temp.isNotEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 3),
                          decoration: BoxDecoration(
                            color: kSmsPrimary,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text('${temp.length}',
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600)),
                        ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
                  child: TextField(
                    controller: classSearchCtrl,
                    cursorColor: kSmsPrimary,
                    onChanged: (v) => setDialogState(
                            () => classQuery = v.trim().toLowerCase()),
                    decoration: InputDecoration(
                      hintText: 'Search class...',
                      prefixIcon:
                      const Icon(Icons.search, color: kSmsPrimary),
                      suffixIcon: classQuery.isEmpty
                          ? null
                          : IconButton(
                        icon: const Icon(Icons.close, size: 18),
                        onPressed: () {
                          classSearchCtrl.clear();
                          setDialogState(() => classQuery = '');
                        },
                      ),
                      filled: true,
                      fillColor: Colors.red.shade50,
                      isDense: true,
                      contentPadding: EdgeInsets.zero,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
                CheckboxListTile(
                  activeColor: kSmsPrimary,
                  value: allSel,
                  title: const Text('Select All',
                      style: TextStyle(fontWeight: FontWeight.w600)),
                  onChanged: visibleIds.isEmpty
                      ? null
                      : (v) => setDialogState(() => v == true
                      ? temp.addAll(visibleIds)
                      : temp.removeAll(visibleIds)),
                ),
                const Divider(height: 0),
                if (visible.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text('No class found',
                        style: TextStyle(color: Colors.grey.shade600)),
                  )
                else
                  Flexible(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 300),
                      child: ListView.builder(
                        shrinkWrap: true,
                        itemCount: visible.length,
                        itemBuilder: (_, i) {
                          final id = visibleIds[i];
                          return CheckboxListTile(
                            activeColor: kSmsPrimary,
                            value: temp.contains(id),
                            title: Text(_classTitle(visible[i]),
                                style: const TextStyle(fontSize: 14)),
                            onChanged: (v) => setDialogState(() =>
                            v == true ? temp.add(id) : temp.remove(id)),
                          );
                        },
                      ),
                    ),
                  ),
                const Divider(height: 0),
                Padding(
                  padding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => Navigator.pop(dialogContext),
                          child: const Text('Cancel',
                              style: TextStyle(color: Colors.grey)),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: kSmsPrimary,
                            foregroundColor: Colors.white,
                          ),
                          onPressed: () =>
                              Navigator.pop(dialogContext, temp.toList()),
                          child: const Text('Apply'),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        });
      },
    );
    classSearchCtrl.dispose();

    if (result == null || !mounted) return;

    // Only reload if selection actually changed
    final changed = result.length != selectedClasses.length ||
        !result.toSet().containsAll(selectedClasses);
    if (!changed) return;

    setState(() => selectedClasses = result);
    _searchController.clear();
    _reloadStudents();
  }

  // ───────────────────────── UI ─────────────────────────

  @override
  Widget build(BuildContext context) {
    final totalSelected = selectedStudents.length;

    return Scaffold(
      backgroundColor: Colors.grey.shade100,
      appBar: AppBar(
        title: Text(_isEdit ? 'Edit SMS Group' : 'Create SMS Group'),
        backgroundColor: kSmsPrimary,
        foregroundColor: Colors.white,
      ),
      body: _isEdit && (_isLoadingGroup || _groupLoadError != null)
          ? (_isLoadingGroup
          ? const Center(
          child: CircularProgressIndicator(color: kSmsPrimary))
          : _messageView(
        icon: Icons.error_outline,
        title: _groupLoadError!,
        buttonText: 'Retry',
        onPressed: _loadGroupForEdit,
      ))
          : GestureDetector(
        onTap: () => FocusScope.of(context).unfocus(),
        child: Column(
          children: [
            // Group name + search
            Container(
              color: Colors.white,
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
              child: Column(
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      _groupImagePicker(),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: _groupNameController,
                          cursorColor: kSmsPrimary,
                          maxLength: _maxGroupNameLength,
                          textCapitalization: TextCapitalization.words,
                          textInputAction: TextInputAction.done,
                          decoration: InputDecoration(
                            labelText: 'Group Name',
                            hintText: 'e.g. Class 10 Students',
                            counterText: '',
                            prefixIcon:
                            const Icon(Icons.groups, color: kSmsPrimary),
                            floatingLabelStyle: const TextStyle(color: kSmsPrimary),
                            border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(10)),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide:
                              const BorderSide(color: kSmsPrimary, width: 2),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _searchController,
                    cursorColor: kSmsPrimary,
                    enabled: selectedClasses.isNotEmpty,
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      hintText: selectedClasses.isEmpty
                          ? 'Select a class first'
                          : 'Search by name, class or adm no...',
                      prefixIcon:
                      const Icon(Icons.search, color: kSmsPrimary),
                      suffixIcon: _searchController.text.isEmpty
                          ? null
                          : IconButton(
                        icon: const Icon(Icons.close, size: 18),
                        onPressed: () {
                          _searchController.clear();
                          FocusScope.of(context).unfocus();
                        },
                      ),
                      filled: true,
                      fillColor: Colors.red.shade50,
                      contentPadding: EdgeInsets.zero,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // Students count + class filter
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
              child: Row(
                children: [
                  const Icon(Icons.school, color: kSmsPrimary, size: 20),
                  const SizedBox(width: 6),
                  Text('Students ($_totalCount)',
                      style: const TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 15)),
                  const Spacer(),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: kSmsPrimary,
                      side: BorderSide(
                        color: selectedClasses.isEmpty
                            ? Colors.grey.shade400
                            : kSmsPrimary,
                      ),
                    ),
                    onPressed: _isLoadingClasses || _isSelectingAll
                        ? null
                        : _openClassFilter,
                    icon: _isLoadingClasses
                        ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: kSmsPrimary),
                    )
                        : const Icon(Icons.filter_list, size: 18),
                    label: Text(selectedClasses.isEmpty
                        ? 'Select Class'
                        : '${selectedClasses.length} Class'
                        '${selectedClasses.length > 1 ? 'es' : ''}'),
                  ),
                ],
              ),
            ),

            // Select all (only when students are shown)
            if (_filteredStudents.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 12, 0),
                child: Row(
                  children: [
                    InkWell(
                      onTap: _isBusy ? null : _toggleSelectAll,
                      child: Row(
                        children: [
                          _isSelectingAll
                              ? const Padding(
                            padding: EdgeInsets.all(14),
                            child: SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2, color: kSmsPrimary),
                            ),
                          )
                              : Checkbox(
                            value: _allSelected,
                            activeColor: kSmsPrimary,
                            onChanged: _isBusy
                                ? null
                                : (_) => _toggleSelectAll(),
                          ),
                          Text(
                            _isSelectingAll
                                ? 'Loading all students...'
                                : 'Select All',
                            style:
                            const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ],
                      ),
                    ),
                    const Spacer(),
                    if (_totalCount > 0)
                      Text('Showing ${_filteredStudents.length}/$_totalCount',
                          style: TextStyle(
                              color: Colors.grey.shade600, fontSize: 12)),
                  ],
                ),
              ),

            // Student list
            Expanded(child: _studentBody()),

            // Bottom bar
            _bottomBar(totalSelected),
          ],
        ),
      ),
    );
  }

  Widget _studentBody() {
    if (selectedClasses.isEmpty) return _selectClassPrompt();
    if (_isLoadingStudents) {
      return const Center(
          child: CircularProgressIndicator(color: kSmsPrimary));
    }
    if (_studentError != null) {
      return _messageView(
        icon: Icons.wifi_off,
        title: _studentError!,
        buttonText: 'Retry',
        onPressed: _reloadStudents,
      );
    }
    if (_filteredStudents.isEmpty) {
      return _messageView(
        icon: Icons.person_search,
        title: _searchController.text.isEmpty
            ? 'No students in selected class'
            : 'No student matches "${_searchController.text}"',
      );
    }

    return ListView.builder(
      controller: _studentScrollController,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
      itemCount: _filteredStudents.length + (_isLoadingMore ? 1 : 0),
      itemBuilder: (_, i) {
        if (i >= _filteredStudents.length) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Center(child: CircularProgressIndicator(color: kSmsPrimary)),
          );
        }
        final s = _filteredStudents[i];
        final id = _studentKey(s);
        return _StudentTile(
          key: ValueKey(id),
          selected: selectedStudents.contains(id),
          title: (s['student_name'] ?? 'UNKNOWN').toString().toUpperCase(),
          subtitle: _studentClass(s).toUpperCase(),
          admNo: _admById[id] ?? '',
          imageUrl: _imageById[id] ?? '',
          onTap: () => _toggle(id),
        );
      },
    );
  }

  Widget _bottomBar(int totalSelected) {
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
        decoration: BoxDecoration(
          color: Colors.white,
          boxShadow: [
            BoxShadow(color: Colors.black.withOpacity(0.08), blurRadius: 6),
          ],
        ),
        child: Row(
          children: [
            Expanded(
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: totalSelected == 0 ? null : _showSelectedSheet,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    children: [
                      Flexible(
                        child: Text('$totalSelected selected',
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 15)),
                      ),
                      if (totalSelected > 0) ...[
                        const SizedBox(width: 6),
                        const Text('View',
                            style: TextStyle(
                                color: kSmsPrimary,
                                fontWeight: FontWeight.w600,
                                decoration: TextDecoration.underline,
                                decorationColor: kSmsPrimary)),
                        const Icon(Icons.keyboard_arrow_up,
                            color: kSmsPrimary, size: 18),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: kSmsPrimary,
                foregroundColor: Colors.white,
                disabledBackgroundColor: Colors.red.shade200,
                disabledForegroundColor: Colors.white,
                padding:
                const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10)),
              ),
              onPressed: _isCreating || _isSelectingAll ? null : _createGroup,
              icon: _isCreating
                  ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                    strokeWidth: 2, color: Colors.white),
              )
                  : const Icon(Icons.check),
              label: Text(_isEdit
                  ? (_isCreating ? 'Updating...' : 'Update Group')
                  : (_isCreating ? 'Creating...' : 'Create Group')),
            ),
          ],
        ),
      ),
    );
  }

  /// Shown before any class is selected
  Widget _selectClassPrompt() {
    if (_isLoadingClasses) {
      return const Center(
          child: CircularProgressIndicator(color: kSmsPrimary));
    }
    if (classes.isEmpty) {
      return _messageView(
        icon: Icons.error_outline,
        title: 'Could not load classes',
        buttonText: 'Retry',
        onPressed: _fetchClasses,
      );
    }
    return _messageView(
      icon: Icons.class_outlined,
      title: 'Select a class to see students',
      subtitle: 'Students will load after you choose a class',
      buttonText: 'Select Class',
      onPressed: _openClassFilter,
    );
  }

  Widget _messageView({
    required IconData icon,
    required String title,
    String? subtitle,
    String? buttonText,
    VoidCallback? onPressed,
  }) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 64, color: Colors.red.shade200),
            const SizedBox(height: 12),
            Text(title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                    fontSize: 16, fontWeight: FontWeight.w600)),
            if (subtitle != null) ...[
              const SizedBox(height: 4),
              Text(subtitle,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.grey.shade600)),
            ],
            if (buttonText != null && onPressed != null) ...[
              const SizedBox(height: 16),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: kSmsPrimary,
                  foregroundColor: Colors.white,
                ),
                onPressed: onPressed,
                child: Text(buttonText),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Lightweight student row (faster than Card + CheckboxListTile)
class _StudentTile extends StatelessWidget {
  final bool selected;
  final String title;
  final String subtitle;
  final String admNo;
  final String imageUrl;
  final VoidCallback onTap;

  const _StudentTile({
    super.key,
    required this.selected,
    required this.title,
    required this.subtitle,
    this.admNo = '',
    required this.imageUrl,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Material(
        color: selected ? Colors.red.shade50 : Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(
              color: selected ? kSmsPrimary : Colors.grey.shade200, width: 1),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                Checkbox(
                  value: selected,
                  activeColor: kSmsPrimary,
                  onChanged: (_) => onTap(),
                ),
                _StudentAvatar(name: title, imageUrl: imageUrl, radius: 22),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontWeight: FontWeight.w700, fontSize: 14)),
                      if (subtitle.isNotEmpty)
                        Text(subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 12, color: Colors.grey.shade600)),
                      if (admNo.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        _AdmNoChip(admNo: admNo),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// ───────────────────────── Selected students sheet ─────────────────────────
class _SelectedEntry {
  final String id;
  final String name;
  final String info; // class
  final String image;
  final String admNo;
  final String searchText;
  _SelectedEntry(this.id, this.name, this.info, this.image, this.admNo)
      : searchText = '$name $info $admNo'.toLowerCase();
}

class _SelectedSheet extends StatefulWidget {
  final List<String> studentIds;
  final Map<String, String> nameById;
  final Map<String, String> infoById;
  final Map<String, String> imageById;
  final Map<String, String> admById;
  final ValueChanged<String> onRemove;
  final VoidCallback onClearAll;

  const _SelectedSheet({
    required this.studentIds,
    required this.nameById,
    required this.infoById,
    required this.imageById,
    required this.admById,
    required this.onRemove,
    required this.onClearAll,
  });

  @override
  State<_SelectedSheet> createState() => _SelectedSheetState();
}

class _SelectedSheetState extends State<_SelectedSheet> {
  final TextEditingController _searchCtrl = TextEditingController();
  late List<_SelectedEntry> _all;
  List<_SelectedEntry> _visible = [];
  String _query = '';

  @override
  void initState() {
    super.initState();
    // Build once (not on every rebuild)
    _all = [
      for (final id in widget.studentIds)
        _SelectedEntry(id, widget.nameById[id] ?? id,
            widget.infoById[id] ?? '', widget.imageById[id] ?? '',
            widget.admById[id] ?? ''),
    ];
    _applyFilter();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _applyFilter() {
    _visible = _query.isEmpty
        ? List.of(_all)
        : _all.where((e) => e.searchText.contains(_query)).toList();
  }

  void _onSearch(String v) {
    setState(() {
      _query = v.trim().toLowerCase();
      _applyFilter();
    });
  }

  void _remove(_SelectedEntry e) {
    widget.onRemove(e.id);
    setState(() {
      _all.remove(e);
      _applyFilter();
    });
    if (_all.isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Navigator.of(context).pop();
      });
    }
  }

  void _clearAll() {
    widget.onClearAll();
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);

    return Padding(
      padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
      child: SizedBox(
        height: media.size.height * 0.75,
        child: Column(
          children: [
            const SizedBox(height: 8),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.grey.shade300,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
              child: Row(
                children: [
                  Text('Selected Students (${_all.length})',
                      style: const TextStyle(
                          fontSize: 18, fontWeight: FontWeight.bold)),
                  const Spacer(),
                  TextButton(
                    onPressed: _clearAll,
                    child: const Text('Clear All',
                        style: TextStyle(color: kSmsPrimary)),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
              child: TextField(
                controller: _searchCtrl,
                cursorColor: kSmsPrimary,
                onChanged: _onSearch,
                decoration: InputDecoration(
                  hintText: 'Search by name, class or adm no...',
                  prefixIcon: const Icon(Icons.search, color: kSmsPrimary),
                  suffixIcon: _query.isEmpty
                      ? null
                      : IconButton(
                    icon: const Icon(Icons.close, size: 18),
                    onPressed: () {
                      _searchCtrl.clear();
                      _onSearch('');
                    },
                  ),
                  filled: true,
                  fillColor: Colors.red.shade50,
                  contentPadding: EdgeInsets.zero,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: _visible.isEmpty
                  ? Center(
                child: Text('No match found',
                    style: TextStyle(color: Colors.grey.shade600)),
              )
              // Lazy list: only visible rows are built -> opens instantly
                  : ListView.builder(
                itemCount: _visible.length,
                itemBuilder: (_, i) => _personRow(_visible[i]),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _personRow(_SelectedEntry e) {
    return SizedBox(
      height: 68,
      child: Row(
        children: [
          const SizedBox(width: 16),
          _StudentAvatar(name: e.name, imageUrl: e.image, radius: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  e.name.toUpperCase(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                if (e.info.isNotEmpty)
                  Text(
                    'Class: ${e.info}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style:
                    TextStyle(fontSize: 12, color: Colors.grey.shade600),
                  ),
                if (e.admNo.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  _AdmNoChip(admNo: e.admNo),
                ],
              ],
            ),
          ),
          IconButton(
            tooltip: 'Remove',
            icon: const Icon(Icons.close, color: kSmsPrimary),
            onPressed: () => _remove(e),
          ),
        ],
      ),
    );
  }
}

/// Admission number as plain text (used in list + selected sheet)
class _AdmNoChip extends StatelessWidget {
  final String admNo;
  const _AdmNoChip({required this.admNo});

  @override
  Widget build(BuildContext context) {
    return Text(
      admNo,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
    );
  }
}

/// Student photo with fallback to first letter (no crash on bad / slow URL)
class _StudentAvatar extends StatelessWidget {
  final String name;
  final String imageUrl;
  final double radius;

  const _StudentAvatar({
    required this.name,
    required this.imageUrl,
    this.radius = 18,
  });

  @override
  Widget build(BuildContext context) {
    final size = radius * 2;
    final letter = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      color: kSmsPrimary,
      child: Text(
        name.trim().isNotEmpty ? name.trim()[0].toUpperCase() : '?',
        style: TextStyle(
            color: Colors.white,
            fontSize: radius * 0.8,
            fontWeight: FontWeight.w600),
      ),
    );

    final validUrl = imageUrl.startsWith('http');

    return ClipOval(
      child: SizedBox(
        width: size,
        height: size,
        child: !validUrl
            ? letter
            : Image.network(
          imageUrl,
          width: size,
          height: size,
          fit: BoxFit.cover,
          // Decode small image -> less memory, smooth scrolling
          cacheWidth:
          (size * MediaQuery.of(context).devicePixelRatio).round(),
          loadingBuilder: (_, child, progress) =>
          progress == null ? child : letter,
          errorBuilder: (_, __, ___) => letter,
        ),
      ),
    );
  }
}