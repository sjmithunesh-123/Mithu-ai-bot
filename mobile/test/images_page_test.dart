import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mithu_ai_bot/pages/images_page.dart';
import 'package:mithu_ai_bot/services/api_service.dart';

class _FakeImagesApi extends ApiService {
  _FakeImagesApi({List<Map<String, dynamic>> historyItems = const []})
      : historyItems = historyItems,
        super(
          baseUrl: 'https://backend.example',
        );

  final List<Map<String, dynamic>> historyItems;
  final Uint8List png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+j8ioAAAAASUVORK5CYII=',
  );
  String? generatedImageId;
  String? deletedImageId;
  String? imageUrl;

  @override
  Future<List<Map<String, dynamic>>> imageHistory() async => historyItems;

  @override
  Future<Map<String, dynamic>> imageProviderHealth() async => {
        'provider': 'automatic1111',
        'status': 'available',
        'cost_tier': 'local',
      };

  @override
  Future<Map<String, dynamic>> generateImage({
    required String imageId,
    required String prompt,
    required String style,
    required String aspectRatio,
    String resolution = 'standard',
  }) async {
    generatedImageId = imageId;
    return {
      'id': imageId,
      'url': '/api/images/$imageId/file',
      'width': 1024,
      'height': 1024,
      'model_name': 'Automatic1111',
    };
  }

  @override
  Future<Map<String, dynamic>> imageDetail(String id) async => {
        'signed_url': 'https://storage.example/signed-image',
      };

  @override
  Future<Uint8List> imageBytes(String url) async {
    imageUrl = url;
    return png;
  }

  @override
  Future<void> deleteImage(String id) async {
    deletedImageId = id;
  }
}

void main() {
  testWidgets('generates and previews an image from the configured provider',
      (tester) async {
    final api = _FakeImagesApi();
    await tester.pumpWidget(
      MaterialApp(
        home: ImagesPage(
          api: api,
          conversationId: '',
          language: 'en',
          historyRevision: 0,
          onConversationChanged: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, 'A blue robot');
    await tester.pump();
    await tester.ensureVisible(find.text('Generate image'));
    expect(
      tester.widget<TextField>(find.byType(TextField).first).controller!.text,
      'A blue robot',
    );
    expect(
      tester
          .widget<FilledButton>(
            find.ancestor(
              of: find.text('Generate image'),
              matching: find.byType(FilledButton),
            ),
          )
          .onPressed,
      isNotNull,
    );
    await tester.tap(find.text('Generate image'));
    await tester.pumpAndSettle();

    expect(api.generatedImageId, isNotNull);
    expect(api.imageUrl, 'https://storage.example/signed-image');
    expect(find.byTooltip('Copy prompt'), findsOneWidget);
    expect(find.byTooltip('Regenerate'), findsOneWidget);
    expect(find.byTooltip('Download image'), findsOneWidget);
    api.close();
  });

  testWidgets('image history can delete an owned image', (tester) async {
    final api = _FakeImagesApi(
      historyItems: [
        {
          'id': 'image-1',
          'status': 'completed',
          'prompt': 'A quiet lake',
          'provider': 'automatic1111',
          'width': 512,
          'height': 512,
          'url': '/api/images/image-1/file',
        },
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: ImagesPage(
          api: api,
          conversationId: '',
          language: 'en',
          historyRevision: 0,
          onConversationChanged: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Image history'));
    await tester.pumpAndSettle();
    expect(find.text('A quiet lake'), findsWidgets);

    await tester.tap(find.byTooltip('Delete image'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete').last);
    await tester.pumpAndSettle();

    expect(api.deletedImageId, 'image-1');
    expect(find.text('A quiet lake'), findsNothing);
    api.close();
  });
}
