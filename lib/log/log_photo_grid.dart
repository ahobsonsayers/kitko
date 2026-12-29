import 'dart:typed_data';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

/// One picture in the log form, with the details the site keeps for it.
class LogPhotoTile {
  const LogPhotoTile({
    this.bytes,
    this.url,
    this.name = '',
    this.description = '',
  }) : assert(bytes != null || url != null);

  final Uint8List? bytes;
  final String? url;
  final String name;
  final String description;
}

/// The chosen photos as square tiles, with the Add tile that opens the camera
/// or the gallery.
class LogPhotoGrid extends StatelessWidget {
  const LogPhotoGrid({
    super.key,
    required this.photos,
    required this.onAdd,
    required this.onEdit,
    required this.onRemove,
    required this.atLimit,
  });

  final List<LogPhotoTile> photos;
  final VoidCallback? onAdd;
  final ValueChanged<int> onEdit;
  final ValueChanged<int> onRemove;
  final bool atLimit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (index, photo) in photos.indexed)
              _PhotoTile(
                index: index,
                photo: photo,
                onEdit: () => onEdit(index),
                onRemove: () => onRemove(index),
              ),
            if (!atLimit) _AddTile(onTap: onAdd),
          ],
        ),
        if (atLimit)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              '10 photos is the limit',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
      ],
    );
  }
}

class _PhotoTile extends StatelessWidget {
  const _PhotoTile({
    required this.index,
    required this.photo,
    required this.onEdit,
    required this.onRemove,
  });

  final int index;
  final LogPhotoTile photo;
  final VoidCallback onEdit;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasDetails = photo.name.isNotEmpty || photo.description.isNotEmpty;
    final cacheWidth = (96 * MediaQuery.devicePixelRatioOf(context)).round();
    return SizedBox(
      key: ValueKey('photo-$index'),
      width: 96,
      height: 96,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (photo.bytes != null)
              Image.memory(
                photo.bytes!,
                fit: BoxFit.cover,
                cacheWidth: cacheWidth,
              )
            else if (photo.url!.isNotEmpty)
              CachedNetworkImage(
                imageUrl: photo.url!,
                fit: BoxFit.cover,
                memCacheWidth: cacheWidth,
                placeholder: (context, url) => const SizedBox.shrink(),
                errorWidget: (context, url, error) =>
                    const Icon(Icons.broken_image_outlined),
              )
            else
              const Center(child: Icon(Icons.broken_image_outlined)),
            Material(
              color: Colors.transparent,
              child: Semantics(
                button: true,
                label: 'Edit photo details',
                child: InkWell(onTap: onEdit),
              ),
            ),
            Positioned(
              top: 0,
              right: 0,
              child: _CircleButton(
                key: ValueKey('remove-photo-$index'),
                tooltip: 'Remove photo',
                icon: Icons.close,
                onTap: onRemove,
              ),
            ),
            if (hasDetails)
              Positioned(
                bottom: 4,
                right: 4,
                child: IgnorePointer(
                  child: Container(
                    key: ValueKey('photo-edit-$index'),
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surface,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.edit, size: 14),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _CircleButton extends StatelessWidget {
  const _CircleButton({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.onTap,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    // The target is the Material minimum, while the drawn circle stays 32 dp
    // at the tile corner so the middle of the tile remains the edit action.
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        label: tooltip,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox(
              width: 48,
              height: 48,
              child: Align(
                alignment: Alignment.topRight,
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Material(
                    color: Theme.of(context).colorScheme.surface,
                    shape: const CircleBorder(),
                    clipBehavior: Clip.antiAlias,
                    child: SizedBox(
                      width: 32,
                      height: 32,
                      child: Icon(icon, size: 18),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AddTile extends StatelessWidget {
  const _AddTile({required this.onTap});

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // A minimum square, not a fixed one: at large text the label needs the
    // extra line and the tile grows to hold it instead of clipping.
    return SizedBox(
      width: 96,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 96),
        child: Material(
          color: theme.colorScheme.surfaceContainerLow,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: theme.colorScheme.outlineVariant),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: const ValueKey('add-photo'),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.add_a_photo_outlined,
                    size: 24,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Add photo',
                    maxLines: 2,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
