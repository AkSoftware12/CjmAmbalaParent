// admin_group_chat_screen.dart
//
// Admin / staff side group chat.
// API: GET https://softcjm.cjmambala.co.in/api/group/message/chat/{groupId}?page=N
//
// pubspec.yaml dependencies:
//   http: ^1.2.0
//   shared_preferences: ^2.2.0
//   url_launcher: ^6.2.0
//   file_picker: (same version as the compose tab)
//
// Usage:
//   Navigator.push(context, MaterialPageRoute(
//     builder: (_) => const AdminGroupChatScreen(groupId: 1, groupName: 'Group LKG-UKG'),
//   ));

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

// Adjust this path to wherever group_message_api.dart lives.
// It provides the shared 'teachertoken' auth, ApiRoutes.baseUrl and errors.
import 'group_message_api.dart';
// Existing report screen: lib/TecaherUi/UI/AdminSmsGroupScreen/
import 'sms_message_report_screen.dart';

const Color _kAdminChatPrimary = Color(0xFFB71C1C);
const Color _kAdminChatMineBubble = Color(0xFFEEEEEE); // light grey
const Color _kAdminChatBg = Color(0xFFF4F1EE);

/* ============================================================
 *  HELPERS
 * ============================================================ */

int _aInt(dynamic v, [int fallback = 0]) {
  if (v is int) return v;
  if (v is num) return v.toInt();
  return int.tryParse(v?.toString() ?? '') ?? fallback;
}

/// null, "", and 0 all mean "no parent".
int? _aNullableInt(dynamic v) {
  final n = v is num ? v.toInt() : int.tryParse(v?.toString() ?? '');
  return (n == null || n == 0) ? null : n;
}

String? _aStr(dynamic v) {
  if (v == null) return null;
  final s = v.toString().trim();
  return s.isEmpty || s.toLowerCase() == 'null' ? null : s;
}

bool _aBool(dynamic v) {
  if (v is bool) return v;
  if (v is num) return v != 0;
  final s = v?.toString().toLowerCase();
  return s == 'true' || s == '1';
}

DateTime? _aDate(dynamic v) {
  final s = _aStr(v);
  // toLocal(): server UTC ("...Z") -> device time (IST), else times are 5:30 off.
  return s == null
      ? null
      : DateTime.tryParse(s.replaceFirst(' ', 'T'))?.toLocal();
}

/* ============================================================
 *  MODELS
 * ============================================================ */

/// Poora response: status, message, group_id, group_name, data[], meta
class AdminGroupChatResponse {
  final String status;
  final String message;
  final int groupId;
  final String groupName;
  final List<AdminGroupMessage> data;
  final AdminChatMeta meta;

  const AdminGroupChatResponse({
    required this.status,
    required this.message,
    required this.groupId,
    required this.groupName,
    required this.data,
    required this.meta,
  });

  bool get isSuccess => status.toLowerCase() == 'success';

  factory AdminGroupChatResponse.fromJson(Map<String, dynamic> json) {
    final list = json['data'] is List ? json['data'] as List : const [];
    return AdminGroupChatResponse(
      status: _aStr(json['status']) ?? '',
      message: _aStr(json['message']) ?? '',
      groupId: _aInt(json['group_id']),
      groupName: _aStr(json['group_name']) ?? '',
      data: list
          .whereType<Map>()
          .map((e) => AdminGroupMessage.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      meta: json['meta'] is Map
          ? AdminChatMeta.fromJson(Map<String, dynamic>.from(json['meta']))
          : const AdminChatMeta(),
    );
  }

  Map<String, dynamic> toJson() => {
    'status': status,
    'message': message,
    'group_id': groupId,
    'group_name': groupName,
    'data': data.map((e) => e.toJson()).toList(),
    'meta': meta.toJson(),
  };
}

class AdminChatMeta {
  final int currentPage;
  final int perPage;
  final int total;
  final int lastPage;

  const AdminChatMeta({
    this.currentPage = 1,
    this.perPage = 50,
    this.total = 0,
    this.lastPage = 1,
  });

  bool get hasMore => currentPage < lastPage;

  factory AdminChatMeta.fromJson(Map<String, dynamic> json) => AdminChatMeta(
    currentPage: _aInt(json['current_page'], 1),
    perPage: _aInt(json['per_page'], 50),
    total: _aInt(json['total']),
    lastPage: _aInt(json['last_page'], 1),
  );

  Map<String, dynamic> toJson() => {
    'current_page': currentPage,
    'per_page': perPage,
    'total': total,
    'last_page': lastPage,
  };
}

enum AdminAttachmentKind { none, image, pdf, file }

/// Ek message (staff ya student, dono ka)
class AdminGroupMessage {
  final int id;
  final int groupId;
  final int? parentId;
  final String? title;
  final String? body;
  final String? attachment;
  final String? attachmentUrl;
  final String? attachmentType; // image / pdf / file
  final String senderType; // user (staff) / student
  final int senderId;
  final String senderName;
  final String? admissionNo;
  final String? className; // JSON key: "class"
  final String? senderPhotoUrl;
  final bool isMine;
  final DateTime? seenAt;
  final DateTime? createdAt;

  const AdminGroupMessage({
    required this.id,
    required this.groupId,
    this.parentId,
    this.title,
    this.body,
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

  bool get isStudent => senderType.toLowerCase() == 'student';
  bool get isStaff => !isStudent;
  bool get isReply => parentId != null;
  bool get isSeen => seenAt != null;
  bool get hasTitle => title != null;
  bool get hasBody => body != null;
  bool get hasAttachment => attachmentUrl != null;

  AdminAttachmentKind get attachmentKind {
    if (!hasAttachment) return AdminAttachmentKind.none;
    final t = (attachmentType ?? '').toLowerCase();
    // Use only the path so "photo.jpg?token=..." is still detected.
    final url = (Uri.tryParse(attachmentUrl!)?.path ?? attachmentUrl!)
        .toLowerCase();
    if (t == 'image' || RegExp(r'\.(jpe?g|png|gif|webp)$').hasMatch(url)) {
      return AdminAttachmentKind.image;
    }
    if (t == 'pdf' || url.endsWith('.pdf')) return AdminAttachmentKind.pdf;
    return AdminAttachmentKind.file;
  }

  /// "LAIQA GARG • UKG - A" (student) ya sirf naam (staff)
  String get senderSubtitle =>
      isStudent && className != null ? '$senderName • $className' : senderName;

  String get initials {
    final parts = senderName
        .replaceAll(RegExp(r'^(Sr\.|Mr\.|Mrs\.|Ms\.|Dr\.)\s*', caseSensitive: false), '')
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return (parts.first[0] + parts.last[0]).toUpperCase();
  }

  /// Reply preview ke liye chhota text
  String get previewText {
    if (hasBody) return body!;
    switch (attachmentKind) {
      case AdminAttachmentKind.image:
        return '📷 Photo';
      case AdminAttachmentKind.pdf:
        return '📄 PDF';
      case AdminAttachmentKind.file:
        return '📎 File';
      case AdminAttachmentKind.none:
        return title ?? '';
    }
  }

  factory AdminGroupMessage.fromJson(Map<String, dynamic> json) =>
      AdminGroupMessage(
        id: _aInt(json['id']),
        groupId: _aInt(json['group_id']),
        parentId: _aNullableInt(json['parent_id']),
        title: _aStr(json['title']),
        body: _aStr(json['body']),
        attachment: _aStr(json['attachment']),
        attachmentUrl: _aStr(json['attachment_url']),
        attachmentType: _aStr(json['attachment_type']),
        senderType: _aStr(json['sender_type']) ?? '',
        senderId: _aInt(json['sender_id']),
        senderName: _aStr(json['sender_name']) ?? '',
        // API key "adm_no" (int, e.g. 3531); "admission_no" as fallback.
        admissionNo: _aStr(json['adm_no'] ?? json['admission_no']),
        className: _aStr(json['class']),
        senderPhotoUrl: _aStr(json['sender_photo_url']),
        isMine: _aBool(json['is_mine']),
        seenAt: _aDate(json['seen_at']),
        createdAt: _aDate(json['created_at']),
      );

  Map<String, dynamic> toJson() => {
    'id': id,
    'group_id': groupId,
    'parent_id': parentId,
    'title': title,
    'body': body,
    'attachment': attachment,
    'attachment_url': attachmentUrl,
    'attachment_type': attachmentType,
    'sender_type': senderType,
    'sender_id': senderId,
    'sender_name': senderName,
    'adm_no': admissionNo,
    'class': className,
    'sender_photo_url': senderPhotoUrl,
    'is_mine': isMine,
    'seen_at': seenAt?.toIso8601String(),
    'created_at': createdAt?.toIso8601String(),
  };
}

/* ============================================================
 *  API
 * ============================================================ */

class AdminGroupChatApi {
  /// Same token, base URL and error handling as the rest of GroupMessageApi.
  /// Throws GroupMessageException (its toString() is the plain message).
  static Future<AdminGroupChatResponse> fetchChat(int groupId,
      {int page = 1}) async {
    final json = await GroupMessageApi.chat(groupId, page: page);
    return AdminGroupChatResponse.fromJson(json);
  }
}

/* ============================================================
 *  SCREEN
 * ============================================================ */

class AdminGroupChatScreen extends StatefulWidget {
  final int groupId;
  final String? groupName;

  const AdminGroupChatScreen({
    super.key,
    required this.groupId,
    this.groupName,
  });

  @override
  State<AdminGroupChatScreen> createState() => _AdminGroupChatScreenState();
}

class _AdminGroupChatScreenState extends State<AdminGroupChatScreen> {
  final ScrollController _scroll = ScrollController();

  /// Sabse naya pehle (API ki order). ListView reverse: true hai,
  /// isliye naya message neeche dikhta hai.
  final List<AdminGroupMessage> _messages = [];
  final Map<int, AdminGroupMessage> _byId = {};

  String? _groupName;
  AdminChatMeta _meta = const AdminChatMeta();
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _groupName = widget.groupName;
    _scroll.addListener(_onScroll);
    _load();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    // reverse list: maxScrollExtent = sabse purana (upar)
    if (_scroll.position.pixels >= _scroll.position.maxScrollExtent - 200) {
      _loadMore();
    }
  }

  Future<void> _load({bool showLoader = true}) async {
    if (showLoader) setState(() => _loading = true);
    try {
      final res = await AdminGroupChatApi.fetchChat(widget.groupId);
      if (!mounted) return;
      setState(() {
        _messages
          ..clear()
          ..addAll(res.data);
        _byId
          ..clear()
          ..addEntries(res.data.map((m) => MapEntry(m.id, m)));
        _meta = res.meta;
        if (res.groupName.isNotEmpty) _groupName = res.groupName;
        _error = null;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      final msg = e.toString().replaceFirst('Exception: ', '');
      // Pull-to-refresh failed but we already have messages: keep them.
      if (!showLoader && _messages.isNotEmpty) {
        setState(() => _loading = false);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(msg)));
        return;
      }
      setState(() {
        _error = msg;
        _loading = false;
      });
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || _loading || !_meta.hasMore) return;
    setState(() => _loadingMore = true);
    try {
      final res = await AdminGroupChatApi.fetchChat(widget.groupId,
          page: _meta.currentPage + 1);
      if (!mounted) return;
      setState(() {
        for (final m in res.data) {
          if (_byId.containsKey(m.id)) continue;
          _byId[m.id] = m;
          _messages.add(m);
        }
        _meta = res.meta;
        _loadingMore = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadingMore = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    }
  }

  /* ---------------- UI ---------------- */

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _kAdminChatBg,
      appBar: AppBar(
        backgroundColor: _kAdminChatPrimary,
        foregroundColor: Colors.white,
        titleSpacing: 0,
        title: Row(
          children: [
            CircleAvatar(
              radius: 18,
              backgroundColor: Colors.white,
              child: Icon(Icons.groups, color: _kAdminChatPrimary),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _groupName ?? 'Group Chat',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                  ),
                  if (!_loading && _error == null)
                    Text(
                      '${_meta.total} messages',
                      style: const TextStyle(fontSize: 12, color: Colors.white70),
                    ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _loading ? null : () => _load(),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(child: _buildBody()),
          _ChatComposer(groupId: widget.groupId, onSent: _onSent),
        ],
      ),
    );
  }

  /// After a send: reload page 1 and jump to the newest message.
  Future<void> _onSent() async {
    await _load(showLoader: false);
    if (mounted && _scroll.hasClients) {
      _scroll.animateTo(0,
          duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
    }
  }

  Widget _buildBody() {
    if (_loading) {
      return const Center(
        child: CircularProgressIndicator(color: _kAdminChatPrimary),
      );
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline, size: 48, color: Colors.grey),
              const SizedBox(height: 12),
              Text(_error!, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: _kAdminChatPrimary,
                  foregroundColor: Colors.white,
                ),
                onPressed: () => _load(),
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }
    if (_messages.isEmpty) {
      return RefreshIndicator(
        color: _kAdminChatPrimary,
        onRefresh: () => _load(showLoader: false),
        child: ListView(
          children: const [
            SizedBox(height: 200),
            Icon(Icons.chat_bubble_outline, size: 48, color: Colors.grey),
            SizedBox(height: 12),
            Center(child: Text('Abhi koi message nahi hai')),
          ],
        ),
      );
    }

    return RefreshIndicator(
      color: _kAdminChatPrimary,
      onRefresh: () => _load(showLoader: false),
      child: ListView.builder(
        controller: _scroll,
        reverse: true,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 16),
        itemCount: _messages.length + (_loadingMore ? 1 : 0),
        itemBuilder: (context, i) {
          if (i == _messages.length) {
            return const Padding(
              padding: EdgeInsets.all(12),
              child: Center(
                child: SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                      strokeWidth: 2, color: _kAdminChatPrimary),
                ),
              ),
            );
          }
          final msg = _messages[i];
          // reverse list mein i+1 = usse purana message (upar wala)
          final older = i + 1 < _messages.length ? _messages[i + 1] : null;
          final showDate = older == null || !_sameDay(older.createdAt, msg.createdAt);
          // Har message par sender ki photo + naam dikhao.
          const showSender = true;

          return Column(
            children: [
              if (showDate) _DateChip(date: msg.createdAt),
              _AdminMessageBubble(
                message: msg,
                parent: msg.parentId == null ? null : _byId[msg.parentId],
                showSender: showSender,
                onOpenAttachment: _openAttachment,
                // 3-dot menu only on my own messages
                onReport: msg.isMine ? () => _openReport(msg) : null,
                onDelete: msg.isMine ? () => _confirmDelete(msg) : null,
              ),
            ],
          );
        },
      ),
    );
  }

  /* ---------------- 3-DOT MENU: REPORT / DELETE ---------------- */

  void _openReport(AdminGroupMessage msg) {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => SmsMessageReportScreen(messageId: msg.id),
    ));
  }

  Future<void> _confirmDelete(AdminGroupMessage msg) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete message?'),
        content: const Text(
            'This message will be deleted for everyone in the group.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    try {
      final serverMsg = await GroupMessageApi.deleteMessage(msg.id);
      if (!mounted) return;
      setState(() {
        _messages.removeWhere((m) => m.id == msg.id);
        _byId.remove(msg.id);
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(serverMsg ?? 'Message deleted')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    }
  }

  static bool _sameDay(DateTime? a, DateTime? b) =>
      a != null &&
          b != null &&
          a.year == b.year &&
          a.month == b.month &&
          a.day == b.day;

  Future<void> _openAttachment(AdminGroupMessage msg) async {
    if (msg.attachmentKind == AdminAttachmentKind.image) {
      Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => _AdminImagePreview(
          url: msg.attachmentUrl!,
          title: msg.senderName,
        ),
      ));
      return;
    }
    final uri = Uri.parse(msg.attachmentUrl!);
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('File open nahi ho payi')),
      );
    }
  }
}

/* ============================================================
 *  WIDGETS
 * ============================================================ */

class _DateChip extends StatelessWidget {
  final DateTime? date;
  const _DateChip({this.date});

  static const _months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
  ];

  String _label() {
    if (date == null) return '';
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final d = DateTime(date!.year, date!.month, date!.day);
    final diff = today.difference(d).inDays;
    if (diff == 0) return 'Today';
    if (diff == 1) return 'Yesterday';
    return '${d.day} ${_months[d.month - 1]} ${d.year}';
  }

  @override
  Widget build(BuildContext context) {
    final label = _label();
    if (label.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 18, bottom: 6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 2)],
        ),
        child: Text(label,
            style: const TextStyle(fontSize: 12, color: Colors.black54)),
      ),
    );
  }
}

class _SenderAvatar extends StatelessWidget {
  final AdminGroupMessage message;
  const _SenderAvatar({required this.message});

  @override
  Widget build(BuildContext context) {
    final fallback = CircleAvatar(
      radius: 16,
      backgroundColor:
      message.isStudent ? Colors.indigo.shade100 : Colors.red.shade100,
      child: Text(
        message.initials,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.bold,
          color: message.isStudent ? Colors.indigo : _kAdminChatPrimary,
        ),
      ),
    );
    final avatar = message.senderPhotoUrl == null
        ? fallback
        : ClipOval(
      child: Image.network(
        message.senderPhotoUrl!,
        width: 32,
        height: 32,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => fallback,
        loadingBuilder: (_, child, p) => p == null ? child : fallback,
      ),
    );
    // Parent SizedBox(width: 42) width ko force karta tha, isliye photo
    // 42x32 ka oval ban jata tha. Align + fixed 32x32 se ab gol rahega.
    return SizedBox(width: 32, height: 32, child: avatar);
  }
}

class _AdminMessageBubble extends StatelessWidget {
  final AdminGroupMessage message;
  final AdminGroupMessage? parent;
  final bool showSender;
  final void Function(AdminGroupMessage) onOpenAttachment;
  final VoidCallback? onReport;
  final VoidCallback? onDelete;

  const _AdminMessageBubble({
    required this.message,
    required this.parent,
    required this.showSender,
    required this.onOpenAttachment,
    this.onReport,
    this.onDelete,
  });

  String _time(DateTime? d) {
    if (d == null) return '';
    final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
    final m = d.minute.toString().padLeft(2, '0');
    return '$h:$m ${d.hour < 12 ? 'AM' : 'PM'}';
  }

  @override
  Widget build(BuildContext context) {
    final mine = message.isMine;
    final maxW = MediaQuery.of(context).size.width * 0.75;

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        // Sender naam (sirf dusron ke messages par)
        if (!mine && showSender) ...[
          // Photo | naam
          //       | class • adm no  (ya "Staff")
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _SenderAvatar(message: message),
              const SizedBox(width: 8),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      message.senderName,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                        color: message.isStudent
                            ? Colors.indigo
                            : _kAdminChatPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    if (message.isStudent &&
                        (message.className != null ||
                            message.admissionNo != null))
                      _Tag(
                        text: [message.className, message.admissionNo]
                            .whereType<String>()
                            .join(' • '),
                      ),
                    if (message.isStaff) const _Tag(text: 'Staff'),
                  ],
                ),
              ),
            ],
          ),
          // Header aur message ke beech underline
          Divider(height: 14, thickness: 1, color: Colors.grey.shade300),
        ],

        // Reply preview
        if (message.isReply) _ReplyPreview(parent: parent),

        // Attachment
        if (message.hasAttachment)
          _AttachmentView(
            message: message,
            onTap: () => onOpenAttachment(message),
          ),

        // Body (title is not shown in chat). Old title-only messages
        // fall back to the title so the bubble is never empty.
        if (message.hasBody)
          SelectableText(message.body!, style: const TextStyle(fontSize: 14.5))
        else if (!message.hasAttachment && message.hasTitle)
          SelectableText(message.title!,
              style: const TextStyle(fontSize: 14.5)),

        // Time + seen
        const SizedBox(height: 4),
        Align(
          alignment: Alignment.bottomRight,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_time(message.createdAt),
                  style: const TextStyle(fontSize: 11, color: Colors.black45)),
              if (mine) ...[
                const SizedBox(width: 4),
                Icon(
                  message.isSeen ? Icons.done_all : Icons.done,
                  size: 15,
                  color: message.isSeen ? Colors.blue : Colors.black38,
                ),
              ],
            ],
          ),
        ),
      ],
    );

    final hasMenu = mine && (onReport != null || onDelete != null);

    final bubble = Container(
      constraints: BoxConstraints(maxWidth: maxW),
      // Gap between messages: bigger when the sender changes.
      margin: EdgeInsets.only(top: showSender ? 14 : 6, bottom: 2),
      // Less right padding when the ⋮ button sits inside.
      padding: EdgeInsets.fromLTRB(12, hasMenu ? 4 : 10, hasMenu ? 0 : 12, 8),
      decoration: BoxDecoration(
        color: mine ? _kAdminChatMineBubble : Colors.white,
        borderRadius: BorderRadius.only(
          topLeft: const Radius.circular(14),
          topRight: const Radius.circular(14),
          bottomLeft: Radius.circular(mine ? 14 : 4),
          bottomRight: Radius.circular(mine ? 4 : 14),
        ),
        boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 1.5)],
      ),
      child: hasMenu
          ? Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Flexible(
            child: Padding(
              padding: const EdgeInsets.only(top: 6),
              child: content,
            ),
          ),
          // ⋮ inside the bubble, top-right
          _MessageMenu(onReport: onReport, onDelete: onDelete),
        ],
      )
          : content,
    );

    if (mine) {
      // Keep my bubbles away from the left edge.
      return Padding(
        padding: const EdgeInsets.only(left: 48),
        child: Align(alignment: Alignment.centerRight, child: bubble),
      );
    }

    // Photo ab bubble ke andar naam ke saath hai, bahar alag column nahi.
    return Padding(
      padding: const EdgeInsets.only(right: 48),
      child: Align(alignment: Alignment.centerLeft, child: bubble),
    );
  }
}

/// ⋮ button; the menu opens right next to it.
class _MessageMenu extends StatelessWidget {
  final VoidCallback? onReport;
  final VoidCallback? onDelete;
  const _MessageMenu({this.onReport, this.onDelete});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 32,
      height: 32,
      child: PopupMenuButton<String>(
        tooltip: 'More',
        padding: EdgeInsets.zero,
        icon: const Icon(Icons.more_vert, size: 20, color: Colors.black45),
        position: PopupMenuPosition.under,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        onSelected: (v) {
          if (v == 'report') onReport?.call();
          if (v == 'delete') onDelete?.call();
        },
        itemBuilder: (_) => [
          if (onReport != null)
            const PopupMenuItem(
              value: 'report',
              height: 42,
              child: Row(
                children: [
                  Icon(Icons.bar_chart_rounded,
                      size: 20, color: _kAdminChatPrimary),
                  SizedBox(width: 10),
                  Text('Report'),
                ],
              ),
            ),
          if (onDelete != null)
            const PopupMenuItem(
              value: 'delete',
              height: 42,
              child: Row(
                children: [
                  Icon(Icons.delete_outline_rounded,
                      size: 20, color: Colors.red),
                  SizedBox(width: 10),
                  Text('Delete', style: TextStyle(color: Colors.red)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  final String text;
  const _Tag({required this.text});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
    decoration: BoxDecoration(
      color: Colors.grey.shade200,
      borderRadius: BorderRadius.circular(6),
    ),
    child: Text(text,
        style: const TextStyle(fontSize: 10, color: Colors.black54)),
  );
}

class _ReplyPreview extends StatelessWidget {
  final AdminGroupMessage? parent;
  const _ReplyPreview({this.parent});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.fromLTRB(8, 5, 8, 5),
      decoration: BoxDecoration(
        color: Colors.black.withOpacity(0.05),
        borderRadius: BorderRadius.circular(6),
        border: const Border(
          left: BorderSide(color: _kAdminChatPrimary, width: 3),
        ),
      ),
      child: parent == null
          ? const Text('Reply to a message',
          style: TextStyle(fontSize: 12, fontStyle: FontStyle.italic))
          : Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(parent!.isMine ? 'You' : parent!.senderName,
              style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: _kAdminChatPrimary)),
          Text(parent!.previewText,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, color: Colors.black54)),
        ],
      ),
    );
  }
}

class _AttachmentView extends StatelessWidget {
  final AdminGroupMessage message;
  final VoidCallback onTap;
  const _AttachmentView({required this.message, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final kind = message.attachmentKind;

    if (kind == AdminAttachmentKind.image) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: GestureDetector(
          onTap: onTap,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: Image.network(
              message.attachmentUrl!,
              width: 220,
              height: 220,
              fit: BoxFit.cover,
              loadingBuilder: (_, child, p) => p == null
                  ? child
                  : Container(
                width: 220,
                height: 220,
                color: Colors.black12,
                child: const Center(
                  child: CircularProgressIndicator(
                      strokeWidth: 2, color: _kAdminChatPrimary),
                ),
              ),
              errorBuilder: (_, __, ___) => Container(
                width: 220,
                height: 120,
                color: Colors.black12,
                child: const Icon(Icons.broken_image, color: Colors.black38),
              ),
            ),
          ),
        ),
      );
    }

    final isPdf = kind == AdminAttachmentKind.pdf;
    final name = message.attachment ?? message.attachmentUrl!.split('/').last;

    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: Colors.black.withOpacity(0.05),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                isPdf ? Icons.picture_as_pdf : Icons.insert_drive_file,
                color: isPdf ? Colors.red : Colors.blueGrey,
                size: 32,
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 13, fontWeight: FontWeight.w500)),
                    Text(
                      isPdf ? 'PDF • Tap to open' : 'File • Tap to open',
                      style: const TextStyle(fontSize: 11, color: Colors.black45),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              const Icon(Icons.open_in_new, size: 18, color: Colors.black45),
            ],
          ),
        ),
      ),
    );
  }
}

class _AdminImagePreview extends StatelessWidget {
  final String url;
  final String title;
  const _AdminImagePreview({required this.url, required this.title});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(title, style: const TextStyle(fontSize: 16)),
        actions: [
          IconButton(
            icon: const Icon(Icons.open_in_browser),
            onPressed: () => launchUrl(Uri.parse(url),
                mode: LaunchMode.externalApplication),
          ),
        ],
      ),
      body: Center(
        child: InteractiveViewer(
          minScale: 1,
          maxScale: 5,
          child: Image.network(
            url,
            fit: BoxFit.contain,
            errorBuilder: (_, __, ___) =>
            const Icon(Icons.broken_image, color: Colors.white54, size: 64),
          ),
        ),
      ),
    );
  }
}
/* ============================================================
 *  COMPOSER (send message + attachment)
 *  Uses GroupMessageApi.send -> POST /group/message/send
 *  (multipart: group_id, title, body, attachment)
 * ============================================================ */

class _ChatComposer extends StatefulWidget {
  final int groupId;
  final Future<void> Function() onSent;
  const _ChatComposer({required this.groupId, required this.onSent});

  @override
  State<_ChatComposer> createState() => _ChatComposerState();
}

class _ChatComposerState extends State<_ChatComposer> {
  final _msgCtrl = TextEditingController();
  PlatformFile? _attachment;
  bool _sending = false;

  @override
  void dispose() {
    _msgCtrl.dispose();
    super.dispose();
  }

  /// Text only, file only, or both.
  bool get _canSend =>
      !_sending && (_msgCtrl.text.trim().isNotEmpty || _attachment != null);

  void _toast(String msg) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(msg)));

  Future<void> _pick() async {
    try {
      final res = await FilePicker.platform.pickFiles(type: FileType.any);
      final file = res?.files.single;
      if (file == null || !mounted) return;
      if (file.path == null) {
        _toast('Could not read this file');
        return;
      }
      setState(() => _attachment = file);
    } catch (_) {
      if (mounted) _toast('Could not open files');
    }
  }

  Future<void> _send() async {
    final body = _msgCtrl.text.trim();
    if (body.isEmpty && _attachment == null) {
      _toast('Write a message or attach a file');
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() => _sending = true);
    try {
      // No title in chat. Empty body is not sent at all.
      await GroupMessageApi.send(
        groupId: '${widget.groupId}',
        body: body,
        attachmentPath: _attachment?.path, // sent as field `attachment`
      );
      if (!mounted) return;
      _msgCtrl.clear();
      setState(() => _attachment = null);
      await widget.onSent();
    } catch (e) {
      if (mounted) _toast(e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  IconData _fileIcon(String ext) {
    if (const ['jpg', 'jpeg', 'png', 'gif', 'webp', 'heic'].contains(ext)) {
      return Icons.image_rounded;
    }
    if (ext == 'pdf') return Icons.picture_as_pdf_rounded;
    return Icons.insert_drive_file_rounded;
  }

  @override
  Widget build(BuildContext context) {
    final f = _attachment;
    return Material(
      color: Colors.white,
      elevation: 6,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 10, 10, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Selected attachment preview
              if (f != null)
                Container(
                  margin: const EdgeInsets.fromLTRB(6, 2, 6, 6),
                  padding: const EdgeInsets.fromLTRB(10, 6, 2, 6),
                  decoration: BoxDecoration(
                    color: Colors.grey.shade100,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      Icon(_fileIcon((f.extension ?? '').toLowerCase()),
                          color: _kAdminChatPrimary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(f.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 13)),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.close, size: 18),
                        onPressed: _sending
                            ? null
                            : () => setState(() => _attachment = null),
                      ),
                    ],
                  ),
                ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  IconButton(
                    tooltip: 'Attach',
                    icon: const Icon(Icons.attach_file_rounded,
                        color: Colors.black54),
                    onPressed: _sending ? null : _pick,
                  ),
                  Expanded(
                    child: Container(
                      decoration: BoxDecoration(
                        color: Colors.grey.shade100,
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: TextField(
                        controller: _msgCtrl,
                        enabled: !_sending,
                        minLines: 1,
                        maxLines: 5,
                        textCapitalization: TextCapitalization.sentences,
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                          isDense: true,
                          hintText: 'Type a message',
                          border: InputBorder.none,
                          contentPadding: EdgeInsets.fromLTRB(14, 12, 14, 12),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: Material(
                      color: _canSend || _sending
                          ? _kAdminChatPrimary
                          : Colors.grey.shade400,
                      shape: const CircleBorder(),
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: _canSend ? _send : null,
                        child: SizedBox(
                          width: 46,
                          height: 46,
                          child: Center(
                            child: _sending
                                ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2, color: Colors.white),
                            )
                                : const Icon(Icons.send_rounded,
                                color: Colors.white, size: 20),
                          ),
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
  }
}