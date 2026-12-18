import 'dart:async';

import 'package:flutter/material.dart';

import 'group_message_api.dart';
import 'sms_group_common.dart';

/// Shared look & small widgets for the SMS group detail screens.

/// ---------------- THEME HELPERS ----------------
const kSmsBg = Color(0xFFF5F6FA);
const kSmsText = Color(0xFF1E2330);
const kSmsMuted = Color(0xFF8A90A2);

Color smsDarken(Color c, [double amt = .14]) {
  final hsl = HSLColor.fromColor(c);
  return hsl.withLightness((hsl.lightness - amt).clamp(0.0, 1.0)).toColor();
}

LinearGradient get smsPrimaryGradient => LinearGradient(
  colors: [kSmsPrimary, smsDarken(kSmsPrimary)],
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
);

BoxDecoration smsCardDeco({double radius = 18}) => BoxDecoration(
  color: Colors.white,
  borderRadius: BorderRadius.circular(radius),
  boxShadow: [
    BoxShadow(
      color: Colors.black.withAlpha(12),
      blurRadius: 16,
      offset: const Offset(0, 6),
    ),
  ],
);

/// ---------------- SMALL HELPERS ----------------
String smsErrText(Object e) {
  if (e is GroupMessageException) return e.message;
  if (e is TimeoutException) return 'Request timed out. Please try again.';
  return SmsGroupApi.errorText(e);
}

String _two(int n) => n.toString().padLeft(2, '0');

/// 26-11-2026 10:40 AM
String smsFmtDateTime(DateTime? d) {
  if (d == null) return '';
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  return '${_two(d.day)}-${_two(d.month)}-${d.year} '
      '${_two(h)}:${_two(d.minute)} ${d.hour < 12 ? 'AM' : 'PM'}';
}

/// 26-11-2026 10:40
String smsFmtDateTime24(DateTime? d) {
  if (d == null) return '';
  return '${_two(d.day)}-${_two(d.month)}-${d.year} '
      '${_two(d.hour)}:${_two(d.minute)}';
}

String smsInitial(String name) =>
    name.trim().isNotEmpty ? name.trim()[0].toUpperCase() : '?';

const kSmsPinkSoft = Color(0xFFFFEBEE);
const kSmsPinkBorder = Color(0xFFF8D7DA);

/// Round avatar with a pink person-icon fallback (as in the report design).
Widget smsPersonAvatar(String? url, double radius) => NetworkAvatar(
  url: url ?? '',
  radius: radius,
  backgroundColor: const Color(0xFFFFCDD2),
  fallback: Icon(Icons.person_rounded,
      color: kSmsPrimary, size: radius * 0.95),
);


/// ---------------- SHARED: EMPTY / ERROR STATE ----------------
class SmsEmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final String? actionText;
  final IconData actionIcon;
  final VoidCallback? onAction;
  const SmsEmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.actionText,
    this.actionIcon = Icons.edit_rounded,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 96,
              height: 96,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: kSmsPrimary.withAlpha(20),
              ),
              child: Center(
                child: Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: smsPrimaryGradient,
                  ),
                  child: Icon(icon, color: Colors.white, size: 30),
                ),
              ),
            ),
            const SizedBox(height: 18),
            Text(title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                    fontSize: 17, fontWeight: FontWeight.w700, color: kSmsText)),
            const SizedBox(height: 6),
            Text(subtitle,
                textAlign: TextAlign.center,
                style:
                const TextStyle(fontSize: 13, color: kSmsMuted, height: 1.4)),
            if (actionText != null) ...[
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: onAction,
                icon: Icon(actionIcon, size: 18),
                label: Text(actionText!),
                style: FilledButton.styleFrom(
                  backgroundColor: kSmsPrimary,
                  padding:
                  const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class SmsErrorState extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;
  const SmsErrorState({
    super.key,
    required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) => SmsEmptyState(
    icon: Icons.cloud_off_rounded,
    title: 'Could not load data',
    subtitle: message,
    actionText: 'Retry',
    actionIcon: Icons.refresh_rounded,
    onAction: onRetry,
  );
}

class SmsLoader extends StatelessWidget {
  const SmsLoader({super.key});

  @override
  Widget build(BuildContext context) => const Center(
    child: Padding(
      padding: EdgeInsets.all(16),
      child: SizedBox(
        width: 26,
        height: 26,
        child: CircularProgressIndicator(strokeWidth: 2.6, color: kSmsPrimary),
      ),
    ),
  );
}


class SmsSectionTitle extends StatelessWidget {
  final String text;
  const SmsSectionTitle(this.text, {super.key});

  @override
  Widget build(BuildContext context) {
    return Text(text.toUpperCase(),
        style: const TextStyle(
            fontSize: 11.5,
            letterSpacing: 1.1,
            fontWeight: FontWeight.w700,
            color: kSmsMuted));
  }
}
