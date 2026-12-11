import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:video_player/video_player.dart';
import 'package:visibility_detector/visibility_detector.dart';

/// One picture or video of a timeline post.
class PostMedia {
  final String url;
  final bool isVideo;
  const PostMedia(this.url, {this.isVideo = false});
}

final _mediaEndpoint = RegExp(r'/api/posts/\d+/media/\d+$');

/// Cover picture the server makes for a post video (…/posts/{id}/media/{i}/poster), like the site's getVideoPosterUrl.
String? videoPosterUrl(String url) => _mediaEndpoint.hasMatch(url) ? '$url/poster' : null;

/// Same layout as the site's PostMediaGrid: 1 = full width at its own height;
/// 2 = side by side; 3 = one big + two; 4 = 2×2; more = 2×2 with "+N" on the last tile.
class PostMediaGrid extends StatelessWidget {
  final List<PostMedia> items;
  final void Function(int index) onTap;
  const PostMediaGrid({super.key, required this.items, required this.onTap});

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    if (items.length == 1) {
      final it = items.first;
      return ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: it.isVideo ? FeedVideo(url: it.url, onTap: () => onTap(0)) : _single(it.url),
      );
    }
    final shown = items.take(4).toList();
    final extra = items.length - shown.length;
    final n = shown.length;
    Widget tile(int i) => Expanded(child: _GridTile(item: shown[i], extra: i == n - 1 ? extra : 0, onTap: () => onTap(i)));
    const gap = SizedBox(width: 3, height: 3);
    final Widget grid = switch (n) {
      2 => Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [tile(0), gap, tile(1)]),
      3 => Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          tile(0),
          gap,
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [tile(1), gap, tile(2)])),
        ]),
      _ => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [tile(0), gap, tile(1)])),
          gap,
          Expanded(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [tile(2), gap, tile(3)])),
        ]),
    };
    return ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 560),
      child: AspectRatio(
        aspectRatio: n == 2 ? 2 / 1.15 : 1,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: ColoredBox(color: const Color(0xFFF7F8FA), child: grid),
        ),
      ),
    );
  }

  Widget _single(String url) => GestureDetector(
        onTap: () => onTap(0),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 560),
          child: CachedNetworkImage(
            imageUrl: url,
            width: double.infinity,
            fit: BoxFit.contain,
            placeholder: (_, __) => Container(height: 220, color: const Color(0xFFEEEEEE)),
            errorWidget: (_, __, ___) => _broken(),
          ),
        ),
      );
}

Widget _broken() => Container(
      height: 200,
      color: const Color(0xFF262626),
      alignment: Alignment.center,
      child: const Icon(Icons.broken_image_outlined, color: Colors.white54, size: 36),
    );

/// Round play button over a soft dark shade (site: rgba(0,0,0,.45) + white ring).
class PlayBadge extends StatelessWidget {
  final double size;
  const PlayBadge({super.key, this.size = 46});

  @override
  Widget build(BuildContext context) => Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, stops: [0, 0.6], colors: [Color(0x59000000), Color(0x00000000)]),
        ),
        alignment: Alignment.center,
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: const Color(0x73000000),
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white.withAlpha(217), width: 2),
          ),
          child: Padding(
            padding: const EdgeInsetsDirectional.only(start: 3),
            child: Icon(Icons.play_arrow_rounded, color: Colors.white, size: size * 0.6),
          ),
        ),
      );
}

class _GridTile extends StatelessWidget {
  final PostMedia item;
  final int extra;
  final VoidCallback onTap;
  const _GridTile({required this.item, required this.extra, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final poster = item.isVideo ? videoPosterUrl(item.url) : item.url;
    return GestureDetector(
      onTap: onTap,
      child: Stack(fit: StackFit.expand, children: [
        ColoredBox(color: item.isVideo ? Colors.black : const Color(0xFFE9ECF1)),
        if (poster != null)
          CachedNetworkImage(
            imageUrl: poster,
            fit: BoxFit.cover,
            memCacheWidth: 600,
            errorWidget: (_, __, ___) => item.isVideo ? const SizedBox.shrink() : const Icon(Icons.broken_image_outlined, color: Colors.black26),
          ),
        if (item.isVideo && extra == 0) const PlayBadge(),
        if (extra > 0)
          Container(
            color: Colors.black.withAlpha(128),
            alignment: Alignment.center,
            child: Text('+$extra', textDirection: TextDirection.ltr, style: GoogleFonts.tajawal(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w800)),
          ),
      ]),
    );
  }
}

/// A post's only video in the feed: cover picture first, then plays muted while at least
/// half of it is on screen and pauses when it leaves (site MediaBox). A tap opens the viewer with sound.
class FeedVideo extends StatefulWidget {
  final String url;
  final VoidCallback onTap;
  const FeedVideo({super.key, required this.url, required this.onTap});

  @override
  State<FeedVideo> createState() => _FeedVideoState();
}

class _FeedVideoState extends State<FeedVideo> {
  VideoPlayerController? _ctrl;
  bool _failed = false;
  bool _visible = false;

  Future<void> _start() async {
    if (_ctrl != null || _failed) {
      _ctrl?.play();
      return;
    }
    final c = VideoPlayerController.networkUrl(Uri.parse(widget.url), videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true));
    _ctrl = c;
    try {
      await c.initialize();
      await c.setVolume(0);
      await c.setLooping(true);
      if (!mounted || _ctrl != c) return;
      setState(() {});
      if (_visible) c.play();
    } catch (e) {
      debugPrint('[media] feed video failed: $e');
      if (mounted) setState(() => _failed = true);
    }
  }

  void _onVisibility(VisibilityInfo info) {
    if (!mounted) return;
    _visible = info.visibleFraction >= 0.5;
    if (_visible) {
      _start();
    } else if (info.visibleFraction == 0 && _ctrl != null) {
      // Off screen: free the decoder; the cover picture shows again next time.
      final c = _ctrl;
      _ctrl = null;
      c?.dispose();
      setState(() {});
    } else {
      _ctrl?.pause();
    }
  }

  @override
  void dispose() {
    _ctrl?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _ctrl;
    final ready = c != null && c.value.isInitialized;
    final poster = videoPosterUrl(widget.url);
    return VisibilityDetector(
      key: ValueKey('fv-${widget.url}'),
      onVisibilityChanged: _onVisibility,
      child: GestureDetector(
        onTap: widget.onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 200, maxHeight: 560),
          child: ColoredBox(
            color: Colors.black,
            child: Stack(alignment: Alignment.center, children: [
              if (ready)
                AspectRatio(aspectRatio: c.value.aspectRatio, child: VideoPlayer(c))
              else if (poster != null)
                CachedNetworkImage(
                  imageUrl: poster,
                  width: double.infinity,
                  fit: BoxFit.contain,
                  placeholder: (_, __) => const SizedBox(height: 260),
                  errorWidget: (_, __, ___) => const SizedBox(height: 260),
                )
              else
                const SizedBox(height: 260, width: double.infinity),
              if (!ready || _failed) const Positioned.fill(child: PlayBadge()),
              if (ready)
                PositionedDirectional(
                  bottom: 8,
                  end: 8,
                  child: Container(
                    padding: const EdgeInsets.all(5),
                    decoration: const BoxDecoration(color: Colors.black45, shape: BoxShape.circle),
                    child: const Icon(Icons.volume_off_rounded, color: Colors.white, size: 16),
                  ),
                ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Full-screen video with sound: tap to pause/play, progress bar at the bottom.
class ViewerVideo extends StatefulWidget {
  final String url;
  const ViewerVideo({super.key, required this.url});

  @override
  State<ViewerVideo> createState() => _ViewerVideoState();
}

class _ViewerVideoState extends State<ViewerVideo> {
  late final VideoPlayerController _ctrl = VideoPlayerController.networkUrl(Uri.parse(widget.url));
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _ctrl.initialize().then((_) {
      if (!mounted) return;
      _ctrl.setLooping(true);
      _ctrl.play();
      setState(() {});
    }).catchError((Object e) {
      debugPrint('[media] viewer video failed: $e');
      if (mounted) setState(() => _failed = true);
    });
    _ctrl.addListener(_tick);
  }

  bool _wasPlaying = false;
  void _tick() {
    final p = _ctrl.value.isPlaying;
    if (p != _wasPlaying && mounted) setState(() => _wasPlaying = p);
  }

  @override
  void dispose() {
    _ctrl.removeListener(_tick);
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final poster = videoPosterUrl(widget.url);
    final ready = _ctrl.value.isInitialized;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        if (!ready) return;
        _ctrl.value.isPlaying ? _ctrl.pause() : _ctrl.play();
      },
      child: Stack(alignment: Alignment.center, children: [
        if (ready)
          Center(child: AspectRatio(aspectRatio: _ctrl.value.aspectRatio, child: VideoPlayer(_ctrl)))
        else if (poster != null)
          Center(child: CachedNetworkImage(imageUrl: poster, fit: BoxFit.contain, errorWidget: (_, __, ___) => const SizedBox.shrink())),
        if (_failed)
          const Icon(Icons.error_outline, color: Colors.white54, size: 48)
        else if (!ready)
          const CircularProgressIndicator(color: Color(0xFFD4A017), strokeWidth: 2)
        else if (!_ctrl.value.isPlaying)
          const SizedBox(width: 72, height: 72, child: PlayBadge(size: 64)),
        if (ready)
          Positioned(
            left: 16,
            right: 16,
            top: 58, // under the close button; the publisher text covers the bottom
            child: SafeArea(
              bottom: false,
              child: VideoProgressIndicator(
                _ctrl,
                allowScrubbing: true,
                colors: const VideoProgressColors(playedColor: Color(0xFFD4A017), bufferedColor: Colors.white30, backgroundColor: Colors.white12),
              ),
            ),
          ),
      ]),
    );
  }
}
