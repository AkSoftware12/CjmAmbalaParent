import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../constants.dart';
import '../UI/Auth/login_screen.dart';

class SessionGuard {
  static bool _dialogShowing = false;

  /// Returns `true` if caller should proceed, `false` if session was
  /// invalidated (user already redirected to LoginPage).
  static Future<bool> check(BuildContext context) async {
    final prefs = await SharedPreferences.getInstance();

    final token = prefs.getString('token');
    final newUsertoken = prefs.getString('newusertoken');
    final teacherToken = prefs.getString('teachertoken');

    String? type;
    String? bearer;
    if (token != null && token.isNotEmpty) {
      type = 'student';
      bearer = token;
    } else if (newUsertoken != null && newUsertoken.isNotEmpty) {
      type = 'student';
      bearer = newUsertoken;
    } else if (teacherToken != null && teacherToken.isNotEmpty) {
      type = 'teacher';
      bearer = teacherToken;
    }

    if (type == null || bearer == null) return true;

    final studentId = prefs.getString('selected_student_id');
    if (studentId == null || studentId.isEmpty) return true;

    final result = await _verify(id: studentId, type: type, bearer: bearer);
    if (result == null) return true;

    await _clearSession(prefs);
    if (!context.mounted) return false;
    await _showForceLogoutDialog(
      context,
      result['message']?.toString() ??
          'Your password was changed. Please login again.',
    );
    if (!context.mounted) return false;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginPage()),
      (route) => false,
    );
    return false;
  }

  static Future<Map<String, dynamic>?> _verify({
    required String id,
    required String type,
    required String bearer,
  }) async {
    try {
      final uri = Uri.parse('${ApiRoutes.verifyToken}?id=$id&type=$type');
      debugPrint('[verify-token] POST $uri');
      final response = await http
          .post(uri, headers: {'Authorization': 'Bearer $bearer'})
          .timeout(const Duration(seconds: 10));
      debugPrint('[verify-token] status=${response.statusCode}');
      debugPrint('[verify-token] body=${response.body}');
      if (response.statusCode != 401) return null;
      try {
        final decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic>) return decoded;
      } catch (_) {}
      return <String, dynamic>{};
    } catch (e) {
      debugPrint('[verify-token] error: $e');
      return null;
    }
  }

  static Future<void> _clearSession(SharedPreferences prefs) async {
    final selectedId = prefs.getString('selected_student_id');
    final historyJson = prefs.getString('loginHistory');
    if (historyJson != null && selectedId != null) {
      try {
        final history =
            List<Map<String, dynamic>>.from(jsonDecode(historyJson) as List);
        history.removeWhere(
          (e) => e['student_id']?.toString() == selectedId,
        );
        await prefs.setString('loginHistory', jsonEncode(history));
      } catch (_) {}
    }
    await prefs.remove('token');
    await prefs.remove('newusertoken');
    await prefs.remove('teachertoken');
    await prefs.remove('alumniToken');
    await prefs.remove('selected_student_id');
    await prefs.remove('studentList');
    await prefs.remove('user_role');
  }

  static Future<void> _showForceLogoutDialog(
    BuildContext context,
    String message,
  ) async {
    if (_dialogShowing) return;
    _dialogShowing = true;
    try {
      await showDialog(
        context: context,
        barrierDismissible: false,
        barrierColor: Colors.black.withOpacity(0.6),
        builder: (ctx) => Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: EdgeInsets.symmetric(horizontal: 24.sp),
          child: Container(
            padding: EdgeInsets.fromLTRB(20.sp, 48.sp, 20.sp, 20.sp),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(24),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.15),
                  blurRadius: 24,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.topCenter,
              children: [
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(height: 16.sp),
                    Text(
                      'Session Ended',
                      style: GoogleFonts.poppins(
                        fontSize: 15.sp,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF1A1A1A),
                      ),
                    ),
                    SizedBox(height: 8.sp),
                    Text(
                      message,
                      textAlign: TextAlign.center,
                      style: GoogleFonts.poppins(
                        fontSize: 10.sp,
                        fontWeight: FontWeight.w400,
                        color: Colors.grey.shade700,
                        height: 1.5,
                      ),
                    ),
                    SizedBox(height: 18.sp),
                    SizedBox(
                      width: double.infinity,
                      height: 42,
                      child: ElevatedButton(
                        onPressed: () => Navigator.of(ctx).pop(),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primary,
                          foregroundColor: Colors.white,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: Text(
                          'Login Again',
                          style: GoogleFonts.poppins(
                            fontSize: 12.sp,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.3,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                Positioned(
                  top: -40,
                  child: Container(
                    width: 76,
                    height: 76,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        colors: [
                          AppColors.primary,
                          AppColors.primary.withOpacity(0.75),
                        ],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.primary.withOpacity(0.35),
                          blurRadius: 18,
                          offset: const Offset(0, 6),
                        ),
                      ],
                      border: Border.all(color: Colors.white, width: 4),
                    ),
                    child: const Icon(
                      Icons.lock_reset_rounded,
                      color: Colors.white,
                      size: 38,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    } finally {
      _dialogShowing = false;
    }
  }
}