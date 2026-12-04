import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../../core/utils/media_url_helper.dart';

/// The figure a question refers to ("as in the figure below"): a graph, a
/// diagram or a table. Shown on a white card since most figures are drawn on
/// white, and opens full screen with pinch zoom when tapped.
class QuestionFigure extends StatelessWidget {
  const QuestionFigure({super.key, required this.imageUrl, this.maxHeight = 260});

  final String imageUrl;
  final double maxHeight;

  @override
  Widget build(BuildContext context) {
    final url = fixMediaUrl(imageUrl);
    if (url.isEmpty) return const SizedBox.shrink();

    return GestureDetector(
      onTap: () => _openFullScreen(context, url),
      child: Container(
        width: double.infinity,
        constraints: BoxConstraints(maxHeight: maxHeight),
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Stack(
          children: [
            Center(
              child: CachedNetworkImage(
                imageUrl: url,
                fit: BoxFit.contain,
                placeholder: (_, __) => const SizedBox(
                  height: 120,
                  child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
                ),
                errorWidget: (_, __, ___) => const SizedBox(
                  height: 80,
                  child: Center(
                    child: Text(
                      'Figure could not be loaded',
                      style: TextStyle(color: Color(0xFF6B706A), fontSize: 12),
                    ),
                  ),
                ),
              ),
            ),
            const Positioned(
              right: 0,
              bottom: 0,
              child: Icon(Icons.zoom_in_rounded, size: 18, color: Color(0xFF8A8F88)),
            ),
          ],
        ),
      ),
    );
  }

  void _openFullScreen(BuildContext context, String url) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => Scaffold(
          backgroundColor: Colors.white,
          appBar: AppBar(
            backgroundColor: Colors.white,
            foregroundColor: Colors.black87,
            elevation: 0,
            title: const Text('Figure'),
          ),
          body: InteractiveViewer(
            minScale: 1,
            maxScale: 5,
            child: Center(
              child: CachedNetworkImage(imageUrl: url, fit: BoxFit.contain),
            ),
          ),
        ),
      ),
    );
  }
}
