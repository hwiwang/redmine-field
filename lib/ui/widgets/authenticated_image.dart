import 'dart:collection';
import 'dart:typed_data';
import 'package:material_ui/material_ui.dart';
import '../../data/api/redmine_api_client.dart';
import '../../l10n/app_localizations.dart';
import 'local_photo_image.dart';

class AuthenticatedImage extends StatefulWidget {
  final RedmineApiClient apiClient;
  final String imageUrl;
  final String? title;
  final BoxFit fit;
  final double? height;
  final double? width;

  const AuthenticatedImage({
    super.key,
    required this.apiClient,
    required this.imageUrl,
    this.title,
    this.fit = BoxFit.cover,
    this.height,
    this.width,
  });

  @override
  State<AuthenticatedImage> createState() => _AuthenticatedImageState();
}

class _AuthenticatedImageState extends State<AuthenticatedImage> {
  static final LinkedHashMap<String, Uint8List> _memCache =
      LinkedHashMap<String, Uint8List>();
  static const int _maxCacheEntries = 48;

  late Future<Uint8List> _future;

  @override
  void initState() {
    super.initState();
    _future = _loadBytes();
  }

  @override
  void didUpdateWidget(covariant AuthenticatedImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.imageUrl != widget.imageUrl ||
        oldWidget.apiClient.server.id != widget.apiClient.server.id) {
      _future = _loadBytes();
    }
  }

  String get _cacheKey => '${widget.apiClient.server.id}::${widget.imageUrl}';

  Future<Uint8List> _loadBytes() async {
    final cached = _memCache[_cacheKey];
    if (cached != null) return cached;
    final bytes = await widget.apiClient.downloadAttachmentBytes(widget.imageUrl);
    if (_memCache.length >= _maxCacheEntries) {
      _memCache.remove(_memCache.keys.first);
    }
    _memCache[_cacheKey] = bytes;
    return bytes;
  }

  void _openZoomDialog(Uint8List bytes) {
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog.fullscreen(
        backgroundColor: Colors.black,
        child: Stack(
          children: [
            Center(
              child: InteractiveViewer(
                minScale: 0.5,
                maxScale: 5.0,
                child: Image.memory(bytes),
              ),
            ),
            Positioned(
              top: 40,
              left: 16,
              right: 16,
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.title ?? '',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, color: Colors.white, size: 28),
                    onPressed: () => Navigator.of(ctx).pop(),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Uint8List>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return Container(
            height: widget.height,
            width: widget.width,
            color: const Color(0xFFF1F5F9),
            child: const Center(child: CircularProgressIndicator(strokeWidth: 2)),
          );
        }
        if (snapshot.hasError || !snapshot.hasData) {
          return Container(
            height: widget.height,
            width: widget.width,
            color: const Color(0xFFF8FAFC),
            padding: const EdgeInsets.all(8),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.broken_image_outlined, color: Color(0xFF94A3B8)),
                const SizedBox(height: 4),
                Text(
                  AppStrings.of(context).imageLoadFailed,
                  style: Theme.of(context)
                      .textTheme
                      .bodySmall
                      ?.copyWith(color: const Color(0xFF64748B)),
                ),
              ],
            ),
          );
        }
        final bytes = snapshot.data!;
        return InkWell(
          onTap: () => _openZoomDialog(bytes),
          child: Image.memory(
            bytes,
            height: widget.height,
            width: widget.width,
            fit: widget.fit,
          ),
        );
      },
    );
  }
}

void showLocalPhotoPreviewDialog(BuildContext context, String path, {String? title}) {
  showDialog<void>(
    context: context,
    builder: (ctx) => Dialog.fullscreen(
      backgroundColor: Colors.black,
      child: Stack(
        children: [
          Center(
            child: InteractiveViewer(
              minScale: 0.5,
              maxScale: 5.0,
              child: LocalPhotoImage(path: path, fit: BoxFit.contain),
            ),
          ),
          Positioned(
            top: 40,
            left: 16,
            right: 16,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    title ?? '',
                    style: const TextStyle(color: Colors.white, fontSize: 15),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close, color: Colors.white, size: 28),
                  onPressed: () => Navigator.of(ctx).pop(),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
