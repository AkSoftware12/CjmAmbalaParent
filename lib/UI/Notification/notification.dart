import 'package:avi/constants.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:convert';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import '../../CommonCalling/data_not_found.dart';
import '../../CommonCalling/progressbarWhite.dart';
import '../../utils/date_time_utils.dart';
import '../Notice/notice_detail.dart';
// TODO: apne project ke hisaab se sahi path lagayein
import '../SmsGroup/GroupList/student_sms_group_list.dart';

class NotificationScreen extends StatelessWidget {
  const NotificationScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        backgroundColor: AppColors.secondary,
        appBar: AppBar(
          backgroundColor: AppColors.secondary,
          iconTheme: const IconThemeData(color: Colors.white),
          centerTitle: false,
          title: Text(
            'Notifications',
            style: GoogleFonts.poppins(
              color: Colors.white,
              fontSize: 20,
              fontWeight: FontWeight.bold,
            ),
          ),
          bottom: TabBar(
            indicatorColor: Colors.white,
            indicatorWeight: 3,
            labelColor: Colors.white,
            unselectedLabelColor: Colors.white70,
            labelStyle: GoogleFonts.poppins(
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
            unselectedLabelStyle: GoogleFonts.poppins(fontSize: 14),
            tabs: const [
              Tab(text: 'Notice'),
              Tab(text: 'SMS Group'),
            ],
          ),
        ),
        body: const TabBarView(
          children: [
            NoticeTab(),
            GroupNotificationTab(),
          ],
        ),
      ),
    );
  }
}

/* ============================ COMMON HELPERS ============================ */

String parseHtmlString(String htmlText) {
  return htmlText
      .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'</p>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'<[^>]*>'), '')
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .trim();
}

Future<String?> _getToken() async {
  final prefs = await SharedPreferences.getInstance();
  return prefs.getString('token');
}

/// Dono tabs ka same card design
class _NotificationCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  final String date;
  final bool isRead;
  final VoidCallback? onTap;

  const _NotificationCard({
    required this.icon,
    required this.title,
    required this.message,
    required this.date,
    required this.isRead,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Card(
        margin: const EdgeInsets.symmetric(vertical: 5, horizontal: 8),
        elevation: 3,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
        child: ListTile(
          contentPadding: const EdgeInsets.all(3),
          leading: Container(
            width: 30.sp,
            height: 30.sp,
            decoration: BoxDecoration(
              color: AppColors.primary.withOpacity(0.1),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: AppColors.primary),
          ),
          title: Text(
            title,
            style: GoogleFonts.poppins(
              fontSize: 13.sp,
              fontWeight: isRead ? FontWeight.normal : FontWeight.bold,
            ),
          ),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(message, style: GoogleFonts.poppins(fontSize: 11.sp)),
              Text(
                date,
                style: GoogleFonts.poppins(fontSize: 9.sp, color: Colors.grey),
              ),
            ],
          ),
          // Unread ho to "New" badge
          trailing: isRead
              ? null
              : Container(
            margin: const EdgeInsets.only(right: 8),
            padding:
            const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: Colors.red,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              'New',
              style: GoogleFonts.poppins(
                color: Colors.white,
                fontSize: 9.sp,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/* ================================ NOTICE TAB ================================ */

class NoticeTab extends StatefulWidget {
  const NoticeTab({super.key});

  @override
  State<NoticeTab> createState() => _NoticeTabState();
}

class _NoticeTabState extends State<NoticeTab>
    with AutomaticKeepAliveClientMixin {
  bool isLoading = false;
  List notifications = [];

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    fetchNotices();
  }

  Future<void> fetchNotices() async {
    setState(() => isLoading = true);
    try {
      final token = await _getToken();
      final response = await http.get(
        Uri.parse(ApiRoutes.notifications),
        headers: {'Authorization': 'Bearer $token'},
      );

      if (response.statusCode == 200) {
        final jsonResponse = json.decode(response.body);
        notifications = jsonResponse['notifications'] ?? [];
      }
    } catch (e) {
      debugPrint('Notice error: $e');
    }
    if (mounted) setState(() => isLoading = false);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);

    if (isLoading) return WhiteCircularProgressWidget();

    if (notifications.isEmpty) {
      return Center(
        child: DataNotFoundWidget(title: 'Notification Not Available.'),
      );
    }

    return RefreshIndicator(
      onRefresh: fetchNotices,
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.zero,
        itemCount: notifications.length,
        itemBuilder: (context, index) {
          final n = notifications[index];
          return _NotificationCard(
            icon: Icons.notifications,
            title: n['title']?.toString() ?? '',
            message: parseHtmlString(n['description'] ?? ''),
            date: AppDateTimeUtils.date(n['date'] ?? ''),
            isRead: n['isRead'] == true,
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => NotificationDetailScreen(
                    noticeId: n['id'].toString(),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

/* ============================= SMS GROUP TAB ============================= */

class GroupNotificationTab extends StatefulWidget {
  const GroupNotificationTab({super.key});

  @override
  State<GroupNotificationTab> createState() => _GroupNotificationTabState();
}

class _GroupNotificationTabState extends State<GroupNotificationTab>
    with AutomaticKeepAliveClientMixin {
  final ScrollController _scrollController = ScrollController();

  bool isLoading = false;
  bool isLoadingMore = false;
  List groupNotifications = [];
  int currentPage = 1;
  int lastPage = 1;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    fetchGroupNotifications();
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scrollController.position.pixels >=
        _scrollController.position.maxScrollExtent - 200 &&
        !isLoadingMore &&
        currentPage < lastPage) {
      fetchGroupNotifications(page: currentPage + 1);
    }
  }

  Future<void> fetchGroupNotifications({int page = 1}) async {
    setState(() {
      if (page == 1) {
        isLoading = true;
      } else {
        isLoadingMore = true;
      }
    });

    try {
      final token = await _getToken();
      final response = await http.get(
        Uri.parse('${ApiRoutes.groupNotifications}?page=$page'),
        headers: {
          'Authorization': 'Bearer $token',
          'Accept': 'application/json',
        },
      );

      if (response.statusCode == 200) {
        final jsonResponse = json.decode(response.body);
        final List data = jsonResponse['data'] ?? [];
        final meta = jsonResponse['meta'] ?? {};

        if (page == 1) {
          groupNotifications = data;
        } else {
          groupNotifications.addAll(data);
        }
        currentPage = meta['current_page'] ?? page;
        lastPage = meta['last_page'] ?? page;
      }
    } catch (e) {
      debugPrint('Group notification error: $e');
    }

    if (mounted) {
      setState(() {
        isLoading = false;
        isLoadingMore = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);

    if (isLoading) return WhiteCircularProgressWidget();

    if (groupNotifications.isEmpty) {
      return RefreshIndicator(
        onRefresh: () => fetchGroupNotifications(),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            SizedBox(height: 150.sp),
            DataNotFoundWidget(title: 'Group Notification Not Available.'),
          ],
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: () => fetchGroupNotifications(),
      child: ListView.builder(
        controller: _scrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.zero,
        itemCount: groupNotifications.length + (isLoadingMore ? 1 : 0),
        itemBuilder: (context, index) {
          if (index == groupNotifications.length) {
            return const Padding(
              padding: EdgeInsets.all(12),
              child: Center(
                child: CircularProgressIndicator(color: Colors.white),
              ),
            );
          }

          final n = groupNotifications[index];
          return _NotificationCard(
            icon: Icons.groups,
            title: n['title']?.toString() ?? '',
            message: n['message']?.toString() ?? '',
            date: AppDateTimeUtils.date(n['created_at'] ?? ''),
            isRead: n['is_read'] == true,
            onTap: () async {
              await Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => const StudentGroupListScreen(),
                ),
              );
              // wapas aane par list refresh (read status update ho jaye)
              if (mounted) fetchGroupNotifications();
            },
          );
        },
      ),
    );
  }
}