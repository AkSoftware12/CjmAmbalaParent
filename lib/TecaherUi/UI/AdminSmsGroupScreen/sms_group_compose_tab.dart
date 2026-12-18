import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import 'group_message_api.dart';
import 'sms_group_common.dart';
import 'sms_group_ui.dart';

/// ---------------- COMPOSE TAB ----------------
class SmsComposeTab extends StatefulWidget {
  final SmsGroup group;
  final VoidCallback onSent;
  const SmsComposeTab({
    super.key,
    required this.group, required this.onSent});

  @override
  State<SmsComposeTab> createState() => _SmsComposeTabState();
}

class _SmsComposeTabState extends State<SmsComposeTab>
    with AutomaticKeepAliveClientMixin {
  final TextEditingController _msgCtrl = TextEditingController();
  final FocusNode _msgFocus = FocusNode();
  bool _sending = false;
  PlatformFile? _attachment;

  late Future<GroupMembersResult> _membersFuture;
  GroupMembersResult? _membersResult;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _membersFuture = _loadMembers();
  }

  Future<GroupMembersResult> _loadMembers() {
    final f = GroupMessageApi.members(widget.group.id);
    f.then((r) {
      if (mounted) setState(() => _membersResult = r);
    }).catchError((_) {});
    return f;
  }

  Future<GroupMembersResult> _reloadMembers() {
    _membersFuture = _loadMembers();
    return _membersFuture;
  }

  List<GroupMember> get _members => _membersResult?.members ?? const [];
  int get _recipientCount => _membersResult?.total ?? widget.group.memberCount;
  String _plural(int n) => n == 1 ? 'student' : 'students';

  @override
  void dispose() {
    _msgCtrl.dispose();
    _msgFocus.dispose();
    super.dispose();
  }

  int get _len => _msgCtrl.text.length;
  int get _smsParts => _len == 0 ? 0 : (_len <= 160 ? 1 : (_len / 153).ceil());
  int get _partLimit => _smsParts <= 1 ? 160 : _smsParts * 153;

  /// Message ya attachment — koi ek bhi ho (ya dono) to send allowed hai.
  bool get _hasContent =>
      _msgCtrl.text.trim().isNotEmpty || _attachment != null;

  bool get _canSend => !_sending && _hasContent;

  Future<void> _send() async {
    if (_sending) return;
    final body = _msgCtrl.text.trim();
    if (!_hasContent) {
      showSmsToast(context, 'Please write a message or add an attachment',
          error: true);
      _msgFocus.requestFocus();
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() => _sending = true);
    try {
      final msg = await runWithLoader(
        context,
            () => GroupMessageApi.send(
          groupId: widget.group.id,
          title: '', // title field UI se hata diya gaya hai
          body: body,
          attachmentPath: _attachment?.path,
        ),
      );
      if (!mounted) return;
      showSmsToast(context,
          msg ??
              'Message sent to $_recipientCount ${_plural(_recipientCount)}');
      _msgCtrl.clear();
      setState(() => _attachment = null);
      widget.onSent();
    } catch (e) {
      if (mounted) showSmsToast(context, smsErrText(e), error: true);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _pickAttachment() async {
    try {
      final res = await FilePicker.platform.pickFiles(type: FileType.any);
      final file = res?.files.single;
      if (file == null || !mounted) return;
      if (file.path == null) {
        showSmsToast(context, 'Could not read this file', error: true);
        return;
      }
      setState(() => _attachment = file);
    } catch (e) {
      if (mounted) showSmsToast(context, 'Could not open files', error: true);
    }
  }

  void _openMembers() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _MembersSheet(
        initial: _membersFuture,
        cached: _membersResult,
        reload: _reloadMembers,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 28),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      children: [
        _recipientsCard(),
        const SizedBox(height: 22),
        const SmsSectionTitle('Message'),
        const SizedBox(height: 10),
        _messageCard(),
        const SizedBox(height: 22),
        const SmsSectionTitle('Attachment (optional)'),
        const SizedBox(height: 10),
        _attachmentCard(),
        const SizedBox(height: 22),
        _sendButton(),
      ],
    );
  }

  Widget _recipientsCard() {
    final shown = _members.take(4).toList();
    final extra = _recipientCount - shown.length;
    final groupName = _membersResult?.groupName ?? '';

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: smsCardDeco(),
      child: Row(
        children: [
          // if (shown.isEmpty)
          //   Container(
          //     width: 44,
          //     height: 44,
          //     decoration: BoxDecoration(
          //         shape: BoxShape.circle, gradient: smsPrimaryGradient),
          //     child: const Icon(Icons.groups_rounded, color: Colors.white),
          //   )
          // else
          //   SizedBox(
          //     width: 22.0 * (shown.length - 1) + 40 + (extra > 0 ? 22 : 0),
          //     height: 40,
          //     child: Stack(
          //       children: [
          //         for (var i = 0; i < shown.length; i++)
          //           Positioned(
          //             left: i * 22.0,
          //             child: _ringAvatar(
          //               NetworkAvatar(
          //                 url: shown[i].imageUrl,
          //                 radius: 18,
          //                 backgroundColor: kSmsPrimary,
          //                 fallback: Text(
          //                   smsInitial(shown[i].name),
          //                   style: const TextStyle(
          //                       color: Colors.white,
          //                       fontWeight: FontWeight.w700),
          //                 ),
          //               ),
          //             ),
          //           ),
          //         if (extra > 0)
          //           Positioned(
          //             left: shown.length * 22.0,
          //             child: _ringAvatar(
          //               CircleAvatar(
          //                 radius: 18,
          //                 backgroundColor: const Color(0xFFEDEFF5),
          //                 child: Text('+$extra',
          //                     style: const TextStyle(
          //                         fontSize: 11,
          //                         fontWeight: FontWeight.w700,
          //                         color: kSmsText)),
          //               ),
          //             ),
          //           ),
          //       ],
          //     ),
          //   ),
          // const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(' All members',
                    style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: kSmsText)),
                const SizedBox(height: 2),
                Text(
                    [
                      if (groupName.isNotEmpty) groupName,
                      '$_recipientCount '
                          '${_recipientCount == 1 ? 'member' : 'members'}',
                    ].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12, color: kSmsMuted)),
              ],
            ),
          ),
          TextButton(
            onPressed: _openMembers,
            style: TextButton.styleFrom(
              foregroundColor: kSmsPrimary,
              backgroundColor: kSmsPrimary.withAlpha(18),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10)),
            ),
            child: const Text('View',
                style: TextStyle(fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }

  Widget _ringAvatar(Widget child) => Container(
    padding: const EdgeInsets.all(2),
    decoration:
    const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
    child: child,
  );

  Widget _messageCard() {
    final progress = _len == 0 ? 0.0 : (_len / _partLimit).clamp(0.0, 1.0);
    return Container(
      decoration: smsCardDeco(),
      child: Column(
        children: [
          TextField(
            controller: _msgCtrl,
            focusNode: _msgFocus,
            cursorColor: kSmsPrimary,
            minLines: 6,
            maxLines: 10,
            textCapitalization: TextCapitalization.sentences,
            onChanged: (_) => setState(() {}),
            style: const TextStyle(fontSize: 15, color: kSmsText, height: 1.45),
            decoration: const InputDecoration(
              hintText: 'Type your message here...',
              hintStyle: TextStyle(color: kSmsMuted),
              border: InputBorder.none,
              contentPadding: EdgeInsets.fromLTRB(16, 16, 16, 8),
            ),
          ),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 3,
                backgroundColor: const Color(0xFFEDEFF5),
                color: kSmsPrimary,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
            child: Row(
              children: [
                Text('$_len / $_partLimit',
                    style: const TextStyle(fontSize: 12, color: kSmsMuted)),
                const SizedBox(width: 8),
                if (_smsParts > 0)
                  Container(
                    padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: kSmsPrimary.withAlpha(20),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text('$_smsParts SMS',
                        style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: kSmsPrimary)),
                  ),
                const Spacer(),
                if (_len > 0)
                  IconButton(
                    tooltip: 'Clear',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.backspace_outlined,
                        size: 18, color: kSmsMuted),
                    onPressed: () {
                      _msgCtrl.clear();
                      setState(() {});
                    },
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _attachmentCard() {
    final f = _attachment;
    if (f == null) {
      return Container(
        decoration: smsCardDeco(),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: _sending ? null : _pickAttachment,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: kSmsPrimary.withAlpha(20),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(Icons.attach_file_rounded,
                        color: kSmsPrimary),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Add attachment',
                            style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w700,
                                color: kSmsText)),
                        SizedBox(height: 2),
                        Text('Image, PDF or document',
                            style: TextStyle(fontSize: 12, color: kSmsMuted)),
                      ],
                    ),
                  ),
                  const Icon(Icons.add_circle_outline_rounded,
                      color: kSmsPrimary),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final ext = (f.extension ?? '').toLowerCase();
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
      decoration: smsCardDeco().copyWith(
        border: Border.all(color: kSmsPrimary.withAlpha(60)),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: kSmsPrimary.withAlpha(20),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(_fileIcon(ext), color: kSmsPrimary),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(f.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: kSmsText)),
                const SizedBox(height: 2),
                Text(
                    [if (ext.isNotEmpty) ext.toUpperCase(), _fileSize(f.size)]
                        .join(' · '),
                    style: const TextStyle(fontSize: 12, color: kSmsMuted)),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Change',
            onPressed: _sending ? null : _pickAttachment,
            icon: const Icon(Icons.swap_horiz_rounded, color: kSmsMuted),
          ),
          IconButton(
            tooltip: 'Remove',
            onPressed:
            _sending ? null : () => setState(() => _attachment = null),
            icon: const Icon(Icons.close_rounded, color: kSmsPrimary),
          ),
        ],
      ),
    );
  }

  IconData _fileIcon(String ext) {
    if (const ['jpg', 'jpeg', 'png', 'gif', 'webp', 'heic'].contains(ext)) {
      return Icons.image_rounded;
    }
    if (ext == 'pdf') return Icons.picture_as_pdf_rounded;
    if (const ['doc', 'docx', 'txt'].contains(ext)) {
      return Icons.description_rounded;
    }
    if (const ['xls', 'xlsx', 'csv'].contains(ext)) {
      return Icons.table_chart_rounded;
    }
    if (const ['mp4', 'mov', 'mkv', '3gp'].contains(ext)) {
      return Icons.movie_rounded;
    }
    if (const ['mp3', 'wav', 'm4a', 'aac'].contains(ext)) {
      return Icons.audiotrack_rounded;
    }
    return Icons.insert_drive_file_rounded;
  }

  String _fileSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  Widget _sendButton() {
    final enabled = _canSend;
    return AnimatedOpacity(
      duration: const Duration(milliseconds: 200),
      opacity: enabled ? 1 : 0.55,
      child: Container(
        height: 54,
        decoration: BoxDecoration(
          gradient: smsPrimaryGradient,
          borderRadius: BorderRadius.circular(16),
          boxShadow: enabled
              ? [
            BoxShadow(
              color: kSmsPrimary.withAlpha(90),
              blurRadius: 16,
              offset: const Offset(0, 8),
            ),
          ]
              : null,
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: _sending ? null : _send,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.send_rounded, color: Colors.white, size: 20),
                const SizedBox(width: 10),
                Text(
                    _sending
                        ? 'Sending...'
                        : 'Send to $_recipientCount ${_plural(_recipientCount)}',
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}


/// ---------------- MEMBERS BOTTOM SHEET ----------------
class _MembersSheet extends StatefulWidget {
  final Future<GroupMembersResult> initial;
  final GroupMembersResult? cached;
  final Future<GroupMembersResult> Function() reload;

  const _MembersSheet({
    required this.initial,
    required this.reload,
    this.cached,
  });

  @override
  State<_MembersSheet> createState() => _MembersSheetState();
}

class _MembersSheetState extends State<_MembersSheet> {
  final TextEditingController _searchCtrl = TextEditingController();
  late Future<GroupMembersResult> _future = widget.initial;
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _retry() => setState(() => _future = widget.reload());

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      initialChildSize: 0.75,
      minChildSize: 0.4,
      maxChildSize: 0.95,
      builder: (_, scrollCtrl) => Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: FutureBuilder<GroupMembersResult>(
          future: _future,
          initialData: widget.cached,
          builder: (context, snap) {
            final data = snap.data;
            final loading =
                data == null && snap.connectionState != ConnectionState.done;
            final members = data?.members ?? const <GroupMember>[];
            final q = _query.trim().toLowerCase();
            final visible = q.isEmpty
                ? members
                : members
                .where((m) =>
            m.name.toLowerCase().contains(q) ||
                m.className.toLowerCase().contains(q) ||
                m.studentId.toLowerCase().contains(q))
                .toList();

            return Column(
              children: [
                const SizedBox(height: 10),
                Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: const Color(0xFFDADDE5),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                _header(data),
                if (members.isNotEmpty) _searchField(),
                Expanded(
                  child: _body(
                    loading: loading,
                    error: data == null && snap.hasError ? snap.error : null,
                    members: members,
                    visible: visible,
                    scrollCtrl: scrollCtrl,
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _header(GroupMembersResult? data) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
      child: Row(
        children: [
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Recipients',
                    style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: kSmsText)),
                if ((data?.groupName ?? '').isNotEmpty)
                  Text(data!.groupName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12, color: kSmsMuted)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (data != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: kSmsPrimary.withAlpha(20),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text('${data.total}',
                  style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: kSmsPrimary)),
            ),
        ],
      ),
    );
  }

  Widget _searchField() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
      child: TextField(
        controller: _searchCtrl,
        cursorColor: kSmsPrimary,
        onChanged: (v) => setState(() => _query = v),
        decoration: InputDecoration(
          hintText: 'Search by name, class, adm no',
          hintStyle: const TextStyle(color: kSmsMuted),
          prefixIcon: const Icon(Icons.search_rounded, color: kSmsPrimary),
          suffixIcon: _query.isEmpty
              ? null
              : IconButton(
            icon: const Icon(Icons.close_rounded, size: 18),
            onPressed: () {
              _searchCtrl.clear();
              FocusScope.of(context).unfocus();
              setState(() => _query = '');
            },
          ),
          filled: true,
          fillColor: kSmsBg,
          contentPadding: EdgeInsets.zero,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide.none,
          ),
        ),
      ),
    );
  }

  Widget _body({
    required bool loading,
    required Object? error,
    required List<GroupMember> members,
    required List<GroupMember> visible,
    required ScrollController scrollCtrl,
  }) {
    if (loading) {
      return const Center(
        child: CircularProgressIndicator(color: kSmsPrimary),
      );
    }
    if (error != null) {
      return Column(
        children: [
          Expanded(
            child: SmsEmptyState(
              icon: Icons.cloud_off_rounded,
              title: 'Could not load members',
              subtitle: smsErrText(error),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: 28),
            child: TextButton.icon(
              onPressed: _retry,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Retry',
                  style: TextStyle(fontWeight: FontWeight.w700)),
              style: TextButton.styleFrom(
                foregroundColor: kSmsPrimary,
                backgroundColor: kSmsPrimary.withAlpha(18),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10)),
              ),
            ),
          ),
        ],
      );
    }
    if (members.isEmpty) {
      return const SmsEmptyState(
        icon: Icons.people_outline_rounded,
        title: 'No students in this group',
        subtitle: 'This group does not have any members yet.',
      );
    }
    if (visible.isEmpty) {
      return SmsEmptyState(
        icon: Icons.person_search_rounded,
        title: 'No students found',
        subtitle: 'No names match "$_query"',
      );
    }
    return ListView.builder(
      controller: scrollCtrl,
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 24),
      itemCount: visible.length,
      itemBuilder: (_, i) {
        final m = visible[i];
        final sub = [
          if (m.className.isNotEmpty) m.className,
          if (m.studentId.isNotEmpty) m.studentId,
        ].join(' · ');
        return ListTile(
          shape:
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          leading: NetworkAvatar(
            url: m.imageUrl,
            radius: 21,
            backgroundColor: kSmsPrimary,
            fallback: Text(
              smsInitial(m.name),
              style: const TextStyle(
                  color: Colors.white, fontWeight: FontWeight.w700),
            ),
          ),
          title: Text(m.name.toUpperCase(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: kSmsText)),
          subtitle: sub.isEmpty
              ? null
              : Text(sub,
              style: const TextStyle(fontSize: 12, color: kSmsMuted)),
        );
      },
    );
  }
}