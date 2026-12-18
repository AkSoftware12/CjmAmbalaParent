import 'dart:async';

import 'package:flutter/material.dart';

import 'admin_group_chat.dart';
import 'group_message_api.dart'; // ← adjust to where GroupMessageApi lives
import 'sms_group_ui.dart';

/// ---------------- INBOX TAB ----------------
/// Replies received from students — `GET /group/message/inbox`.
class SmsInboxTab extends StatefulWidget {
  final VoidCallback onCompose;

  /// Called when a conversation is tapped. If null, a details sheet is shown.
  final void Function(InboxConversation conversation)? onOpenConversation;

  const SmsInboxTab({
    super.key,
    required this.onCompose,
    this.onOpenConversation,
  });

  @override
  State<SmsInboxTab> createState() => _SmsInboxTabState();
}

class _SmsInboxTabState extends State<SmsInboxTab>
    with AutomaticKeepAliveClientMixin {
  static const _red = Color(0xFFF44336);
  static const _navy = Color(0xFF0D1440);
  static const _card = Color(0xFFF1F4FB);

  final _searchCtrl = TextEditingController();
  Timer? _debounce;

  InboxPage? _data;
  int _page = 1;
  bool _loading = true;
  String? _error;
  int _reqId = 0; // drops stale responses when user pages/searches quickly

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load({int? page}) async {
    final target = page ?? _page;
    final id = ++_reqId;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await GroupMessageApi.inbox(
        page: target,
        search: _searchCtrl.text,
      );
      if (!mounted || id != _reqId) return;
      setState(() {
        _data = res;
        _page = res.meta.currentPage;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || id != _reqId) return;
      setState(() {
        _error = e is GroupMessageException
            ? e.message
            : 'Could not load inbox. Check your connection and try again.';
        _loading = false;
      });
    }
  }

  void _onSearchChanged(String _) {
    setState(() {}); // refresh clear button + local filter
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 450), () => _load(page: 1));
  }

  void _clearSearch() {
    _searchCtrl.clear();
    _onSearchChanged('');
  }

  /// Local filter on the loaded page (works even if the API ignores `search`).
  List<InboxConversation> get _visible {
    final items = _data?.items ?? const <InboxConversation>[];
    final q = _searchCtrl.text.trim().toLowerCase();
    if (q.isEmpty) return items;
    return items.where((c) {
      return c.studentName.toLowerCase().contains(q) ||
          c.className.toLowerCase().contains(q) ||
          c.displayClass.toLowerCase().contains(q) ||
          c.admissionNo.toLowerCase().contains(q) ||
          c.lastReply.toLowerCase().contains(q) ||
          c.messageTitle.toLowerCase().contains(q) ||
          c.groupName.toLowerCase().contains(q);
    }).toList();
  }

  void _open(InboxConversation c) {
    if (widget.onOpenConversation != null) {
      widget.onOpenConversation!(c);
      return;
    }
    Navigator.of(context)
        .push(MaterialPageRoute(
      builder: (_) => AdminGroupChatScreen(
        groupId: c.groupId,
        groupName: c.groupName,
      ),
    ))
    // Wapas aane par unread count refresh
        .then((_) {
      if (mounted) _load();
    });
  }
  // void _open(InboxConversation c) {
  //   if (widget.onOpenConversation != null) {
  //     widget.onOpenConversation!(c);
  //   } else {
  //     _showDetailsSheet(c);
  //   }
  // }

  // ------------------------------------------------------------------ UI

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final meta = _data?.meta ?? const PageMeta();


    return Column(
      children: [
        // Header: "Inbox (154)"  [ <  1 ▾  > ]
        Padding(
          padding: const EdgeInsets.fromLTRB(5, 5, 5, 5),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Text(
                  'Inbox (${meta.total})',
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.red,
                    fontSize: 22,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if ((_data?.unreadTotal ?? 0) > 0) ...[
                const SizedBox(width: 8),
                _UnreadChip(count: _data!.unreadTotal),
              ],
              const Spacer(),
              _Pager(
                page: _page,
                lastPage: meta.lastPage,
                enabled: !_loading,
                onChanged: (p) => _load(page: p),
              ),
            ],
          ),
        ),

        // Search
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 4, 10, 8),
          child: Material(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            child: TextField(
              controller: _searchCtrl,
              onChanged: _onSearchChanged,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) {
                _debounce?.cancel();
                _load(page: 1);
              },
              decoration: InputDecoration(
                hintText: 'Search by name, class, section or message...',
                hintStyle: TextStyle(color: Colors.grey.shade600),
                prefixIcon: Icon(Icons.search, color: Colors.grey.shade600),
                suffixIcon: _searchCtrl.text.isEmpty
                    ? null
                    : IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: _clearSearch,
                ),
                border: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(vertical: 16),
              ),
            ),
          ),
        ),

        if (_loading && _data != null)
          const LinearProgressIndicator(
            minHeight: 2,
            color: Colors.white,
            backgroundColor: Colors.transparent,
          ),

        Expanded(child: _body()),
      ],
    );
  }

  Widget _body() {
    if (_data == null) {
      if (_loading) {
        return const Center(
          child: CircularProgressIndicator(color: Colors.white),
        );
      }
      return _ErrorView(message: _error ?? 'Something went wrong.', onRetry: _load);
    }

    final items = _visible;

    if (items.isEmpty) {
      if (_searchCtrl.text.trim().isNotEmpty) {
        return const SmsEmptyState(
          icon: Icons.search_off_rounded,
          title: 'No matches',
          subtitle: 'Try a different name, class or keyword.',
        );
      }
      return SmsEmptyState(
        icon: Icons.mark_chat_unread_rounded,
        title: 'Inbox is empty',
        subtitle: 'Replies from students will appear here.',
        actionText: 'Write a message',
        onAction: widget.onCompose,
      );
    }

    return RefreshIndicator(
      color: _red,
      onRefresh: () => _load(),
      child: ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(10, 4, 10, 24),
        itemCount: items.length,
        separatorBuilder: (_, __) => const SizedBox(height: 12),
        itemBuilder: (_, i) =>
            _InboxTile(conversation: items[i], onTap: () => _open(items[i])),
      ),
    );
  }

  void _showDetailsSheet(InboxConversation c) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.6,
        maxChildSize: 0.92,
        builder: (_, scroll) => ListView(
          controller: scroll,
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.grey.shade300,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                _Avatar(url: c.studentPhotoUrl, name: c.studentName, size: 52),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(c.studentName.toUpperCase(),
                          style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                              color: _navy)),
                      const SizedBox(height: 2),
                      Text(
                        [c.displayClass, c.admissionNo]
                            .where((e) => e.isNotEmpty)
                            .join('  •  '),
                        style: TextStyle(color: Colors.grey.shade700),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            _SheetSection(
              label: 'YOUR MESSAGE · ${c.groupName}',
              time: c.messageSentAt,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (c.messageTitle.isNotEmpty)
                    Text(c.messageTitle,
                        style: const TextStyle(
                            fontWeight: FontWeight.w700, color: _navy)),
                  if (c.messageBody.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    SelectableText(c.messageBody),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 14),
            _SheetSection(
              label: c.repliesCount > 1
                  ? 'LATEST REPLY (${c.repliesCount} total)'
                  : 'REPLY',
              time: c.lastReplyAt,
              highlight: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (c.lastReply.isNotEmpty) SelectableText(c.lastReply),
                  if (c.hasAttachment) ...[
                    const SizedBox(height: 8),
                    _AttachmentPreview(
                      url: c.lastReplyAttachmentUrl!,
                      type: c.lastReplyAttachmentType,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ======================================================================
// Widgets
// ======================================================================

class _InboxTile extends StatelessWidget {
  final InboxConversation conversation;
  final VoidCallback onTap;

  const _InboxTile({
    required this.conversation,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = conversation;
    final unread = c.isUnread;

    return Material(
      color: unread
          ? _SmsInboxTabState._navy.withAlpha(10) // halka tint unread ke liye
          : _SmsInboxTabState._card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: unread
              ? _SmsInboxTabState._navy.withAlpha(40)
              : Colors.grey.shade200,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              _Avatar(url: c.studentPhotoUrl, name: c.studentName),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _buildHeaderRow(c, unread),
                    const SizedBox(height: 2),
                    _buildMetaLine(c),
                    const SizedBox(height: 6),
                    _buildPreviewRow(c, unread),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (c.unreadCount > 0) ...[
                    _UnreadChip(count: c.unreadCount, compact: true),
                    const SizedBox(height: 4),
                  ],
                  const Icon(
                    Icons.chevron_right_rounded,
                    color: _SmsInboxTabState._navy,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Name (left) + date/time (right)
  Widget _buildHeaderRow(InboxConversation c, bool unread) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Text(
            c.studentName.toUpperCase(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 15,
              fontWeight: unread ? FontWeight.w800 : FontWeight.w600,
              color: _SmsInboxTabState._navy,
              letterSpacing: 0.3,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          _fmtDateTime(c.lastReplyAt),
          style: TextStyle(
            fontSize: 11.5,
            color: unread ? _SmsInboxTabState._red : Colors.grey.shade600,
            fontWeight: unread ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
      ],
    );
  }

  /// Class • Admission No — ek hi line mein
  Widget _buildMetaLine(InboxConversation c) {
    final parts = [c.displayClass, c.admissionNo]
        .where((s) => s.trim().isNotEmpty)
        .toList();

    return Text(
      parts.join('  •  '),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: 12.5,
        color: Colors.grey.shade600,
        fontWeight: FontWeight.w500,
      ),
    );
  }

  /// Push pin icon + last message preview
  Widget _buildPreviewRow(InboxConversation c, bool unread) {
    final preview = c.previewText.trim();
    final text = preview.isNotEmpty
        ? preview
        : (c.hasAttachment ? 'Attachment' : 'No messages yet');

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        if (c.hasAttachment) ...[
          Icon(
            Icons.push_pin,
            size: 15,
            color: _SmsInboxTabState._red,
          ),
          const SizedBox(width: 4),
        ],
        Expanded(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13.5,
              color: unread ? Colors.black87 : Colors.grey.shade700,
              fontWeight: unread ? FontWeight.w600 : FontWeight.w400,
              fontStyle:
              preview.isEmpty ? FontStyle.italic : FontStyle.normal,
            ),
          ),
        ),
      ],
    );
  }
}
class _Avatar extends StatelessWidget {
  final String? url;
  final String name;
  final double size;
  const _Avatar({required this.url, required this.name, this.size = 60});

  @override
  Widget build(BuildContext context) {
    final fallback = Container(
      width: size,
      height: size,
      color: const Color(0xFFFFE3E0),
      alignment: Alignment.center,
      child: Text(
        _initials(name),
        style: TextStyle(
          color: _SmsInboxTabState._red,
          fontWeight: FontWeight.w700,
          fontSize: size * 0.32,
        ),
      ),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: url == null
          ? fallback
          : Image.network(
        url!,
        width: size,
        height: size,
        fit: BoxFit.cover,
        cacheWidth: (size * 3).round(),
        errorBuilder: (_, __, ___) => fallback,
        loadingBuilder: (_, child, progress) =>
        progress == null ? child : fallback,
      ),
    );
  }

  static String _initials(String n) {
    final parts = n.trim().split(RegExp(r'\s+')).where((e) => e.isNotEmpty);
    if (parts.isEmpty) return '?';
    return parts.take(2).map((e) => e[0].toUpperCase()).join();
  }
}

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

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: Colors.red,
        borderRadius: BorderRadius.circular(30),
        border: Border.all(color: Colors.white.withOpacity(0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _circle(Icons.chevron_left, canPrev ? () => onChanged(page - 1) : null),
          PopupMenuButton<int>(
            enabled: enabled && lastPage > 1,
            initialValue: page,
            onSelected: onChanged,
            constraints: const BoxConstraints(maxHeight: 320),
            itemBuilder: (_) => [
              for (var p = 1; p <= lastPage; p++)
                PopupMenuItem(value: p, child: Text('Page $p')),
            ],
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('$page',
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.w600)),
                  const Icon(Icons.arrow_drop_down, color: Colors.white),
                ],
              ),
            ),
          ),
          _circle(Icons.chevron_right, canNext ? () => onChanged(page + 1) : null),
        ],
      ),
    );
  }

  Widget _circle(IconData icon, VoidCallback? onTap) => Material(
    color: Colors.white.withOpacity(onTap == null ? 0.12 : 0.25),
    shape: const CircleBorder(),
    child: InkWell(
      customBorder: const CircleBorder(),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: Icon(icon,
            color: Colors.white.withOpacity(onTap == null ? 0.5 : 1)),
      ),
    ),
  );
}

class _UnreadChip extends StatelessWidget {
  final int count;
  final bool compact;
  const _UnreadChip({required this.count, this.compact = false});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: compact ? const EdgeInsets.only(bottom: 4) : EdgeInsets.zero,
      padding: EdgeInsets.symmetric(
          horizontal: compact ? 6 : 8, vertical: compact ? 1 : 2),
      decoration: BoxDecoration(
        color: compact ? _SmsInboxTabState._red : Colors.white,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        compact ? '$count' : '$count new',
        style: TextStyle(
          color: compact ? Colors.white : _SmsInboxTabState._red,
          fontSize: compact ? 11 : 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;
  const _ErrorView({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.cloud_off_rounded, color: Colors.white, size: 48),
            const SizedBox(height: 12),
            Text(message,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white, fontSize: 15)),
            const SizedBox(height: 16),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: _SmsInboxTabState._red,
              ),
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }
}

class _SheetSection extends StatelessWidget {
  final String label;
  final DateTime? time;
  final Widget child;
  final bool highlight;
  const _SheetSection({
    required this.label,
    required this.child,
    this.time,
    this.highlight = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: highlight ? const Color(0xFFFFF1EF) : _SmsInboxTabState._card,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(label,
                    style: TextStyle(
                        fontSize: 11,
                        letterSpacing: 0.6,
                        fontWeight: FontWeight.w700,
                        color: highlight
                            ? _SmsInboxTabState._red
                            : Colors.grey.shade700)),
              ),
              if (time != null)
                Text(_fmtDateTime(time),
                    style:
                    TextStyle(fontSize: 11, color: Colors.grey.shade600)),
            ],
          ),
          const SizedBox(height: 8),
          child,
        ],
      ),
    );
  }
}

class _AttachmentPreview extends StatelessWidget {
  final String url;
  final String? type;
  const _AttachmentPreview({required this.url, this.type});

  bool get _isImage {
    final t = (type ?? '').toLowerCase();
    if (t.startsWith('image') || ['jpg', 'jpeg', 'png', 'webp', 'gif'].contains(t)) {
      return true;
    }
    return RegExp(r'\.(jpe?g|png|webp|gif)$', caseSensitive: false)
        .hasMatch(Uri.tryParse(url)?.path ?? url);
  }

  @override
  Widget build(BuildContext context) {
    if (_isImage) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Image.network(url,
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => _fileRow()),
      );
    }
    return _fileRow();
  }

  Widget _fileRow() => Row(
    children: [
      const Icon(Icons.attach_file, size: 18, color: _SmsInboxTabState._red),
      const SizedBox(width: 6),
      Expanded(
        child: SelectableText(Uri.decodeFull(url.split('/').last),
            maxLines: 1,
            style: const TextStyle(
                color: _SmsInboxTabState._red,
                fontWeight: FontWeight.w600)),
      ),
    ],
  );
}

/// 26-11-2026 06:54 AM
String _fmtDateTime(DateTime? d) {
  if (d == null) return '';
  String two(int v) => v.toString().padLeft(2, '0');
  final h12 = d.hour % 12 == 0 ? 12 : d.hour % 12;
  return '${two(d.day)}-${two(d.month)}-${d.year} '
      '${two(h12)}:${two(d.minute)} ${d.hour < 12 ? 'AM' : 'PM'}';
}