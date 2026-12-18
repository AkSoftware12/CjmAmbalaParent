import 'package:flutter/material.dart';

import 'create_update_sms_group_screen.dart';
import 'sms_group_common.dart';
import 'sms_group_detail_screen.dart';

// Other files import this one for kSmsPrimary etc. -> keep them working
export 'sms_group_common.dart';

/// Thoda dark shade header gradient ke liye
final Color _kSmsDark = Color.lerp(kSmsPrimary, Colors.black, .35)!;
const Color _kBg = Color(0xFFF5F6FA);

/// ---------------- GROUP LIST SCREEN ----------------
class SmsGroupScreen extends StatefulWidget {
  const SmsGroupScreen({super.key});

  @override
  State<SmsGroupScreen> createState() => _SmsGroupScreenState();
}

class _SmsGroupScreenState extends State<SmsGroupScreen> {
  final TextEditingController _searchController = TextEditingController();
  List<SmsGroup> _groups = [];
  String _search = '';
  bool _onlyUnread = false;
  bool _loading = true;
  String? _error;

  // Header sizes
  static const double _toolbarH = kToolbarHeight; // 56
  static const double _searchH = 68;
  static const double _statsH = 52;

  @override
  void initState() {
    super.initState();
    _loadGroups();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  /// Always fresh from backend
  Future<void> _loadGroups({bool showLoader = true}) async {
    if (showLoader) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final groups = await SmsGroupApi.fetchGroups();
      if (!mounted) return;
      setState(() {
        _groups = groups;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      final msg = SmsGroupApi.errorText(e);
      if (_groups.isEmpty) {
        setState(() => _error = msg);
      } else {
        showSmsToast(context, msg, error: true); // keep old list visible
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _createGroup() async {
    final created = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => const CreateSmsGroupScreen()),
    );
    if (created != true || !mounted) return;
    showSmsToast(context, 'Group created');
    _loadGroups(showLoader: false);
  }

  /// Opens the same full screen as Create, pre-filled from group/edit API
  Future<void> _editGroup(SmsGroup group) async {
    final updated = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => CreateSmsGroupScreen(groupId: group.id),
      ),
    );
    if (updated != true || !mounted) return;
    showSmsToast(context, 'Group updated');
    _loadGroups(showLoader: false);
  }

  Future<void> _deleteGroup(SmsGroup group) async {
    final ok = await showGroupDeleteDialog(
      context,
      groupName: group.name,
      memberCount: group.memberCount,
    );
    if (!ok || !mounted) return;
    try {
      final msg =
      await runWithLoader(context, () => SmsGroupApi.deleteGroup(group.id));
      if (!mounted) return;
      // Remove instantly from UI, then sync with server
      setState(() => _groups.removeWhere((g) => g.id == group.id));
      showSmsToast(context, msg ?? 'Group deleted');
      _loadGroups(showLoader: false);
    } catch (e) {
      if (mounted) showSmsToast(context, SmsGroupApi.errorText(e), error: true);
    }
  }

  Future<void> _openGroup(SmsGroup group) async {
    // Group khulte hi badge turant hata do (server pe read mark detail screen karegi)
    if (group.unreadCount > 0) {
      setState(() {
        final i = _groups.indexWhere((g) => g.id == group.id);
        if (i != -1) _groups[i] = _groups[i].copyWith(unreadCount: 0);
      });
    }
    await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => SmsGroupDetailScreen(group: group)),
    );
    // Wapas aane par hamesha refresh -> naye unread counts mil jayenge
    if (mounted) _loadGroups(showLoader: false);
  }

  void _clearSearch() {
    _searchController.clear();
    FocusScope.of(context).unfocus();
    setState(() => _search = '');
  }

  // ---------------------------------------------------------------- BUILD

  @override
  Widget build(BuildContext context) {
    final q = _search.trim().toLowerCase();
    final filtered = _groups.where((g) {
      if (_onlyUnread && g.unreadCount <= 0) return false;
      if (q.isNotEmpty && !g.name.toLowerCase().contains(q)) return false;
      return true;
    }).toList();

    final topPad = MediaQuery.of(context).padding.top;

    return Scaffold(
      backgroundColor: _kBg,
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: kSmsPrimary,
        foregroundColor: Colors.white,
        elevation: 6,
        shape: const StadiumBorder(),
        onPressed: _createGroup,
        icon: const Icon(Icons.group_add_rounded),
        label: const Text(
          'New Group',
          style: TextStyle(fontWeight: FontWeight.w700, letterSpacing: .3),
        ),
      ),
      body: RefreshIndicator(
        color: kSmsPrimary,
        edgeOffset: topPad + _toolbarH + _searchH,
        onRefresh: () => _loadGroups(showLoader: false),
        child: CustomScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          physics: const AlwaysScrollableScrollPhysics(
            parent: BouncingScrollPhysics(),
          ),
          slivers: [
            _header(topPad),
            ..._content(filtered),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------- HEADER

  Widget _header(double topPad) {
    return SliverAppBar(
      pinned: true,
      elevation: 0,
      scrolledUnderElevation: 0,
      backgroundColor: kSmsPrimary,
      foregroundColor: Colors.white,
      expandedHeight: _toolbarH + _statsH + _searchH,
      title: const Text(
        'SMS Groups',
        style: TextStyle(fontWeight: FontWeight.w800, letterSpacing: .2),
      ),
      flexibleSpace: LayoutBuilder(
        builder: (context, c) {
          // 1 = poora khula, 0 = collapse -> stats fade out
          final t = ((c.maxHeight - topPad - _toolbarH - _searchH) / _statsH)
              .clamp(0.0, 1.0);
          return Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [kSmsPrimary, _kSmsDark],
              ),
            ),
            child: Stack(
              children: [
                // Decorative bubbles
                Positioned(
                  right: -40,
                  top: -30,
                  child: _bubble(160, .08),
                ),
                Positioned(
                  right: 70,
                  top: topPad + 30,
                  child: _bubble(60, .07),
                ),
                Positioned(
                  left: -30,
                  bottom: -50,
                  child: _bubble(120, .06),
                ),
                Positioned(
                  left: 16,
                  right: 16,
                  top: topPad + _toolbarH,
                  height: _statsH,
                  child: Opacity(
                    opacity: t,
                    child: IgnorePointer(ignoring: t < .5, child: _statsRow()),
                  ),
                ),
              ],
            ),
          );
        },
      ),
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(_searchH),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: _searchField(),
        ),
      ),
    );
  }

  Widget _bubble(double size, double opacity) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: Colors.white.withOpacity(opacity),
    ),
  );

  Widget _statsRow() {
    final unreadGroups = _groups.where((g) => g.unreadCount > 0).length;
    final totalUnread = _groups.fold<int>(0, (s, g) => s + g.unreadCount);
    final n = _groups.length;

    return Row(
      children: [
        _statPill(
          icon: Icons.groups_2_rounded,
          text: '$n group${n == 1 ? '' : 's'}',
          active: !_onlyUnread,
          onTap: () => setState(() => _onlyUnread = false),
        ),
        const SizedBox(width: 8),
        _statPill(
          icon: Icons.mark_chat_unread_rounded,
          text: totalUnread == 0
              ? 'All caught up'
              : '${totalUnread > 99 ? '99+' : totalUnread} unread'
              ' • $unreadGroups',
          active: _onlyUnread,
          onTap: unreadGroups == 0
              ? null
              : () => setState(() => _onlyUnread = !_onlyUnread),
        ),
      ],
    );
  }

  /// Header ki chhoti pill. active = white solid (filter laga hua)
  Widget _statPill({
    required IconData icon,
    required String text,
    required bool active,
    VoidCallback? onTap,
  }) {
    final fg = active ? kSmsPrimary : Colors.white;
    return Material(
      color: active ? Colors.white : Colors.white.withOpacity(.16),
      shape: StadiumBorder(
        side: BorderSide(color: Colors.white.withOpacity(active ? 1 : .25)),
      ),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: AnimatedPadding(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 15, color: fg),
              const SizedBox(width: 6),
              Text(
                text,
                style: TextStyle(
                  color: fg,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _searchField() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(.12),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: TextField(
        controller: _searchController,
        cursorColor: kSmsPrimary,
        textInputAction: TextInputAction.search,
        onChanged: (v) => setState(() => _search = v),
        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
        decoration: InputDecoration(
          hintText: 'Search groups...',
          hintStyle: TextStyle(color: Colors.grey.shade500),
          prefixIcon: const Icon(Icons.search_rounded, color: kSmsPrimary),
          suffixIcon: _search.isEmpty
              ? null
              : IconButton(
            icon: Icon(Icons.cancel_rounded,
                size: 20, color: Colors.grey.shade400),
            onPressed: _clearSearch,
          ),
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(vertical: 13),
          border: InputBorder.none,
        ),
      ),
    );
  }

  // ---------------------------------------------------------------- CONTENT

  List<Widget> _content(List<SmsGroup> filtered) {
    // 1) Pehli baar loading -> skeleton
    if (_loading && _groups.isEmpty) {
      return [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
          sliver: SliverList(
            delegate: SliverChildBuilderDelegate(
                  (_, i) => const _SkeletonTile(),
              childCount: 7,
            ),
          ),
        ),
      ];
    }

    // 2) Error, list khali
    if (_error != null && _groups.isEmpty) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: smsInfoView(
            icon: Icons.wifi_off_rounded,
            title: _error!,
            button: 'Retry',
            onPressed: _loadGroups,
          ),
        ),
      ];
    }

    // 3) Kuch nahi mila / koi group nahi
    if (filtered.isEmpty) {
      return [
        SliverFillRemaining(hasScrollBody: false, child: _emptyView()),
      ];
    }

    // 4) Asli list
    final label = _onlyUnread
        ? 'UNREAD • ${filtered.length}'
        : _search.trim().isNotEmpty
        ? '${filtered.length} RESULT${filtered.length == 1 ? '' : 'S'}'
        : 'ALL GROUPS';

    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              letterSpacing: 1.1,
              fontWeight: FontWeight.w800,
              color: Colors.grey.shade600,
            ),
          ),
        ),
      ),
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 100),
        sliver: SliverList(
          delegate: SliverChildBuilderDelegate(
                (_, i) => _EntryAnimation(
              key: ValueKey(filtered[i].id),
              index: i,
              child: _groupTile(filtered[i]),
            ),
            childCount: filtered.length,
          ),
        ),
      ),
    ];
  }

  Widget _emptyView() {
    final noGroups = _groups.isEmpty;
    final String title;
    final String subtitle;
    final IconData icon;

    if (noGroups) {
      icon = Icons.groups_rounded;
      title = 'No SMS groups yet';
      subtitle = 'Create a group to message many people at once';
    } else if (_onlyUnread && _search.trim().isEmpty) {
      icon = Icons.done_all_rounded;
      title = 'All caught up!';
      subtitle = 'No unread messages in any group';
    } else {
      icon = Icons.search_off_rounded;
      title = 'No group matches "${_search.trim()}"';
      subtitle = 'Try a different name';
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 24, 32, 100),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 104,
            height: 104,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  kSmsPrimary.withOpacity(.15),
                  kSmsPrimary.withOpacity(.05),
                ],
              ),
            ),
            child: Icon(icon, size: 50, color: kSmsPrimary),
          ),
          const SizedBox(height: 20),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: Colors.black87,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 14, color: Colors.grey.shade600),
          ),
          const SizedBox(height: 20),
          if (noGroups)
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: kSmsPrimary,
                padding:
                const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
                shape: const StadiumBorder(),
              ),
              onPressed: _createGroup,
              icon: const Icon(Icons.add_rounded),
              label: const Text('Create group',
                  style: TextStyle(fontWeight: FontWeight.w700)),
            )
          else
            TextButton.icon(
              style: TextButton.styleFrom(foregroundColor: kSmsPrimary),
              onPressed: () {
                _clearSearch();
                setState(() => _onlyUnread = false);
              },
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Show all groups',
                  style: TextStyle(fontWeight: FontWeight.w700)),
            ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------- TILE

  Widget _groupTile(SmsGroup g) {
    final hasUnread = g.unreadCount > 0;
    final n = g.unreadCount;
    final radius = BorderRadius.circular(18);

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        type: MaterialType.transparency,
        child: Ink(
          decoration: BoxDecoration(
            color: hasUnread ? Color.lerp(Colors.white, kSmsPrimary, .04) : Colors.white,
            borderRadius: radius,
            border: Border.all(
              color: hasUnread
                  ? kSmsPrimary.withOpacity(.28)
                  : Colors.grey.shade200,
            ),
            boxShadow: [
              BoxShadow(
                color: hasUnread
                    ? kSmsPrimary.withOpacity(.10)
                    : Colors.black.withOpacity(.04),
                blurRadius: 14,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: InkWell(
            borderRadius: radius,
            splashColor: kSmsPrimary.withOpacity(.08),
            highlightColor: kSmsPrimary.withOpacity(.04),
            onTap: () => _openGroup(g),
            onLongPress: () => _editGroup(g),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 4, 12),
              child: Row(
                children: [
                  _avatar(g, hasUnread),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          g.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight:
                            hasUnread ? FontWeight.w800 : FontWeight.w700,
                            color: Colors.black87,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            if (hasUnread) ...[
                              Flexible(
                                child: _chip(
                                  icon: Icons.mark_chat_unread_rounded,
                                  text:
                                  '${n > 99 ? '99+' : n} new message${n == 1 ? '' : 's'}',
                                  color: kSmsPrimary,
                                  bg: kSmsPrimary.withOpacity(.10),
                                ),
                              ),
                              const SizedBox(width: 6),
                            ],
                            _chip(
                              icon: Icons.people_alt_rounded,
                              text: '${g.memberCount}',
                              color: Colors.grey.shade700,
                              bg: Colors.grey.shade100,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  if (hasUnread) ...[
                    const SizedBox(width: 8),
                    _unreadBadge(n),
                  ],
                  PopupMenuButton<String>(
                    tooltip: 'More',
                    icon: Icon(Icons.more_vert_rounded,
                        color: Colors.grey.shade500),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14)),
                    onSelected: (v) {
                      if (v == 'edit') _editGroup(g);
                      if (v == 'delete') _deleteGroup(g);
                    },
                    itemBuilder: (_) => smsGroupMenuItems(),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Avatar + ring. Unread ho to gradient ring (story jaisa)
  Widget _avatar(SmsGroup g, bool hasUnread) {
    return Container(
      padding: const EdgeInsets.all(2.5),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: hasUnread
            ? LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [kSmsPrimary, _kSmsDark],
        )
            : null,
        color: hasUnread ? null : Colors.grey.shade200,
      ),
      child: Container(
        padding: const EdgeInsets.all(2),
        decoration:
        const BoxDecoration(shape: BoxShape.circle, color: Colors.white),
        child: NetworkAvatar(
          url: g.imageUrl,
          radius: 23,
          fallback: const Icon(Icons.groups_rounded, color: kSmsPrimary),
        ),
      ),
    );
  }

  Widget _chip({
    required IconData icon,
    required String text,
    required Color color,
    required Color bg,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: color,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Round badge (WhatsApp style). Fixed height -> kabhi stretch nahi hoga.
  /// 1-9: gol circle, 10+: chhoti pill, 99 ke upar "99+"
  Widget _unreadBadge(int count) {
    final text = count > 99 ? '99+' : '$count';
    return Container(
      height: 24,
      constraints: const BoxConstraints(minWidth: 24),
      padding: EdgeInsets.symmetric(horizontal: text.length > 1 ? 7 : 0),
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: [kSmsPrimary, _kSmsDark]),
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: kSmsPrimary.withOpacity(.35),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Center(
        widthFactor: 1,
        child: Text(
          text,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 12.5,
            fontWeight: FontWeight.w800,
            height: 1,
          ),
        ),
      ),
    );
  }
}

/// ---------------- HELPERS ----------------

/// List item pehli baar aaye to halka fade + slide up
class _EntryAnimation extends StatelessWidget {
  const _EntryAnimation({super.key, required this.index, required this.child});

  final int index;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final ms = 260 + (index.clamp(0, 8) * 45);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: ms),
      curve: Curves.easeOutCubic,
      child: child,
      builder: (_, v, child) => Opacity(
        opacity: v,
        child: Transform.translate(
          offset: Offset(0, (1 - v) * 18),
          child: child,
        ),
      ),
    );
  }
}

/// Loading ke time pulse karta hua placeholder card (no package needed)
class _SkeletonTile extends StatefulWidget {
  const _SkeletonTile();

  @override
  State<_SkeletonTile> createState() => _SkeletonTileState();
}

class _SkeletonTileState extends State<_SkeletonTile>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Widget _bar(double w, double h) => Container(
    width: w,
    height: h,
    decoration: BoxDecoration(
      color: Colors.grey.shade300,
      borderRadius: BorderRadius.circular(8),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: FadeTransition(
        opacity: Tween(begin: .45, end: 1.0).animate(_c),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: Colors.grey.shade200),
          ),
          child: Row(
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.grey.shade300,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _bar(140, 13),
                    const SizedBox(height: 10),
                    _bar(80, 11),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}