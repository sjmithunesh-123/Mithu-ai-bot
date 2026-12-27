import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:image_picker/image_picker.dart';
import 'package:share_plus/share_plus.dart';

import '../services/api_service.dart';

class _ProtectedImage extends StatefulWidget {
  const _ProtectedImage({
    required this.api,
    required this.url,
    required this.width,
    required this.fit,
  });

  final ApiService api;
  final String url;
  final double width;
  final BoxFit fit;

  @override
  State<_ProtectedImage> createState() => _ProtectedImageState();
}

class _ProtectedImageState extends State<_ProtectedImage> {
  Uint8List? _bytes;
  String? _error;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant _ProtectedImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.api != widget.api || oldWidget.url != widget.url) {
      _bytes = null;
      _error = null;
      _load();
    }
  }

  Future<void> _load() async {
    final generation = ++_generation;
    try {
      final bytes = await widget.api.imageBytes(widget.url);
      if (mounted && generation == _generation) setState(() => _bytes = bytes);
    } on ApiException catch (error) {
      if (mounted && generation == _generation) {
        setState(() => _error = error.message);
      }
    } on Exception catch (error) {
      if (mounted && generation == _generation) {
        setState(() => _error = error.toString());
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bytes = _bytes;
    if (bytes != null) {
      return Image.memory(bytes, width: widget.width, fit: widget.fit);
    }
    return Tooltip(
      message: _error ?? 'Loading image',
      child: Center(
        child: Icon(
          _error != null ? Icons.broken_image_outlined : Icons.image_outlined,
          color: Theme.of(context).colorScheme.primary,
          size: 28,
        ),
      ),
    );
  }
}

class ImagesPage extends StatefulWidget {
  const ImagesPage({
    super.key,
    required this.api,
    required this.conversationId,
    required this.language,
    required this.historyRevision,
    required this.onConversationChanged,
    this.onOpenNavigation,
    this.requestedMode = 'generate',
    this.modeRequest = 0,
  });

  final ApiService api;
  final String conversationId;
  final String language;
  final int historyRevision;
  final ValueChanged<String> onConversationChanged;
  final VoidCallback? onOpenNavigation;
  final String requestedMode;
  final int modeRequest;

  @override
  State<ImagesPage> createState() => _ImagesPageState();
}

class _ImagesPageState extends State<ImagesPage> {
  static const _galleryChannel = MethodChannel('com.mithu.ai/gallery');
  static final _random = Random.secure();
  final _prompt = TextEditingController();
  final _question = TextEditingController();
  final _picker = ImagePicker();
  String _mode = 'generate';
  String _style = 'cinematic';
  String _ratio = '1:1';
  String _resolution = 'standard';
  String _visionAction = 'analyze';
  bool _busy = false;
  String _status = '';
  String? _activeImageId;
  String? _previewId;
  Map<String, dynamic> _provider = {};
  String _analysis = '';
  Uint8List? _preview;
  String _imageName = 'mithu-image.png';
  List<Map<String, dynamic>> _history = [];

  List<Map<String, dynamic>> get _completedImages =>
      _history.where((item) => item['status'] == 'completed').toList();

  @override
  void initState() {
    super.initState();
    _loadHistory();
    _loadProviderHealth();
  }

  @override
  void didUpdateWidget(covariant ImagesPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.api != widget.api ||
        oldWidget.historyRevision != widget.historyRevision) {
      _loadHistory();
      _loadProviderHealth();
    }
    if (oldWidget.modeRequest != widget.modeRequest) {
      setState(() {
        _mode = widget.requestedMode;
        _status = '';
      });
    }
  }

  @override
  void dispose() {
    _prompt.dispose();
    _question.dispose();
    super.dispose();
  }

  Future<void> _loadHistory() async {
    try {
      final items = await widget.api.imageHistory();
      if (mounted) setState(() => _history = items);
    } catch (error) {
      if (mounted) _showError(error);
    }
  }

  Future<void> _loadProviderHealth() async {
    if (!widget.api.isConfigured) return;
    try {
      final provider = await widget.api.imageProviderHealth();
      if (mounted) setState(() => _provider = provider);
    } catch (error) {
      if (mounted) setState(() => _provider = {'status': 'unavailable'});
    }
  }

  String _newImageId() => List.generate(
        32,
        (_) => _random.nextInt(16).toRadixString(16),
      ).join();

  Future<void> _generate() async {
    if (_busy || _prompt.text.trim().isEmpty) return;
    final imageId = _newImageId();
    setState(() {
      _busy = true;
      _activeImageId = imageId;
      _status = 'Generating with ${_provider['provider'] ?? 'your provider'}…';
      _analysis = '';
    });
    try {
      final image = await widget.api.generateImage(
        imageId: imageId,
        prompt: _prompt.text.trim(),
        style: _style,
        aspectRatio: _ratio,
        resolution: _resolution,
      );
      final detail = await widget.api.imageDetail(imageId);
      final url =
          detail['signed_url'] as String? ?? image['url'] as String? ?? '';
      final bytes = await widget.api.imageBytes(url);
      if (!mounted) return;
      setState(() {
        _preview = bytes;
        _previewId = imageId;
        _imageName = '${image['id'] ?? 'mithu-image'}.png';
        _status =
            '${image['width']} × ${image['height']} px · ${image['model_name']}';
      });
      await _loadHistory();
    } catch (error) {
      if (mounted) {
        if (error is ApiException &&
            error.message.toLowerCase().contains('cancelled')) {
          setState(() => _status = 'Image generation cancelled.');
        } else {
          setState(() => _status = '');
          _showError(error);
        }
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _activeImageId = null;
        });
      }
    }
  }

  Future<void> _cancelGeneration() async {
    final id = _activeImageId;
    if (!_busy || id == null) return;
    try {
      await widget.api.cancelImageGeneration(id);
      if (mounted) setState(() => _status = 'Cancelling image generation…');
    } catch (error) {
      if (mounted) _showError(error);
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
        _previewId = null;
        _analysis = '';
      });
    } catch (error) {
      if (mounted) _showError(error);
    }
  }

  Future<void> _analyze() async {
    final image = _preview;
    if (_busy || image == null) {
      if (image == null)
        _showError(const ApiException('Choose an image to analyze.'));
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
    if (item['status'] != null && item['status'] != 'completed') {
      _showError(ApiException('This image did not finish generating.'));
      return;
    }
    setState(() {
      _busy = true;
      _status = 'Loading saved image…';
    });
    try {
      final id = item['id'] as String? ?? '';
      final detail = await widget.api.imageDetail(id);
      final url =
          detail['signed_url'] as String? ?? item['url'] as String? ?? '';
      final bytes = await widget.api.imageBytes(url);
      if (!mounted) return;
      setState(() {
        _preview = bytes;
        _previewId = id;
        _imageName = '${item['id'] ?? 'mithu-image'}.png';
        _prompt.text = item['prompt'] as String? ?? '';
        _style = item['style'] as String? ?? _style;
        _ratio = item['aspect_ratio'] as String? ?? _ratio;
        _status = '';
        _mode = 'generate';
      });
    } catch (error) {
      if (mounted) _showError(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _copyPrompt() async {
    final prompt = _prompt.text.trim();
    if (prompt.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: prompt));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Prompt copied')),
      );
    }
  }

  Future<void> _deleteHistoryImage(String id,
      {StateSetter? setSheetState}) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete generated image?'),
        content:
            const Text('This removes the image from your history and storage.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await widget.api.deleteImage(id);
      if (!mounted) return;
      setState(() {
        _history.removeWhere((item) => item['id'] == id);
        if (_previewId == id) {
          _preview = null;
          _previewId = null;
          _status = '';
        }
      });
      setSheetState?.call(() {});
    } catch (error) {
      if (mounted) _showError(error);
    }
  }

  Future<void> _showHistory() async {
    await _loadHistory();
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) => SafeArea(
          child: SizedBox(
            height: MediaQuery.sizeOf(context).height * .82,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 18, 12, 12),
                  child: Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Image history',
                          style: TextStyle(
                              fontSize: 19, fontWeight: FontWeight.w800),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Refresh image history',
                        onPressed: () async {
                          await _loadHistory();
                          setSheetState(() {});
                        },
                        icon: const Icon(Icons.refresh_rounded),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: _history.isEmpty
                      ? const Center(child: Text('No generated images yet.'))
                      : ListView.separated(
                          itemCount: _history.length,
                          separatorBuilder: (_, __) => const Divider(height: 1),
                          itemBuilder: (context, index) {
                            final item = _history[index];
                            final completed = item['status'] == 'completed';
                            return ListTile(
                              leading: SizedBox(
                                width: 54,
                                height: 54,
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(9),
                                  child: completed
                                      ? _ProtectedImage(
                                          api: widget.api,
                                          url: item['url'] as String? ?? '',
                                          width: 54,
                                          fit: BoxFit.cover,
                                        )
                                      : const Icon(
                                          Icons.image_not_supported_outlined),
                                ),
                              ),
                              title: Text(
                                item['prompt'] as String? ?? 'Image',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle: Text(
                                completed
                                    ? '${item['provider']} · ${item['width']}×${item['height']}'
                                    : (item['status'] as String? ??
                                        'Unavailable'),
                              ),
                              onTap: completed
                                  ? () {
                                      Navigator.pop(sheetContext);
                                      _openHistoryImage(item);
                                    }
                                  : null,
                              trailing: IconButton(
                                tooltip: 'Delete image',
                                onPressed: () => _deleteHistoryImage(
                                  item['id'] as String,
                                  setSheetState: setSheetState,
                                ),
                                icon: const Icon(Icons.delete_outline_rounded),
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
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
      if (mounted)
        _showError(ApiException(error.message ?? 'Could not save the image.'));
    } on MissingPluginException {
      if (mounted) {
        _showError(const ApiException(
            'Image saving is unavailable in this Android build.'));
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
      SnackBar(
          content: Text(error.toString()),
          backgroundColor: const Color(0xFF7A2736)),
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
          title: const Text('Images',
              style: TextStyle(fontWeight: FontWeight.w800)),
          actions: [
            IconButton(
              tooltip: 'Image history',
              onPressed: _showHistory,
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
                    Icon(Icons.check_circle_outline_rounded,
                        color: Theme.of(context).colorScheme.primary, size: 18),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      _status,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ),
                  ),
                  if (_busy &&
                      {'automatic1111', 'local'}
                          .contains(_provider['provider']))
                    TextButton.icon(
                      onPressed: _cancelGeneration,
                      icon: const Icon(Icons.stop_circle_outlined, size: 18),
                      label: const Text('Cancel'),
                    ),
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
                      code: TextStyle(
                        color: Theme.of(context).colorScheme.primary,
                        fontFamily: 'monospace',
                      ),
                    ),
                  ),
                ),
              ),
            ],
            if (_mode == 'generate' && _history.isNotEmpty) ...[
              const SizedBox(height: 24),
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'RECENT IMAGES',
                      style: TextStyle(
                          fontWeight: FontWeight.w800, letterSpacing: 1.1),
                    ),
                  ),
                  TextButton(
                    onPressed: _showHistory,
                    child: const Text('View all'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (_completedImages.isEmpty)
                const Text('No completed images yet.')
              else
                SizedBox(
                  height: 112,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: _completedImages.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 10),
                    itemBuilder: (context, index) {
                      final item = _completedImages[index];
                      return InkWell(
                        onTap: () => _openHistoryImage(item),
                        borderRadius: BorderRadius.circular(14),
                        child: Container(
                          width: 112,
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color:
                                Theme.of(context).colorScheme.surfaceContainerLow,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: Theme.of(context)
                                  .colorScheme
                                  .outline
                                  .withValues(alpha: .6),
                            ),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Expanded(
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(9),
                                  child: _ProtectedImage(
                                    api: widget.api,
                                    url: item['url'] as String? ?? '',
                                    width: 92,
                                    fit: BoxFit.cover,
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

  Widget _generator() {
    final localProvider =
        {'automatic1111', 'local'}.contains(_provider['provider']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Describe the image you want',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        if (_provider.isNotEmpty) ...[
          const SizedBox(height: 8),
          _providerNotice(),
        ],
        const SizedBox(height: 10),
        TextField(
          controller: _prompt,
          onChanged: (_) => setState(() {}),
          minLines: 2,
          maxLines: 5,
          maxLength: 2000,
          decoration: const InputDecoration(
            hintText:
                'A cinematic mountain observatory beneath the northern lights…',
            alignLabelWithHint: true,
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                initialValue: _style,
                decoration: const InputDecoration(labelText: 'Style'),
                items: const [
                  DropdownMenuItem(
                      value: 'realistic', child: Text('Realistic')),
                  DropdownMenuItem(
                      value: 'cinematic', child: Text('Cinematic')),
                  DropdownMenuItem(value: '3D', child: Text('3D render')),
                  DropdownMenuItem(value: 'cartoon', child: Text('Cartoon')),
                  DropdownMenuItem(value: 'artistic', child: Text('Artistic')),
                  DropdownMenuItem(value: 'logo', child: Text('Logo')),
                  DropdownMenuItem(value: 'poster', child: Text('Poster')),
                ],
                onChanged: (value) => setState(() => _style = value ?? _style),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: DropdownButtonFormField<String>(
                initialValue: _ratio,
                decoration: const InputDecoration(labelText: 'Aspect ratio'),
                items: const [
                  DropdownMenuItem(value: '1:1', child: Text('Square')),
                  DropdownMenuItem(value: '16:9', child: Text('Landscape')),
                  DropdownMenuItem(value: '9:16', child: Text('Portrait')),
                  DropdownMenuItem(value: '4:3', child: Text('Classic')),
                  DropdownMenuItem(value: '3:4', child: Text('Tall')),
                  DropdownMenuItem(value: '3:2', child: Text('Wide')),
                  DropdownMenuItem(value: '2:3', child: Text('Portrait 2:3')),
                ],
                onChanged: (value) => setState(() => _ratio = value ?? _ratio),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        DropdownButtonFormField<String>(
          initialValue: _resolution,
          decoration: const InputDecoration(labelText: 'Resolution'),
          items: [
            const DropdownMenuItem(
              value: 'standard',
              child: Text('Standard · provider supported'),
            ),
            DropdownMenuItem(
              value: 'high',
              enabled: localProvider,
              child: const Text('High · Automatic1111 only'),
            ),
          ],
          onChanged: (value) =>
              setState(() => _resolution = value ?? _resolution),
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
  }

  Widget _vision() => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Ask MITHU about an image',
              style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _busy ? null : _chooseImage,
            icon: const Icon(Icons.add_photo_alternate_outlined),
            label: Text(
                _preview == null ? 'Choose an image' : 'Choose another image'),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _visionAction,
            decoration: const InputDecoration(labelText: 'Analysis'),
            items: const [
              DropdownMenuItem(value: 'analyze', child: Text('Ask a question')),
              DropdownMenuItem(
                  value: 'describe', child: Text('Describe the scene')),
              DropdownMenuItem(value: 'ocr', child: Text('Read text (OCR)')),
            ],
            onChanged: (value) =>
                setState(() => _visionAction = value ?? _visionAction),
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
                      tooltip: 'Download image',
                      onPressed: _saveImage,
                      icon: const Icon(Icons.download_rounded),
                    ),
                    IconButton(
                      tooltip: 'Share image',
                      onPressed: _shareImage,
                      icon: const Icon(Icons.share_outlined),
                    ),
                    IconButton(
                      tooltip: 'Copy prompt',
                      onPressed: _copyPrompt,
                      icon: const Icon(Icons.content_copy_rounded),
                    ),
                    IconButton(
                      tooltip: 'Regenerate',
                      onPressed: _busy || _prompt.text.trim().isEmpty
                          ? null
                          : _generate,
                      icon: const Icon(Icons.refresh_rounded),
                    ),
                    if (_previewId != null)
                      IconButton(
                        tooltip: 'Delete image',
                        onPressed: () => _deleteHistoryImage(_previewId!),
                        icon: const Icon(Icons.delete_outline_rounded),
                      ),
                  ],
                ),
              ),
          ],
        ),
      );

  Widget _providerNotice() {
    final provider = _provider['provider'] as String? ?? 'unknown';
    final status = _provider['status'] as String? ?? 'unavailable';
    final local = provider == 'automatic1111' || provider == 'local';
    final message = local
        ? status == 'available'
            ? 'Free local generator is reachable from the backend.'
            : 'Automatic1111 is not reachable. Start it with --api and configure AUTOMATIC1111_URL on the backend host.'
        : '$provider image generation may require a paid provider account ($status).';
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: Theme.of(context).colorScheme.outline.withValues(alpha: .6),
        ),
      ),
      child: Row(
        children: [
          Icon(
            status == 'available' || status == 'available_paid'
                ? Icons.check_circle_outline_rounded
                : Icons.info_outline_rounded,
            color: Theme.of(context).colorScheme.primary,
            size: 18,
          ),
          const SizedBox(width: 9),
          Expanded(child: Text(message, style: const TextStyle(fontSize: 12))),
        ],
      ),
    );
  }
}
