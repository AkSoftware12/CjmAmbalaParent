import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

// TODO: Adjust this path to where your constants.dart (ApiRoutes) lives
import '../../../../constants.dart';

/// Shared code for SMS Group screens:
/// colors, models, API, popups and small widgets.

/// App primary color (red)
const Color kSmsPrimary = Colors.red;

/// ---------------- MODELS (filled only from API, nothing saved locally) ----------------

/// Returns a usable image URL from API, or '' if missing / invalid
String _imageFrom(Map<String, dynamic> j) {
  for (final k in const ['image_url', 'image', 'photo', 'student_image']) {
    final v = j[k]?.toString().trim() ?? '';
    if (v.isNotEmpty && v != 'null' && v.startsWith('http')) return v;
  }
  return '';
}

class SmsGroupMember {
  final String id;
  final String name;
  final String className;
  final String imageUrl;

  SmsGroupMember({
    required this.id,
    required this.name,
    required this.className,
    this.imageUrl = '',
  });

  factory SmsGroupMember.fromJson(Map<String, dynamic> j) => SmsGroupMember(
    id: (j['id'] ?? j['student_id'] ?? '').toString(),
    name: (j['student_name'] ?? j['name'] ?? 'Unknown').toString(),
    className: (j['class'] ?? j['class_name'] ?? '').toString(),
    imageUrl: _imageFrom(j),
  );
}

class SmsGroup {
  final String id;
  final String name;
  final int memberCount;
  final List<SmsGroupMember> members;
  final String createdAt;
  final String imageUrl; // '' -> icon is shown
  final int unreadCount; // from API "unread_count"

  SmsGroup({
    required this.id,
    required this.name,
    required this.memberCount,
    required this.members,
    required this.createdAt,
    this.imageUrl = '',
    this.unreadCount = 0,
  });

  /// Accepts common backend key names so small API differences don't break UI
  factory SmsGroup.fromJson(Map<String, dynamic> j) {
    final rawMembers = j['students'] ?? j['members'] ?? j['receivers'];
    final members = rawMembers is List
        ? rawMembers
        .whereType<Map>()
        .map((e) => SmsGroupMember.fromJson(Map<String, dynamic>.from(e)))
        .toList()
        : <SmsGroupMember>[];

    final count = j['students_count'] ??
        j['members_count'] ??
        j['total_students'] ??
        j['total_members'];


    return SmsGroup(
      id: (j['id'] ?? '').toString(),
      name: (j['name'] ?? j['group_name'] ?? j['title'] ?? 'Unnamed').toString(),
      memberCount: int.tryParse(count?.toString() ?? '') ?? members.length,
      unreadCount: int.tryParse('${j['unread_count'] ?? 0}') ?? 0,
      members: members,
      createdAt: (j['created_at'] ?? '').toString(),
      imageUrl: _imageFrom(j),
    );
  }

  /// Copy with some fields changed (e.g. unreadCount: 0 after opening group)
  SmsGroup copyWith({
    String? name,
    int? memberCount,
    List<SmsGroupMember>? members,
    String? createdAt,
    String? imageUrl,
    int? unreadCount,
  }) {
    return SmsGroup(
      id: id,
      name: name ?? this.name,
      memberCount: memberCount ?? this.memberCount,
      members: members ?? this.members,
      createdAt: createdAt ?? this.createdAt,
      imageUrl: imageUrl ?? this.imageUrl,
      unreadCount: unreadCount ?? this.unreadCount,
    );
  }
}

/// ---------------- API ----------------
class SmsGroupApi {
  static const Duration _timeout = Duration(seconds: 30);

  static Future<Map<String, String>> _headers({bool json = false}) async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('teachertoken') ?? '';
    if (token.isEmpty) throw Exception('Session expired. Please log in again.');
    return {
      'Authorization': 'Bearer $token',
      'Accept': 'application/json',
      if (json) 'Content-Type': 'application/json',
    };
  }

  static String errorText(Object e) {
    if (e is TimeoutException) return 'Server is taking too long. Try again.';
    final t = e.toString();
    if (t.startsWith('Exception: ')) return t.substring(11);
    if (t.contains('SocketException') || t.contains('Failed host')) {
      return 'No internet connection.';
    }
    return 'Something went wrong. Try again.';
  }

  static Exception _responseError(http.Response r, String fallback) {
    if (r.statusCode == 401) {
      return Exception('Session expired. Please log in again.');
    }
    try {
      final d = jsonDecode(r.body);
      if (d is Map && d['message'] != null) return Exception(d['message']);
    } catch (_) {}
    return Exception('$fallback (${r.statusCode})');
  }

  /// GET group list
  static Future<List<SmsGroup>> fetchGroups() async {
    final r = await http
    // TODO: Add in ApiRoutes -> group list endpoint
        .get(Uri.parse(ApiRoutes.listGroup), headers: await _headers())
        .timeout(_timeout);

    if (r.statusCode != 200) throw _responseError(r, 'Failed to load groups');

    final body = jsonDecode(r.body);
    // Supports: [ ... ] | {data: [ ... ]} | {groups: [ ... ]} | {data: {data: [ ... ]}}
    dynamic list = body;
    if (body is Map) {
      list = body['data'] ?? body['groups'];
      if (list is Map) list = list['data'];
    }
    if (list is! List) return [];

    return list
        .whereType<Map>()
        .map((e) => SmsGroup.fromJson(Map<String, dynamic>.from(e)))
        .where((g) => g.id.isNotEmpty)
        .toList();
  }

  /// Delete group
  /// POST {base}/group/delete/{id}
  /// Success: {"status":"success","message":"Group deleted successfully.", ...}
  /// Returns the server message to show in snackbar.
  static Future<String> deleteGroup(String id) async {
    final r = await http
        .post(
      Uri.parse('${ApiRoutes.deleteGroup}$id'),
      headers: await _headers(),
    )
        .timeout(_timeout);

    if (r.statusCode != 200 && r.statusCode != 204) {
      throw _responseError(r, 'Failed to delete group');
    }

    try {
      final d = jsonDecode(r.body);
      if (d is Map) {
        final status = d['status']?.toString().toLowerCase();
        final msg = d['message']?.toString();
        if (status != null && status != 'success') {
          throw Exception(msg ?? 'Failed to delete group');
        }
        if (msg != null && msg.isNotEmpty) return msg;
      }
    } on FormatException {
      // empty body with 200/204 -> still success
    }
    return 'Group deleted';
  }
}

/// ---------------- COMMON DIALOGS ----------------

/// Round icon used at top of popups
Widget _dialogIcon(IconData icon) => Container(
  height: 64,
  width: 64,
  decoration: BoxDecoration(
    color: kSmsPrimary.withOpacity(.1),
    shape: BoxShape.circle,
  ),
  child: Icon(icon, color: kSmsPrimary, size: 34),
);

/// Two buttons row: grey Cancel + red action
Widget _dialogButtons({
  required BuildContext ctx,
  required String actionText,
  required VoidCallback onAction,
}) {
  return Row(
    children: [
      Expanded(
        child: InkWell(
          onTap: () => Navigator.pop(ctx),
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
                      fontWeight: FontWeight.w600, color: Colors.black87)),
            ),
          ),
        ),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: InkWell(
          onTap: onAction,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 13),
            decoration: BoxDecoration(
              color: kSmsPrimary,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Center(
              child: Text(actionText,
                  style: const TextStyle(
                      fontWeight: FontWeight.w700, color: Colors.white)),
            ),
          ),
        ),
      ),
    ],
  );
}

/// Delete group popup. Explains that ALL group data and messages go.
Future<bool> showGroupDeleteDialog(BuildContext context,
    {required String groupName, required int memberCount}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _dialogIcon(Icons.delete_outline_rounded),
            const SizedBox(height: 16),
            const Text('Delete Group?',
                style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: Colors.black87)),
            const SizedBox(height: 8),
            Text.rich(
              TextSpan(
                style: TextStyle(
                    fontSize: 13.5, color: Colors.grey.shade700, height: 1.5),
                children: [
                  const TextSpan(text: 'Are you sure you want to delete '),
                  TextSpan(
                    text: '"$groupName"',
                    style: const TextStyle(
                        fontWeight: FontWeight.w700, color: Colors.black87),
                  ),
                  const TextSpan(text: '?'),
                ],
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 14),

            // What will be deleted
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
                  const Text('This will permanently delete:',
                      style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: kSmsPrimary,
                          fontSize: 13)),
                  const SizedBox(height: 8),
                  _deleteRow(Icons.groups, 'Group name & photo'),
                  _deleteRow(Icons.people_outline,
                      '$memberCount member${memberCount == 1 ? '' : 's'} from this group'),
                  _deleteRow(Icons.message_outlined,
                      'All messages sent to this group'),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.warning_amber_rounded,
                    size: 16, color: Colors.orange.shade700),
                const SizedBox(width: 4),
                Text('This action cannot be undone',
                    style: TextStyle(
                        fontSize: 12,
                        color: Colors.orange.shade800,
                        fontWeight: FontWeight.w600)),
              ],
            ),
            const SizedBox(height: 20),
            _dialogButtons(
              ctx: ctx,
              actionText: 'Yes, Delete',
              onAction: () => Navigator.pop(ctx, true),
            ),
          ],
        ),
      ),
    ),
  );
  return ok == true;
}

Widget _deleteRow(IconData icon, String text) => Padding(
  padding: const EdgeInsets.only(bottom: 6),
  child: Row(
    children: [
      Icon(icon, size: 16, color: kSmsPrimary),
      const SizedBox(width: 8),
      Expanded(
        child: Text(text,
            style: const TextStyle(fontSize: 13, color: Colors.black87)),
      ),
    ],
  ),
);

/// 3-dot menu items (shared by list + detail screen)
List<PopupMenuEntry<String>> smsGroupMenuItems() => [
  const PopupMenuItem(
    value: 'edit',
    child: Row(
      children: [
        Icon(Icons.edit_outlined, color: kSmsPrimary, size: 20),
        SizedBox(width: 12),
        Text('Edit Group'),
      ],
    ),
  ),
  const PopupMenuDivider(height: 1),
  const PopupMenuItem(
    value: 'delete',
    child: Row(
      children: [
        Icon(Icons.delete_outline, color: kSmsPrimary, size: 20),
        SizedBox(width: 12),
        Text('Delete Group', style: TextStyle(color: kSmsPrimary)),
      ],
    ),
  ),
];

final ButtonStyle kSmsRedButton = ElevatedButton.styleFrom(
  backgroundColor: kSmsPrimary,
  foregroundColor: Colors.white,
);

void showSmsToast(BuildContext context, String msg, {bool error = false}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(msg),
      backgroundColor: error ? Colors.redAccent : Colors.green,
    ));
}

/// Small blocking loader while edit/delete API runs
Future<T?> runWithLoader<T>(BuildContext context, Future<T> Function() task) async {
  showDialog(
    context: context,
    barrierDismissible: false,
    builder: (_) => const Center(
      child: CircularProgressIndicator(color: kSmsPrimary),
    ),
  );
  try {
    return await task();
  } finally {
    if (context.mounted) Navigator.of(context, rootNavigator: true).pop();
  }
}

Widget smsInfoView({
  required IconData icon,
  required String title,
  String? subtitle,
  String? button,
  VoidCallback? onPressed,
}) {
  return Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 72, color: Colors.red.shade200),
          const SizedBox(height: 12),
          Text(title,
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.grey.shade700, fontSize: 16)),
          if (subtitle != null) ...[
            const SizedBox(height: 4),
            Text(subtitle,
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.grey.shade500)),
          ],
          if (button != null && onPressed != null) ...[
            const SizedBox(height: 16),
            ElevatedButton(
                style: kSmsRedButton, onPressed: onPressed, child: Text(button)),
          ],
        ],
      ),
    ),
  );
}

/// Handles Android back button and returns `_changed` to the list screen.
/// Uses WillPopScope (works on all Flutter versions).
class PopScopeCompat extends StatelessWidget {
  final Widget child;
  final VoidCallback onBack;
  const PopScopeCompat({super.key, required this.child, required this.onBack});

  @override
  Widget build(BuildContext context) {
    // ignore: deprecated_member_use
    return WillPopScope(
      onWillPop: () async {
        onBack();
        return false;
      },
      child: child,
    );
  }
}

/// Round network image. If URL is empty, broken or still loading,
/// shows [fallback] (icon / letter) — never crashes.
class NetworkAvatar extends StatelessWidget {
  final String? url;
  final double radius;
  final Widget fallback;
  final Color? backgroundColor;

  const NetworkAvatar({
    super.key,
    required this.url,
    required this.fallback,
    this.radius = 20,
    this.backgroundColor,
  });

  @override
  Widget build(BuildContext context) {
    final size = radius * 2;
    final placeholder = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      color: backgroundColor ?? Colors.red.shade50,
      child: fallback,
    );

    return ClipOval(
      child: SizedBox(
        width: size,
        height: size,
        child: (url ?? '').trim().isEmpty
            ? placeholder
            : Image.network(
          url!,
          width: size,
          height: size,
          fit: BoxFit.cover,
          cacheWidth:
          (size * MediaQuery.of(context).devicePixelRatio).round(),
          loadingBuilder: (_, child, progress) =>
          progress == null ? child : placeholder,
          errorBuilder: (_, __, ___) => placeholder,
        ),
      ),
    );
  }
}