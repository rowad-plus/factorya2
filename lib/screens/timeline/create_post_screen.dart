import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:video_compress/video_compress.dart';
import '../../data/app_data.dart';
import '../../services/api_client.dart';
import '../../services/auth_service.dart';
import '../../services/l10n.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common_widgets.dart';

String _tri(String ar, String tr, String en) => L10n.i.lang == 'ar' ? ar : (L10n.i.lang == 'tr' ? tr : en);

/// A picture or video chosen for the post (already made smaller on the phone).
class _Picked {
  final XFile file;
  final bool video;
  final Uint8List? thumb;
  const _Picked(this.file, {this.video = false, this.thumb});
}

/// New post (`POST /posts`): text in the current language, up to 4 pictures/videos and an optional sector.
/// Pictures become high-resolution WebP (short side 1920px, ~150–400 KB) and videos 720p before upload,
/// so posting is fast; the server then brings videos under ~1 MB and makes their cover picture.
class CreatePostScreen extends StatefulWidget {
  const CreatePostScreen({super.key});

  @override
  State<CreatePostScreen> createState() => _CreatePostScreenState();
}

class _CreatePostScreenState extends State<CreatePostScreen> {
  final _text = TextEditingController();
  final List<_Picked> _images = [];
  int? _sector;
  bool _posting = false;
  double? _videoProgress; // 0..1 while a video is being made smaller
  Subscription? _progressSub;
  static const _maxMedia = 4;

  @override
  void dispose() {
    _text.dispose();
    _progressSub?.unsubscribe();
    if (_videoProgress != null && !kIsWeb) VideoCompress.cancelCompression();
    super.dispose();
  }

  bool get _full => _images.length >= _maxMedia;

  Future<void> _pick() async {
    if (_full || _videoProgress != null) return;
    final left = _maxMedia - _images.length;
    final picked = await ImagePicker().pickMultiImage(limit: left < 2 ? 2 : left, imageQuality: 95, maxWidth: 3000, maxHeight: 3000);
    if (picked.isEmpty || !mounted) return;
    final small = <_Picked>[];
    for (final f in picked.take(left)) {
      small.add(_Picked(await _shrinkImage(f)));
    }
    if (mounted) setState(() => _images.addAll(small));
  }

  /// High resolution (short side 1920px) but a small file: WebP, quality 75, lower if still over 400 KB.
  static Future<XFile> _shrinkImage(XFile f) async {
    if (kIsWeb) return f;
    try {
      final dir = (await Directory.systemTemp.createTemp('post')).path;
      for (final q in const [75, 62]) {
        final out = await FlutterImageCompress.compressAndGetFile(
          f.path,
          '$dir/img_$q.webp',
          minWidth: 1920,
          minHeight: 1920,
          quality: q,
          format: CompressFormat.webp,
          keepExif: false,
        );
        if (out == null) return f;
        if (await out.length() <= 400 * 1024 || q == 62) {
          return await out.length() < await f.length() ? XFile(out.path, name: 'photo.webp') : f;
        }
      }
    } catch (_) {}
    return f;
  }

  Future<void> _pickVideo() async {
    if (_full || _videoProgress != null) return;
    final v = await ImagePicker().pickVideo(source: ImageSource.gallery, maxDuration: const Duration(minutes: 5));
    if (v == null || !mounted) return;
    if (kIsWeb) {
      setState(() => _images.add(_Picked(v, video: true)));
      return;
    }
    setState(() => _videoProgress = 0);
    _progressSub = VideoCompress.compressProgress$.subscribe((p) {
      if (mounted) setState(() => _videoProgress = (p / 100).clamp(0, 1).toDouble());
    });
    try {
      final thumb = await VideoCompress.getByteThumbnail(v.path, quality: 60, position: 1000);
      final info = await VideoCompress.compressVideo(v.path, quality: VideoQuality.Res1280x720Quality, includeAudio: true, frameRate: 30);
      final original = await File(v.path).length();
      final small = info?.path != null && (info!.filesize ?? original) < original ? XFile(info.path!, name: 'video.mp4') : v;
      if (!mounted) return;
      if (await File(small.path).length() > 200 * 1024 * 1024) {
        showAppToast(context, '⚠️ ${_tri('الفيديو كبير جداً (أكثر من 200 ميجا)', 'Video çok büyük (200 MB üstü)', 'Video is too large (over 200 MB)')}');
        return;
      }
      setState(() => _images.add(_Picked(small, video: true, thumb: thumb)));
    } catch (_) {
      if (mounted) setState(() => _images.add(_Picked(v, video: true)));
    } finally {
      _progressSub?.unsubscribe();
      _progressSub = null;
      if (mounted) setState(() => _videoProgress = null);
    }
  }

  Future<void> _publish() async {
    if (_text.text.trim().isEmpty && _images.isEmpty) {
      showAppToast(context, '⚠️ ${t('home.create_post_placeholder', 'اكتب محتوى المنشور')}');
      return;
    }
    setState(() => _posting = true);
    try {
      final files = <MapEntry<String, http.MultipartFile>>[];
      for (final m in _images) {
        final name = m.video && !m.file.name.contains('.') ? '${m.file.name}.mp4' : m.file.name;
        files.add(MapEntry(
          'media[]',
          kIsWeb ? http.MultipartFile.fromBytes('media[]', await m.file.readAsBytes(), filename: name) : await http.MultipartFile.fromPath('media[]', m.file.path, filename: name),
        ));
      }
      await ApiClient.i.postMultipart('/posts', fields: {
        if (_text.text.trim().isNotEmpty) 'content_${L10n.i.lang}': _text.text.trim(),
        if (_sector != null) 'sector_id': '$_sector',
      }, files: files);
      if (!mounted) return;
      if (!kIsWeb) unawaited(VideoCompress.deleteAllCache());
      Navigator.pop(context);
      showAppToast(context, '✅ ${t('post.publish', 'نشر')}');
      AppData.refresh();
    } on ApiException catch (e) {
      if (mounted) showAppToast(context, '⚠️ ${e.message}');
    } finally {
      if (mounted) setState(() => _posting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final name = AuthService.i.name;
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: Row(children: [
              IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close)),
              Expanded(child: Text(t('home.create_post_placeholder', 'إنشاء منشور'), style: GoogleFonts.tajawal(fontSize: 16, fontWeight: FontWeight.w800))),
              ElevatedButton(
                onPressed: _posting || _videoProgress != null ? null : _publish,
                style: ElevatedButton.styleFrom(backgroundColor: AppColors.gold, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20))),
                child: _posting ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.dark)) : Text(t('post.publish', 'نشر'), style: GoogleFonts.tajawal(fontWeight: FontWeight.w800, color: AppColors.dark)),
              ),
            ]),
          ),
          const Divider(height: 1),
          Expanded(
            child: ListView(padding: const EdgeInsets.all(14), children: [
              Row(children: [
                CircleAvatar(backgroundColor: AppColors.gold, child: Text(name.isEmpty ? '?' : String.fromCharCode(name.runes.first).toUpperCase(), style: GoogleFonts.tajawal(fontWeight: FontWeight.w800, color: AppColors.dark))),
                const SizedBox(width: 10),
                Text(name, style: GoogleFonts.tajawal(fontSize: 14.5, fontWeight: FontWeight.w700)),
              ]),
              const SizedBox(height: 10),
              TextField(
                controller: _text,
                maxLines: 8,
                minLines: 4,
                style: GoogleFonts.tajawal(fontSize: 15),
                decoration: InputDecoration(border: InputBorder.none, hintText: t('home.create_post_placeholder', 'اكتب منشورك هنا...'), hintStyle: GoogleFonts.tajawal(color: AppColors.muted)),
              ),
              if (_images.isNotEmpty)
                SizedBox(
                  height: 92,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: _images.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 8),
                    itemBuilder: (_, i) => Stack(children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: _images[i].video
                            ? Container(
                                width: 92,
                                height: 92,
                                color: Colors.black,
                                child: Stack(fit: StackFit.expand, children: [
                                  if (_images[i].thumb != null) Image.memory(_images[i].thumb!, fit: BoxFit.cover),
                                  const Center(child: Icon(Icons.play_circle_outline, color: Colors.white, size: 32)),
                                ]),
                              )
                            : FutureBuilder(future: _images[i].file.readAsBytes(), builder: (_, s) => s.hasData ? Image.memory(s.data!, width: 92, height: 92, fit: BoxFit.cover) : const SizedBox(width: 92, height: 92)),
                      ),
                      PositionedDirectional(top: 2, end: 2, child: GestureDetector(onTap: () => setState(() => _images.removeAt(i)), child: const CircleAvatar(radius: 10, backgroundColor: Colors.black54, child: Icon(Icons.close, size: 12, color: Colors.white)))),
                    ]),
                  ),
                ),
              if (_videoProgress != null)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${_tri('جاري تصغير الفيديو', 'Video küçültülüyor', 'Making the video smaller')}… ${(_videoProgress! * 100).round()}%', style: GoogleFonts.tajawal(fontSize: 12.5, color: AppColors.muted)),
                    const SizedBox(height: 6),
                    LinearProgressIndicator(value: _videoProgress, color: AppColors.gold, backgroundColor: AppColors.gold3, minHeight: 4, borderRadius: BorderRadius.circular(4)),
                  ]),
                ),
              const SizedBox(height: 12),
              Row(children: [
                OutlinedButton.icon(onPressed: _full || _videoProgress != null ? null : _pick, icon: const Icon(Icons.image_outlined, color: AppColors.gold), label: Text(t('post.add_image', 'صورة'), style: GoogleFonts.tajawal(color: AppColors.text))),
                const SizedBox(width: 8),
                OutlinedButton.icon(onPressed: _full || _videoProgress != null ? null : _pickVideo, icon: const Icon(Icons.videocam_outlined, color: AppColors.gold), label: Text(_tri('فيديو', 'Video', 'Video'), style: GoogleFonts.tajawal(color: AppColors.text))),
                const SizedBox(width: 8),
                Expanded(
                  child: DropdownButtonFormField<int>(
                    initialValue: _sector,
                    isExpanded: true,
                    decoration: InputDecoration(hintText: t('nav.gates', 'القطاعات'), contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8), border: OutlineInputBorder(borderRadius: BorderRadius.circular(10))),
                    items: [for (final d in AppData.doors) DropdownMenuItem(value: d['id'] as int, child: Text(d['name'] as String, overflow: TextOverflow.ellipsis, style: GoogleFonts.tajawal(fontSize: 13)))],
                    onChanged: (v) => setState(() => _sector = v),
                  ),
                ),
              ]),
              const SizedBox(height: 12),
              Text(
                L10n.i.lang == 'ar'
                    ? 'يُمنع نشر أي محتوى مسيء أو مخالف. يراجع فريقنا البلاغات خلال 24 ساعة ويحذف المحتوى المخالف ويطرد صاحبه.'
                    : (L10n.i.lang == 'tr'
                        ? 'Uygunsuz içerik yayınlamak yasaktır. Ekibimiz bildirimleri 24 saat içinde inceler, ihlal eden içeriği kaldırır ve sahibini çıkarır.'
                        : 'Objectionable content is prohibited. We review reports within 24 hours, remove violating content and eject its author.'),
                style: GoogleFonts.tajawal(fontSize: 12, color: AppColors.muted, height: 1.6),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}
