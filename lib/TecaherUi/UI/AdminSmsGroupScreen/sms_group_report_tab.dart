import 'package:flutter/material.dart';

import 'group_message_api.dart';
import 'sms_group_common.dart';
import 'sms_group_ui.dart';

/// ---------------- REPORT DATA ----------------
/// Loads `GET /group/message/report?group_id=..&page=..` page by page.
class GroupMessagesStore extends ChangeNotifier {
  final String groupId;
  GroupMessagesStore(this.groupId);

  List<GroupMessage> messages = [];
  MessageReportSummary summary = MessageReportSummary.empty;
  PageMeta meta = const PageMeta();
  bool loading = false;
  bool loadedOnce = false;
  String? error;

  int _gen = 0;
  bool _disposed = false;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  /// Reloads the current page.
  Future<void> refresh() => loadPage(meta.currentPage);

  Future<void> loadPage(int page) async {
    final gen = ++_gen;
    loading = true;
    error = null;
    _notify();
    try {
      final res = await GroupMessageApi.report(
          groupId: groupId, page: page < 1 ? 1 : page);
      if (gen != _gen) return;
      messages = res.messages;
      summary = res.summary;
      meta = res.meta;
      loadedOnce = true;
    } catch (e) {
      if (gen != _gen) return;
      error = smsErrText(e);
    }
    loading = false;
    _notify();
  }

  /// Removes a deleted message and reloads the page
  /// (goes back one page if this page became empty).
  Future<void> afterDelete(int messageId) async {
    messages = messages.where((m) => m.id != messageId).toList();
    _notify();
    final page = messages.isEmpty && meta.currentPage > 1
        ? meta.currentPage - 1
        : meta.currentPage;
    await loadPage(page);
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}


/// ---------------- REPORT TAB ----------------
/// Teachers can delete a message only within this time after sending it.
const kTeacherDeleteWindow = Duration(minutes: 180);

class SmsReportTab extends StatefulWidget {
  final GroupMessagesStore store;
  final ValueChanged<GroupMessage> onOpen;

  /// true  -> delete allowed only within [kTeacherDeleteWindow]
  /// false -> (admin / principal) delete allowed any time
  final bool isTeacher;

  const SmsReportTab({
    super.key,
    required this.store,
    required this.onOpen,
    this.isTeacher = true,
  });

  @override
  State<SmsReportTab> createState() => _SmsReportTabState();
}

class _SmsReportTabState extends State<SmsReportTab>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  bool _canDelete(GroupMessage m) {
    if (!widget.isTeacher) return true;
    final sent = m.createdAt;
    if (sent == null) return false;
    return DateTime.now().difference(sent) <= kTeacherDeleteWindow;
  }

  Future<void> _delete(GroupMessage m) async {
    // Re-check at tap time: the 180 minutes may have run out
    // while the screen was open.
    if (!_canDelete(m)) {
      showSmsToast(
          context,
          'Messages can only be deleted within '
              '${kTeacherDeleteWindow.inMinutes} minutes of sending.',
          error: true);
      setState(() {});
      return;
    }
    final ok = await _confirmDelete(m);
    if (!ok || !mounted) return;
    try {
      final msg = await runWithLoader(
          context, () => GroupMessageApi.deleteMessage(m.id));
      if (!mounted) return;
      showSmsToast(context, msg ?? 'Message deleted');
      await widget.store.afterDelete(m.id);
    } catch (e) {
      if (mounted) showSmsToast(context, smsErrText(e), error: true);
    }
  }

  Future<bool> _confirmDelete(GroupMessage m) async {
    Duration? left;
    if (widget.isTeacher && m.createdAt != null) {
      left = kTeacherDeleteWindow - DateTime.now().difference(m.createdAt!);
      if (left.isNegative) left = Duration.zero;
    }

    final ok = await showGeneralDialog<bool>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Close',
      barrierColor: Colors.black.withAlpha(140),
      transitionDuration: const Duration(milliseconds: 260),
      pageBuilder: (ctx, _, __) => _DeleteMessageDialog(
        message: m,
        timeLeft: left,
      ),
      transitionBuilder: (_, anim, __, child) {
        final curved =
        CurvedAnimation(parent: anim, curve: Curves.easeOutBack);
        return FadeTransition(
          opacity: anim,
          child: ScaleTransition(
            scale: Tween(begin: 0.88, end: 1.0).animate(curved),
            child: child,
          ),
        );
      },
    );
    return ok == true;
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final s = widget.store;
    return ColoredBox(
      color: kSmsPrimary,
      child: ListenableBuilder(
        listenable: s,
        builder: (context, _) => Column(
          children: [
            _header(s),
            Expanded(child: _content(s)),
          ],
        ),
      ),
    );
  }

  Widget _header(GroupMessagesStore s) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 12, 10),
      child: Row(
        children: [
          Expanded(
            child: Text('Sent (${s.meta.total})',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.w700)),
          ),
          _Pager(
            page: s.meta.currentPage,
            lastPage: s.meta.lastPage,
            enabled: !s.loading,
            onChanged: s.loadPage,
          ),
        ],
      ),
    );
  }

  Widget _content(GroupMessagesStore s) {
    if (s.loading && !s.loadedOnce) {
      return const Center(
          child: CircularProgressIndicator(color: Colors.white));
    }
    if (s.error != null && s.messages.isEmpty) {
      return _whiteBox(SmsErrorState(message: s.error!, onRetry: s.refresh));
    }
    if (s.messages.isEmpty) {
      return _whiteBox(const SmsEmptyState(
        icon: Icons.insights_rounded,
        title: 'No messages sent yet',
        subtitle: 'Messages you send to this group will appear here.',
      ));
    }
    return Stack(
      children: [
        RefreshIndicator(
          color: kSmsPrimary,
          onRefresh: s.refresh,
          child: ListView.builder(
            key: PageStorageKey('report-page-${s.meta.currentPage}'),
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(10, 0, 10, 24),
            itemCount: s.messages.length,
            itemBuilder: (_, i) {
              final m = s.messages[i];
              return _ReportCard(
                message: m,
                onTap: () => widget.onOpen(m),
                onDelete: _canDelete(m) ? () => _delete(m) : null,
              );
            },
          ),
        ),
        if (s.loading)
          const Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: LinearProgressIndicator(
                minHeight: 2,
                color: Colors.white,
                backgroundColor: Colors.transparent),
          ),
      ],
    );
  }

  Widget _whiteBox(Widget child) => SingleChildScrollView(
    padding: const EdgeInsets.fromLTRB(10, 0, 10, 24),
    child: Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
      ),
      child: child,
    ),
  );
}

/// ‹  1 ▾  ›  page selector
class _Pager extends StatelessWidget {
  final int page;
  final int lastPage;
  final bool enabled;
  final ValueChanged<int> onChanged;
  const _Pager({
    required this.page,
    required this.lastPage,
    required this.enabled,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final canPrev = enabled && page > 1;
    final canNext = enabled && page < lastPage;

    Widget arrow(IconData icon, bool on, VoidCallback tap) => InkWell(
      customBorder: const CircleBorder(),
      onTap: on ? tap : null,
      child: Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: Colors.white.withAlpha(on ? 55 : 25),
        ),
        child: Icon(icon,
            size: 20, color: Colors.white.withAlpha(on ? 255 : 110)),
      ),
    );

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: Colors.white.withAlpha(30),
        borderRadius: BorderRadius.circular(30),
        border: Border.all(color: Colors.white.withAlpha(90)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          arrow(Icons.chevron_left_rounded, canPrev, () => onChanged(page - 1)),
          PopupMenuButton<int>(
            enabled: enabled && lastPage > 1,
            initialValue: page,
            onSelected: onChanged,
            constraints: const BoxConstraints(maxHeight: 320),
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12)),
            itemBuilder: (_) => [
              for (var p = 1; p <= lastPage; p++)
                PopupMenuItem(value: p, child: Text('Page $p')),
            ],
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('$page',
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 17,
                          fontWeight: FontWeight.w600)),
                  const SizedBox(width: 14),
                  const Icon(Icons.arrow_drop_down_rounded,
                      color: Colors.white),
                ],
              ),
            ),
          ),
          arrow(Icons.chevron_right_rounded, canNext, () => onChanged(page + 1)),
        ],
      ),
    );
  }
}

class _ReportCard extends StatelessWidget {
  final GroupMessage message;
  final VoidCallback onTap;

  /// null -> delete button hidden
  final VoidCallback? onDelete;

  const _ReportCard({
    required this.message,
    required this.onTap,
    this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final m = message;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: kSmsPinkBorder),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 10, 14, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                smsPersonAvatar(m.senderPhotoUrl, 24),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(m.senderName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 16.5,
                              fontWeight: FontWeight.w700,
                              color: kSmsText)),
                      const SizedBox(height: 1),
                      Text(smsFmtDateTime(m.createdAt),
                          style:
                          const TextStyle(fontSize: 12.5, color: kSmsMuted)),
                      const SizedBox(height: 6),
                      Text(m.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFFD32F2F))),
                      if (m.body.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(m.body,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 14,
                                color: kSmsMuted,
                                height: 1.35)),
                      ],
                    ],
                  ),
                ),
                if (onDelete != null) ...[
                  const SizedBox(width: 8),
                  Material(
                    color: kSmsPinkSoft,
                    borderRadius: BorderRadius.circular(12),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: onDelete,
                      child: const Padding(
                        padding: EdgeInsets.all(9),
                        child: Tooltip(
                          message: 'Delete message',
                          child: Icon(Icons.delete_outline_rounded,
                              color: kSmsPrimary, size: 22),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// ---------------- DELETE CONFIRM DIALOG ----------------
class _DeleteMessageDialog extends StatelessWidget {
  final GroupMessage message;

  /// Time left for a teacher to delete; null = no limit.
  final Duration? timeLeft;

  const _DeleteMessageDialog({required this.message, this.timeLeft});

  String _leftText(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes % 60;
    if (h > 0) return '${h}h ${m}m left to delete';
    if (d.inMinutes > 0) return '${d.inMinutes} min left to delete';
    return 'Less than a minute left';
  }

  @override
  Widget build(BuildContext context) {
    final m = message;
    final urgent = timeLeft != null && timeLeft!.inMinutes < 15;

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Material(
          color: Colors.white,
          elevation: 0,
          borderRadius: BorderRadius.circular(28),
          clipBehavior: Clip.antiAlias,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // ---- Header ----
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(20, 26, 20, 22),
                  decoration: BoxDecoration(gradient: smsPrimaryGradient),
                  child: Column(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Colors.white.withAlpha(40),
                        ),
                        child: Container(
                          width: 62,
                          height: 62,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: Colors.white,
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withAlpha(35),
                                blurRadius: 14,
                                offset: const Offset(0, 6),
                              ),
                            ],
                          ),
                          child: const Icon(Icons.delete_forever_rounded,
                              color: kSmsPrimary, size: 32),
                        ),
                      ),
                      const SizedBox(height: 14),
                      const Text('Delete this message?',
                          style: TextStyle(
                              color: Colors.white,
                              fontSize: 19,
                              fontWeight: FontWeight.w800)),
                      const SizedBox(height: 4),
                      Text('It will be removed for everyone in this group.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              color: Colors.white.withAlpha(215),
                              fontSize: 13)),
                    ],
                  ),
                ),

                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
                  child: Column(
                    children: [
                      // ---- Message preview ----
                      Container(
                        width: double.infinity,
                        decoration: BoxDecoration(
                          color: kSmsBg,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: IntrinsicHeight(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Container(
                                width: 4,
                                decoration: const BoxDecoration(
                                  color: kSmsPrimary,
                                  borderRadius: BorderRadius.horizontal(
                                      left: Radius.circular(16)),
                                ),
                              ),
                              Expanded(
                                child: Padding(
                                  padding:
                                  const EdgeInsets.fromLTRB(12, 12, 12, 12),
                                  child: Column(
                                    crossAxisAlignment:
                                    CrossAxisAlignment.start,
                                    children: [
                                      Text(m.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                              fontSize: 14.5,
                                              fontWeight: FontWeight.w700,
                                              color: kSmsText)),
                                      if (m.body.isNotEmpty) ...[
                                        const SizedBox(height: 3),
                                        Text(m.body,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                                fontSize: 13,
                                                color: kSmsMuted,
                                                height: 1.35)),
                                      ],
                                      const SizedBox(height: 10),
                                      Wrap(
                                        spacing: 8,
                                        runSpacing: 6,
                                        children: [
                                          _pill(Icons.people_alt_rounded,
                                              '${m.receiversCount} recipient${m.receiversCount == 1 ? '' : 's'}'),
                                          if (m.createdAt != null)
                                            _pill(Icons.schedule_rounded,
                                                smsFmtDateTime(m.createdAt)),
                                          if (m.attachmentUrl != null)
                                            _pill(Icons.attach_file_rounded,
                                                'Attachment'),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),

                      // ---- Teacher time left ----
                      if (timeLeft != null) ...[
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 9),
                          decoration: BoxDecoration(
                            color: urgent
                                ? const Color(0xFFFFF3E0)
                                : const Color(0xFFE8F5E9),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            children: [
                              Icon(Icons.timer_outlined,
                                  size: 18,
                                  color: urgent
                                      ? const Color(0xFFE65100)
                                      : const Color(0xFF2E7D32)),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(_leftText(timeLeft!),
                                    style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: urgent
                                            ? const Color(0xFFE65100)
                                            : const Color(0xFF2E7D32))),
                              ),
                            ],
                          ),
                        ),
                      ],

                      // ---- Warning ----
                      const SizedBox(height: 12),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.warning_amber_rounded,
                              size: 16, color: Colors.orange.shade700),
                          const SizedBox(width: 5),
                          Text('This action cannot be undone',
                              style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.orange.shade800)),
                        ],
                      ),
                      const SizedBox(height: 18),

                      // ---- Buttons ----
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () => Navigator.pop(context, false),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: kSmsText,
                                side: const BorderSide(
                                    color: Color(0xFFDADDE5), width: 1.4),
                                padding:
                                const EdgeInsets.symmetric(vertical: 14),
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14)),
                              ),
                              child: const Text('Keep it',
                                  style: TextStyle(
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w700)),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: smsPrimaryGradient,
                                borderRadius: BorderRadius.circular(14),
                                boxShadow: [
                                  BoxShadow(
                                    color: kSmsPrimary.withAlpha(90),
                                    blurRadius: 14,
                                    offset: const Offset(0, 6),
                                  ),
                                ],
                              ),
                              child: TextButton.icon(
                                onPressed: () => Navigator.pop(context, true),
                                icon: const Icon(Icons.delete_rounded,
                                    size: 19),
                                label: const Text('Delete',
                                    style: TextStyle(
                                        fontSize: 14.5,
                                        fontWeight: FontWeight.w800)),
                                style: TextButton.styleFrom(
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(
                                      vertical: 14),
                                  shape: RoundedRectangleBorder(
                                      borderRadius:
                                      BorderRadius.circular(14)),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _pill(IconData icon, String text) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(20),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 13, color: kSmsMuted),
        const SizedBox(width: 4),
        Text(text,
            style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: kSmsMuted)),
      ],
    ),
  );
}