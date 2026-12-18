import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../GroupChat/student_group_chat_screen.dart';

/// ============================================================
/// MODEL
/// ============================================================
// Model for:  GET /api/student/group-message/groups
//
// {
//   "status": "success",
//   "message": "Groups you belong to.",
//   "total": 1,
//   "unread_total": 0,
//   "groups": [
//     {
//       "id": 1,
//       "name": "Group LKG-UKG",
//       "image_url": null,
//       "members_count": 1,
//       "unread_count": 0
//     }
//   ]
// }

int _toInt(dynamic v) {
  if (v == null) return 0;
  if (v is int) return v;
  if (v is num) return v.toInt();
  return int.tryParse(v.toString()) ?? 0;
}

String? _toNullableString(dynamic v) {
  if (v == null) return null;
  final s = v.toString().trim();
  return s.isEmpty || s.toLowerCase() == 'null' ? null : s;
}

/// A group the student belongs to.
class StudentGroup {
  final int id;
  final String name;
  final String? imageUrl;
  final int membersCount;
  final int unreadCount;

  const StudentGroup({
    required this.id,
    required this.name,
    this.imageUrl,
    this.membersCount = 0,
    this.unreadCount = 0,
  });

  bool get hasUnread => unreadCount > 0;
  bool get hasImage => imageUrl != null && imageUrl!.isNotEmpty;

  /// Initials for the avatar, e.g. "Group LKG-UKG" -> "GL"
  String get initials {
    final parts =
    name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return (parts[0][0] + parts[1][0]).toUpperCase();
  }

  factory StudentGroup.fromJson(Map<String, dynamic> json) {
    return StudentGroup(
      id: _toInt(json['id']),
      name: (json['name'] ?? '').toString(),
      imageUrl: _toNullableString(json['image_url']),
      membersCount: _toInt(json['members_count']),
      unreadCount: _toInt(json['unread_count']),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'image_url': imageUrl,
    'members_count': membersCount,
    'unread_count': unreadCount,
  };

  StudentGroup copyWith({
    int? id,
    String? name,
    String? imageUrl,
    int? membersCount,
    int? unreadCount,
  }) {
    return StudentGroup(
      id: id ?? this.id,
      name: name ?? this.name,
      imageUrl: imageUrl ?? this.imageUrl,
      membersCount: membersCount ?? this.membersCount,
      unreadCount: unreadCount ?? this.unreadCount,
    );
  }
}

/// Full API response.
class StudentGroupListResponse {
  final String status;
  final String message;
  final int total;
  final int unreadTotal;
  final List<StudentGroup> groups;

  const StudentGroupListResponse({
    required this.status,
    required this.message,
    required this.total,
    required this.unreadTotal,
    required this.groups,
  });

  bool get isSuccess => status.toLowerCase() == 'success';
  bool get isEmpty => groups.isEmpty;

  factory StudentGroupListResponse.fromJson(Map<String, dynamic> json) {
    final rawGroups = json['groups'];
    final groups = rawGroups is List
        ? rawGroups
        .whereType<Map>()
        .map((e) => StudentGroup.fromJson(Map<String, dynamic>.from(e)))
        .toList()
        : <StudentGroup>[];

    return StudentGroupListResponse(
      status: (json['status'] ?? '').toString(),
      message: (json['message'] ?? '').toString(),
      total: json['total'] == null ? groups.length : _toInt(json['total']),
      unreadTotal: _toInt(json['unread_total']),
      groups: groups,
    );
  }

  Map<String, dynamic> toJson() => {
    'status': status,
    'message': message,
    'total': total,
    'unread_total': unreadTotal,
    'groups': groups.map((g) => g.toJson()).toList(),
  };
}

/// ============================================================
/// CONSTANTS + API + UI
/// ============================================================
const Color kGroupPrimary = Color(0xFFC62828); // red theme
/// Key under which the login token is saved in SharedPreferences (change to your key)
const String kTokenPrefKey = 'token';

const String kStudentGroupsUrl =
    'https://softcjm.cjmambala.co.in/api/student/group-message/groups';

/// ------------------------------------------------------------
/// API
/// ------------------------------------------------------------
class StudentGroupApi {
  static Future<StudentGroupListResponse> fetchGroups() async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString(kTokenPrefKey) ?? '';
    if (token.isEmpty) {
      throw Exception('Token not found. Please log in again.');
    }

    final res = await http.get(
      Uri.parse(kStudentGroupsUrl),
      headers: {
        'Accept': 'application/json',
        'Authorization': 'Bearer $token',
      },
    ).timeout(const Duration(seconds: 30));

    Map<String, dynamic> body;
    try {
      body = jsonDecode(res.body) as Map<String, dynamic>;
    } catch (_) {
      throw Exception('Invalid response from server (${res.statusCode})');
    }

    if (res.statusCode == 401) {
      throw Exception('Session expired. Please log in again.');
    }
    if (res.statusCode != 200 || body['status'] != 'success') {
      throw Exception(body['message']?.toString() ?? 'Failed to load groups');
    }
    return StudentGroupListResponse.fromJson(body);
  }
}

/// ------------------------------------------------------------
/// Screen
/// ------------------------------------------------------------
class StudentGroupListScreen extends StatefulWidget {
  /// Called when a group is tapped (e.g. to open the chat screen)
  final void Function(StudentGroup group)? onGroupTap;

  const StudentGroupListScreen({
    super.key,
    this.onGroupTap,
  });

  @override
  State<StudentGroupListScreen> createState() => _StudentGroupListScreenState();
}

class _StudentGroupListScreenState extends State<StudentGroupListScreen> {
  final TextEditingController _searchController = TextEditingController();

  List<StudentGroup> _groups = [];
  int _total = 0;
  int _unreadTotal = 0;
  bool _loading = true;
  String? _error;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _load();
    _searchController.addListener(() {
      setState(() => _query = _searchController.text.trim().toLowerCase());
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load({bool showLoader = true}) async {
    if (showLoader) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final res = await StudentGroupApi.fetchGroups();
      if (!mounted) return;
      setState(() {
        _groups = res.groups;
        _total = res.total;
        _unreadTotal = res.unreadTotal;
        _error = null;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
        _loading = false;
      });
    }
  }

  List<StudentGroup> get _filtered {
    if (_query.isEmpty) return _groups;
    return _groups.where((g) => g.name.toLowerCase().contains(_query)).toList();
  }

  void _openGroup(StudentGroup group) {
    // Reset this group's unread count locally when opened
    if (group.hasUnread) {
      setState(() {
        _unreadTotal = (_unreadTotal - group.unreadCount).clamp(0, 1 << 30);
        _groups = _groups
            .map((g) => g.id == group.id ? g.copyWith(unreadCount: 0) : g)
            .toList();
      });
    }
    if (widget.onGroupTap != null) {
      widget.onGroupTap!(group);
    } else {
      Navigator.of(context)
          .push(MaterialPageRoute(
        builder: (_) => StudentGroupChatScreen(
          groupId: group.id,
          groupName: group.name,
          groupImageUrl: group.imageUrl,
        ),
      ))
      // Refresh unread counts when coming back from the chat
          .then((_) => _load(showLoader: false));
    }
  }

  // ---------------- UI ----------------

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F5F5),
      appBar: AppBar(
        backgroundColor: kGroupPrimary,
        foregroundColor: Colors.white,
        elevation: 0,
        title: const Text('My Groups',
            style: TextStyle(fontWeight: FontWeight.bold)),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
            onPressed: _loading ? null : _load,
          ),
        ],
      ),
      body: Column(
        children: [
          _buildTopSection(),
          Expanded(child: _buildBody()),
        ],
      ),
    );
  }

  Widget _buildTopSection() {






    return Container(
      color: kGroupPrimary,
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 14),
      child: Column(
        children: [
          TextField(
            controller: _searchController,
            cursorColor: kGroupPrimary,
            decoration: InputDecoration(
              hintText: 'Search group...',
              prefixIcon: const Icon(Icons.search, color: Colors.grey),
              suffixIcon: _query.isEmpty
                  ? null
                  : IconButton(
                icon: const Icon(Icons.close, size: 18),
                onPressed: () {
                  _searchController.clear();
                  FocusScope.of(context).unfocus();
                },
              ),
              filled: true,
              fillColor: Colors.white,
              contentPadding: EdgeInsets.zero,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              const Icon(Icons.groups, color: Colors.white, size: 20),
              const SizedBox(width: 6),
              Text(
                'Groups ($_total)',
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 15,
                ),
              ),
              const Spacer(),
              if (_unreadTotal > 0)
                Container(
                  padding:
                  const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    '$_unreadTotal new',
                    style: const TextStyle(
                      color: kGroupPrimary,
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const Center(
        child: CircularProgressIndicator(color: kGroupPrimary),
      );
    }

    if (_error != null) {
      return _StateView(
        icon: Icons.error_outline,
        title: 'Something went wrong',
        subtitle: _error!,
        actionText: 'Retry',
        onAction: _load,
      );
    }

    final list = _filtered;

    return RefreshIndicator(
      color: kGroupPrimary,
      onRefresh: () => _load(showLoader: false),
      child: list.isEmpty
          ? ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          SizedBox(
            height: MediaQuery.of(context).size.height * 0.55,
            child: _groups.isEmpty
                ? const _StateView(
              icon: Icons.group_off_outlined,
              title: 'No groups yet',
              subtitle: 'You are not a member of any group yet.',
            )
                : _StateView(
              icon: Icons.search_off,
              title: 'No matches',
              subtitle: 'No group found for '
                  '"${_searchController.text}".',
            ),
          ),
        ],
      )
          : ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
        itemCount: list.length,
        separatorBuilder: (_, __) => const SizedBox(height: 10),
        itemBuilder: (_, i) => _GroupCard(
          group: list[i],
          onTap: () => _openGroup(list[i]),
        ),
      ),
    );
  }
}

/// ------------------------------------------------------------
/// Group card
/// ------------------------------------------------------------
class _GroupCard extends StatelessWidget {
  final StudentGroup group;
  final VoidCallback onTap;

  const _GroupCard({required this.group, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final unread = group.hasUnread;

    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      elevation: unread ? 2 : 0.5,
      shadowColor: Colors.black26,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border(
              left: BorderSide(
                color: unread ? kGroupPrimary : Colors.transparent,
                width: 4,
              ),
            ),
          ),
          child: Row(
            children: [
              _GroupAvatar(group: group),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      group.name.toUpperCase(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: unread ? FontWeight.w800 : FontWeight.w600,
                        color: Colors.black87,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Icon(Icons.people_alt_outlined,
                            size: 14, color: Colors.grey.shade600),
                        const SizedBox(width: 4),
                        Text(
                          '${group.membersCount} '
                              '${group.membersCount == 1 ? 'Member' : 'Members'}',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: Colors.grey.shade700,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (unread)
                Container(
                  constraints:
                  const BoxConstraints(minWidth: 24, minHeight: 24),
                  padding: const EdgeInsets.symmetric(horizontal: 7),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: kGroupPrimary,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    group.unreadCount > 99 ? '99+' : '${group.unreadCount}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                )
              else
                Icon(Icons.chevron_right, color: Colors.grey.shade400),
            ],
          ),
        ),
      ),
    );
  }
}

/// Shows the group photo, or initials in a red box if there is none
class _GroupAvatar extends StatelessWidget {
  final StudentGroup group;
  final double size;

  /// true when shown on the red AppBar (white box, red initials)
  final bool lightBackground;

  const _GroupAvatar({
    required this.group,
    this.size = 52,
    this.lightBackground = false,
  });

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(size * 0.23);
    final fallback = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: lightBackground ? Colors.white : kGroupPrimary,
        borderRadius: radius,
      ),
      child: Text(
        group.initials,
        style: TextStyle(
          color: lightBackground ? kGroupPrimary : Colors.white,
          fontWeight: FontWeight.bold,
          fontSize: size * 0.35,
        ),
      ),
    );

    if (!group.hasImage) return fallback;

    return ClipRRect(
      borderRadius: radius,
      child: Image.network(
        group.imageUrl!,
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => fallback,
        loadingBuilder: (_, child, progress) =>
        progress == null ? child : fallback,
      ),
    );
  }
}

/// Empty / error state view
class _StateView extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final String? actionText;
  final VoidCallback? onAction;

  const _StateView({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.actionText,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: Colors.red.shade50,
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 44, color: kGroupPrimary),
            ),
            const SizedBox(height: 14),
            Text(title,
                style: const TextStyle(
                    fontSize: 17, fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.grey.shade600),
            ),
            if (actionText != null && onAction != null) ...[
              const SizedBox(height: 16),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: kGroupPrimary,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10)),
                ),
                onPressed: onAction,
                icon: const Icon(Icons.refresh),
                label: Text(actionText!),
              ),
            ],
          ],
        ),
      ),
    );
  }
}