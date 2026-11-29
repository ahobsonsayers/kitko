import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:geocache/api/cache_details.dart';

/// Opens the full-screen picture viewer at [index].
Future<void> showCacheImages(
  BuildContext context,
  List<CacheImage> images, {
  int index = 0,
}) {
  return Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => CacheImageViewer(images: images, initialIndex: index),
    ),
  );
}

/// A black viewer over the card: swipe between pictures, pinch to zoom.
class CacheImageViewer extends StatefulWidget {
  const CacheImageViewer({
    super.key,
    required this.images,
    this.initialIndex = 0,
  });

  final List<CacheImage> images;
  final int initialIndex;

  @override
  State<CacheImageViewer> createState() => _CacheImageViewerState();
}

class _CacheImageViewerState extends State<CacheImageViewer> {
  late final PageController _controller = PageController(
    initialPage: widget.initialIndex,
  );
  late int _index = widget.initialIndex;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.images.isEmpty) {
      return Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(backgroundColor: Colors.black),
      );
    }
    final current = widget.images[_index];
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Stack(
          children: [
            PageView.builder(
              controller: _controller,
              itemCount: widget.images.length,
              onPageChanged: (index) => setState(() => _index = index),
              itemBuilder: (context, index) => InteractiveViewer(
                panEnabled: false,
                child: Center(
                  child: CachedNetworkImage(
                    imageUrl: widget.images[index].url,
                    fit: BoxFit.contain,
                    placeholder: (context, url) => const SizedBox.shrink(),
                    errorWidget: (context, url, error) => const Icon(
                      Icons.broken_image_outlined,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              top: 0,
              right: 0,
              child: IconButton(
                tooltip: 'Close',
                color: Colors.white,
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '${_index + 1} / ${widget.images.length}',
                      key: const ValueKey('image-index'),
                      style: const TextStyle(color: Colors.white70),
                    ),
                    if (current.caption != null)
                      Text(
                        current.caption!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.white),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
