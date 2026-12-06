import 'dart:convert';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import '../data/ds_api.dart';
import '../data/session_data.dart';
import '../data/session_store.dart';
import 'session_list_page.dart';
import 'markdown_view.dart';
import 'theme.dart';

class _CodexListApi extends DshApi {
  final DshApi base;
  _CodexListApi(this.base) : super(base.prefs);
  @override
  Future<ApiResult> api(String method, [Map<String, dynamic> body = const {}]) {
    final action = const {
      'session.list': 'list',
      'session.rename': 'rename',
      'session.archive': 'archive',
    }[method];
    if (action == null)
      return Future.value(const ApiResult(ok: false, errorMessage: '不支持此操作'));
    return base.api('codex.chat', {
      'action': action,
      if (body.containsKey('sessionId')) 'id': body['sessionId'],
      if (body.containsKey('title')) 'title': body['title'],
      if (body.containsKey('archived')) 'archived': body['archived'],
    });
  }
}

class CodexSessions extends StatefulWidget {
  final DshApi api;
  const CodexSessions(this.api, {super.key});
  @override
  State<CodexSessions> createState() => _CodexSessionsState();
}

class _CodexSessionsState extends State<CodexSessions> {
  final store = SessionStore();
  late final adapter = _CodexListApi(widget.api);
  @override
  Widget build(BuildContext context) => SessionListPage(
    api: adapter,
    store: store,
    dark: Theme.of(context).brightness == Brightness.dark,
    onOpenSession: (s) => Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => _Chat(widget.api, s))),
  );
}

class _Chat extends StatefulWidget {
  final DshApi api;
  final SessionItem session;
  const _Chat(this.api, this.session);
  @override
  State<_Chat> createState() => _ChatState();
}

class _ChatState extends State<_Chat> {
  final input = TextEditingController();
  List<dynamic>? messages;
  String? error;
  Timer? timer;
  bool sending = false;
  @override
  void initState() {
    super.initState();
    refresh();
  }

  Future<void> refresh() async {
    final r = await widget.api.api('codex.chat', {
      'action': 'history',
      'id': widget.session.id,
    });
    if (!mounted) return;
    setState(() {
      error = r.ok ? null : r.friendlyError;
      if (r.ok) messages = r.value!['value'] as List;
    });
    timer = Timer(const Duration(seconds: 3), refresh);
  }

  Uint8List? picture;

  Future<void> choosePicture() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.image,
        withData: true,
      );
      if (!mounted || result == null) return;
      final file = result.files.single;
      if (file.bytes == null || file.size > 8 * 1024 * 1024) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('请选择 8 MB 以内的图片')));
        return;
      }
      setState(() => picture = file.bytes);
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('读取图片失败')));
    }
  }

  Future<void> send() async {
    final text = input.text;
    if (sending || (text.trim().isEmpty && picture == null)) return;
    setState(() => sending = true);
    final r = await widget.api.api('codex.chat', {
      'action': 'send',
      'id': widget.session.id,
      'text': text,
      if (picture != null) 'picture': base64Encode(picture!),
    });
    if (!mounted) return;
    setState(() {
      sending = false;
      if (r.ok) picture = null;
    });
    if (r.ok && input.text == text) input.clear();
    if (!r.ok)
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(r.friendlyError)));
  }

  @override
  void dispose() {
    timer?.cancel();
    input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final c = DshColors.of(dark);
    return Scaffold(
      appBar: AppBar(title: Text(widget.session.title)),
      body: SafeArea(
        child: Column(
          children: [
            if (error != null) Text(error!),
            Expanded(
              child: messages == null
                  ? const Center(child: CircularProgressIndicator())
                  : ListView.builder(
                      reverse: true,
                      padding: const EdgeInsets.all(12),
                      itemCount: messages!.length,
                      itemBuilder: (context, index) {
                        final m = messages![messages!.length - 1 - index];
                        final isUser = m['user'] == true;
                        return Align(
                          alignment: isUser
                              ? Alignment.centerRight
                              : Alignment.centerLeft,
                          child: Card(
                            color: isUser ? c.userBubble : c.cardSolid,
                            surfaceTintColor: Colors.transparent,
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: isUser
                                  ? SelectableText(
                                      m['text'] as String,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 13.5,
                                        height: 1.45,
                                      ),
                                    )
                                  : DshMarkdown(m['text'] as String, c: c),
                            ),
                          ),
                        );
                      },
                    ),
            ),
            if (picture != null)
              Row(
                children: [
                  Image.memory(
                    picture!,
                    width: 80,
                    height: 70,
                    fit: BoxFit.contain,
                  ),
                  IconButton(
                    tooltip: '移除图片',
                    onPressed: sending
                        ? null
                        : () => setState(() => picture = null),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  IconButton(
                    tooltip: '选择图片',
                    onPressed: sending ? null : choosePicture,
                    icon: const Icon(Icons.image_outlined),
                  ),
                  Expanded(
                    child: TextField(
                      controller: input,
                      minLines: 1,
                      maxLines: 5,
                      decoration: const InputDecoration(
                        hintText: '给 Codex 发消息',
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: '发送',
                    onPressed: sending ? null : send,
                    icon: const Icon(Icons.send),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
