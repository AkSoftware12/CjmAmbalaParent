import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
// TODO: apne project ka sahi path lagao jahan ApiRoutes defined hai
import '../../../constants.dart';
import '../SmsGroup/GroupList/student_sms_group_list.dart';
import '../StudentMsg/StudentTabScreen/student_tab_screen.dart';
// TODO: AdminMsgTabScreen ka sahi path lagao

/// Do cards: "SMS Group" aur "Message" — dono ka apna alag count. Red theme.
class SmsDashboardCards extends StatelessWidget {
  final int groupCount;
  final int messageCount;
  final VoidCallback? onGroupTap;
  final VoidCallback? onMessageTap;

  const SmsDashboardCards({
    super.key,
    required this.groupCount,
    required this.messageCount,
    this.onGroupTap,
    this.onMessageTap,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _CountCard(
          title: 'SMS Group',
          count: groupCount,
          icon: Icons.groups_rounded,
          colors: const [Color(0xFFFF5252), Color(0xFFB71C1C)],
          onTap: onGroupTap,
        ),
        const SizedBox(height: 16),
        _CountCard(
          title: 'Message',
          count: messageCount,
          icon: Icons.chat_bubble_rounded,
          colors: const [Color(0xFFE53935), Color(0xFF7F0000)],
          onTap: onMessageTap,
        ),
      ],
    );
  }
}

class _CountCard extends StatelessWidget {
  final String title;
  final int count;
  final IconData icon;
  final List<Color> colors;
  final VoidCallback? onTap;

  const _CountCard({
    required this.title,
    required this.count,
    required this.icon,
    required this.colors,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(22);
    return Container(
      width: double.infinity,
      height: 120,
      decoration: BoxDecoration(
        borderRadius: radius,
        gradient: LinearGradient(
          colors: colors,
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        boxShadow: [
          BoxShadow(
            color: colors.last.withOpacity(0.45),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: radius,
          onTap: onTap,
          child: Stack(
            children: [
              // Background decorative circles
              Positioned(
                right: -30,
                top: -30,
                child: _circle(110, 0.12),
              ),
              Positioned(
                right: 20,
                bottom: -40,
                child: _circle(90, 0.08),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.2),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Icon(icon, color: Colors.white, size: 30),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                    // Count — 0 ho to kuch nahi dikhega
                    if (count > 0)
                      TweenAnimationBuilder<int>(
                        tween: IntTween(begin: 0, end: count),
                        duration: const Duration(milliseconds: 600),
                        builder: (_, value, __) => value == 0
                            ? const SizedBox.shrink() // animation start me bhi "0" na dikhe
                            : Text(
                          '$value',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 38,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _circle(double size, double opacity) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: Colors.white.withOpacity(opacity),
    ),
  );
}

/// Dashboard screen — counts teacher dashboard API se aate hain.
class DashboardMessageScreen extends StatefulWidget {
  // TODO: `dynamic` ko wahi type se badlo jo AdminMsgTabScreen me hai
  final dynamic messageSendPermissionsApp;

  const DashboardMessageScreen({
    super.key,
    required this.messageSendPermissionsApp,
  });

  @override
  State<DashboardMessageScreen> createState() => _SmsDashboardScreenState();
}

class _SmsDashboardScreenState extends State<DashboardMessageScreen> {
  int smsCount = 0; // SMS Group card  -> group_message_unread
  int messageCount = 0; // Message card -> message_count
  bool isLoading = true;

  @override
  void initState() {
    super.initState();
    fetchData();
  }

  int _toInt(dynamic v) {
    if (v == null) return 0;
    if (v is int) return v;
    if (v is double) return v.toInt();
    return int.tryParse(v.toString()) ?? 0;
  }

  /// Sirf token se dashboard API hit hoti hai — koi body / query param nahi.
  Future<void> fetchData() async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('token');

    // Token hi nahi hai to API hit karne ka matlab nahi
    if (token == null || token.isEmpty) {
      if (!mounted) return;
      setState(() => isLoading = false);
      return;
    }

    try {
      final response = await http.get(
        Uri.parse(ApiRoutes.getDashboard),
        headers: {
          'Authorization': 'Bearer $token',
          'Accept': 'application/json',
        },
      );

      if (!mounted) return;

      if (response.statusCode == 200) {
        final body = json.decode(response.body);
        final data = (body is Map && body['data'] is Map)
            ? body['data'] as Map
            : <String, dynamic>{};
        setState(() {
          messageCount = _toInt(data['message_count']);
          smsCount = _toInt(data['group_message_unread']);
          isLoading = false;
        });
      } else {
        setState(() => isLoading = false);
        debugPrint('Dashboard API error: ${response.statusCode}');
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => isLoading = false);
      debugPrint('Error fetching data: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFFFF5F5),
      appBar: AppBar(
        backgroundColor: const Color(0xFFC62828),
        foregroundColor: Colors.white,
        elevation: 0,
        title: const Text(
          'Messages',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      body: RefreshIndicator(
        color: const Color(0xFFC62828),
        onRefresh: fetchData, // neeche kheench kar refresh
        child: ListView(
          padding: const EdgeInsets.all(16),
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            const Text(
              'Overview',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: Color(0xFF7F0000),
              ),
            ),
            const SizedBox(height: 14),
            if (isLoading)
              const Padding(
                padding: EdgeInsets.only(top: 60),
                child: Center(
                  child: CircularProgressIndicator(color: Color(0xFFC62828)),
                ),
              )
            else
              SmsDashboardCards(
                groupCount: smsCount,
                messageCount: messageCount,
                onGroupTap: () async {
                  await Navigator.push(context, MaterialPageRoute(
                    builder: (_) => const StudentGroupListScreen(),
                  ));
                  fetchData();
                },
                onMessageTap: () async {
                  await Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => StudentMsgTabScreen(
                        messageSendPermissionsApp: widget.messageSendPermissionsApp,
                      ),
                    ),
                  );
                  fetchData(); // wapas aane par count refresh
                },
              ),
          ],
        ),
      ),
    );
  }
}