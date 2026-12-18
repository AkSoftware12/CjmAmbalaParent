import 'package:flutter/material.dart';

import 'create_update_sms_group_screen.dart';
import 'group_message_api.dart';
import 'sms_group_common.dart';
import 'sms_group_compose_tab.dart';
import 'sms_group_inbox_tab.dart';
import 'sms_group_report_tab.dart';
import 'sms_group_ui.dart';
import 'sms_message_report_screen.dart';

/// ---------------- GROUP DETAIL SCREEN ----------------
/// Tabs: Inbox | Compose | Report
/// Returns `true` if group changed.
class SmsGroupDetailScreen extends StatefulWidget {
  final SmsGroup group;

  /// Teachers can delete a sent message only within 180 minutes.
  /// Pass false for admin / principal (can delete any time).
  final bool isTeacher;

  const SmsGroupDetailScreen({
    super.key,
    required this.group,
    this.isTeacher = true,
  });

  @override
  State<SmsGroupDetailScreen> createState() => _SmsGroupDetailScreenState();
}

class _SmsGroupDetailScreenState extends State<SmsGroupDetailScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabCtrl = TabController(length: 3, vsync: this);
  late final GroupMessagesStore _store =
  GroupMessagesStore(widget.group.id);
  late String _name = widget.group.name;
  bool _changed = false;

  @override
  void initState() {
    super.initState();
    _store.loadPage(1);
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    _store.dispose();
    super.dispose();
  }

  Future<void> _editGroupName() async {
    final updated = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => CreateSmsGroupScreen(groupId: widget.group.id),
      ),
    );
    if (updated != true || !mounted) return;
    showSmsToast(context, 'Group updated');
    Navigator.pop(context, true);
  }

  Future<void> _deleteGroup() async {
    final ok = await showGroupDeleteDialog(
      context,
      groupName: _name,
      memberCount: widget.group.memberCount,
    );
    if (!ok || !mounted) return;
    try {
      final msg = await runWithLoader(
          context, () => SmsGroupApi.deleteGroup(widget.group.id));
      if (!mounted) return;
      showSmsToast(context, msg ?? 'Group deleted');
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showSmsToast(context, smsErrText(e), error: true);
    }
  }

  void _openMessage(GroupMessage m) {
    // Navigator.push(
    //   context,
    //   MaterialPageRoute(builder: (_) => SmsMessageReportScreen(message: m)),
    // );
  }

  @override
  Widget build(BuildContext context) {
    return PopScopeCompat(
      onBack: () => Navigator.pop(context, _changed),
      child: Scaffold(
        backgroundColor: kSmsBg,
        appBar: AppBar(
          elevation: 0,
          scrolledUnderElevation: 0,
          titleSpacing: 0,
          backgroundColor: kSmsPrimary,
          foregroundColor: Colors.white,
          flexibleSpace:
          Container(decoration: BoxDecoration(gradient: smsPrimaryGradient)),
          leading:
          BackButton(onPressed: () => Navigator.pop(context, _changed)),
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border:
                  Border.all(color: Colors.white.withAlpha(180), width: 2),
                ),
                child: NetworkAvatar(
                  url: widget.group.imageUrl,
                  radius: 19,
                  backgroundColor: Colors.white,
                  fallback:
                  const Icon(Icons.groups, color: kSmsPrimary, size: 24),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 17, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 3),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: Colors.white.withAlpha(45),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.people_alt_rounded,
                              size: 11, color: Colors.white),
                          const SizedBox(width: 4),
                          Text('${widget.group.memberCount} members',
                              style: const TextStyle(
                                  fontSize: 10.5,
                                  color: Colors.white,
                                  fontWeight: FontWeight.w600)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          actions: [
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert_rounded),
              onSelected: (v) {
                if (v == 'edit') _editGroupName();
                if (v == 'delete') _deleteGroup();
              },
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14)),
              itemBuilder: (_) => smsGroupMenuItems(),
            ),
          ],
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(62),
            child: Container(
              height: 46,
              margin: const EdgeInsets.fromLTRB(14, 2, 14, 14),
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: Colors.black.withAlpha(30),
                borderRadius: BorderRadius.circular(14),
              ),
              child: TabBar(
                controller: _tabCtrl,
                indicatorSize: TabBarIndicatorSize.tab,
                dividerColor: Colors.transparent,
                overlayColor: WidgetStateProperty.all(Colors.transparent),
                indicator: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(10),
                  boxShadow: [
                    BoxShadow(
                        color: Colors.black.withAlpha(30),
                        blurRadius: 8,
                        offset: const Offset(0, 2)),
                  ],
                ),
                labelColor: kSmsPrimary,
                unselectedLabelColor: Colors.white,
                labelStyle: const TextStyle(
                    fontSize: 12.5, fontWeight: FontWeight.w700),
                unselectedLabelStyle: const TextStyle(
                    fontSize: 12.5, fontWeight: FontWeight.w500),
                tabs: const [
                  _TabLabel(icon: Icons.inbox_rounded, text: 'Inbox'),
                  _TabLabel(icon: Icons.edit_rounded, text: 'Compose'),
                  // _TabLabel(icon: Icons.insights_rounded, text: 'Sms Report'),
                ],
              ),
            ),
          ),
        ),
        body: TabBarView(
          controller: _tabCtrl,
          children: [
            SmsInboxTab(onCompose: () => _tabCtrl.animateTo(1)),
            SmsComposeTab(
              group: widget.group,
              onSent: () {
                _store.loadPage(1); // newest message is on page 1
                _tabCtrl.animateTo(2); // Report tab
              },
            ),
            // SmsReportTab(
            //   store: _store,
            //   onOpen: _openMessage,
            //   isTeacher: widget.isTeacher,
            // ),
          ],
        ),
      ),
    );
  }
}

class _TabLabel extends StatelessWidget {
  final IconData icon;
  final String text;
  const _TabLabel({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    return Tab(
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 16),
          const SizedBox(width: 6),
          Flexible(child: Text(text.toUpperCase(), overflow: TextOverflow.ellipsis)),
        ],
      ),
    );
  }
}