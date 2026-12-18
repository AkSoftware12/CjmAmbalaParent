import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import 'group_message_api.dart';
import 'sms_group_common.dart';
import 'sms_group_ui.dart';

/// ---------------- MESSAGE REPORT SCREEN ----------------
/// GET /group/message/report/{id}
/// Only the message id is needed; everything else is loaded from the API.
class SmsMessageReportScreen extends StatefulWidget {
  final int messageId;
  const SmsMessageReportScreen({
    super.key,
    required this.messageId});

  @override
  State<SmsMessageReportScreen> createState() => _SmsMessageReportScreenState();
}

class _SmsMessageReportScreenState extends State<SmsMessageReportScreen> {
  GroupMessage? _message; // null until the first load finishes
  List<MessageReceipt> _students = [];
  PageMeta _meta = const PageMeta();
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final d = await GroupMessageApi.detail(widget.messageId);
      if (!mounted) return;
      setState(() {
        _message = d.message;
        _students = d.students;
        _meta = d.meta;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = smsErrText(e);
        _loading = false;
      });
    }
  }

  String get _readText => _message == null
      ? ''
      : '${_message!.respondedCount} / ${_message!.receiversCount} Responded';

  void _copy() {
    final m = _message;
    if (m == null) return;
    Clipboard.setData(ClipboardData(
        text: m.title.isEmpty ? m.body : '${m.title}\n${m.body}'));
    showSmsToast(context, 'Message copied');
  }

  Future<void> _openAttachment() async {
    final raw = _message?.attachmentUrl?.trim();
    if (raw == null || raw.isEmpty) {
      showSmsToast(context, 'No attachment found', error: true);
      return;
    }
    // Spaces / special chars in file names break Uri.parse on some servers.
    final uri = Uri.tryParse(Uri.encodeFull(raw));
    if (uri == null || !uri.hasScheme) {
      showSmsToast(context, 'Invalid attachment link', error: true);
      return;
    }
    try {
      // Opens PDF / image / doc in the browser or a matching app.
      var ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok) ok = await launchUrl(uri, mode: LaunchMode.platformDefault);
      if (!ok && mounted) {
        showSmsToast(context, 'Could not open attachment', error: true);
      }
    } catch (_) {
      if (!mounted) return;
      showSmsToast(context, 'Could not open attachment', error: true);
    }
  }

  void _openReceivers() {
    final m = _message;
    if (m == null) return;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _ReceiversSheet(
        message: m,
        initialStudents: _students,
        initialMeta: _meta,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final m = _message;
    // First load (or first load failed): no message data yet.
    if (m == null) {
      return Scaffold(
        backgroundColor: const Color(0xFFF5F5FA),
        appBar: AppBar(
          elevation: 0,
          scrolledUnderElevation: 0,
          backgroundColor: smsDarken(kSmsPrimary, .06),
          foregroundColor: Colors.white,
          title: const Text('Message Report'),
        ),
        body: _error != null
            ? Center(child: SmsErrorState(message: _error!, onRetry: _load))
            : const Center(child: SmsLoader()),
      );
    }
    return Scaffold(
      backgroundColor: const Color(0xFFF5F5FA),
      appBar: AppBar(
        elevation: 0,
        scrolledUnderElevation: 0,
        toolbarHeight: 72,
        titleSpacing: 0,
        backgroundColor: smsDarken(kSmsPrimary, .06),
        foregroundColor: Colors.white,
        title: Row(
          children: [
            smsPersonAvatar(m.senderPhotoUrl, 24),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(m.senderName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 18, fontWeight: FontWeight.w700)),
                  Text(_readText,
                      style: TextStyle(
                          fontSize: 13, color: Colors.white.withAlpha(200))),
                ],
              ),
            ),
          ],
        ),
      ),
      body: RefreshIndicator(
        color: kSmsPrimary,
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
          children: [
            _messageCard(m),
            const SizedBox(height: 18),
            if (_loading && _students.isEmpty)
              const SmsLoader()
            else if (_error != null && _students.isEmpty)
              Container(
                decoration: _outlinedCard(),
                child: SmsErrorState(message: _error!, onRetry: _load),
              )
            else
              _receiversCard(m),
          ],
        ),
      ),
    );
  }

  BoxDecoration _outlinedCard() => BoxDecoration(
    color: Colors.white,
    borderRadius: BorderRadius.circular(20),
    border: Border.all(color: kSmsPinkBorder),
  );

  Widget _messageCard(GroupMessage m) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 16),
      decoration: _outlinedCard(),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          smsPersonAvatar(m.senderPhotoUrl, 26),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(m.senderName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: kSmsText)),
                    ),
                    IconButton(
                      tooltip: 'Copy',
                      visualDensity: VisualDensity.compact,
                      onPressed: _copy,
                      icon: const Icon(Icons.copy_rounded,
                          size: 20, color: kSmsMuted),
                    ),
                    Text(smsFmtDateTime24(m.createdAt),
                        style:
                        const TextStyle(fontSize: 12.5, color: kSmsMuted)),
                  ],
                ),
                if (m.title.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(m.title,
                      style: const TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                          color: kSmsText)),
                ],
                if (m.body.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  SelectableText(m.body,
                      style: const TextStyle(
                          fontSize: 14.5, color: kSmsText, height: 1.45)),
                ],
                if (m.attachmentUrl != null) ...[
                  const SizedBox(height: 10),
                  Material(
                    color: kSmsPinkSoft,
                    borderRadius: BorderRadius.circular(10),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: _openAttachment,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 7),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.attach_file_rounded,
                                size: 16, color: kSmsPrimary),
                            const SizedBox(width: 4),
                            Text(
                                (m.attachmentType?.isNotEmpty ?? false)
                                    ? m.attachmentType!.toUpperCase()
                                    : 'Attachment',
                                style: const TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: kSmsPrimary)),
                            const SizedBox(width: 6),
                            const Icon(Icons.open_in_new_rounded,
                                size: 14, color: kSmsPrimary),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _receiversCard(GroupMessage m) {
    return Container(
      decoration: _outlinedCard(),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: _openReceivers,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Container(
                  width: 50,
                  height: 50,
                  decoration: BoxDecoration(
                    color: kSmsPinkSoft,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Icon(Icons.groups_rounded,
                      color: kSmsPrimary, size: 28),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Text('View Receivers (${m.receiversCount})',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: kSmsText)),
                ),
                Container(
                  padding:
                  const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: const Color(0xFFE8F5E9),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(_readText,
                      style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF2E7D32))),
                ),
                const SizedBox(width: 6),
                const Icon(Icons.keyboard_arrow_up_rounded, color: kSmsMuted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// ---------------- RECEIVERS BOTTOM SHEET ----------------
class _ReceiversSheet extends StatefulWidget {
  final GroupMessage message;
  final List<MessageReceipt> initialStudents;
  final PageMeta initialMeta;
  const _ReceiversSheet({
    required this.message,
    required this.initialStudents,
    required this.initialMeta,
  });

  @override
  State<_ReceiversSheet> createState() => _ReceiversSheetState();
}

class _ReceiversSheetState extends State<_ReceiversSheet> {
  final TextEditingController _searchCtrl = TextEditingController();
  late List<MessageReceipt> _students = widget.initialStudents;
  late PageMeta _meta = widget.initialMeta;
  bool _loadingMore = false;
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadMore() async {
    if (_loadingMore || !_meta.hasMore) return;
    setState(() => _loadingMore = true);
    try {
      final d = await GroupMessageApi.detail(widget.message.id,
          page: _meta.currentPage + 1);
      if (!mounted) return;
      final seen = _students.map((s) => s.studentId).toSet();
      setState(() {
        _students = [
          ..._students,
          ...d.students.where((s) => !seen.contains(s.studentId)),
        ];
        _meta = d.meta;
        _loadingMore = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadingMore = false);
      showSmsToast(context, smsErrText(e), error: true);
    }
  }

  void _search() {
    FocusScope.of(context).unfocus();
    setState(() => _query = _searchCtrl.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.message;
    final q = _query.toLowerCase();
    final visible = q.isEmpty
        ? _students
        : _students
        .where((s) =>
    s.name.toLowerCase().contains(q) ||
        s.className.toLowerCase().contains(q) ||
        s.admissionNo.toLowerCase().contains(q))
        .toList();
    final pct = m.receiversCount == 0
        ? 0.0
        : m.respondedCount * 100 / m.receiversCount;

    return DraggableScrollableSheet(
      initialChildSize: 0.82,
      minChildSize: 0.4,
      maxChildSize: 0.95,
      builder: (_, scrollCtrl) => Container(
        decoration: const BoxDecoration(
          color: Color(0xFFFFF7F7),
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: Column(
          children: [
            const SizedBox(height: 12),
            Container(
              width: 56,
              height: 6,
              decoration: BoxDecoration(
                color: const Color(0xFFEF9A9A),
                borderRadius: BorderRadius.circular(6),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 12),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _searchCtrl,
                      cursorColor: kSmsPrimary,
                      textInputAction: TextInputAction.search,
                      onSubmitted: (_) => _search(),
                      onChanged: (v) {
                        if (v.trim().isEmpty && _query.isNotEmpty) {
                          setState(() => _query = '');
                        }
                      },
                      decoration: InputDecoration(
                        hintText: 'Search receiver...',
                        hintStyle: const TextStyle(color: kSmsMuted),
                        prefixIcon: const Icon(Icons.search_rounded,
                            color: kSmsPrimary),
                        filled: true,
                        fillColor: Colors.white,
                        contentPadding:
                        const EdgeInsets.symmetric(vertical: 14),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(18),
                          borderSide: const BorderSide(color: kSmsPinkBorder),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(18),
                          borderSide: const BorderSide(color: kSmsPrimary),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  FilledButton.icon(
                    onPressed: _search,
                    icon: const Icon(Icons.search_rounded, size: 20),
                    label: const Text('Search',
                        style: TextStyle(fontWeight: FontWeight.w700)),
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFD32F2F),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 18, vertical: 16),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(18)),
                    ),
                  ),
                ],
              ),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: Container(
                margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                padding:
                const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
                decoration: BoxDecoration(
                  color: kSmsPinkSoft,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: kSmsPinkBorder),
                ),
                child: Text(
                    'Responded by : ${m.respondedCount}/${m.receiversCount} '
                        '(${pct.toStringAsFixed(2)}%) Recipient(s)',
                    style: const TextStyle(
                        fontSize: 13.5,
                        fontStyle: FontStyle.italic,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFFC62828))),
              ),
            ),
            Expanded(
              child: visible.isEmpty
                  ? SmsEmptyState(
                icon: Icons.person_search_rounded,
                title: 'No receivers found',
                subtitle: _query.isEmpty
                    ? 'No students in this message.'
                    : 'No names match "$_query"',
              )
                  : NotificationListener<ScrollNotification>(
                onNotification: (n) {
                  if (_query.isEmpty && n.metrics.extentAfter < 300) {
                    _loadMore();
                  }
                  return false;
                },
                child: ListView.separated(
                  controller: scrollCtrl,
                  padding: const EdgeInsets.only(bottom: 24),
                  itemCount: visible.length + (_loadingMore ? 1 : 0),
                  separatorBuilder: (_, __) => const Divider(
                      height: 1, color: Color(0xFFEDEDED)),
                  itemBuilder: (_, i) {
                    if (i >= visible.length) return const SmsLoader();
                    return _ReceiverTile(receipt: visible[i]);
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ReceiverTile extends StatelessWidget {
  final MessageReceipt receipt;
  const _ReceiverTile({required this.receipt});

  @override
  Widget build(BuildContext context) {
    final r = receipt;
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(14, 12, 16, 12),
      child: Row(
        children: [
          NetworkAvatar(
            url: r.photoUrl ?? '',
            radius: 28,
            backgroundColor: kSmsPrimary,
            fallback: Text(smsInitial(r.name),
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.w700)),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(r.name.toUpperCase(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: kSmsText)),
                const SizedBox(height: 2),
                Text(r.className.replaceAll(' ', ''),
                    style: const TextStyle(fontSize: 13.5, color: kSmsMuted)),
                Text(r.admissionNo.replaceAll(' ', ''),
                    style: const TextStyle(fontSize: 13.5, color: kSmsMuted)),
              ],
            ),
          ),
          Tooltip(
            message: r.responded ? 'Responded' : 'Not responded yet',
            child: Icon(Icons.done_all_rounded,
                size: 24,
                color: r.responded
                    ? const Color(0xFF1E88E5)
                    : const Color(0xFFBDBDBD)),
          ),
        ],
      ),
    );
  }
}
