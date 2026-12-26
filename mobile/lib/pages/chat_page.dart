import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown/flutter_markdown.dart';

import '../models/chat_message.dart';
import '../services/api_service.dart';

class ChatPage extends StatefulWidget {
  const ChatPage({
    super.key,
    required this.api,
    required this.conversationId,
    required this.revision,
    required this.language,
    required this.onConversationChanged,
    required this.onNewConversation,
    required this.onOpenSettings,
    required this.onOpenVoice,
  });

  final ApiService api;
  final String conversationId;
  final int revision;
  final String language;
  final ValueChanged<String> onConversationChanged;
  final VoidCallback onNewConversation;
  final VoidCallback onOpenSettings;
  final VoidCallback onOpenVoice;

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final List<ChatMessage> _messages = [];
  bool _busy = false;
  int _loadGeneration = 0;

  @override
  void initState() {
    super.initState();
    _restoreConversation();
  }

  @override
  void didUpdateWidget(covariant ChatPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.api != widget.api ||
        oldWidget.conversationId != widget.conversationId ||
        oldWidget.revision != widget.revision) {
      _restoreConversation();
    }
  }

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _restoreConversation() async {
    final generation = ++_loadGeneration;
    if (widget.conversationId.isEmpty) {
      if (mounted) setState(() => _messages.clear());
      return;
    }
    if (!widget.api.isConfigured) return;
    try {
      final conversation = await widget.api.conversation(widget.conversationId);
      if (!mounted || generation != _loadGeneration) return;
      final messages = (conversation['messages'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(ChatMessage.fromJson)
          .toList();
      setState(() {
        _messages
          ..clear()
          ..addAll(messages);
      });
      _scrollToEnd();
    } catch (error) {
      if (mounted) _showError(error);
    }
  }

  Future<void> _send() async {
    final prompt = _input.text.trim();
    if (_busy || prompt.isEmpty) return;
    if (!widget.api.isConfigured) {
      _showError(const ApiException('Configure the backend URL and token in Settings first.'));
      return;
    }
    _input.clear();
    setState(() {
      _busy = true;
      _messages.add(ChatMessage(role: 'user', content: prompt));
    });
    _scrollToEnd();
    try {
      final result = await widget.api.chat(
        message: prompt,
        conversationId: widget.conversationId,
        language: widget.language,
      );
      final id = result['conversation_id'] as String? ?? '';
      if (!mounted) return;
      setState(() => _messages.add(
            ChatMessage(
              role: 'assistant',
              content: result['response'] as String? ?? '',
            ),
          ));
      widget.onConversationChanged(id);
      _scrollToEnd();
    } catch (error) {
      if (mounted) {
        _input.text = prompt;
        _showError(error);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _regenerate() async {
    if (_busy || _messages.length < 2) return;
    final previousUser = _messages[_messages.length - 2];
    final latest = _messages.last;
    if (!previousUser.isUser || latest.isUser) return;
    setState(() => _busy = true);
    try {
      final result = await widget.api.chat(
        message: previousUser.content,
        conversationId: widget.conversationId,
        language: widget.language,
        regenerate: true,
      );
      if (!mounted) return;
      setState(() {
        _messages[_messages.length - 1] = ChatMessage(
          role: 'assistant',
          content: result['response'] as String? ?? '',
        );
      });
    } catch (error) {
      if (mounted) _showError(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _attachFile() async {
    if (_busy) return;
    try {
      final selection = await FilePicker.platform.pickFiles(
        type: FileType.any,
        withData: true,
        allowMultiple: false,
      );
      if (selection == null || selection.files.isEmpty) return;
      final file = selection.files.single;
      if (file.size > 12 * 1024 * 1024) {
        throw const ApiException('Select a file no larger than 12 MB.');
      }
      final Uint8List? bytes = file.bytes ??
          (file.path == null ? null : await File(file.path!).readAsBytes());
      if (bytes == null) {
        throw const ApiException('The selected file could not be read.');
      }
      final question = _input.text.trim();
      _input.clear();
      final isImage = {
        'jpg',
        'jpeg',
        'png',
        'webp',
        'gif',
        'bmp',
        'tiff',
      }.contains(file.extension?.toLowerCase());
      final prompt = question.isEmpty
          ? isImage
              ? 'Describe this image.'
              : 'Summarize this file.'
          : question;
      setState(() {
        _busy = true;
        _messages.add(
          ChatMessage(
            role: 'user',
            content: prompt,
            attachmentName: file.name,
            attachmentBytes: isImage ? bytes : null,
          ),
        );
      });
      _scrollToEnd();
      final result = isImage
          ? await widget.api.analyzeImage(
              name: file.name,
              bytes: bytes,
              question: prompt,
              conversationId: widget.conversationId,
              language: widget.language,
            )
          : await widget.api.analyzeFile(
              name: file.name,
              bytes: bytes,
              question: prompt,
              conversationId: widget.conversationId,
              language: widget.language,
            );
      final id = result['conversation_id'] as String? ?? '';
      if (!mounted) return;
      setState(() => _messages.add(
            ChatMessage(
              role: 'assistant',
              content: result['result'] as String? ?? '',
            ),
          ));
      widget.onConversationChanged(id);
      _scrollToEnd();
    } catch (error) {
      if (mounted) _showError(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _showHistory() async {
    if (!widget.api.isConfigured) {
      _showError(const ApiException('Connect to your backend in Settings to view chat history.'));
      return;
    }
    final search = TextEditingController();
    final historyFuture = widget.api.history();
    final deletedIds = <String>{};
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF101C31),
      builder: (context) => StatefulBuilder(
        builder: (context, setSheetState) => SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              12,
              20,
              MediaQuery.viewInsetsOf(context).bottom + 20,
            ),
            child: SizedBox(
              height: MediaQuery.sizeOf(context).height * .75,
              child: Column(
                children: [
                  Container(
                    width: 38,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 16),
                    decoration: BoxDecoration(
                      color: Colors.white24,
                      borderRadius: BorderRadius.circular(5),
                    ),
                  ),
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Conversation history',
                          style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
                        ),
                      ),
                      IconButton(
                        tooltip: 'New chat',
                        onPressed: () {
                          Navigator.pop(context);
                          widget.onNewConversation();
                        },
                        icon: const Icon(Icons.add_comment_outlined),
                      ),
                    ],
                  ),
                  TextField(
                    controller: search,
                    onChanged: (_) => setSheetState(() {}),
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search_rounded),
                      hintText: 'Search conversations',
                    ),
                  ),
                  const SizedBox(height: 10),
                  Expanded(
                    child: FutureBuilder<List<Map<String, dynamic>>>(
                      future: historyFuture,
                      builder: (context, snapshot) {
                        if (snapshot.hasError) {
                          return Center(child: Text('Could not load history: ${snapshot.error}'));
                        }
                        if (!snapshot.hasData) {
                          return const Center(child: CircularProgressIndicator());
                        }
                        final query = search.text.trim().toLowerCase();
                        final items = snapshot.data!
                            .where((item) => !deletedIds.contains(item['id']))
                            .where((item) => (item['title'] as String? ?? '')
                                .toLowerCase()
                                .contains(query))
                            .toList();
                        if (items.isEmpty) {
                          return const Center(child: Text('No conversations found.'));
                        }
                        return ListView.builder(
                          itemCount: items.length,
                          itemBuilder: (context, index) {
                            final item = items[index];
                            final id = item['id'] as String? ?? '';
                            return ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: const CircleAvatar(
                                backgroundColor: Color(0x1F45B5FF),
                                child: Icon(Icons.chat_bubble_outline, color: Color(0xFF45B5FF)),
                              ),
                              title: Text(
                                item['title'] as String? ?? 'Conversation',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle: Text('${item['message_count'] ?? 0} messages'),
                              onTap: () {
                                Navigator.pop(context);
                                widget.onConversationChanged(id);
                              },
                              trailing: IconButton(
                                tooltip: 'Delete conversation',
                                icon: const Icon(Icons.delete_outline_rounded),
                                onPressed: () async {
                                  try {
                                    await widget.api.deleteConversation(id);
                                    deletedIds.add(id);
                                    setSheetState(() {});
                                  } catch (error) {
                                    if (context.mounted) {
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        SnackBar(content: Text(error.toString())),
                                      );
                                    }
                                  }
                                },
                              ),
                            );
                          },
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    search.dispose();
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _showError(Object error) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(error.toString()),
        backgroundColor: const Color(0xFF7A2736),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          titleSpacing: 18,
          title: const Row(
            children: [
              Icon(Icons.auto_awesome_rounded, color: Color(0xFF45B5FF), size: 22),
              SizedBox(width: 9),
              Text('MITHU AI BOT', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
            ],
          ),
          actions: [
            IconButton(
              tooltip: 'Conversation history',
              onPressed: _showHistory,
              icon: const Icon(Icons.history_rounded),
            ),
            IconButton(
              tooltip: 'New chat',
              onPressed: widget.onNewConversation,
              icon: const Icon(Icons.add_comment_outlined),
            ),
          ],
        ),
        body: Column(
          children: [
            if (!widget.api.isConfigured) _connectionNotice(),
            Expanded(
              child: _messages.isEmpty ? _welcome() : _messageList(),
            ),
            _composer(),
          ],
        ),
      );

  Widget _connectionNotice() => Material(
        color: const Color(0xFF142A42),
        child: InkWell(
          onTap: widget.onOpenSettings,
          child: const Padding(
            padding: EdgeInsets.symmetric(horizontal: 18, vertical: 12),
            child: Row(
              children: [
                Icon(Icons.link_rounded, color: Color(0xFF75D4FF), size: 18),
                SizedBox(width: 10),
                Expanded(child: Text('Connect to your secure backend in Settings to start.')),
                Icon(Icons.chevron_right_rounded, color: Colors.white54),
              ],
            ),
          ),
        ),
      );

  Widget _welcome() => ListView(
        padding: const EdgeInsets.fromLTRB(22, 54, 22, 30),
        children: [
          Container(
            width: 62,
            height: 62,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              color: const Color(0x1F45B5FF),
              border: Border.all(color: const Color(0x5545B5FF)),
            ),
            child: const Icon(Icons.auto_awesome_rounded, color: Color(0xFF75D4FF), size: 32),
          ),
          const SizedBox(height: 25),
          const Text(
            'How can I help?',
            style: TextStyle(fontSize: 29, fontWeight: FontWeight.w800, letterSpacing: -.7),
          ),
          const SizedBox(height: 9),
          Text(
            'Ask a question, talk to your companion, or share a file to explore.',
            style: TextStyle(color: Colors.white.withOpacity(.62), height: 1.5),
          ),
          const SizedBox(height: 28),
          _promptCard(
            Icons.lightbulb_outline_rounded,
            'Explain something',
            'Explain quantum computing in simple terms.',
          ),
          _promptCard(
            Icons.translate_rounded,
            'English or Tamil',
            'Help me plan a productive day.',
          ),
          _promptCard(
            Icons.image_search_outlined,
            'Understand a file',
            'Attach a document or image to summarize it.',
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: widget.onOpenVoice,
            icon: const Icon(Icons.graphic_eq_rounded),
            label: const Text('Open voice companion'),
          ),
        ],
      );

  Widget _promptCard(IconData icon, String title, String prompt) => Card(
        margin: const EdgeInsets.only(bottom: 11),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () {
            if (prompt.startsWith('Attach')) {
              _attachFile();
            } else {
              _input.text = prompt;
              _send();
            }
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 14),
            child: Row(
              children: [
                Icon(icon, color: const Color(0xFF75D4FF), size: 20),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
                      const SizedBox(height: 3),
                      Text(
                        prompt,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: Colors.white.withOpacity(.55), fontSize: 12),
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.arrow_forward_rounded, color: Colors.white38, size: 18),
              ],
            ),
          ),
        ),
      );

  Widget _messageList() => ListView.builder(
        controller: _scroll,
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
        itemCount: _messages.length + (_busy ? 1 : 0),
        itemBuilder: (context, index) {
          if (_busy && index == _messages.length) {
            return const Padding(
              padding: EdgeInsets.fromLTRB(8, 14, 8, 18),
              child: Row(
                children: [
                  SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  SizedBox(width: 11),
                  Text('MITHU is thinking…', style: TextStyle(color: Colors.white60)),
                ],
              ),
            );
          }
          return _messageBubble(index);
        },
      );

  Widget _messageBubble(int index) {
    final message = _messages[index];
    final isLastAssistant = !message.isUser && index == _messages.length - 1;
    return Align(
      alignment: message.isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * .88,
        ),
        child: Container(
          margin: const EdgeInsets.only(bottom: 14),
          padding: const EdgeInsets.fromLTRB(15, 13, 13, 10),
          decoration: BoxDecoration(
            color: message.isUser
                ? const Color(0xFF12304B)
                : const Color(0xFF111E32),
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(19),
              topRight: const Radius.circular(19),
              bottomLeft: Radius.circular(message.isUser ? 19 : 5),
              bottomRight: Radius.circular(message.isUser ? 5 : 19),
            ),
            border: Border.all(
              color: message.isUser
                  ? const Color(0x3345B5FF)
                  : Colors.white.withOpacity(.06),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (message.attachmentBytes != null)
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.memory(
                    message.attachmentBytes!,
                    height: 150,
                    width: 210,
                    fit: BoxFit.cover,
                  ),
                ),
              if (message.attachmentName != null) ...[
                if (message.attachmentBytes != null) const SizedBox(height: 8),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.attach_file_rounded, size: 15, color: Color(0xFF75D4FF)),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        message.attachmentName!,
                        style: const TextStyle(fontSize: 12, color: Color(0xFFB6DFFF)),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
              ],
              if (message.isUser)
                Text(message.content, style: const TextStyle(height: 1.45))
              else
                MarkdownBody(
                  data: message.content,
                  selectable: true,
                  styleSheet: MarkdownStyleSheet(
                    p: const TextStyle(color: Colors.white, height: 1.5, fontSize: 14),
                    h1: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w700),
                    h2: const TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w700),
                    h3: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700),
                    code: const TextStyle(
                      color: Color(0xFFB6E8FF),
                      backgroundColor: Color(0xFF07101F),
                      fontFamily: 'monospace',
                    ),
                    codeblockDecoration: BoxDecoration(
                      color: const Color(0xFF07101F),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.white12),
                    ),
                    blockquoteDecoration: const BoxDecoration(
                      border: Border(left: BorderSide(color: Color(0xFF45B5FF), width: 3)),
                    ),
                  ),
                ),
              if (!message.isUser) ...[
                const SizedBox(height: 4),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'Copy response',
                      visualDensity: VisualDensity.compact,
                      onPressed: () async {
                        await Clipboard.setData(ClipboardData(text: message.content));
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Response copied')),
                          );
                        }
                      },
                      icon: const Icon(Icons.copy_rounded, size: 16),
                    ),
                    if (isLastAssistant)
                      IconButton(
                        tooltip: 'Regenerate response',
                        visualDensity: VisualDensity.compact,
                        onPressed: _busy ? null : _regenerate,
                        icon: const Icon(Icons.refresh_rounded, size: 17),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _composer() => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
          child: Container(
            decoration: BoxDecoration(
              color: const Color(0xFF101C31),
              borderRadius: BorderRadius.circular(23),
              border: Border.all(color: Colors.white.withOpacity(.09)),
              boxShadow: const [
                BoxShadow(color: Color(0x33000000), blurRadius: 20, offset: Offset(0, -5)),
              ],
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                IconButton(
                  tooltip: 'Attach a file or image',
                  onPressed: _busy ? null : _attachFile,
                  icon: const Icon(Icons.add_circle_outline_rounded),
                  color: const Color(0xFF75D4FF),
                ),
                Expanded(
                  child: TextField(
                    controller: _input,
                    minLines: 1,
                    maxLines: 5,
                    textInputAction: TextInputAction.newline,
                    decoration: const InputDecoration(
                      filled: false,
                      hintText: 'Message MITHU…',
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      contentPadding: EdgeInsets.symmetric(vertical: 15),
                    ),
                    onSubmitted: (_) => _send(),
                  ),
                ),
                IconButton(
                  tooltip: 'Voice assistant',
                  onPressed: widget.onOpenVoice,
                  icon: const Icon(Icons.mic_none_rounded),
                  color: const Color(0xFF75D4FF),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(0, 0, 7, 7),
                  child: IconButton.filled(
                    tooltip: 'Send',
                    onPressed: _busy ? null : _send,
                    icon: const Icon(Icons.arrow_upward_rounded),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
}
