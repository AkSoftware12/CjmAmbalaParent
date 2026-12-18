import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

// Group chat screen for students.
// Opened from StudentGroupListScreen:
//   Navigator.push(context, MaterialPageRoute(
//     builder: (_) => StudentGroupChatScreen(groupId: 1, groupName: 'Group LKG-UKG'),
//   ));

const Color _kChatPrimary = Color(0xFFB11E27); // app bar / accent red
const Color _kChatBg = Color(0xFFF3F0ED); // warm off-white background
const Color _kSenderName = Color(0xFF3949AB); // indigo sender name
const Color _kMineBubble = Color(0xFFEDEDED); // my message bubble

/// Key under which the login token is saved in SharedPreferences
/// (keep the same as in student_group_list_screen.dart)
const String _kChatTokenKey = 'token';

int _cInt(dynamic v) {
  if (v == null) return 0;
  if (v is int) return v;
  if (v is num) return v.toInt();
  return int.tryParse(v.toString()) ?? 0;
}

String? _cStr(dynamic v) {
  if (v == null) return null;
  final s = v.toString().trim();
  return s.isEmpty || s.toLowerCase() == 'null' ? null : s;
}

/// ============================================================
/// CHAT  —  GET /api/student/group-message/chat/{groupId}?page=N
/// SEND  —  POST /api/student/group-message/send/{groupId}  (body)
/// ============================================================

const String _kChatUrl =
    'https://softcjm.cjmambala.co.in/api/student/group-message/chat';
const String _kSendUrl =
    'https://softcjm.cjmambala.co.in/api/student/group-message/send';

/// One message in the group chat.
class GroupChatMessage {
  final int id;
  final int groupId;
  final int? parentId;
  final String? title;
  final String body;
  final String? attachment;
  final String? attachmentUrl;
  final String? attachmentType;
  final String senderType;
  final int senderId;
  final String senderName;
  final String? admissionNo;
  final String? className;
  final String? senderPhotoUrl;
  final bool isMine;
  final DateTime? seenAt;
  final DateTime? createdAt;

  const GroupChatMessage({
    required this.id,
    required this.groupId,
    this.parentId,
    this.title,
    this.body = '',
    this.attachment,
    this.attachmentUrl,
    this.attachmentType,
    this.senderType = '',
    this.senderId = 0,
    this.senderName = '',
    this.admissionNo,
    this.className,
    this.senderPhotoUrl,
    this.isMine = false,
    this.seenAt,
    this.createdAt,
  });

  static DateTime? _parseDate(dynamic v) {
    final s = _cStr(v);
    return s == null ? null : DateTime.tryParse(s.replaceFirst(' ', 'T'));
  }

  static bool _toBool(dynamic v) {
    if (v is bool) return v;
    if (v is num) return v != 0;
    final s = v?.toString().toLowerCase();
    return s == 'true' || s == '1';
  }

  /// Sender photo: checks the usual keys (top level and a nested "sender"
  /// object) and turns a relative path into a full URL.
  static String? _photoFrom(Map<String, dynamic> json) {
    final sender = json['sender'] is Map
        ? Map<String, dynamic>.from(json['sender'] as Map)
        : const <String, dynamic>{};
    const topKeys = [
      'sender_photo_url', 'sender_photo', 'sender_image', 'sender_avatar',
      'photo_url', 'profile_photo', 'profile_image',
    ];
    const nestedKeys = [
      'photo_url', 'photo', 'image_url', 'image', 'avatar',
      'profile_photo', 'profile_image',
    ];
    String? v;
    for (final k in topKeys) {
      v ??= _cStr(json[k]);
    }
    for (final k in nestedKeys) {
      v ??= _cStr(sender[k]);
    }
    if (v == null) return null;
    if (v.startsWith('http://') || v.startsWith('https://')) return v;
    return 'https://softcjm.cjmambala.co.in/${v.replaceFirst(RegExp(r'^/+'), '')}';
  }

  factory GroupChatMessage.fromJson(Map<String, dynamic> json) {
    return GroupChatMessage(
      id: _cInt(json['id']),
      groupId: _cInt(json['group_id']),
      parentId: json['parent_id'] == null ? null : _cInt(json['parent_id']),
      title: _cStr(json['title']),
      body: (json['body'] ?? '').toString(),
      attachment: _cStr(json['attachment']),
      attachmentUrl: _cStr(json['attachment_url']),
      attachmentType: _cStr(json['attachment_type']),
      senderType: (json['sender_type'] ?? '').toString(),
      senderId: _cInt(json['sender_id']),
      senderName: (json['sender_name'] ?? '').toString(),
      admissionNo: _cStr(json['admission_no']),
      className: _cStr(json['class']),
      senderPhotoUrl: _photoFrom(json),
      isMine: _toBool(json['is_mine']),
      seenAt: _parseDate(json['seen_at']),
      createdAt: _parseDate(json['created_at']),
    );
  }

  bool get hasAttachment => attachmentUrl != null;

  bool get isImage {
    final t = (attachmentType ?? '').toLowerCase();
    if (t.contains('image')) return true;
    final u = (attachmentUrl ?? '').toLowerCase().split('?').first;
    return u.endsWith('.jpg') ||
        u.endsWith('.jpeg') ||
        u.endsWith('.png') ||
        u.endsWith('.gif') ||
        u.endsWith('.webp');
  }

  String get attachmentName {
    final src = attachment ?? attachmentUrl ?? '';
    return src.split('/').last.split('?').first;
  }

  String get senderInitials {
    final parts = senderName
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return (parts[0][0] + parts[1][0]).toUpperCase();
  }

  /// "12:13 PM"
  String get timeText {
    final d = createdAt;
    if (d == null) return '';
    final h12 = d.hour % 12 == 0 ? 12 : d.hour % 12;
    return '${h12.toString().padLeft(2, '0')}:'
        '${d.minute.toString().padLeft(2, '0')} ${d.hour < 12 ? 'AM' : 'PM'}';
  }
}

class GroupChatPage {
  final int groupId;
  final String groupName;
  final List<GroupChatMessage> messages;
  final int currentPage;
  final int lastPage;
  final int total;

  const GroupChatPage({
    required this.groupId,
    required this.groupName,
    required this.messages,
    required this.currentPage,
    required this.lastPage,
    required this.total,
  });

  factory GroupChatPage.fromJson(Map<String, dynamic> json) {
    final raw = json['data'];
    final meta = json['meta'] is Map
        ? Map<String, dynamic>.from(json['meta'] as Map)
        : <String, dynamic>{};
    final messages = raw is List
        ? raw
        .whereType<Map>()
        .map((e) => GroupChatMessage.fromJson(Map<String, dynamic>.from(e)))
        .toList()
        : <GroupChatMessage>[];
    return GroupChatPage(
      groupId: _cInt(json['group_id']),
      groupName: (json['group_name'] ?? '').toString(),
      messages: messages,
      currentPage: meta['current_page'] == null ? 1 : _cInt(meta['current_page']),
      lastPage: meta['last_page'] == null ? 1 : _cInt(meta['last_page']),
      total: meta['total'] == null ? messages.length : _cInt(meta['total']),
    );
  }
}

class GroupChatApi {
  static Future<GroupChatPage> fetchChat(int groupId, {int page = 1}) async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString(_kChatTokenKey) ?? '';
    if (token.isEmpty) {
      throw Exception('Token not found. Please log in again.');
    }

    final res = await http.get(
      Uri.parse('$_kChatUrl/$groupId?page=$page'),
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
      throw Exception(body['message']?.toString() ?? 'Failed to load chat');
    }
    return GroupChatPage.fromJson(body);
  }

  /// Sends a text message (and optional attachment) to the group.
  /// Returns the server-created message (when the API echoes it) or null.
  static Future<GroupChatMessage?> sendMessage(
      int groupId,
      String body, {
        String? attachmentPath,
      }) async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString(_kChatTokenKey) ?? '';
    if (token.isEmpty) {
      throw Exception('Token not found. Please log in again.');
    }

    final req = http.MultipartRequest('POST', Uri.parse('$_kSendUrl/$groupId'))
      ..headers.addAll({
        'Accept': 'application/json',
        'Authorization': 'Bearer $token',
      })
      ..fields['body'] = body;
    if (attachmentPath != null && attachmentPath.isNotEmpty) {
      req.files
          .add(await http.MultipartFile.fromPath('attachment', attachmentPath));
    }
    final streamed = await req.send().timeout(const Duration(seconds: 60));
    final res = await http.Response.fromStream(streamed);

    Map<String, dynamic> json;
    try {
      json = jsonDecode(res.body) as Map<String, dynamic>;
    } catch (_) {
      throw Exception('Invalid response from server (${res.statusCode})');
    }
    if (res.statusCode == 401) {
      throw Exception('Session expired. Please log in again.');
    }
    final ok = res.statusCode >= 200 &&
        res.statusCode < 300 &&
        json['status'] != 'error';
    if (!ok) {
      final errors = json['errors'];
      if (errors is Map && errors.isNotEmpty) {
        final first = errors.values.first;
        final msg = first is List && first.isNotEmpty
            ? '${first.first}'
            : '$first';
        throw Exception(msg);
      }
      throw Exception(json['message']?.toString() ?? 'Failed to send message');
    }

    final data = json['data'];
    if (data is Map) {
      return GroupChatMessage.fromJson(Map<String, dynamic>.from(data));
    }
    return null;
  }
}

class StudentGroupChatScreen extends StatefulWidget {
  final int groupId;
  final String groupName;
  final String? groupImageUrl;

  const StudentGroupChatScreen({
    super.key,
    required this.groupId,
    required this.groupName,
    this.groupImageUrl,
  });

  @override
  State<StudentGroupChatScreen> createState() => _StudentGroupChatScreenState();
}

class _StudentGroupChatScreenState extends State<StudentGroupChatScreen> {
  final ScrollController _scroll = ScrollController();
  final TextEditingController _composer = TextEditingController();
  final FocusNode _composerFocus = FocusNode();

  /// Always kept sorted oldest -> newest.
  List<GroupChatMessage> _messages = [];
  late String _groupName = widget.groupName;
  int _page = 1;
  int _lastPage = 1;
  bool _loading = true;
  bool _loadingMore = false;
  bool _sending = false;
  bool _canSend = false;
  String? _error;
  PlatformFile? _selectedFile;

  /// Decreasing counter used to tag optimistic (not-yet-confirmed) messages.
  /// Real server ids are positive; temp ids are negative so they never collide.
  int _tempIdCounter = -1;

  bool get _hasMore => _page < _lastPage;

  @override
  void initState() {
    super.initState();
    _load();
    // List is reversed, so "maxScrollExtent" is the top (oldest messages).
    _scroll.addListener(() {
      if (_scroll.position.pixels >= _scroll.position.maxScrollExtent - 80) {
        _loadMore();
      }
    });
    _composer.addListener(() {
      final can = _composer.text.trim().isNotEmpty || _selectedFile != null;
      if (can != _canSend) setState(() => _canSend = can);
    });
  }

  Future<void> _pickFile() async {
    if (_sending) return;
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.any,
        withData: false,
      );
      if (result == null || result.files.isEmpty) return;
      final f = result.files.first;
      if (f.path == null) return;
      setState(() {
        _selectedFile = f;
        _canSend = true;
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not pick file: $e')),
      );
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    _composer.dispose();
    _composerFocus.dispose();
    super.dispose();
  }

  /// Scrolls the reversed list so the newest message is visible.
  void _scrollToBottom({bool animate = true}) {
    if (!_scroll.hasClients) return;
    if (animate) {
      _scroll.animateTo(
        0,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    } else {
      _scroll.jumpTo(0);
    }
  }

  void _merge(List<GroupChatMessage> incoming) {
    final byId = {for (final m in _messages) m.id: m};
    for (final m in incoming) {
      byId[m.id] = m;
    }
    final list = byId.values.toList()
      ..sort((a, b) {
        final ad = a.createdAt, bd = b.createdAt;
        if (ad != null && bd != null && ad != bd) return ad.compareTo(bd);
        return a.id.compareTo(b.id);
      });
    _messages = list;
  }

  Future<void> _load({bool showLoader = true}) async {
    if (showLoader) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final res = await GroupChatApi.fetchChat(widget.groupId, page: 1);
      if (!mounted) return;
      setState(() {
        if (showLoader) _messages = [];
        _merge(res.messages);
        if (res.groupName.isNotEmpty) _groupName = res.groupName;
        _page = res.currentPage;
        _lastPage = res.lastPage;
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

  Future<void> _loadMore() async {
    if (_loadingMore || _loading || !_hasMore) return;
    setState(() => _loadingMore = true);
    try {
      final res =
      await GroupChatApi.fetchChat(widget.groupId, page: _page + 1);
      if (!mounted) return;
      setState(() {
        _merge(res.messages);
        _page = res.currentPage;
        _lastPage = res.lastPage;
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  Future<void> _sendMessage() async {
    final text = _composer.text.trim();
    final file = _selectedFile;
    if ((text.isEmpty && file == null) || _sending) return;

    final tempId = _tempIdCounter--;
    final name = file?.name;
    final isImage = name != null &&
        RegExp(r'\.(jpg|jpeg|png|gif|webp)$', caseSensitive: false)
            .hasMatch(name);
    final optimistic = GroupChatMessage(
      id: tempId,
      groupId: widget.groupId,
      body: text,
      attachment: name,
      attachmentUrl: file?.path,
      attachmentType: file == null
          ? null
          : (isImage ? 'image' : (file.extension ?? 'file')),
      isMine: true,
      createdAt: DateTime.now(),
    );

    setState(() {
      _sending = true;
      _messages = [..._messages, optimistic];
      _composer.clear();
      _selectedFile = null;
      _canSend = false;
    });
    WidgetsBinding.instance
        .addPostFrameCallback((_) => _scrollToBottom(animate: false));

    try {
      final sent = await GroupChatApi.sendMessage(
        widget.groupId,
        text,
        attachmentPath: file?.path,
      );
      if (!mounted) return;
      setState(() {
        _messages = _messages.where((m) => m.id != tempId).toList();
        if (sent != null) _merge([sent]);
      });
      _load(showLoader: false);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _messages = _messages.where((m) => m.id != tempId).toList();
        _composer.text = text;
        _composer.selection =
            TextSelection.collapsed(offset: _composer.text.length);
        _selectedFile = file;
        _canSend = text.isNotEmpty || file != null;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  // ---------------- UI ----------------

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _kChatBg,
      appBar: AppBar(
        backgroundColor: _kChatPrimary,
        foregroundColor: Colors.white,
        elevation: 0,
        titleSpacing: 0,
        title: Row(
          children: [
            _ChatGroupAvatar(name: _groupName, imageUrl: widget.groupImageUrl),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _groupName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 18, fontWeight: FontWeight.w600),
                  ),
                  if (!_loading && _error == null)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        '${_messages.length} '
                            '${_messages.length == 1 ? 'message' : 'messages'}',
                        style: const TextStyle(
                            fontSize: 13, color: Colors.white70),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh, size: 24),
            onPressed: _loading ? null : () => _load(showLoader: false),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Expanded(child: _buildBody()),
            _buildComposer(),
          ],
        ),
      ),
    );
  }

  Widget _buildComposer() {
    // Don't show the composer until the first page has loaded successfully —
    // sending to a group we failed to reach would be confusing.
    if (_loading || _error != null) return const SizedBox.shrink();

    final enabled = _canSend && !_sending;

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 6,
            offset: const Offset(0, -2),
          ),
        ],
      ),
      padding: const EdgeInsets.fromLTRB(4, 8, 8, 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          IconButton(
            icon: Icon(Icons.attach_file, size: 24, color: Colors.grey.shade700),
            onPressed: _sending ? null : _pickFile,
          ),
          Expanded(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              constraints: const BoxConstraints(minHeight: 46),
              decoration: BoxDecoration(
                color: const Color(0xFFF2F2F2),
                borderRadius: BorderRadius.circular(28),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_selectedFile != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Row(
                        children: [
                          const Icon(Icons.insert_drive_file,
                              size: 16, color: _kChatPrimary),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              _selectedFile!.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  color: Colors.black54, fontSize: 12),
                            ),
                          ),
                          GestureDetector(
                            onTap: _sending
                                ? null
                                : () => setState(() {
                              _selectedFile = null;
                              _canSend =
                                  _composer.text.trim().isNotEmpty;
                            }),
                            child: const Padding(
                              padding: EdgeInsets.only(left: 4),
                              child: Icon(Icons.close,
                                  size: 16, color: Colors.black54),
                            ),
                          ),
                        ],
                      ),
                    ),
                  TextField(
                    controller: _composer,
                    focusNode: _composerFocus,
                    minLines: 1,
                    maxLines: 5,
                    keyboardType: TextInputType.multiline,
                    textCapitalization: TextCapitalization.sentences,
                    enabled: !_sending,
                    style: const TextStyle(fontSize: 16, color: Colors.black87),
                    decoration: InputDecoration(
                      hintText: 'Type a message',
                      hintStyle:
                      TextStyle(color: Colors.grey.shade600, fontSize: 16),
                      border: InputBorder.none,
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(vertical: 13),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          Material(
            color: enabled ? _kChatPrimary : Colors.grey.shade400,
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: enabled ? _sendMessage : null,
              child: SizedBox(
                width: 46,
                height: 46,
                child: Center(
                  child: _sending
                      ? const SizedBox(
                    height: 20,
                    width: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      valueColor: AlwaysStoppedAnimation(Colors.white),
                    ),
                  )
                      : const Icon(Icons.send, color: Colors.white, size: 22),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const Center(
        child: CircularProgressIndicator(color: _kChatPrimary),
      );
    }
    if (_error != null) {
      return _ChatStateView(
        icon: Icons.error_outline,
        title: 'Something went wrong',
        subtitle: _error!,
        actionText: 'Retry',
        onAction: _load,
      );
    }
    if (_messages.isEmpty) {
      return RefreshIndicator(
        color: _kChatPrimary,
        onRefresh: () => _load(showLoader: false),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            SizedBox(
              height: MediaQuery.of(context).size.height * 0.6,
              child: const _ChatStateView(
                icon: Icons.chat_bubble_outline,
                title: 'No messages yet',
                subtitle: 'Messages in this group will appear here.',
              ),
            ),
          ],
        ),
      );
    }

    // Build items newest-first because the list is reversed
    // (newest at the bottom, like a normal chat).
    final items = <Widget>[];
    for (int i = _messages.length - 1; i >= 0; i--) {
      final msg = _messages[i];
      final prev = i > 0 ? _messages[i - 1] : null;

      items.add(_ChatBubble(message: msg));

      if (prev == null || !_sameDay(prev.createdAt, msg.createdAt)) {
        items.add(_DateChip(date: msg.createdAt));
      }
    }
    if (_loadingMore) {
      items.add(const Padding(
        padding: EdgeInsets.all(12),
        child: Center(
          child: SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(
                strokeWidth: 2, color: _kChatPrimary),
          ),
        ),
      ));
    }

    return RefreshIndicator(
      color: _kChatPrimary,
      onRefresh: () => _load(showLoader: false),
      child: ListView(
        controller: _scroll,
        reverse: true,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        children: items,
      ),
    );
  }

  static bool _sameDay(DateTime? a, DateTime? b) {
    if (a == null || b == null) return a == b;
    return a.year == b.year && a.month == b.month && a.day == b.day;
  }
}

/// White pill: "Today" / "Yesterday" / "26 Nov 2026"
class _DateChip extends StatelessWidget {
  final DateTime? date;
  const _DateChip({required this.date});

  static const _months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
  ];

  String get _label {
    final d = date;
    if (d == null) return '';
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(d.year, d.month, d.day);
    final diff = today.difference(day).inDays;
    if (diff == 0) return 'Today';
    if (diff == 1) return 'Yesterday';
    return '${d.day} ${_months[d.month - 1]} ${d.year}';
  }

  @override
  Widget build(BuildContext context) {
    if (_label.isEmpty) return const SizedBox.shrink();
    return Center(
      child: Container(
        margin: const EdgeInsets.only(top: 8, bottom: 16),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.06),
              blurRadius: 4,
              offset: const Offset(0, 1),
            ),
          ],
        ),
        child: Text(
          _label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w500,
            color: Colors.grey.shade600,
          ),
        ),
      ),
    );
  }
}

class _ChatBubble extends StatelessWidget {
  final GroupChatMessage message;

  const _ChatBubble({required this.message});

  static const _radius = 18.0;

  List<BoxShadow> get _shadow => [
    BoxShadow(
      color: Colors.black.withValues(alpha: 0.06),
      blurRadius: 6,
      offset: const Offset(0, 2),
    ),
  ];

  /// "UKG - A • 3531" — only class & admission no., never sender_type
  /// (so "user" / "teacher" etc. is never shown).
  String? get _subtitle {
    final parts = [message.className, message.admissionNo]
        .whereType<String>()
        .where((s) => s.isNotEmpty)
        .toList();
    return parts.isEmpty ? null : parts.join(' • ');
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.of(context).size.width * 0.75;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Align(
        alignment:
        message.isMine ? Alignment.centerRight : Alignment.centerLeft,
        child: SizedBox(
          width: width,
          child: message.isMine ? _mine(context) : _other(),
        ),
      ),
    );
  }

  // ---------- Content shared by both bubble types ----------
  List<Widget> _content() => [
    if (message.title != null) ...[
      Text(
        message.title!,
        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
      ),
      const SizedBox(height: 4),
    ],
    if (message.hasAttachment) ...[
      _AttachmentView(message: message),
      const SizedBox(height: 8),
    ],
    if (message.body.trim().isNotEmpty)
      Text(
        message.body,
        style: const TextStyle(
          fontSize: 16,
          height: 1.35,
          color: Colors.black87,
        ),
      ),
  ];

  Widget _time() => Text(
    message.timeText,
    style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
  );

  // ---------- Someone else's message (white card) ----------
  Widget _other() {
    final sub = _subtitle;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(_radius),
        boxShadow: _shadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              _SenderAvatar(message: message, size: 32),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      message.senderName.toUpperCase(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 0.3,
                        color: _kSenderName,
                      ),
                    ),
                    if (sub != null) ...[
                      const SizedBox(height: 4),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 1),
                        decoration: BoxDecoration(
                          color: const Color(0xFFEFEFEF),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          sub,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 12, color: Colors.grey.shade700),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Divider(height: 1, thickness: 1, color: Colors.grey.shade300),
          const SizedBox(height: 8),
          ..._content(),
          const SizedBox(height: 8),
          Align(alignment: Alignment.centerRight, child: _time()),
        ],
      ),
    );
  }

  // ---------- My message (light grey card with ⋮ menu) ----------
  Widget _mine(BuildContext context) {
    final pending = message.id < 0; // optimistic, not yet confirmed
    return Container(
      padding: const EdgeInsets.fromLTRB(13, 10, 4, 10),
      decoration: BoxDecoration(
        color: _kMineBubble,
        borderRadius: BorderRadius.circular(_radius),
        boxShadow: _shadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: _content(),
                ),
              ),
              _menu(context, enabled: !pending),
            ],
          ),
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.only(right: 14),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                _time(),
                const SizedBox(width: 6),
                Icon(
                  pending
                      ? Icons.schedule
                      : (message.seenAt != null ? Icons.done_all : Icons.done),
                  size: 15,
                  color: message.seenAt != null
                      ? Colors.blue
                      : Colors.grey.shade600,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _menu(BuildContext context, {required bool enabled}) {
    final hasText = message.body.trim().isNotEmpty;
    return SizedBox(
      width: 36,
      height: 32,
      child: PopupMenuButton<String>(
        enabled: enabled && hasText,
        padding: EdgeInsets.zero,
        icon: Icon(Icons.more_vert, color: Colors.grey.shade700, size: 20),
        shape:
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        onSelected: (v) {
          if (v == 'copy') {
            Clipboard.setData(ClipboardData(text: message.body));
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Message copied')),
            );
          }
        },
        itemBuilder: (_) => const [
          PopupMenuItem(
            value: 'copy',
            child: Row(
              children: [
                Icon(Icons.copy, size: 18),
                SizedBox(width: 10),
                Text('Copy'),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SenderAvatar extends StatelessWidget {
  final GroupChatMessage message;
  final double size;
  const _SenderAvatar({required this.message, this.size = 40});

  @override
  Widget build(BuildContext context) {
    final fallback = CircleAvatar(
      radius: size / 2,
      backgroundColor: message.isMine ? _kChatPrimary : Colors.grey.shade400,
      child: Text(
        message.senderInitials,
        style: TextStyle(
            color: Colors.white,
            fontSize: size * 0.36,
            fontWeight: FontWeight.bold),
      ),
    );
    final url = message.senderPhotoUrl;
    if (url == null) return fallback;
    return ClipOval(
      child: Image.network(
        url,
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => fallback,
        loadingBuilder: (_, child, p) => p == null ? child : fallback,
      ),
    );
  }
}

class _AttachmentView extends StatelessWidget {
  final GroupChatMessage message;
  const _AttachmentView({required this.message});

  bool get _isLocal {
    final u = message.attachmentUrl ?? '';
    return u.isNotEmpty && !u.startsWith('http://') && !u.startsWith('https://');
  }

  @override
  Widget build(BuildContext context) {
    final url = message.attachmentUrl!;

    if (message.isImage) {
      final child = _isLocal
          ? Image.file(
        File(url),
        width: double.infinity,
        height: 200,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => _brokenImage(),
      )
          : Image.network(
        url,
        width: double.infinity,
        height: 200,
        fit: BoxFit.cover,
        loadingBuilder: (_, child, p) => p == null
            ? child
            : Container(
          width: double.infinity,
          height: 200,
          color: Colors.grey.shade200,
          alignment: Alignment.center,
          child: const CircularProgressIndicator(
              strokeWidth: 2, color: _kChatPrimary),
        ),
        errorBuilder: (_, __, ___) => _brokenImage(),
      );

      return GestureDetector(
        onTap: _isLocal
            ? null
            : () => Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => _FullImageView(url: url),
        )),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: child,
        ),
      );
    }

    // Non-image file
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          const Icon(Icons.insert_drive_file, color: _kChatPrimary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message.attachmentName.isEmpty
                  ? 'Attachment'
                  : message.attachmentName,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 14),
            ),
          ),
        ],
      ),
    );
  }

  Widget _brokenImage() => Container(
    width: double.infinity,
    height: 120,
    color: Colors.grey.shade200,
    alignment: Alignment.center,
    child: const Icon(Icons.broken_image, color: Colors.grey),
  );
}

class _FullImageView extends StatelessWidget {
  final String url;
  const _FullImageView({required this.url});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
      ),
      body: Center(
        child: InteractiveViewer(
          child: Image.network(url, fit: BoxFit.contain),
        ),
      ),
    );
  }
}

/// Group photo in the AppBar, or a white circle with a group icon.
class _ChatGroupAvatar extends StatelessWidget {
  final String name;
  final String? imageUrl;
  const _ChatGroupAvatar({required this.name, this.imageUrl});

  @override
  Widget build(BuildContext context) {
    const size = 38.0;
    final fallback = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: const BoxDecoration(
        color: Colors.white,
        shape: BoxShape.circle,
      ),
      child: const Icon(Icons.groups, color: _kChatPrimary, size: 22),
    );
    final url = imageUrl;
    if (url == null || url.isEmpty) return fallback;
    return ClipOval(
      child: Image.network(
        url,
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => fallback,
        loadingBuilder: (_, child, p) => p == null ? child : fallback,
      ),
    );
  }
}

/// Empty / error state view
class _ChatStateView extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final String? actionText;
  final VoidCallback? onAction;

  const _ChatStateView({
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
              child: Icon(icon, size: 44, color: _kChatPrimary),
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
                  backgroundColor: _kChatPrimary,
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