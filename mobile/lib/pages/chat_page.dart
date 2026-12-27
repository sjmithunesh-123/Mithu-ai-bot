import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:markdown/markdown.dart' as md;

import '../models/chat_message.dart';
import '../services/api_service.dart';

class _CopyCodeBlockBuilder extends MarkdownElementBuilder {
  _CopyCodeBlockBuilder();

  @override
  Widget? visitElementAfterWithContext(
    BuildContext context,
    md.Element element,
    TextStyle? preferredStyle,
    TextStyle? parentStyle,
  ) {
    final languageClass = element.attributes['class'] ?? '';
    if (!languageClass.startsWith('language-')) return null;
    final code = element.textContent.replaceFirst(RegExp(r'\n$'), '');
    final language = languageClass.substring('language-'.length);
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFF07101F),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(left: 12),
                  child: Text(
                    language,
                    style: const TextStyle(color: Colors.white54, fontSize: 12),
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Copy code',
                visualDensity: VisualDensity.compact,
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: code));
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Code copied')),
                  );
                },
                icon: const Icon(Icons.copy_rounded, size: 16),
              ),
            ],
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: SelectableText(
              code,
              style: const TextStyle(
                color: Color(0xFFB6E8FF),
                fontFamily: 'monospace',
                height: 1.45,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class ChatPage extends StatefulWidget {
  const ChatPage({
    super.key,
    required this.api,
    required this.conversationId,
    required this.revision,
    required this.language,
    required this.userName,
    required this.onConversationChanged,
    required this.onNewConversation,
    required this.onOpenSettings,
    required this.onOpenVoice,
    this.onOpenNavigation,
    this.onOpenImages,
    this.historyRequest = 0,
  });

  final ApiService api;
  final String conversationId;
  final int revision;
  final String language;
  final String userName;
  final ValueChanged<String> onConversationChanged;
  final VoidCallback onNewConversation;
  final VoidCallback onOpenSettings;
  final VoidCallback onOpenVoice;
  final VoidCallback? onOpenNavigation;
  final VoidCallback? onOpenImages;
  final int historyRequest;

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
    if (oldWidget.historyRequest != widget.historyRequest) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _showHistory();
      });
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
      _showError(const ApiException(
        'Set a backend URL in Settings before sending a message.',
      ));
      return;
    }
    _input.clear();
    final userMessageIndex = _messages.length;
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
      setState(() {
        if (userMessageIndex < _messages.length) {
          _messages[userMessageIndex] = ChatMessage(
            role: 'user',
            content: prompt,
            id: result['user_message_id'] as String?,
          );
        }
        _messages.add(
          ChatMessage(
            role: 'assistant',
            content: result['response'] as String? ?? '',
            id: result['assistant_message_id'] as String?,
            modelName: result['model_name'] as String? ?? '',
          ),
        );
      });
      widget.onConversationChanged(id);
      _scrollToEnd();
    } catch (error) {
      if (mounted) {
        _input.text = prompt;
        _showError(error, onRetry: () => _send());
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
          id: result['assistant_message_id'] as String? ?? _messages.last.id,
          modelName: result['model_name'] as String? ?? '',
        );
      });
    } catch (error) {
      if (mounted) _showError(error, onRetry: () => _regenerate());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  bool _canEditMessage(int index) {
    if (_busy || _messages[index].id == null) return false;
    if (index == _messages.length - 1) return _messages[index].isUser;
    return index == _messages.length - 2 &&
        _messages[index].isUser &&
        !_messages.last.isUser;
  }

  Future<void> _editMessage(int index) async {
    final message = _messages[index];
    var editedText = message.content;
    final updated = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Edit your message'),
        content: TextField(
          autofocus: true,
          minLines: 1,
          maxLines: 6,
          onChanged: (value) => editedText = value,
          decoration: const InputDecoration(hintText: 'Message'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, editedText),
            child: const Text('Save and regenerate'),
          ),
        ],
      ),
    );
    if (updated == null || updated.trim().isEmpty || message.id == null) return;

    setState(() => _busy = true);
    try {
      final result = await widget.api.editMessage(
        id: message.id!,
        content: updated.trim(),
        language: widget.language,
      );
      if (!mounted) return;
      setState(() {
        _messages[index] = ChatMessage(
          role: 'user',
          content: updated.trim(),
          id: result['user_message_id'] as String? ?? message.id,
        );
        final assistantIndex = index + 1;
        final assistant = ChatMessage(
          role: 'assistant',
          content: result['response'] as String? ?? '',
          id: result['assistant_message_id'] as String?,
          modelName: result['model_name'] as String? ?? '',
        );
        if (assistantIndex < _messages.length &&
            !_messages[assistantIndex].isUser) {
          _messages[assistantIndex] = assistant;
        } else {
          _messages.insert(assistantIndex, assistant);
        }
      });
      _scrollToEnd();
    } catch (error) {
      if (mounted) {
        _showError(error, onRetry: () => _editMessage(index));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _deleteMessage(int index) async {
    final message = _messages[index];
    if (_busy || message.id == null) return;
    try {
      await widget.api.deleteMessage(message.id!);
      if (mounted) setState(() => _messages.removeAt(index));
    } catch (error) {
      if (mounted) _showError(error);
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
    if (_busy) return;
    final search = TextEditingController();
    final historyFuture = widget.api.history();
    final deletedIds = <String>{};
    final knownIds = <String>{};
    final editedTitles = <String, String>{};
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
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
                      color: Theme.of(context)
                          .colorScheme
                          .onSurface
                          .withValues(alpha: .22),
                      borderRadius: BorderRadius.circular(5),
                    ),
                  ),
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Conversation history',
                          style: TextStyle(
                              fontSize: 19, fontWeight: FontWeight.w700),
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
                      IconButton(
                        tooltip: 'Clear chat history',
                        onPressed: () async {
                          final confirmed = await showDialog<bool>(
                            context: context,
                            builder: (dialogContext) => AlertDialog(
                              title: const Text('Clear chat history?'),
                              content: const Text(
                                'This permanently deletes your conversations. Generated images are not affected.',
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () =>
                                      Navigator.pop(dialogContext, false),
                                  child: const Text('Cancel'),
                                ),
                                FilledButton(
                                  onPressed: () =>
                                      Navigator.pop(dialogContext, true),
                                  child: const Text('Clear chats'),
                                ),
                              ],
                            ),
                          );
                          if (confirmed != true) return;
                          try {
                            await widget.api.clearConversations();
                            setSheetState(() => deletedIds.addAll(knownIds));
                            if (knownIds.contains(widget.conversationId)) {
                              widget.onNewConversation();
                            }
                          } catch (error) {
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text(error.toString())),
                              );
                            }
                          }
                        },
                        icon: const Icon(Icons.delete_sweep_outlined),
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
                          return Center(
                              child: Text(
                                  'Could not load history: ${snapshot.error}'));
                        }
                        if (!snapshot.hasData) {
                          return const Center(
                              child: CircularProgressIndicator());
                        }
                        knownIds.addAll(
                          snapshot.data!
                              .map((item) => item['id'] as String? ?? ''),
                        );
                        final query = search.text.trim().toLowerCase();
                        final items = snapshot.data!
                            .where((item) => !deletedIds.contains(item['id']))
                            .where((item) => (item['title'] as String? ?? '')
                                .toLowerCase()
                                .contains(query))
                            .toList();
                        if (items.isEmpty) {
                          return const Center(
                              child: Text('No conversations found.'));
                        }
                        return ListView.builder(
                          itemCount: items.length,
                          itemBuilder: (context, index) {
                            final item = items[index];
                            final id = item['id'] as String? ?? '';
                            final title = editedTitles[id] ??
                                item['title'] as String? ??
                                'Conversation';
                            return ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: const CircleAvatar(
                                backgroundColor: Color(0x1F45B5FF),
                                child: Icon(Icons.chat_bubble_outline,
                                    color: Color(0xFF45B5FF)),
                              ),
                              title: Text(
                                title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle: Text(
                                  '${item['message_count'] ?? 0} messages'),
                              onTap: () {
                                Navigator.pop(context);
                                widget.onConversationChanged(id);
                              },
                              trailing: PopupMenuButton<String>(
                                tooltip: 'Conversation actions',
                                onSelected: (action) async {
                                  if (action == 'rename') {
                                    await _renameConversation(
                                      context,
                                      id,
                                      title,
                                      editedTitles,
                                      setSheetState,
                                    );
                                    return;
                                  }
                                  if (action != 'delete') return;
                                  try {
                                    await widget.api.deleteConversation(id);
                                    setSheetState(() => deletedIds.add(id));
                                    if (widget.conversationId == id) {
                                      widget.onNewConversation();
                                    }
                                  } catch (error) {
                                    if (context.mounted) {
                                      ScaffoldMessenger.of(context)
                                          .showSnackBar(
                                        SnackBar(
                                            content: Text(error.toString())),
                                      );
                                    }
                                  }
                                },
                                itemBuilder: (context) => const [
                                  PopupMenuItem(
                                    value: 'rename',
                                    child: Text('Rename'),
                                  ),
                                  PopupMenuItem(
                                    value: 'delete',
                                    child: Text('Delete'),
                                  ),
                                ],
                                child: const Padding(
                                  padding: EdgeInsets.all(8),
                                  child: Icon(Icons.more_vert_rounded),
                                ),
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

  Future<void> _renameConversation(
    BuildContext context,
    String id,
    String currentTitle,
    Map<String, String> editedTitles,
    StateSetter setSheetState,
  ) async {
    var editedTitle = currentTitle;
    final title = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Rename conversation'),
        content: TextField(
          autofocus: true,
          maxLength: 255,
          onChanged: (value) => editedTitle = value,
          decoration: const InputDecoration(hintText: 'Conversation name'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, editedTitle),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (title == null || title.trim().isEmpty) return;
    try {
      await widget.api.renameConversation(id, title.trim());
      setSheetState(() => editedTitles[id] = title.trim());
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error.toString())),
        );
      }
    }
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

  void _showError(Object error, {VoidCallback? onRetry}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(error.toString()),
        backgroundColor: const Color(0xFF7A2736),
        action: onRetry == null
            ? null
            : SnackBarAction(
                label: 'Retry',
                textColor: Colors.white,
                onPressed: onRetry,
              ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          leading: widget.onOpenNavigation == null
              ? null
              : IconButton(
                  tooltip: 'Open navigation',
                  onPressed: widget.onOpenNavigation,
                  icon: const Icon(Icons.menu_rounded),
                ),
          titleSpacing: 18,
          title: const Row(
            children: [
              Icon(Icons.auto_awesome_rounded,
                  color: Color(0xFF45B5FF), size: 22),
              SizedBox(width: 9),
              Text('MITHU AI BOT',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
            ],
          ),
          actions: [
            IconButton(
              tooltip: 'Conversation history',
              onPressed: _busy ? null : _showHistory,
              icon: const Icon(Icons.history_rounded),
            ),
            IconButton(
              tooltip: 'New chat',
              onPressed: _busy ? null : widget.onNewConversation,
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
        color: Theme.of(context).colorScheme.primaryContainer,
        child: InkWell(
          onTap: widget.onOpenSettings,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
            child: Row(
              children: [
                Icon(Icons.link_rounded,
                    color: Theme.of(context).colorScheme.primary, size: 18),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Set a backend URL in Settings to use AI features.',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onPrimaryContainer,
                    ),
                  ),
                ),
                Icon(
                  Icons.chevron_right_rounded,
                  color: Theme.of(context)
                      .colorScheme
                      .onPrimaryContainer
                      .withValues(alpha: .65),
                ),
              ],
            ),
          ),
        ),
      );

  Widget _welcome() {
    final colors = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.fromLTRB(22, 54, 22, 30),
      children: [
        Container(
          width: 62,
          height: 62,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            color: colors.primary.withValues(alpha: .12),
            border: Border.all(color: colors.primary.withValues(alpha: .35)),
          ),
          child:
              Icon(Icons.auto_awesome_rounded, color: colors.primary, size: 32),
        ),
        const SizedBox(height: 25),
        Text(
          'How can I help you today?',
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w800,
                letterSpacing: -.5,
              ),
        ),
        const SizedBox(height: 9),
        Text(
          'Hello ${widget.userName}. Ask a question, share a file, or talk to Jarvis.',
          style: TextStyle(
              color: colors.onSurface.withValues(alpha: .62), height: 1.5),
        ),
        const SizedBox(height: 28),
        _promptCard(
          Icons.today_outlined,
          'Plan my day',
          'Help me plan a productive day.',
        ),
        _promptCard(
          Icons.lightbulb_outline_rounded,
          'Explain a difficult idea',
          'Explain quantum computing in simple terms.',
        ),
        _promptCard(
          Icons.code_rounded,
          'Help me debug code',
          'Help me debug this code: ',
        ),
        _promptCard(
          Icons.image_search_outlined,
          'Generate an image',
          'Create an image',
          onTap: widget.onOpenImages,
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: widget.onOpenVoice,
          icon: const Icon(Icons.graphic_eq_rounded),
          label: const Text('Open voice companion'),
        ),
      ],
    );
  }

  Widget _promptCard(
    IconData icon,
    String title,
    String prompt, {
    VoidCallback? onTap,
  }) =>
      Card(
        margin: const EdgeInsets.only(bottom: 11),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () {
            if (onTap != null) {
              onTap();
              return;
            }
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
                Icon(icon,
                    color: Theme.of(context).colorScheme.primary, size: 20),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title,
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                      const SizedBox(height: 3),
                      Text(
                        prompt,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            color: Theme.of(context)
                                .colorScheme
                                .onSurface
                                .withValues(alpha: .55),
                            fontSize: 12),
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.arrow_forward_rounded,
                  color: Theme.of(context)
                      .colorScheme
                      .onSurface
                      .withValues(alpha: .38),
                  size: 18,
                ),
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
            return Padding(
              padding: const EdgeInsets.fromLTRB(8, 14, 8, 18),
              child: Row(
                children: [
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 11),
                  Text('MITHU is thinking…',
                      style: TextStyle(
                        color: Theme.of(context)
                            .colorScheme
                            .onSurface
                            .withValues(alpha: .6),
                      )),
                ],
              ),
            );
          }
          final message = _messages[index];
          final key = ValueKey(
            message.id ?? '${message.role}_${message.content}_$index',
          );
          return TweenAnimationBuilder<double>(
            key: key,
            tween: Tween(begin: 0, end: 1),
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            builder: (context, progress, child) => Opacity(
              opacity: progress,
              child: Transform.translate(
                offset: Offset(0, (1 - progress) * 8),
                child: child,
              ),
            ),
            child: _messageBubble(index),
          );
        },
      );

  Widget _messageBubble(int index) {
    final message = _messages[index];
    final colors = Theme.of(context).colorScheme;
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
                ? colors.primaryContainer
                : colors.surfaceContainerLow,
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(19),
              topRight: const Radius.circular(19),
              bottomLeft: Radius.circular(message.isUser ? 19 : 5),
              bottomRight: Radius.circular(message.isUser ? 5 : 19),
            ),
            border: Border.all(
              color: message.isUser
                  ? colors.primary.withValues(alpha: .2)
                  : colors.outline.withValues(alpha: .28),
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
                    Icon(Icons.attach_file_rounded,
                        size: 15, color: colors.primary),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        message.attachmentName!,
                        style: TextStyle(fontSize: 12, color: colors.primary),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
              ],
              if (message.isUser)
                Text(
                  message.content,
                  style: TextStyle(
                    height: 1.45,
                    color: colors.onPrimaryContainer,
                  ),
                )
              else
                MarkdownBody(
                  data: message.content,
                  selectable: true,
                  builders: {
                    'code': _CopyCodeBlockBuilder(),
                  },
                  styleSheet: MarkdownStyleSheet(
                    p: TextStyle(
                        color: colors.onSurface, height: 1.5, fontSize: 14),
                    h1: TextStyle(
                        color: colors.onSurface,
                        fontSize: 22,
                        fontWeight: FontWeight.w700),
                    h2: TextStyle(
                        color: colors.onSurface,
                        fontSize: 19,
                        fontWeight: FontWeight.w700),
                    h3: TextStyle(
                        color: colors.onSurface,
                        fontSize: 16,
                        fontWeight: FontWeight.w700),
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
                    blockquoteDecoration: BoxDecoration(
                      border: Border(
                        left: BorderSide(color: colors.primary, width: 3),
                      ),
                    ),
                  ),
                ),
              if (message.isUser && message.id != null) ...[
                const SizedBox(height: 4),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_canEditMessage(index))
                      IconButton(
                        tooltip: 'Edit message',
                        visualDensity: VisualDensity.compact,
                        onPressed: () => _editMessage(index),
                        icon: const Icon(Icons.edit_outlined, size: 16),
                      ),
                    IconButton(
                      tooltip: 'Delete message',
                      visualDensity: VisualDensity.compact,
                      onPressed: _busy ? null : () => _deleteMessage(index),
                      icon: const Icon(Icons.delete_outline_rounded, size: 16),
                    ),
                  ],
                ),
              ],
              if (!message.isUser) ...[
                const SizedBox(height: 4),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'Copy response',
                      visualDensity: VisualDensity.compact,
                      onPressed: () async {
                        await Clipboard.setData(
                            ClipboardData(text: message.content));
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
                    if (message.id != null)
                      IconButton(
                        tooltip: 'Delete message',
                        visualDensity: VisualDensity.compact,
                        onPressed: _busy ? null : () => _deleteMessage(index),
                        icon:
                            const Icon(Icons.delete_outline_rounded, size: 16),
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
              color: Theme.of(context).colorScheme.surface,
              borderRadius: BorderRadius.circular(23),
              border: Border.all(
                color: Theme.of(context)
                    .colorScheme
                    .outline
                    .withValues(alpha: .65),
              ),
              boxShadow: const [
                BoxShadow(
                    color: Color(0x33000000),
                    blurRadius: 20,
                    offset: Offset(0, -5)),
              ],
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                IconButton(
                  tooltip: 'Attach a file or image',
                  onPressed: _busy ? null : _attachFile,
                  icon: const Icon(Icons.add_circle_outline_rounded),
                  color: Theme.of(context).colorScheme.primary,
                ),
                Expanded(
                  child: TextField(
                    controller: _input,
                    minLines: 1,
                    maxLines: 5,
                    textInputAction: TextInputAction.send,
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
                  color: Theme.of(context).colorScheme.primary,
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
