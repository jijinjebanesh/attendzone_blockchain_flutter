import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:attendzone_bc/Api/Api.dart';
import 'package:attendzone_bc/Api/project_chat_api.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:open_file/open_file.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:record/record.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:socket_io_client/socket_io_client.dart' as io;
import 'package:flutter/services.dart';

class ChatScreen extends StatefulWidget {
  final String projectId;
  final String projectName;
  final String? senderEmail;

  const ChatScreen({
    super.key,
    required this.projectId,
    required this.projectName,
    this.senderEmail,
  });

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final ProjectChatApi _api = ProjectChatApi();
  final TextEditingController _text = TextEditingController();
  final ScrollController _scroll = ScrollController();
  final AudioRecorder _recorder = AudioRecorder();

  io.Socket? _socket;
  Timer? _typingTimer;
  Timer? _recordingTimer;

  List<ProjectChatMessage> _messages = [];
  ProjectChatMessage? _replyTo;
  Set<String> _typingUsers = {};
  Set<String> _onlineUsers = {};
  Map<String, String> _names = {};

  bool _loading = true;
  bool _connected = false;
  bool _typingSent = false;
  bool _recording = false;
  Duration _recordDuration = Duration.zero;
  String _userId = '';
  String _userName = '';
  String _userEmail = '';
  String _token = '';
  String? _error;
  bool _disposed = false;

  @override
  void initState() {
    super.initState();
    _init();
  }

  void _safeSetState(VoidCallback fn) {
    if (!mounted || _disposed) return;
    setState(fn);
  }

  @override
  void dispose() {
    _disposed = true;
    _typingTimer?.cancel();
    _recordingTimer?.cancel();
    _text.dispose();
    _scroll.dispose();
    _recorder.dispose();
    _socket?.clearListeners();
    _socket?.disconnect();
    _socket?.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    try {
      if (widget.projectId.trim().isEmpty) throw Exception('Missing projectId');
      final prefs = await SharedPreferences.getInstance();
      _token = prefs.getString('token') ?? '';
      _userId = prefs.getString('userid') ?? '';
      _userName = prefs.getString('username') ?? '';
      _userEmail = widget.senderEmail ?? prefs.getString('email') ?? '';
      if (_token.isEmpty || _userId.isEmpty) throw Exception('Please login again');
      await _loadMessages();
      _connect();
    } catch (e) {
      if (!mounted) return;
      _safeSetState(() {
        _loading = false;
        _error = '$e';
      });
    }
  }

  Future<void> _loadMessages() async {
    final list = await _api.getMessages(widget.projectId);
    for (final m in list) {
      if (m.sender != null) _names[m.sender!.id] = m.sender!.name;
    }
    list.sort((a, b) => (a.createdAt ?? DateTime(0)).compareTo(b.createdAt ?? DateTime(0)));
    if (!mounted) return;
    _safeSetState(() {
      _messages = list;
      _loading = false;
    });
    _markUnread();
    WidgetsBinding.instance.addPostFrameCallback((_) => _jumpBottom());
  }

  void _connect() {
    _socket = io.io(
      devUrl,
      io.OptionBuilder()
          .setTransports(['websocket'])
          .setAuth({'token': _token})
          .setExtraHeaders({'x-auth-token': _token})
          .disableAutoConnect()
          .build(),
    );
    _socket?.connect();
    _socket?.onConnect((_) {
      if (!mounted) return;
      _safeSetState(() => _connected = true);
      _socket?.emit('joinProject', {'projectId': widget.projectId});
    });
    _socket?.onDisconnect((_) => mounted ? _safeSetState(() => _connected = false) : null);
    _socket?.on('newMessage', (d) => _onNewMessage(_map(d)));
    _socket?.on('reactionUpdate', (d) => _onReaction(_map(d)));
    _socket?.on('pollUpdated', (d) => _onPoll(_map(d)));
    _socket?.on('messageRead', (d) => _onRead(_map(d)));
    _socket?.on('typing', (d) => _onTyping(_map(d)));
    _socket?.on('presenceUpdate', (d) => _onPresence(_map(d)));
    _socket?.on('messageError', (d) => _onMessageError(_map(d)));
  }

  void _onNewMessage(Map<String, dynamic>? data) {
    if (data == null) return;
    final m = ProjectChatMessage.fromJson(data);
    if (m.projectId.isNotEmpty && m.projectId != widget.projectId) return;
    if (m.sender != null) _names[m.sender!.id] = m.sender!.name;
    _safeSetState(() {
      final byTemp = m.tempId == null ? -1 : _messages.indexWhere((x) => x.tempId == m.tempId);
      final byId = _messages.indexWhere((x) => x.id == m.id);
      if (byTemp >= 0) _messages[byTemp] = m;
      else if (byId >= 0) _messages[byId] = m;
      else _messages.add(m);
      _messages.sort((a, b) => (a.createdAt ?? DateTime(0)).compareTo(b.createdAt ?? DateTime(0)));
    });
    _markRead(m);
    _jumpBottom();
  }

  void _onReaction(Map<String, dynamic>? data) {
    if (data == null) return;
    final messageId = _s(data['messageId']), userId = _s(data['userId']), emoji = _s(data['reaction']), action = _s(data['action']);
    if (messageId.isEmpty || userId.isEmpty || emoji.isEmpty) return;
    _safeSetState(() {
      final i = _messages.indexWhere((m) => m.id == messageId);
      if (i < 0) return;
      final r = [..._messages[i].reactions];
      final x = r.indexWhere((e) => e.senderId == userId);
      if (action == 'removed' && x >= 0) r.removeAt(x);
      if (action != 'removed' && x >= 0) r[x] = ProjectChatReaction(senderId: userId, emoji: emoji, timestamp: DateTime.now());
      if (action != 'removed' && x < 0) r.add(ProjectChatReaction(senderId: userId, emoji: emoji, timestamp: DateTime.now()));
      _messages[i] = _messages[i].copyWith(reactions: r);
    });
  }

  void _onPoll(Map<String, dynamic>? data) {
    if (data == null) return;
    final p = ProjectChatMessage.fromJson(data);
    _safeSetState(() {
      final i = _messages.indexWhere((m) => m.id == p.id);
      if (i >= 0) _messages[i] = p; else _messages.add(p);
    });
  }

  void _onRead(Map<String, dynamic>? data) {
    if (data == null) return;
    final id = _s(data['messageId']), reader = _s(data['reader']);
    _safeSetState(() {
      final i = _messages.indexWhere((m) => m.id == id);
      if (i >= 0 && !_messages[i].readByIds.contains(reader)) {
        _messages[i] = _messages[i].copyWith(readByIds: [..._messages[i].readByIds, reader]);
      }
    });
  }

  void _onTyping(Map<String, dynamic>? data) {
    if (data == null || _s(data['projectId']) != widget.projectId) return;
    final u = _s(data['userId']);
    if (u == _userId || u.isEmpty) return;
    _safeSetState(() => data['isTyping'] == true ? _typingUsers.add(u) : _typingUsers.remove(u));
  }

  void _onPresence(Map<String, dynamic>? data) {
    if (data == null) return;
    final arr = (data['onlineUsers'] as List<dynamic>? ?? []).map(_s).where((e) => e.isNotEmpty).toSet();
    _safeSetState(() => _onlineUsers = arr);
  }

  void _onMessageError(Map<String, dynamic>? data) {
    final tempId = _s(data?['tempId']);
    if (tempId.isEmpty) return;
    _safeSetState(() {
      final i = _messages.indexWhere((m) => m.tempId == tempId);
      if (i >= 0) _messages[i] = _messages[i].copyWith(status: 'failed');
    });
  }

  Future<void> _sendText() async {
    final msg = _text.text.trim();
    if (msg.isEmpty) return;
    final tempId = DateTime.now().millisecondsSinceEpoch.toString();
    final optimistic = ProjectChatMessage(id: tempId, projectId: widget.projectId, senderId: _userId, sender: ProjectChatUser(id: _userId, name: _userName, email: _userEmail), message: msg, type: 'text', metadata: null, caption: null, replyTo: _replyTo == null ? null : ProjectChatReplyPreview(id: _replyTo!.id, senderId: _replyTo!.senderId, message: _replyTo!.message, type: _replyTo!.type, metadata: _replyTo!.metadata, caption: _replyTo!.caption), status: 'sending', readByIds: [_userId], reactions: const [], question: null, options: const [], isMultiSelect: false, createdAt: DateTime.now(), updatedAt: DateTime.now(), tempId: tempId);
    _safeSetState(() { _messages.add(optimistic); _replyTo = null; _text.clear(); });
    _stopTyping();
    _jumpBottom();
    final payload = {'projectId': widget.projectId, 'message': msg, 'type': 'text', 'tempId': tempId, if (optimistic.replyTo != null) 'replyTo': optimistic.replyTo!.id};
    if (_connected) _socket?.emit('sendMessage', payload);
    else { try { final m = await _api.addMessage(projectId: widget.projectId, message: msg, type: 'text', replyTo: optimistic.replyTo?.id); _safeSetState(() { final i = _messages.indexWhere((x) => x.tempId == tempId); if (i >= 0) _messages[i] = m; }); } catch (_) {} }
  }

  Future<void> _upload(File file, String type, {String? name}) async {
    final tempId = DateTime.now().millisecondsSinceEpoch.toString();
    final fName = name ?? file.path.split(Platform.pathSeparator).last;
    final size = await file.length();
    final tmp = ProjectChatMessage(id: tempId, projectId: widget.projectId, senderId: _userId, sender: ProjectChatUser(id: _userId, name: _userName, email: _userEmail), message: file.path, type: type, metadata: {'fileName': fName, 'fileSize': size, 'fileExtension': _ext(fName)}, caption: null, replyTo: _replyTo == null ? null : ProjectChatReplyPreview(id: _replyTo!.id, senderId: _replyTo!.senderId, message: _replyTo!.message, type: _replyTo!.type, metadata: _replyTo!.metadata, caption: _replyTo!.caption), status: 'sending', readByIds: [_userId], reactions: const [], question: null, options: const [], isMultiSelect: false, createdAt: DateTime.now(), updatedAt: DateTime.now(), tempId: tempId);
    _safeSetState(() { _messages.add(tmp); _replyTo = null; });
    try {
      final up = await _api.uploadFile(projectId: widget.projectId, type: type, file: file);
      final payload = {'projectId': widget.projectId, 'message': _s(up['url']), 'type': type, 'metadata': {...?tmp.metadata, ...up}, 'tempId': tempId, if (tmp.replyTo != null) 'replyTo': tmp.replyTo!.id};
      if (_connected) _socket?.emit('sendMessage', payload);
      else { final m = await _api.addMessage(projectId: widget.projectId, message: _s(up['url']), type: type, metadata: payload['metadata'] as Map<String, dynamic>, replyTo: tmp.replyTo?.id); _safeSetState(() { final i = _messages.indexWhere((x) => x.tempId == tempId); if (i >= 0) _messages[i] = m; }); }
    } catch (e) { _safeSetState(() { final i = _messages.indexWhere((m) => m.tempId == tempId); if (i >= 0) _messages[i] = _messages[i].copyWith(status: 'failed'); }); _snack('Upload failed: $e'); }
  }

  void _markUnread() { for (final m in _messages) { _markRead(m); } }
  void _markRead(ProjectChatMessage m) { if (m.senderId == _userId || m.readByIds.contains(_userId) || m.status != 'active') return; if (_connected) _socket?.emit('markAsRead', {'messageId': m.id, 'projectId': widget.projectId}); else _api.markAsRead(m.id).catchError((_) {}); }
  void _onType(String t) { if (t.trim().isEmpty) { _stopTyping(); return; } if (!_typingSent && _connected) { _socket?.emit('typing', {'projectId': widget.projectId, 'isTyping': true}); _typingSent = true; } _typingTimer?.cancel(); _typingTimer = Timer(const Duration(milliseconds: 1200), _stopTyping); }
  void _stopTyping() { _typingTimer?.cancel(); if (_typingSent && _connected) _socket?.emit('typing', {'projectId': widget.projectId, 'isTyping': false}); _typingSent = false; }

  Future<void> _attachmentMenu() async {
    showModalBottomSheet(context: context, builder: (_) => SafeArea(child: Wrap(children: [
      _item(Icons.photo_camera, 'Camera', () async { Navigator.pop(context); final x = await ImagePicker().pickImage(source: ImageSource.camera); if (x != null) _upload(File(x.path), 'image'); }),
      _item(Icons.photo_library, 'Gallery', () async { Navigator.pop(context); final x = await ImagePicker().pickImage(source: ImageSource.gallery); if (x != null) _upload(File(x.path), 'image'); }),
      _item(Icons.videocam, 'Video', () async { Navigator.pop(context); final x = await ImagePicker().pickVideo(source: ImageSource.gallery); if (x != null) _upload(File(x.path), 'video'); }),
      _item(Icons.attach_file, 'File', () async { Navigator.pop(context); final r = await FilePicker.platform.pickFiles(); final p = r?.files.single.path; if (p != null) _upload(File(p), _guessType(p), name: r!.files.single.name); }),
      _item(Icons.mic, 'Record', () async { Navigator.pop(context); _toggleRecord(); }),
      _item(Icons.poll, 'Poll', () async { Navigator.pop(context); _createPoll(); }),
    ])));
  }

  ListTile _item(IconData i, String t, Future<void> Function() f) => ListTile(leading: Icon(i), title: Text(t), onTap: f);

  Future<void> _toggleRecord() async {
    if (_recording) return _stopRecord(true);
    if (!await Permission.microphone.request().isGranted) return;
    final d = await getTemporaryDirectory();
    final p = '${d.path}/r_${DateTime.now().millisecondsSinceEpoch}.m4a';
    await _recorder.start(const RecordConfig(), path: p);
    _safeSetState(() { _recording = true; _recordDuration = Duration.zero; });
    _recordingTimer?.cancel();
    _recordingTimer = Timer.periodic(const Duration(seconds: 1), (_) { if (mounted) _safeSetState(() => _recordDuration += const Duration(seconds: 1)); });
  }

  Future<void> _stopRecord(bool send) async {
    final p = await _recorder.stop();
    _recordingTimer?.cancel();
    if (!mounted) return;
    _safeSetState(() => _recording = false);
    if (send && p != null) _upload(File(p), 'audio');
  }

  Future<void> _createPoll() async {
    final q = TextEditingController(), o1 = TextEditingController(), o2 = TextEditingController(); bool multi = false;
    await showDialog(context: context, builder: (c) => StatefulBuilder(builder: (c, setS) => AlertDialog(title: const Text('Create Poll'), content: Column(mainAxisSize: MainAxisSize.min, children: [
      TextField(controller: q, decoration: const InputDecoration(labelText: 'Question')),
      TextField(controller: o1, decoration: const InputDecoration(labelText: 'Option 1')),
      TextField(controller: o2, decoration: const InputDecoration(labelText: 'Option 2')),
      SwitchListTile(value: multi, onChanged: (v) => setS(() => multi = v), title: const Text('Multi-select'), contentPadding: EdgeInsets.zero),
    ]), actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')), FilledButton(onPressed: () { final opts = [o1.text.trim(), o2.text.trim()].where((e) => e.isNotEmpty).toList(); if (q.text.trim().isEmpty || opts.length < 2) return; if (_connected) _socket?.emit('createPoll', {'projectId': widget.projectId, 'question': q.text.trim(), 'options': opts, 'isMultiSelect': multi}); else _api.createPoll(projectId: widget.projectId, question: q.text.trim(), options: opts, isMultiSelect: multi).then((m) => _safeSetState(() => _messages.add(m))); Navigator.pop(c); }, child: const Text('Create'))])));
    q.dispose(); o1.dispose(); o2.dispose();
  }

  Future<void> _delete(ProjectChatMessage m) async { await _api.softDeleteMessage(m.id); _safeSetState(() { final i = _messages.indexWhere((x) => x.id == m.id); if (i >= 0) _messages[i] = _messages[i].copyWith(status: 'deleted', message: '[This message was deleted]'); }); }
  void _react(ProjectChatMessage m, String e) { if (_connected) _socket?.emit('sendReaction', {'messageId': m.id, 'reaction': e, 'projectId': widget.projectId}); else _api.react(messageId: m.id, reaction: e).then((x) => _onReaction(x)); }
  void _vote(ProjectChatMessage p, int i) { final s = <int>{}; for (int x = 0; x < p.options.length; x++) { if (p.options[x].voterIds.contains(_userId)) s.add(x); } if (p.isMultiSelect) { if (s.contains(i) && s.length > 1) s.remove(i); else s.add(i); } else { s..clear()..add(i); } if (_connected) _socket?.emit('voteInPoll', {'pollId': p.id, 'selectedOptions': s.toList(), 'projectId': widget.projectId}); else _api.voteInPoll(pollId: p.id, selectedOptions: s.toList()).then((u) => _safeSetState(() { final k = _messages.indexWhere((m) => m.id == p.id); if (k >= 0) _messages[k] = u; })); }

  Future<void> _showMessageActions(ProjectChatMessage m) async {
    final me = m.senderId == _userId;
    final scheme = Theme.of(context).colorScheme;
    const emojis = ['👍', '❤️', '🔥', '🎉', '😂', '😮'];

    await showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => SafeArea(
        child: Container(
          margin: const EdgeInsets.fromLTRB(10, 0, 10, 8),
          decoration: BoxDecoration(
            color: scheme.surface,
            borderRadius: BorderRadius.circular(18),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.12),
                blurRadius: 20,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 10),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: scheme.outline.withOpacity(0.25),
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: emojis.map((e) {
                    return InkWell(
                      borderRadius: BorderRadius.circular(999),
                      onTap: () {
                        Navigator.pop(ctx);
                        _react(m, e);
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: scheme.surfaceContainerHighest.withOpacity(0.55),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: scheme.outline.withOpacity(0.15)),
                        ),
                        child: Text(e, style: const TextStyle(fontSize: 20)),
                      ),
                    );
                  }).toList(),
                ),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.reply_rounded),
                title: const Text('Reply'),
                onTap: () {
                  Navigator.pop(ctx);
                  _safeSetState(() => _replyTo = m);
                },
              ),
              if (m.type == 'text' && m.message.trim().isNotEmpty)
                ListTile(
                  leading: const Icon(Icons.copy_rounded),
                  title: const Text('Copy text'),
                  onTap: () async {
                    Navigator.pop(ctx);
                    await Clipboard.setData(ClipboardData(text: m.message));
                    _snack('Copied');
                  },
                ),
              if (me && m.status == 'active')
                ListTile(
                  leading: Icon(Icons.delete_outline_rounded, color: scheme.error),
                  title: Text('Delete message', style: TextStyle(color: scheme.error)),
                  onTap: () {
                    Navigator.pop(ctx);
                    _delete(m);
                  },
                ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(titleSpacing: 0, title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(widget.projectName, style: GoogleFonts.rubik(fontWeight: FontWeight.w700, fontSize: 16)),
      Text(_connected ? '${_onlineUsers.length} online${_typingUsers.isEmpty ? '' : ' • typing...'}' : 'Connecting...', style: GoogleFonts.rubik(fontSize: 11, color: Theme.of(context).colorScheme.onSurfaceVariant)),
    ])),
    body: Column(children: [
      Expanded(child: _loading ? const Center(child: CircularProgressIndicator()) : _error != null ? Center(child: Text(_error!)) : ListView.builder(controller: _scroll, padding: const EdgeInsets.all(12), itemCount: _messages.length, itemBuilder: (_, i) => _bubble(_messages[i]))),
      if (_replyTo != null) Container(color: Theme.of(context).colorScheme.surfaceContainerHighest.withOpacity(0.5), padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8), child: Row(children: [Expanded(child: Text('Replying to ${_name(_replyTo!)}: ${_replyTo!.type == 'text' ? _replyTo!.message : '[${_replyTo!.type}]'}', maxLines: 1, overflow: TextOverflow.ellipsis)), IconButton(onPressed: () => _safeSetState(() => _replyTo = null), icon: const Icon(Icons.close))])),
      if (_recording) Container(color: Theme.of(context).colorScheme.errorContainer.withOpacity(0.35), padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8), child: Row(children: [Text('Recording ${_recordDuration.inMinutes}:${(_recordDuration.inSeconds % 60).toString().padLeft(2, '0')}'), const Spacer(), TextButton(onPressed: () => _stopRecord(false), child: const Text('Discard')), FilledButton(onPressed: () => _stopRecord(true), child: const Text('Send'))])),
      SafeArea(top: false, child: Padding(padding: const EdgeInsets.fromLTRB(8, 6, 8, 8), child: Row(children: [
        IconButton(onPressed: _attachmentMenu, icon: const Icon(Icons.add_circle_outline)),
        Expanded(child: TextField(controller: _text, onChanged: (v) { _safeSetState(() {}); _onType(v); }, minLines: 1, maxLines: 4, decoration: InputDecoration(hintText: 'Message...', filled: true, fillColor: Theme.of(context).colorScheme.surfaceContainerHighest.withOpacity(0.35), border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none), contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11)))),
        const SizedBox(width: 6),
        FilledButton(style: FilledButton.styleFrom(shape: const CircleBorder(), padding: const EdgeInsets.all(12)), onPressed: _text.text.trim().isEmpty ? _toggleRecord : _sendText, child: Icon(_text.text.trim().isEmpty ? Icons.mic : Icons.send)),
      ]))),
    ]),
  );

  Widget _bubble(ProjectChatMessage m) {
    _markRead(m);
    final me = m.senderId == _userId;
    final c = me ? Theme.of(context).colorScheme.primary : Theme.of(context).colorScheme.surfaceContainerHighest.withOpacity(0.6);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Align(
        alignment: me ? Alignment.centerRight : Alignment.centerLeft,
        child: GestureDetector(
          onLongPress: () => _showMessageActions(m),
          child: Container(
            constraints: const BoxConstraints(maxWidth: 310),
            decoration: BoxDecoration(color: c, borderRadius: BorderRadius.only(topLeft: const Radius.circular(16), topRight: const Radius.circular(16), bottomLeft: Radius.circular(me ? 16 : 4), bottomRight: Radius.circular(me ? 4 : 16))),
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (!me) Text(_name(m), style: GoogleFonts.rubik(fontSize: 11, color: Theme.of(context).colorScheme.primary, fontWeight: FontWeight.w700)),
              if (m.replyTo != null) Container(margin: const EdgeInsets.only(bottom: 6), padding: const EdgeInsets.all(6), decoration: BoxDecoration(color: me ? Colors.white.withOpacity(0.18) : Colors.black.withOpacity(0.05), borderRadius: BorderRadius.circular(8)), child: Text(m.replyTo!.type == 'text' ? m.replyTo!.message : '[${m.replyTo!.type}]', maxLines: 1, overflow: TextOverflow.ellipsis, style: GoogleFonts.rubik(fontSize: 11))),
              _content(m, me),
              if (m.reactions.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 5), child: Wrap(spacing: 6, children: _group(m.reactions).entries.map((e) => Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3), decoration: BoxDecoration(color: Colors.black.withOpacity(0.08), borderRadius: BorderRadius.circular(99)), child: Text('${e.key} ${e.value}', style: GoogleFonts.rubik(fontSize: 11)))).toList())),
              const SizedBox(height: 4),
              Row(mainAxisSize: MainAxisSize.min, children: [if (m.status == 'sending') const Icon(Icons.schedule, size: 12) else if (m.status == 'failed') Icon(Icons.error_outline, size: 12, color: Colors.red.shade300) else if (me) Icon(m.readByIds.length > 1 ? Icons.done_all : Icons.done, size: 12, color: m.readByIds.length > 1 ? Colors.lightBlueAccent : null), const SizedBox(width: 4), Text(DateFormat('h:mm a').format(m.createdAt ?? DateTime.now()), style: GoogleFonts.rubik(fontSize: 10))]),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _content(ProjectChatMessage m, bool me) {
    if (m.status == 'deleted') return Text('[This message was deleted]', style: GoogleFonts.rubik(fontStyle: FontStyle.italic));
    if (m.type == 'image') return InkWell(onTap: () => context.push('/media', extra: {'src': m.message, 'heroTag': 'm_${m.id}'}), child: ClipRRect(borderRadius: BorderRadius.circular(10), child: m.message.startsWith('http') ? CachedNetworkImage(imageUrl: m.message, width: 210, height: 180, fit: BoxFit.cover) : Image.file(File(m.message), width: 210, height: 180, fit: BoxFit.cover)));
    if (m.type == 'poll') { final total = m.options.fold<int>(0, (s, o) => s + o.voterIds.length); return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(m.question ?? 'Poll', style: GoogleFonts.rubik(fontWeight: FontWeight.w700)), const SizedBox(height: 6), ...m.options.asMap().entries.map((e) { final c = e.value.voterIds.length; final f = total == 0 ? 0.0 : c / total; return InkWell(onTap: () => _vote(m, e.key), child: Container(height: 36, margin: const EdgeInsets.only(bottom: 6), decoration: BoxDecoration(color: me ? Colors.white.withOpacity(0.1) : Colors.black.withOpacity(0.05), borderRadius: BorderRadius.circular(8)), child: Stack(children: [FractionallySizedBox(widthFactor: f == 0 ? 0.02 : f, child: Container(decoration: BoxDecoration(color: Theme.of(context).colorScheme.primary.withOpacity(0.35), borderRadius: BorderRadius.circular(8)))), Positioned.fill(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 10), child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Text(e.value.text), Text('$c')])))]))); }), Text('$total votes', style: GoogleFonts.rubik(fontSize: 11))]); }
    if (m.type == 'audio') return _AudioMessageBubble(key: ValueKey('audio_${m.id}_${m.message}'), source: m.message, isMe: me);
    if (m.type == 'file' || m.type == 'video') return InkWell(onTap: () => _openAttachment(m), child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(m.type == 'video' ? Icons.video_file : Icons.insert_drive_file), const SizedBox(width: 8), Flexible(child: Text(_s(m.metadata?['fileName'], fallback: m.type.toUpperCase()), maxLines: 1, overflow: TextOverflow.ellipsis))]));
    return SelectableText(m.message, style: GoogleFonts.rubik(color: me ? Colors.white : Theme.of(context).colorScheme.onSurface));
  }

  Future<void> _openAttachment(ProjectChatMessage m) async {
    if (m.type == 'video') { context.push('/media', extra: {'src': m.message, 'heroTag': 'v_${m.id}'}); return; }
    if (!m.message.startsWith('http')) { await OpenFile.open(m.message); return; }
    final fileName = _s(m.metadata?['fileName'], fallback: 'file_${m.id}.${_ext(m.message)}');
    try { final d = await getApplicationDocumentsDirectory(); final p = '${d.path}/$fileName'; await Dio().download(m.message, p); await OpenFile.open(p); } catch (e) { _snack('Open failed: $e'); }
  }

  void _jumpBottom() { if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent); }
  String _name(ProjectChatMessage m) => m.senderId == _userId ? 'You' : m.sender?.name ?? _names[m.senderId] ?? 'Member';
  String _guessType(String p) { final e = _ext(p).toLowerCase(); if (['jpg','jpeg','png','gif','webp','bmp'].contains(e)) return 'image'; if (['mp3','wav','m4a','aac','flac','ogg'].contains(e)) return 'audio'; if (['mp4','mov','avi','mkv','webm'].contains(e)) return 'video'; return 'file'; }
  String _ext(String n) { final x = n.replaceAll('\\', '/'); final i = x.lastIndexOf('.'); return i < 0 || i == x.length - 1 ? '' : x.substring(i + 1); }
  Map<String, int> _group(List<ProjectChatReaction> r) { final m = <String, int>{}; for (final x in r) { m[x.emoji] = (m[x.emoji] ?? 0) + 1; } return m; }
  Map<String, dynamic>? _map(dynamic d) => d is Map<String, dynamic> ? d : d is Map ? d.map((k, v) => MapEntry('$k', v)) : null;
  String _s(dynamic v, {String fallback = ''}) => v == null ? fallback : v is String ? v : '$v';
  void _snack(String t) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t))); }
}

class _AudioMessageBubble extends StatefulWidget {
  final String source;
  final bool isMe;

  const _AudioMessageBubble({
    super.key,
    required this.source,
    required this.isMe,
  });

  @override
  State<_AudioMessageBubble> createState() => _AudioMessageBubbleState();
}

class _AudioMessageBubbleState extends State<_AudioMessageBubble> {
  final AudioPlayer _player = AudioPlayer();
  StreamSubscription<PlayerState>? _stateSub;
  StreamSubscription<Duration>? _durationSub;
  StreamSubscription<Duration>? _positionSub;
  bool _playing = false;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  bool _disposed = false;

  @override
  void initState() {
    super.initState();
    _stateSub = _player.onPlayerStateChanged.listen((state) {
      _safeSetState(() => _playing = state == PlayerState.playing);
    });
    _durationSub = _player.onDurationChanged.listen((duration) {
      _safeSetState(() => _duration = duration);
    });
    _positionSub = _player.onPositionChanged.listen((position) {
      _safeSetState(() => _position = position);
    });
  }

  void _safeSetState(VoidCallback fn) {
    if (!mounted || _disposed) return;
    setState(fn);
  }

  @override
  void dispose() {
    _disposed = true;
    _stateSub?.cancel();
    _durationSub?.cancel();
    _positionSub?.cancel();
    _player.stop();
    _player.dispose();
    super.dispose();
  }

  Future<void> _toggle() async {
    try {
      if (_playing) {
        await _player.pause();
        return;
      }
      if (widget.source.startsWith('http')) {
        await _player.play(UrlSource(widget.source));
      } else {
        if (!File(widget.source).existsSync()) return;
        await _player.play(DeviceFileSource(widget.source));
      }
    } catch (_) {
      // Keep UI stable if source is removed/deleted while player is active.
    }
  }

  Future<void> _seekByRatio(double ratio) async {
    final ms = _duration.inMilliseconds;
    if (ms <= 0) return;
    final clamped = ratio.clamp(0.0, 1.0);
    await _player.seek(Duration(milliseconds: (ms * clamped).round()));
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.isMe ? Colors.white : Theme.of(context).colorScheme.onSurface;
    final maxMs = _duration.inMilliseconds <= 0 ? 1 : _duration.inMilliseconds;
    final value = _position.inMilliseconds.clamp(0, maxMs).toDouble();
    final progress = (value / maxMs).clamp(0.0, 1.0);

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          onPressed: _toggle,
          visualDensity: VisualDensity.compact,
          icon: Icon(
            _playing ? Icons.pause_circle_filled : Icons.play_circle_fill,
            color: color,
            size: 30,
          ),
        ),
        SizedBox(
          width: 132,
          height: 30,
          child: LayoutBuilder(
            builder: (context, constraints) => GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (details) {
                final ratio = details.localPosition.dx / constraints.maxWidth;
                _seekByRatio(ratio);
              },
              onHorizontalDragUpdate: (details) {
                final ratio = details.localPosition.dx / constraints.maxWidth;
                _seekByRatio(ratio);
              },
              child: CustomPaint(
                painter: _WavePainter(
                  seed: widget.source.hashCode,
                  progress: progress,
                  activeColor: color,
                  inactiveColor: color.withOpacity(0.28),
                ),
              ),
            ),
          ),
        ),
        Text(
          _fmt(_position),
          style: GoogleFonts.rubik(
            fontSize: 10,
            color: color.withOpacity(0.9),
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }

  String _fmt(Duration d) {
    final m = d.inMinutes;
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }
}

class _WavePainter extends CustomPainter {
  final int seed;
  final double progress;
  final Color activeColor;
  final Color inactiveColor;

  const _WavePainter({
    required this.seed,
    required this.progress,
    required this.activeColor,
    required this.inactiveColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const bars = 28;
    final barWidth = size.width / (bars * 1.65);
    final gap = barWidth * 0.65;
    final rnd = math.Random(seed);
    final centerY = size.height / 2;

    double x = 0;
    for (int i = 0; i < bars; i++) {
      final h = (size.height * 0.24) + rnd.nextDouble() * (size.height * 0.62);
      final top = centerY - (h / 2);
      final bar = RRect.fromRectAndRadius(
        Rect.fromLTWH(x, top, barWidth, h),
        const Radius.circular(99),
      );
      final ratio = i / (bars - 1);
      final paint = Paint()..color = ratio <= progress ? activeColor : inactiveColor;
      canvas.drawRRect(bar, paint);
      x += barWidth + gap;
    }
  }

  @override
  bool shouldRepaint(covariant _WavePainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.seed != seed ||
        oldDelegate.activeColor != activeColor ||
        oldDelegate.inactiveColor != inactiveColor;
  }
}

