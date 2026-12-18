import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../../constants.dart';

/// ---------------- PARSE HELPERS ----------------
int _int(dynamic v) =>
    v is int ? v : (v is num ? v.toInt() : int.tryParse('${v ?? ''}') ?? 0);

String _str(dynamic v) => v == null ? '' : '$v';

String? _strOrNull(dynamic v) {
  final s = v?.toString().trim();
  return (s == null || s.isEmpty || s == 'null') ? null : s;
}

bool _bool(dynamic v) => v == true || v == 1 || v == '1' || v == 'true';

DateTime? _date(dynamic v) {
  final s = _strOrNull(v);
  // Laravel sends "...Z" (UTC). Convert so IST times show correctly.
  return s == null ? null : DateTime.tryParse(s)?.toLocal();
}

Map<String, dynamic> _map(dynamic v) =>
    v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};

List<Map<String, dynamic>> _list(dynamic v) => v is List
    ? v.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
    : <Map<String, dynamic>>[];

/// ---------------- MODELS ----------------

/// One message sent to a group.
/// Built from `send`, `report` (list rows) and `report/{id}` (detail).
class GroupMessage {
  final int id;
  final int groupId;
  final String groupName;
  final String title;
  final String body;
  final String? attachmentUrl;
  final String? attachmentType;
  final String senderName;
  final String? senderPhotoUrl;
  final bool isMine;
  final DateTime? createdAt;
  final DateTime? lastReplyAt;
  final int receiversCount;
  final int repliesCount;
  final int respondedCount;
  final int pendingCount;
  final int unreadReplies;

  const GroupMessage({
    required this.id,
    required this.groupId,
    required this.groupName,
    required this.title,
    required this.body,
    this.attachmentUrl,
    this.attachmentType,
    required this.senderName,
    this.senderPhotoUrl,
    this.isMine = false,
    this.createdAt,
    this.lastReplyAt,
    this.receiversCount = 0,
    this.repliesCount = 0,
    this.respondedCount = 0,
    this.pendingCount = 0,
    this.unreadReplies = 0,
  });

  factory GroupMessage.fromJson(Map<String, dynamic> j) {
    final receivers = _int(j['receivers_count']);
    final responded = _int(j['responded_count']);
    return GroupMessage(
      id: _int(j['id']),
      groupId: _int(j['group_id']),
      groupName: _str(j['group_name']),
      title: _str(j['title']),
      body: _str(j['body']),
      attachmentUrl: _strOrNull(j['attachment_url']),
      attachmentType: _strOrNull(j['attachment_type']),
      senderName: _str(j['sender_name']),
      senderPhotoUrl: _strOrNull(j['sender_photo_url']),
      isMine: _bool(j['is_mine']),
      createdAt: _date(j['created_at']),
      lastReplyAt: _date(j['last_reply_at']),
      receiversCount: receivers,
      repliesCount: _int(j['replies_count']),
      respondedCount: responded,
      pendingCount: j['pending_count'] != null
          ? _int(j['pending_count'])
          : (receivers - responded).clamp(0, receivers),
      unreadReplies: _int(j['unread_replies']),
    );
  }

  /// 0.0 – 1.0
  double get responseRate =>
      receiversCount == 0 ? 0 : (respondedCount / receiversCount).clamp(0, 1);
}

/// `summary` block of `GET /group/message/report`.
class MessageReportSummary {
  final int messages;
  final int answeredMessages;
  final int totalReceivers;
  final int totalReplies;
  final int respondedReceivers;
  final int pendingReceivers;
  final int unreadReplies;

  const MessageReportSummary({
    this.messages = 0,
    this.answeredMessages = 0,
    this.totalReceivers = 0,
    this.totalReplies = 0,
    this.respondedReceivers = 0,
    this.pendingReceivers = 0,
    this.unreadReplies = 0,
  });

  static const empty = MessageReportSummary();

  factory MessageReportSummary.fromJson(Map<String, dynamic> j) =>
      MessageReportSummary(
        messages: _int(j['messages']),
        answeredMessages: _int(j['answered_messages']),
        totalReceivers: _int(j['total_receivers']),
        totalReplies: _int(j['total_replies']),
        respondedReceivers: _int(j['responded_receivers']),
        pendingReceivers: _int(j['pending_receivers']),
        unreadReplies: _int(j['unread_replies']),
      );

  /// 0.0 – 1.0
  double get responseRate => totalReceivers == 0
      ? 0
      : (respondedReceivers / totalReceivers).clamp(0, 1);
}

class PageMeta {
  final int currentPage;
  final int lastPage;
  final int perPage;
  final int total;

  const PageMeta({
    this.currentPage = 1,
    this.lastPage = 1,
    this.perPage = 20,
    this.total = 0,
  });

  factory PageMeta.fromJson(Map<String, dynamic> j) => PageMeta(
    currentPage: _int(j['current_page']).clamp(1, 1 << 30),
    lastPage: _int(j['last_page']).clamp(1, 1 << 30),
    perPage: j['per_page'] != null ? _int(j['per_page']) : 20,
    total: _int(j['total']),
  );

  bool get hasMore => currentPage < lastPage;
}

class MessageReportPage {
  final MessageReportSummary summary;
  final List<GroupMessage> messages;
  final PageMeta meta;

  const MessageReportPage({
    required this.summary,
    required this.messages,
    required this.meta,
  });

  factory MessageReportPage.fromJson(Map<String, dynamic> j) =>
      MessageReportPage(
        summary: MessageReportSummary.fromJson(_map(j['summary'])),
        messages: _list(j['data']).map(GroupMessage.fromJson).toList(),
        meta: PageMeta.fromJson(_map(j['meta'])),
      );
}

/// One student row in `GET /group/message/report/{id}`.
class MessageReceipt {
  final int studentId;
  final String admissionNo;
  final String name;
  final String className;
  final String? photoUrl;
  final bool responded;
  final int repliesCount;
  final int unreadReplies;
  final DateTime? lastReplyAt;

  const MessageReceipt({
    required this.studentId,
    required this.admissionNo,
    required this.name,
    required this.className,
    this.photoUrl,
    this.responded = false,
    this.repliesCount = 0,
    this.unreadReplies = 0,
    this.lastReplyAt,
  });

  factory MessageReceipt.fromJson(Map<String, dynamic> j) => MessageReceipt(
    studentId: _int(j['student_id']),
    admissionNo: _str(j['adm_no']),
    name: _str(j['student_name']),
    className: _str(j['class']),
    photoUrl: _strOrNull(j['student_photo_url']),
    responded: _bool(j['responded']),
    repliesCount: _int(j['replies_count']),
    unreadReplies: _int(j['unread_replies']),
    lastReplyAt: _date(j['last_reply_at']),
  );
}

class MessageDetail {
  final GroupMessage message;
  final List<MessageReceipt> students;
  final PageMeta meta;

  const MessageDetail({
    required this.message,
    required this.students,
    required this.meta,
  });

  factory MessageDetail.fromJson(Map<String, dynamic> j) {
    // The per-message counts live in `summary`, so merge them into `data`.
    final summary = _map(j['summary']);
    final merged = {
      ..._map(j['data']),
      // Only override keys the summary actually has, so values already in
      // `data` are not wiped to null/0.
      for (final k in const [
        'receivers_count',
        'replies_count',
        'responded_count',
        'pending_count',
        'unread_replies',
      ])
        if (summary[k] != null) k: summary[k],
    };
    return MessageDetail(
      message: GroupMessage.fromJson(merged),
      students: _list(j['students']).map(MessageReceipt.fromJson).toList(),
      meta: PageMeta.fromJson(_map(j['meta'])),
    );
  }
}

/// One student row in `GET /group/members/{groupId}`.
class GroupMember {
  final int id;
  final String studentId;
  final String name;
  final int classSectionId;
  final String className;
  final String? imageUrl;

  const GroupMember({
    required this.id,
    required this.studentId,
    required this.name,
    this.classSectionId = 0,
    this.className = '',
    this.imageUrl,
  });

  factory GroupMember.fromJson(Map<String, dynamic> j) => GroupMember(
    id: _int(j['id']),
    studentId: _str(j['adm_no']),
    name: _str(j['student_name']).trim(),
    classSectionId: _int(j['class_section_id']),
    className: _str(j['class']).trim(),
    imageUrl: _strOrNull(j['student_photo_url']),
  );
}

/// Response of `GET /group/members/{groupId}`.
class GroupMembersResult {
  final int groupId;
  final String groupName;
  final int total;
  final List<GroupMember> members;

  const GroupMembersResult({
    required this.groupId,
    required this.groupName,
    required this.total,
    required this.members,
  });

  factory GroupMembersResult.fromJson(Map<String, dynamic> j) {
    final members = _list(j['members']).map(GroupMember.fromJson).toList();
    return GroupMembersResult(
      groupId: _int(j['group_id']),
      groupName: _str(j['group_name']),
      total: j['total'] != null ? _int(j['total']) : members.length,
      members: members,
    );
  }
}

/// One conversation row in `GET /group/message/inbox`
/// (a student's replies to one group message).
class InboxConversation {
  final String conversationKey;
  final int groupMessageId;
  final int groupId;
  final String groupName;
  final String? groupImageUrl;
  final String messageTitle;
  final String messageBody;
  final DateTime? messageSentAt;
  final int studentId;
  final String studentName;
  final String admissionNo;
  final String className;
  final String? studentPhotoUrl;
  final int lastReplyId;
  final String lastReply;
  final String? lastReplyAttachmentUrl;
  final String? lastReplyAttachmentType;
  final DateTime? lastReplyAt;
  final bool isUnread;
  final int repliesCount;
  final int unreadCount;

  const InboxConversation({
    required this.conversationKey,
    required this.groupMessageId,
    required this.groupId,
    required this.groupName,
    this.groupImageUrl,
    required this.messageTitle,
    required this.messageBody,
    this.messageSentAt,
    required this.studentId,
    required this.studentName,
    required this.admissionNo,
    required this.className,
    this.studentPhotoUrl,
    this.lastReplyId = 0,
    this.lastReply = '',
    this.lastReplyAttachmentUrl,
    this.lastReplyAttachmentType,
    this.lastReplyAt,
    this.isUnread = false,
    this.repliesCount = 0,
    this.unreadCount = 0,
  });

  factory InboxConversation.fromJson(Map<String, dynamic> j) {
    final unread = _int(j['unread_count']);
    return InboxConversation(
      conversationKey: _str(j['conversation_key']),
      groupMessageId: _int(j['group_message_id']),
      groupId: _int(j['group_id']),
      groupName: _str(j['group_name']),
      groupImageUrl: _strOrNull(j['group_image_url']),
      messageTitle: _str(j['message_title']),
      messageBody: _str(j['message_body']),
      messageSentAt: _date(j['message_sent_at']),
      studentId: _int(j['student_id']),
      studentName: _str(j['student_name']).trim(),
      admissionNo: _str(j['adm_no']),
      className: _str(j['class']).trim(),
      studentPhotoUrl: _strOrNull(j['student_photo_url']),
      lastReplyId: _int(j['last_reply_id']),
      lastReply: _str(j['last_reply']).trim(),
      lastReplyAttachmentUrl: _strOrNull(j['last_reply_attachment_url']),
      lastReplyAttachmentType: _strOrNull(j['last_reply_attachment_type']),
      lastReplyAt: _date(j['last_reply_at']),
      isUnread: _bool(j['is_unread']) || unread > 0,
      repliesCount: _int(j['replies_count']),
      unreadCount: unread,
    );
  }

  bool get hasAttachment => lastReplyAttachmentUrl != null;

  /// "UKG - A" -> "UKG (A)"
  String get displayClass {
    final parts = className.split('-').map((e) => e.trim()).toList();
    if (parts.length == 2 && parts[0].isNotEmpty && parts[1].isNotEmpty) {
      return '${parts[0]} (${parts[1]})';
    }
    return className;
  }

  /// First non-empty line of the last reply, for the list preview.
  String get previewText => lastReply
      .split('\n')
      .map((e) => e.trim())
      .firstWhere((e) => e.isNotEmpty, orElse: () => '');
}

/// Response of `GET /group/message/inbox`.
class InboxPage {
  final int unreadTotal;
  final List<InboxConversation> items;
  final PageMeta meta;

  const InboxPage({
    required this.unreadTotal,
    required this.items,
    required this.meta,
  });

  factory InboxPage.fromJson(Map<String, dynamic> j) => InboxPage(
    unreadTotal: _int(j['unread_total']),
    items: _list(j['data']).map(InboxConversation.fromJson).toList(),
    meta: PageMeta.fromJson(_map(j['meta'])),
  );
}

class GroupMessageException implements Exception {
  final String message;
  final int? statusCode;
  const GroupMessageException(this.message, [this.statusCode]);

  @override
  String toString() => message;
}

/// ---------------- API ----------------
class GroupMessageApi {
  GroupMessageApi._();

  static const String baseUrl = ApiRoutes.baseUrl;
  static const Duration _timeout = Duration(seconds: 30);

  /// Same token SmsGroupApi uses (SharedPreferences key: 'teachertoken').
  static Future<Map<String, String>> _headers() async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('teachertoken') ?? '';
    if (token.isEmpty) {
      throw const GroupMessageException(
          'Session expired. Please log in again.', 401);
    }
    return {
      'Accept': 'application/json',
      'Authorization': 'Bearer $token',
    };
  }

  /// GET /group/members/{groupId}
  static Future<GroupMembersResult> members(String groupId) async {
    final res = await http
        .get(Uri.parse('$baseUrl/group/members/$groupId'),
        headers: await _headers())
        .timeout(_timeout);
    return GroupMembersResult.fromJson(_decode(res));
  }

  /// POST /group/message/send
  /// Returns the server's success message.
  static Future<String?> send({
    required String groupId,
    String title = '',
    String body = '',
    String? attachmentPath,
  }) async {
    final req = http.MultipartRequest(
        'POST', Uri.parse('$baseUrl/group/message/send'))
      ..headers.addAll(await _headers())
      ..fields['group_id'] = groupId;
    // Empty title/body are left out, so an attachment-only message works.
    if (title.trim().isNotEmpty) req.fields['title'] = title.trim();
    if (body.trim().isNotEmpty) req.fields['body'] = body.trim();
    if (attachmentPath != null && attachmentPath.isNotEmpty) {
      req.files
          .add(await http.MultipartFile.fromPath('attachment', attachmentPath));
    }
    final streamed = await req.send().timeout(_timeout);
    final res = await http.Response.fromStream(streamed);
    return _strOrNull(_decode(res)['message']);
  }

  /// POST /group/message/delete/{id}
  /// Returns the server's success message.
  static Future<String?> deleteMessage(int messageId) async {
    final res = await http
        .post(Uri.parse('$baseUrl/group/message/delete/$messageId'),
        headers: await _headers())
        .timeout(_timeout);
    return _strOrNull(_decode(res)['message']);
  }

  /// GET /group/message/report
  static Future<MessageReportPage> report({
    String? groupId,
    int page = 1,
    String sort = 'latest',
    DateTime? from,
    DateTime? to,
  }) async {
    final uri = Uri.parse('$baseUrl/group/message/report').replace(
      queryParameters: {
        if (groupId != null && groupId.isNotEmpty) 'group_id': groupId,
        'page': '$page',
        'sort': sort,
        if (from != null) 'from': _ymd(from),
        if (to != null) 'to': _ymd(to),
      },
    );
    final res = await http.get(uri, headers: await _headers()).timeout(_timeout);
    return MessageReportPage.fromJson(_decode(res));
  }

  /// GET /group/message/report/{id}
  static Future<MessageDetail> detail(int messageId, {int page = 1}) async {
    final uri = Uri.parse('$baseUrl/group/message/report/$messageId')
        .replace(queryParameters: {'page': '$page'});
    final res = await http.get(uri, headers: await _headers()).timeout(_timeout);
    return MessageDetail.fromJson(_decode(res));
  }

  /// GET /group/message/inbox
  /// `search` is sent as a query param; the UI also filters the loaded page
  /// locally, so it works even if the backend ignores it.
  static Future<InboxPage> inbox({int page = 1, String? search}) async {
    final q = search?.trim() ?? '';
    final uri = Uri.parse('$baseUrl/group/message/inbox').replace(
      queryParameters: {
        'page': '$page',
        if (q.isNotEmpty) 'search': q,
      },
    );
    final res = await http.get(uri, headers: await _headers()).timeout(_timeout);
    return InboxPage.fromJson(_decode(res));
  }

  /// GET /group/message/chat/{groupId}
  /// Returns the raw decoded JSON; parsed by AdminGroupChatResponse.
  static Future<Map<String, dynamic>> chat(int groupId, {int page = 1}) async {
    final uri = Uri.parse('$baseUrl/group/message/chat/$groupId')
        .replace(queryParameters: {'page': '$page'});
    final res = await http.get(uri, headers: await _headers()).timeout(_timeout);
    return _decode(res);
  }

  static String _ymd(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
          '${d.month.toString().padLeft(2, '0')}-'
          '${d.day.toString().padLeft(2, '0')}';

  static Map<String, dynamic> _decode(http.Response res) {
    Map<String, dynamic> json = {};
    try {
      json = _map(jsonDecode(res.body));
    } catch (_) {}
    final status = json['status'];
    final ok = res.statusCode >= 200 &&
        res.statusCode < 300 &&
        status != 'error' &&
        status != false;
    if (!ok) {
      throw GroupMessageException(
          _errorMessage(json, res.statusCode), res.statusCode);
    }
    return json;
  }

  static String _errorMessage(Map<String, dynamic> j, int code) {
    final errors = j['errors'];
    if (errors is Map && errors.isNotEmpty) {
      final first = errors.values.first;
      if (first is List && first.isNotEmpty) return '${first.first}';
      return '$first';
    }
    final msg = _strOrNull(j['message']);
    if (msg != null) return msg;
    if (code == 401) return 'Session expired. Please log in again.';
    return 'Something went wrong ($code). Please try again.';
  }
}