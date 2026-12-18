import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:http/http.dart' as http;
import '/constants.dart';

/// Forgot Password screen.
/// User sirf apna Adm. No daalta hai, aur backend password
/// student ke registered email par bhej deta hai.
///
/// API: POST /api/forgot-password-credentials  (form-data: admission_no)
/// Response: { "success": true, "message": "Kindly check the email id ..." }
const String _forgotPasswordUrl =
    'https://softcjm.cjmambala.co.in/api/forgot-password-credentials';

class ForgotPasswordScreen extends StatefulWidget {
  final String initialUserId;

  const ForgotPasswordScreen({super.key, this.initialUserId = ''});

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  late final TextEditingController _admNoController;
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    // Login page se aaya text sirf tab bharein jab woh pure digits ho
    final String initial = widget.initialUserId.trim();
    _admNoController = TextEditingController(
      text: RegExp(r'^\d+$').hasMatch(initial) ? initial : '',
    );
  }

  @override
  void dispose() {
    _admNoController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() => _isLoading = true);

    try {
      // Postman jaisa hi form-data (multipart) request
      final request = http.MultipartRequest('POST', Uri.parse(_forgotPasswordUrl))
        ..headers['Accept'] = 'application/json'
        ..fields['admission_no'] = _admNoController.text.trim();

      final streamed =
      await request.send().timeout(const Duration(seconds: 20));
      final response = await http.Response.fromStream(streamed);
      debugPrint('Forgot password response: ${response.body}');

      Map<String, dynamic> jsonResponse = {};
      try {
        jsonResponse = json.decode(response.body) as Map<String, dynamic>;
      } catch (_) {}

      final String message = (jsonResponse['message'] ?? '').toString();

      if (response.statusCode == 200 && jsonResponse['success'] == true) {
        _showResultDialog(
          success: true,
          message: message.isNotEmpty
              ? message
              : 'Your password has been sent to your registered email address.',
        );
      } else {
        _showResultDialog(
          success: false,
          message: message.isNotEmpty
              ? message
              : 'No student found with this Adm. No. Please check and try again.',
        );
      }
    } catch (e) {
      debugPrint('Forgot password error: $e');
      _showResultDialog(
        success: false,
        message:
        'Something went wrong. Please check your internet connection and try again.',
      );
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  /// Message ko dikhata hai, aur usme jo email id hai use bold kar deta hai.
  Widget _buildMessage(String message) {
    final TextStyle normal = TextStyle(
      fontSize: 13.sp,
      color: Colors.grey.shade700,
      height: 1.4,
    );
    final TextStyle bold = normal.copyWith(
      fontWeight: FontWeight.w700,
      color: Colors.black87,
    );

    final RegExp emailRegex =
    RegExp(r'[A-Za-z0-9._%+]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}');

    final List<TextSpan> spans = [];
    int start = 0;
    for (final match in emailRegex.allMatches(message)) {
      if (match.start > start) {
        spans.add(TextSpan(text: message.substring(start, match.start)));
      }
      spans.add(TextSpan(text: match.group(0), style: bold));
      start = match.end;
    }
    if (start < message.length) {
      spans.add(TextSpan(text: message.substring(start)));
    }

    return Text.rich(
      TextSpan(style: normal, children: spans),
      textAlign: TextAlign.center,
    );
  }

  void _showResultDialog({required bool success, required String message}) {
    if (!mounted) return;
    final Color color = success ? Colors.green : Colors.red;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        child: Padding(
          padding: EdgeInsets.fromLTRB(20.sp, 24.sp, 20.sp, 16.sp),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                height: 64.sp,
                width: 64.sp,
                decoration: BoxDecoration(
                  color: color.withOpacity(0.12),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  success
                      ? Icons.mark_email_read_rounded
                      : Icons.error_outline_rounded,
                  color: color,
                  size: 34.sp,
                ),
              ),
              SizedBox(height: 14.sp),
              Text(
                success ? 'Password Reset Successful' : 'Oops!',
                style: TextStyle(
                  fontSize: 18.sp,
                  fontWeight: FontWeight.w700,
                ),
              ),
              SizedBox(height: 8.sp),
              _buildMessage(message),
              SizedBox(height: 20.sp),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: success ? AppColors.secondary : color,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    minimumSize: Size(double.infinity, 44.sp),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed: () {
                    Navigator.of(ctx).pop(); // close dialog
                    if (success) Navigator.of(context).pop(); // back to login
                  },
                  child: Text(
                    success ? 'Back to Login' : 'Try Again',
                    style: TextStyle(
                      fontSize: 14.sp,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      resizeToAvoidBottomInset: true,
      appBar: AppBar(
        backgroundColor: AppColors.primary,
        elevation: 0,
        centerTitle: true,
        iconTheme: const IconThemeData(color: Colors.white),
        leading: IconButton(
          icon: const Icon(CupertinoIcons.back),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          'Forgot Password',
          style: TextStyle(
            color: Colors.white,
            fontSize: 17.sp,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.symmetric(horizontal: 22.sp, vertical: 28.sp),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // ---------- Illustration ----------
                Center(
                  child: Container(
                    height: 110.sp,
                    width: 110.sp,
                    decoration: BoxDecoration(
                      color: AppColors.primary.withOpacity(0.08),
                      shape: BoxShape.circle,
                    ),
                    child: Center(
                      child: Container(
                        height: 78.sp,
                        width: 78.sp,
                        decoration: BoxDecoration(
                          color: AppColors.primary.withOpacity(0.15),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.lock_reset_rounded,
                          size: 42.sp,
                          color: AppColors.primary,
                        ),
                      ),
                    ),
                  ),
                ),
                SizedBox(height: 22.sp),

                // ---------- Heading ----------
                Text(
                  'Forgot your password?',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 20.sp,
                    fontWeight: FontWeight.w700,
                    color: Colors.black87,
                  ),
                ),
                SizedBox(height: 8.sp),
                Text(
                  "Don't worry! Enter your Admission Number and we'll send your password to your registered email.",
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13.sp,
                    color: Colors.grey.shade600,
                    height: 1.45,
                  ),
                ),
                SizedBox(height: 32.sp),

                // ---------- Adm. No field ----------
                Text(
                  'Admission Number',
                  style: TextStyle(
                    fontSize: 13.sp,
                    fontWeight: FontWeight.w600,
                    color: Colors.black87,
                  ),
                ),
                SizedBox(height: 8.sp),
                TextFormField(
                  controller: _admNoController,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  textInputAction: TextInputAction.done,
                  onFieldSubmitted: (_) {
                    if (!_isLoading) _submit();
                  },
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                  ),
                  decoration: InputDecoration(
                    filled: true,
                    fillColor: Colors.grey.shade100,
                    prefixIcon: Icon(
                      CupertinoIcons.number_square_fill,
                      color: AppColors.primary,
                    ),
                    hintText: 'Enter Adm. No',
                    hintStyle: TextStyle(
                      color: Colors.grey.shade500,
                      fontSize: 15,
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      vertical: 16,
                      horizontal: 14,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide.none,
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(color: Colors.grey.shade200),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide:
                      BorderSide(color: AppColors.primary, width: 1.6),
                    ),
                    errorBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(color: Colors.red),
                    ),
                    focusedErrorBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide:
                      const BorderSide(color: Colors.red, width: 1.6),
                    ),
                  ),
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return 'Please enter your Adm. No';
                    }
                    return null;
                  },
                ),
                SizedBox(height: 16.sp),

                // ---------- Info note ----------
                Container(
                  padding: EdgeInsets.all(12.sp),
                  decoration: BoxDecoration(
                    color: Colors.blue.shade50,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.blue.shade100),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.mail_outline_rounded,
                        size: 20.sp,
                        color: Colors.blue.shade700,
                      ),
                      SizedBox(width: 10.sp),
                      Expanded(
                        child: Text(
                          'Your password will be sent only to the email address registered with the school.',
                          style: TextStyle(
                            fontSize: 12.sp,
                            color: Colors.blue.shade900,
                            height: 1.4,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(height: 28.sp),

                // ---------- Submit button ----------
                SizedBox(
                  height: 50.sp,
                  child: ElevatedButton(
                    onPressed: _isLoading ? null : _submit,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.secondary,
                      disabledBackgroundColor:
                      AppColors.secondary.withOpacity(0.7),
                      foregroundColor: Colors.white,
                      elevation: 2,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    child: _isLoading
                        ? SizedBox(
                      height: 22.sp,
                      width: 22.sp,
                      child: const CircularProgressIndicator(
                        strokeWidth: 2.5,
                        color: Colors.white,
                      ),
                    )
                        : Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          'Send Password',
                          style: TextStyle(
                            fontSize: 16.sp,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        SizedBox(width: 8.sp),
                        Icon(Icons.send_rounded, size: 18.sp),
                      ],
                    ),
                  ),
                ),
                SizedBox(height: 18.sp),

                // ---------- Back to login ----------
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      'Remember your password? ',
                      style: TextStyle(
                        fontSize: 13.sp,
                        color: Colors.grey.shade600,
                      ),
                    ),
                    GestureDetector(
                      onTap: () => Navigator.pop(context),
                      child: Text(
                        'Login',
                        style: TextStyle(
                          fontSize: 13.sp,
                          color: AppColors.primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}