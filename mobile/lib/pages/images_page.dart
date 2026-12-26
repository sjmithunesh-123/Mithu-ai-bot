import 'dart:typed_data';

import 'package:cross_file/cross_file.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:image_picker/image_picker.dart';
import 'package:share_plus/share_plus.dart';

import '../services/api_service.dart';

class ImagesPage extends StatefulWidget {
  const ImagesPage({
    super.key,
    required this.api,
    required this.conversationId,
    required this.language,
    required this.historyRevision,
    required this.onConversationChanged,
  });

  final ApiService api;
  final String conversationId;
  final String language;
  final int historyRevision;
  final ValueChanged<String> onConversationChanged;

  @override
  State<ImagesPage> createState() => _ImagesPageState();
}

class _ImagesPageState extends State<ImagesPage> {
  static const _galleryChannel = MethodChannel('com.mithu.ai/gallery');
  final _prompt = TextEditingController();
  final _question = TextEditingController();
  final _picker = ImagePicker();
  String _mode = 'generate';
  String _style = 'cinematic';
  String _ratio = '1:1';
  String _visionAction = 'analyze';
  bool _busy = false;
  String _status = '';
  String _analysis = '';
  Uint8List? _preview;
  String _imageName = 'mithu-image.png';
  List<Map<String, dynamic>> _history = [];

  @override
  void initState() {
    super.initState();
    _loadHistory();
  }

  @override
  void didUpdateWidget(covariant ImagesPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.api != widget.api ||
        oldWidget.historyRevision != widget.historyRevision) {
      _loadHistory();
    }
  }

  @override
  void dispose() {
    _prompt.dispose();
    _question.dispose();
    super.dispose();
  }

  Future<void> _loadHistory() async {
    if (!widget.api.isConfigured) return;
    try {
      final items = await widget.api.imageHistory();
      if (mounted) setState(() => _history = items);
    } catch (error) {
      if (mounted) _showError(error);
    }
  }

  Future<void> _generate() async {
    if (_busy || _prompt.text.trim().isEmpty) return;
    setState(() {
      _busy = true;
      _status = 'Contacting your configured image provider…';
      _analysis = '';
    });
    try {
      final image = await widget.api.generateImage(
        prompt: _prompt.text.trim(),
        style: _style,
        aspectRatio: _ratio,
      );
      final url = image['url'] as String? ?? '';
      final bytes = await widget.api.imageBytes(url);
      if (!mounted) return;
      setState(() {
        _preview = bytes;
        _imageName = '${image['id'] ?? 'mithu-image'}.png';
        _status = 'Image ready';
      });
      await _loadHistory();
    } catch (error) {
      if (mounted) {
        setState(() => _status = '');
        _showError(error);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _chooseImage() async {
    try {
      final image = await _picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 2400,
        maxHeight: 2400,
        imageQuality: 92,
      );
      if (image == null) return;
      final bytes = await image.readAsBytes();
      if (bytes.length > 12 * 1024 * 1024) {
        throw const ApiException('Select an image no larger than 12 MB.');
      }
      setState(() {
        _preview = bytes;
        _imageName = image.name;
        _analysis = '';
      });
    } catch (error) {
      if (mounted) _showError(error);
    }
  }

  Future<void> _analyze() async {
    final image = _preview;
    if (_busy || image == null) {
      if (image == null) _showError(const ApiException('Choose an image to analyze.'));
      return;
    }
    setState(() {
      _busy = true;
      _status = 'Analyzing image…';
      _analysis = '';
    });
    try {
      final result = await widget.api.analyzeImage(
        name: _imageName,
        bytes: image,
        question: _question.text.trim().isEmpty
            ? _visionAction == 'ocr'
                ? 'Extract all readable text from this image.'
                : 'Describe this image.'
            : _question.text.trim(),
        conversationId: widget.conversationId,
        language: widget.language,
        action: _visionAction,
      );
      if (!mounted) return;
      setState(() {
        _analysis = result['result'] as String? ?? '';
        _status = 'Analysis ready';
      });
      final id = result['conversation_id'] as String? ?? '';
      if (id.isNotEmpty) widget.onConversationChanged(id);
    } catch (error) {
      if (mounted) {
        setState(() => _status = '');
        _showError(error);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openHistoryImage(Map<String, dynamic> item) async {
    setState(() {
      _busy = true;
      _status = 'Loading saved image…';
    });
    try {
      final bytes = await widget.api.imageBytes(item['url'] as String? ?? '');
      if (!mounted) return;
      setState(() {
        _preview = bytes;
        _imageName = '${item['id'] ?? 'mithu-image'}.png';
        _prompt.text = item['prompt'] as String? ?? '';
        _status = '';
        _mode = 'generate';
      });
    } catch (error) {
      if (mounted) _showError(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _saveImage() async {
    final bytes = _preview;
    if (bytes == null) return;
    try {
      final uri = await _galleryChannel.invokeMethod<String>(
        'saveImage',
        {
          'bytes': bytes,
          'name': _imageName,
          'mimeType': 'image/png',
        },
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              uri == null || uri.startsWith('content:')
                  ? 'Image saved to Pictures/MITHU AI.'
                  : 'Image saved in app storage: $uri',
            ),
          ),
        );
      }
    } on PlatformException catch (error) {
      if (mounted) _showError(ApiException(error.message ?? 'Could not save the image.'));
    } on MissingPluginException {
      if (mounted) {
        _showError(const ApiException('Image saving is unavailable in this Android build.'));
      }
    }
  }

  Future<void> _shareImage() async {
    final bytes = _preview;
    if (bytes == null) return;
    try {
      await Share.shareXFiles(
        [XFile.fromData(bytes, name: _imageName, mimeType: 'image/png')],
        text: 'Created with MITHU AI BOT',
      );
    } catch (error) {
      if (mounted) _showError(error);
    }
  }

  void _showError(Object error) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(error.toString()), backgroundColor: const Color(0xFF7A2736)),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('Images', style: TextStyle(fontWeight: FontWeight.w800)),
          actions: [
            IconButton(
              tooltip: 'Refresh image history',
              onPressed: _loadHistory,
              icon: const Icon(Icons.history_rounded),
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
          children: [
            _modeSelector(),
            const SizedBox(height: 18),
            if (_mode == 'generate') _generator() else _vision(),
            if (_status.isNotEmpty) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  if (_busy)
                    const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  else
                    const Icon(Icons.check_circle_outline_rounded, color: Color(0xFF75D4FF), size: 18),
                  const SizedBox(width: 9),
                  Text(_status, style: const TextStyle(color: Color(0xFF9CCFF1))),
                ],
              ),
            ],
            if (_preview != null) ...[
              const SizedBox(height: 18),
              _previewCard(),
            ],
            if (_analysis.isNotEmpty) ...[
              const SizedBox(height: 14),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: MarkdownBody(
                    data: _analysis,
                    selectable: true,
                    styleSheet: MarkdownStyleSheet(
                      p: const TextStyle(height: 1.5),
                      code: const TextStyle(color: Color(0xFFB6E8FF), fontFamily: 'monospace'),
                    ),
                  ),
                ),
              ),
            ],
            if (_mode == 'generate' && _history.isNotEmpty) ...[
              const SizedBox(height: 24),
              const Text('RECENT IMAGES', style: TextStyle(fontWeight: FontWeight.w800, letterSpacing: 1.1)),
              const SizedBox(height: 12),
              SizedBox(
                height: 112,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: _history.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 10),
                  itemBuilder: (context, index) {
                    final item = _history[index];
                    return InkWell(
                      onTap: () => _openHistoryImage(item),
                      borderRadius: BorderRadius.circular(14),
                      child: Container(
                        width: 112,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: const Color(0xFF101C31),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: Colors.white12),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Expanded(
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(9),
                                child: Image.network(
                                  '${widget.api.baseUrl}${item['url']}',
                                  width: 92,
                                  fit: BoxFit.cover,
                                  headers: {'X-Jarvis-Token': widget.api.token},
                                  errorBuilder: (_, __, ___) => const Center(
                                    child: Icon(
                                      Icons.image_outlined,
                                      color: Color(0xFF75D4FF),
                                      size: 28,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              item['prompt'] as String? ?? 'Image',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: const TextStyle(fontSize: 11),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ],
        ),
      );

  Widget _modeSelector() => SegmentedButton<String>(
        segments: const [
          ButtonSegment(
            value: 'generate',
            icon: Icon(Icons.auto_awesome_rounded),
            label: Text('Create'),
          ),
          ButtonSegment(
            value: 'vision',
            icon: Icon(Icons.image_search_outlined),
            label: Text('Understand'),
          ),
        ],
        selected: {_mode},
        onSelectionChanged: (values) => setState(() {
          _mode = values.first;
          _status = '';
          _analysis = '';
        }),
      );

  Widget _generator() => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Describe the image you want', style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 10),
          TextField(
            controller: _prompt,
            onChanged: (_) => setState(() {}),
            minLines: 2,
            maxLines: 5,
            maxLength: 2000,
            decoration: const InputDecoration(
              hintText: 'A cinematic mountain observatory beneath the northern lights…',
              alignLabelWithHint: true,
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  value: _style,
                  decoration: const InputDecoration(labelText: 'Style'),
                  items: const [
                    DropdownMenuItem(value: 'realistic', child: Text('Realistic')),
                    DropdownMenuItem(value: 'cinematic', child: Text('Cinematic')),
                    DropdownMenuItem(value: '3D', child: Text('3D render')),
                    DropdownMenuItem(value: 'cartoon', child: Text('Cartoon')),
                    DropdownMenuItem(value: 'artistic', child: Text('Artistic')),
                  ],
                  onChanged: (value) => setState(() => _style = value ?? _style),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: DropdownButtonFormField<String>(
                  value: _ratio,
                  decoration: const InputDecoration(labelText: 'Aspect ratio'),
                  items: const [
                    DropdownMenuItem(value: '1:1', child: Text('Square')),
                    DropdownMenuItem(value: '16:9', child: Text('Landscape')),
                    DropdownMenuItem(value: '9:16', child: Text('Portrait')),
                    DropdownMenuItem(value: '4:3', child: Text('Classic')),
                    DropdownMenuItem(value: '3:4', child: Text('Tall')),
                  ],
                  onChanged: (value) => setState(() => _ratio = value ?? _ratio),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _busy || _prompt.text.trim().isEmpty ? null : _generate,
              icon: const Icon(Icons.auto_awesome_rounded),
              label: Text(_busy ? 'Working…' : 'Generate image'),
            ),
          ),
        ],
      );

  Widget _vision() => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Ask MITHU about an image', style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _busy ? null : _chooseImage,
            icon: const Icon(Icons.add_photo_alternate_outlined),
            label: Text(_preview == null ? 'Choose an image' : 'Choose another image'),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            value: _visionAction,
            decoration: const InputDecoration(labelText: 'Analysis'),
            items: const [
              DropdownMenuItem(value: 'analyze', child: Text('Ask a question')),
              DropdownMenuItem(value: 'describe', child: Text('Describe the scene')),
              DropdownMenuItem(value: 'ocr', child: Text('Read text (OCR)')),
            ],
            onChanged: (value) => setState(() => _visionAction = value ?? _visionAction),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _question,
            maxLines: 3,
            maxLength: 2000,
            decoration: const InputDecoration(
              hintText: 'What would you like to know?',
              alignLabelWithHint: true,
            ),
          ),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _busy ? null : _analyze,
              icon: const Icon(Icons.search_rounded),
              label: const Text('Analyze image'),
            ),
          ),
        ],
      );

  Widget _previewCard() => Card(
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Image.memory(
              _preview!,
              height: 280,
              fit: BoxFit.contain,
              errorBuilder: (_, __, ___) => const SizedBox(
                height: 170,
                child: Center(child: Icon(Icons.broken_image_outlined)),
              ),
            ),
            if (_mode == 'generate')
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 3, 8, 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    IconButton(
                      tooltip: 'Save image',
                      onPressed: _saveImage,
                      icon: const Icon(Icons.download_rounded),
                    ),
                    IconButton(
                      tooltip: 'Share image',
                      onPressed: _shareImage,
                      icon: const Icon(Icons.share_outlined),
                    ),
                    IconButton(
                      tooltip: 'Regenerate',
                      onPressed: _busy || _prompt.text.trim().isEmpty ? null : _generate,
                      icon: const Icon(Icons.refresh_rounded),
                    ),
                  ],
                ),
              ),
          ],
        ),
      );
}
