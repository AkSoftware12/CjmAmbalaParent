import 'dart:async';
import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_linkify/flutter_linkify.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../constants.dart';

class StudentChatScreen extends StatefulWidget {
  final int id;
  final String msgSendId;
  final int? messageSendPermissionsApp;
  final String name;
  final String designation;

  const StudentChatScreen({
    super.key,
    required this.id,
    required this.messageSendPermissionsApp,
    required this.name,
    required this.msgSendId,
    required this.designation,
  });

  @override
  _ChatScreenState createState() => _ChatScreenState();
}

class _ChatScreenState extends State<StudentChatScreen> with WidgetsBindingObserver {
  final TextEditingController messageController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  final List<MessageModel> _messages = [];

  bool isLoading = false;    // only first-time loader (jab cache bhi nahi hai)
  bool isSending = false;    // prevent multi send
  bool _isFetching = false;  // ✅ ab initial + poll dono ke liye ek hi lock
  int _fetchSeq = 0;         // purane (stale) responses ignore karne ke liye
  String? _lastBody;         // ✅ same response aaye to rebuild skip

  PlatformFile? selectedFile;

  Timer? _pollTimer;
  bool _isActive = true;

  // Replace this with actual logged-in user
  final int currentUserId = 1;
  final String currentUserType = "App\\Models\\Student";

  String get _cacheKey => 'chat_cache_${widget.id}';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    debugPrint('Chat Id ${widget.id}');

    // ✅ 1) cache turant dikhao  2) server se fetch  3) uske BAAD polling start
    _loadCached().then((_) async {
      await _fetchMessages(widget.id, initial: _messages.isEmpty);
      if (mounted) _startAutoFetch();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pollTimer?.cancel();
    _pollTimer = null;
    _scrollController.dispose();
    messageController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _isActive = state == AppLifecycleState.resumed;
    // app wapas aaye to turant refresh
    if (_isActive) _fetchMessages(widget.id);
  }

  // ---------------------------------------------------------------------------
  // Cache + parsing
  // ---------------------------------------------------------------------------

  Future<void> _loadCached() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final cached = prefs.getString(_cacheKey);
      if (cached == null || !mounted) return;

      final list = _parse(cached);
      if (list.isNotEmpty) {
        _lastBody = cached;
        setState(() {
          _messages
            ..clear()
            ..addAll(list.reversed);
        });
      }
    } catch (_) {
      // cache kharab ho to ignore
    }
  }

  List<MessageModel> _parse(String body) {
    try {
      final data = json.decode(body);
      final List raw = (data['messages'] ?? []) as List;
      return raw
          .map((e) => MessageModel.fromJson((e as Map).cast<String, dynamic>()))
          .toList();
    } catch (_) {
      return [];
    }
  }

  // ---------------------------------------------------------------------------
  // Polling
  // ---------------------------------------------------------------------------

  void _startAutoFetch() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      if (!_isActive || _isFetching || isSending) return;
      _fetchMessages(widget.id);
    });
  }

  void _scrollToBottom() {
    if (!_scrollController.hasClients) return;
    _scrollController.animateTo(
      0, // reverse:true => bottom is offset 0
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOut,
    );
  }

  Future<void> _fetchMessages(int id, {bool initial = false}) async {
    // ✅ ek time pe ek hi fetch — ab poll initial response ko discard nahi karega
    if (!mounted || _isFetching) return;
    _isFetching = true;
    final seq = ++_fetchSeq;

    if (initial) setState(() => isLoading = true);

    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('token');

      if (token == null) {
        _showErrorSnackBar('No authentication token found');
        return;
      }

      final sw = Stopwatch()..start();
      final response = await http.get(
        Uri.parse('${ApiRoutes.getUserMessagesConversation}$id'),
        headers: {
          'Authorization': 'Bearer $token',
          'Accept': 'application/json',
        },
      ).timeout(const Duration(seconds: 20));
      debugPrint('FETCH ${response.statusCode} in ${sw.elapsedMilliseconds}ms');

      // unmounted / newer request / send chal raha hai => ignore
      if (!mounted || seq != _fetchSeq || isSending) return;
      if (response.statusCode != 200) return;

      // ✅ kuch naya nahi aaya => setState hi mat karo (smooth scrolling)
      if (response.body == _lastBody) return;

      final parsed = _parse(response.body);

      // backend temporary empty => keep old messages
      if (parsed.isEmpty && _messages.isNotEmpty) return;

      _lastBody = response.body;
      prefs.setString(_cacheKey, response.body); // ✅ agli baar instant dikhega

      setState(() {
        _messages
          ..clear()
          ..addAll(parsed.reversed); // newest-first for reverse:true
      });
    } catch (e) {
      debugPrint('FETCH error: $e'); // network error — purane messages dikhte rahenge
    } finally {
      _isFetching = false;
      if (mounted && isLoading) setState(() => isLoading = false);
    }
  }

  // ---------------------------------------------------------------------------
  // File pick + send
  // ---------------------------------------------------------------------------

  Future<void> _pickFile() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.any,
        allowMultiple: false,
        withData: kIsWeb, // web pe path null hota hai, bytes chahiye
      );

      if (result != null && result.files.isNotEmpty) {
        if (!mounted) return;
        setState(() => selectedFile = result.files.first);
      }
    } catch (e) {
      _showErrorSnackBar('Error picking file: $e');
    }
  }

  Future<void> handleSend() async {
    if (isSending) return;

    final text = messageController.text
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .trim();

    if (text.isEmpty && selectedFile == null) {
      _showErrorSnackBar('Please enter a message or select a file');
      return;
    }

    setState(() => isSending = true);
    final ok = await _sendMessage(text);

    if (!mounted) return;
    setState(() => isSending = false);

    if (ok) {
      _lastBody = null; // ✅ force refresh, taaki optimistic message replace ho jaye
      await _fetchMessages(widget.id);
    }
  }

  /// true = server ne message accept kiya
  Future<bool> _sendMessage(String text) async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('token');

    if (token == null) {
      _showErrorSnackBar('No authentication token found');
      return false;
    }

    final fileToSend = selectedFile;

    // Optimistic UI
    final optimistic = MessageModel(
      senderId: currentUserId,
      senderType: currentUserType,
      senderName: "Me",
      body: text,
      attachmentUrl: fileToSend != null ? "uploading" : null,
      createdAt: DateTime.now().toIso8601String(),
      seenByReceiver: "0",
    );

    setState(() {
      _messages.insert(0, optimistic);
      messageController.clear();
      selectedFile = null;
    });
    _scrollToBottom();

    try {
      final request = http.MultipartRequest('POST', Uri.parse(ApiRoutes.sendMessage));

      request.headers.addAll({
        'Authorization': 'Bearer $token',
        'Accept': 'application/json',
      });

      request.fields['receivers[]'] = widget.msgSendId;
      request.fields['body'] = text;

      if (fileToSend != null) {
        if (fileToSend.path != null && !kIsWeb) {
          request.files.add(await http.MultipartFile.fromPath(
            'attachment',
            fileToSend.path!,
            filename: fileToSend.name,
          ));
        } else if (fileToSend.bytes != null) {
          request.files.add(http.MultipartFile.fromBytes(
            'attachment',
            fileToSend.bytes!,
            filename: fileToSend.name,
          ));
        }
      } else {
        request.fields['attachment'] = '';
      }

      final streamed = await request.send().timeout(const Duration(seconds: 60));
      final response = await http.Response.fromStream(streamed);

      debugPrint('SEND ${response.statusCode}: ${response.body}');

      bool success = response.statusCode == 200 || response.statusCode == 201;
      String? serverMsg;
      try {
        final data = json.decode(response.body);
        if (data is Map) {
          serverMsg = data['message']?.toString();
          if (data['status'] != null && data['status'] != 'success') success = false;
        }
      } catch (_) {
        success = false; // JSON nahi aaya => login page / HTML
      }

      if (!success) {
        _rollback(optimistic, text, fileToSend);
        _showErrorSnackBar(serverMsg ?? 'Failed to send message (${response.statusCode})');
        return false;
      }
      return true;
    } catch (e) {
      _rollback(optimistic, text, fileToSend);
      _showErrorSnackBar('Error sending message: $e');
      return false;
    }
  }

  void _rollback(MessageModel optimistic, String text, PlatformFile? file) {
    if (!mounted) return;
    setState(() {
      _messages.remove(optimistic);
      if (messageController.text.isEmpty) messageController.text = text;
      selectedFile ??= file;
    });
  }

  void _showErrorSnackBar(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: Colors.redAccent),
    );
  }

  Future<void> _openAttachment(String? rawUrl) async {
    if (rawUrl == null || rawUrl.trim().isEmpty) return;
    final uri = Uri.tryParse(rawUrl.trim());
    if (uri == null || !uri.hasScheme) return;

    try {
      final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!launched) await launchUrl(uri, mode: LaunchMode.platformDefault);
    } catch (_) {
      try {
        await launchUrl(uri, mode: LaunchMode.platformDefault);
      } catch (_) {
        _showErrorSnackBar('Could not open attachment');
      }
    }
  }

  Future<void> _onOpen(LinkableElement link) async {
    if (!await launchUrl(Uri.parse(link.url))) {
      _showErrorSnackBar('Could not launch ${link.url}');
    }
  }

  // ---------------------------------------------------------------------------
  // UI
  // ---------------------------------------------------------------------------

  Widget _buildMessage(MessageModel message, bool isMe) {
    final isUploading = message.attachmentUrl == "uploading";

    return Padding(
      padding: isMe ? EdgeInsets.only(left: 25.sp) : EdgeInsets.only(right: 25.sp),
      child: Align(
        alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 4, horizontal: 12),
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 14),
          decoration: BoxDecoration(
            color: isMe ? Colors.grey.shade200 : Colors.grey.shade300,
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(12),
              topRight: const Radius.circular(12),
              bottomLeft: Radius.circular(isMe ? 0 : 12),
              bottomRight: Radius.circular(isMe ? 12 : 0),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.05),
                blurRadius: 5,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
            children: [
              if (message.body.isNotEmpty)
                SelectableLinkify(
                  text: message.body,
                  onOpen: _onOpen,
                  style: TextStyle(
                    fontSize: 14.sp,
                    height: 1.45,
                    color: isMe ? Colors.black : Colors.black87,
                  ),
                  linkStyle: TextStyle(
                    color: Colors.blue,
                    fontSize: 14.sp,
                    height: 1.45,
                    fontWeight: FontWeight.bold,
                    decoration: TextDecoration.underline,
                  ),
                ),
              if (isUploading) ...[
                const SizedBox(height: 6),
                const Text(
                  "Uploading...",
                  style: TextStyle(
                    color: Colors.black54,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              if (!isUploading &&
                  message.attachmentUrl != null &&
                  message.attachmentUrl!.isNotEmpty) ...[
                const SizedBox(height: 8),
                GestureDetector(
                  onTap: () => _openAttachment(message.attachmentUrl),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: isMe ? Colors.grey[200] : Colors.blue[50],
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.attachment,
                            size: 16, color: isMe ? Colors.black : Colors.blueAccent),
                        const SizedBox(width: 4),
                        Text(
                          'View Attachment',
                          style: TextStyle(
                            color: isMe ? Colors.black : Colors.blueAccent,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            decoration: TextDecoration.underline,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 4),
              Text(
                message.createdAt.length >= 16
                    ? message.createdAt.substring(0, 16)
                    : message.createdAt,
                style: TextStyle(
                  color: isMe ? Colors.black : Colors.black54,
                  fontSize: 12,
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
      backgroundColor: Colors.grey[100],
      appBar: AppBar(
        iconTheme: const IconThemeData(color: Colors.white),
        title: Row(
          children: [
            const Padding(
              padding: EdgeInsets.only(right: 5.0),
              child: CircleAvatar(
                radius: 18,
                backgroundImage: NetworkImage(
                  'https://cdn-icons-png.flaticon.com/512/149/149071.png',
                ),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.name,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 14.sp,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(
                    '(${widget.designation})',
                    style: TextStyle(color: Colors.white, fontSize: 12.sp),
                  ),
                ],
              ),
            ),
          ],
        ),
        centerTitle: false,
        backgroundColor: AppColors.primary,
        elevation: 2,
      ),
      body: Column(
        children: [
          Expanded(
            child: (isLoading && _messages.isEmpty)
                ? const Center(child: CircularProgressIndicator())
                : ListView.builder(
              controller: _scrollController,
              reverse: true,
              itemCount: _messages.length,
              itemBuilder: (context, index) {
                final message = _messages[index];
                final isMe = message.senderType == currentUserType;
                return _buildMessage(message, isMe);
              },
            ),
          ),
          if (widget.messageSendPermissionsApp == 1)
            SafeArea(
              child: Card(
                color: Colors.grey.shade200,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                  child: Row(
                    children: [
                      IconButton(
                        icon: Icon(Icons.attach_file, color: AppColors.primary),
                        onPressed: isSending ? null : _pickFile,
                      ),
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(30),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withOpacity(0.05),
                                blurRadius: 5,
                                offset: const Offset(0, 3),
                              ),
                            ],
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: messageController,
                                  minLines: 1,
                                  maxLines: 5,
                                  keyboardType: TextInputType.multiline,
                                  textCapitalization: TextCapitalization.sentences,
                                  style: TextStyle(fontSize: 14.sp, color: Colors.black87),
                                  decoration: InputDecoration(
                                    hintText: 'Type a message...',
                                    hintStyle: TextStyle(
                                        color: Colors.grey.shade400, fontSize: 14.sp),
                                    border: InputBorder.none,
                                    isDense: true,
                                    contentPadding: const EdgeInsets.symmetric(vertical: 6),
                                  ),
                                ),
                              ),
                              if (selectedFile != null)
                                Flexible(
                                  child: Padding(
                                    padding: const EdgeInsets.only(left: 8.0),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Flexible(
                                          child: Text(
                                            selectedFile!.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                                color: Colors.black54, fontSize: 12),
                                          ),
                                        ),
                                        GestureDetector(
                                          onTap: isSending
                                              ? null
                                              : () => setState(() => selectedFile = null),
                                          child: const Padding(
                                            padding: EdgeInsets.only(left: 4),
                                            child: Icon(Icons.close,
                                                size: 16, color: Colors.black54),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      CircleAvatar(
                        backgroundColor: AppColors.primary,
                        child: isSending
                            ? const SizedBox(
                          height: 16,
                          width: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor: AlwaysStoppedAnimation(Colors.white),
                          ),
                        )
                            : IconButton(
                          icon: const Icon(Icons.send, color: Colors.white),
                          onPressed: handleSend,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class MessageModel {
  final int senderId;
  final String senderType;
  final String senderName;
  final String body;
  final String? attachmentUrl;
  final String createdAt;
  final String seenByReceiver;

  MessageModel({
    required this.senderId,
    required this.senderType,
    required this.senderName,
    required this.body,
    required this.attachmentUrl,
    required this.createdAt,
    required this.seenByReceiver,
  });

  factory MessageModel.fromJson(Map<String, dynamic> json) {
    return MessageModel(
      senderId: int.tryParse('${json['sender_id']}') ?? 0,
      senderType: (json['sender_type'] ?? '').toString(),
      senderName: (json['sender_name'] ?? 'Unknown').toString(),
      body: (json['body'] ?? '').toString(),
      attachmentUrl: json['attachment_url']?.toString(),
      createdAt: (json['created_at'] ?? DateTime.now().toIso8601String()).toString(),
      seenByReceiver: (json['seen_by_receiver'] ?? '').toString(),
    );
  }
}