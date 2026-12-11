import 'package:flutter/material.dart';
import '../../data/app_data.dart';
import '../../models/post_model.dart';
import '../../services/api_client.dart';
import '../../services/l10n.dart';
import '../../theme/app_theme.dart';
import '../../widgets/post_card.dart';
import '../../widgets/shell_widgets.dart';

/// The post's own page like the site's /post/{id}: whole text, every picture/video and all comments.
class PostDetailScreen extends StatefulWidget {
  final String id;
  const PostDetailScreen({super.key, required this.id});

  @override
  State<PostDetailScreen> createState() => _PostDetailScreenState();
}

class _PostDetailScreenState extends State<PostDetailScreen> {
  late final Future<PostModel?> _post = _load();

  Future<PostModel?> _load() async {
    // Server copy (full comments); the feed copy if the request fails.
    try {
      final r = await ApiClient.i.get('/posts/${widget.id}', query: {'with_comments': 'true', 'lang': L10n.i.lang});
      final d = r['data'] is Map ? Map<String, dynamic>.from(r['data'] as Map) : r;
      if (d['id'] == null) return null;
      return AppData.postFromJson(d);
    } on ApiException {
      return AppData.posts.where((p) => p.id == widget.id).firstOrNull;
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<PostModel?>(
        future: _post,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator(color: AppColors.gold));
          final p = snap.data;
          if (p == null) return emptyState(t('post.not_found', 'المنشور غير موجود'));
          return ListView(padding: const EdgeInsets.only(bottom: 24), children: [
            const HeaderBanner(),
            const SizedBox(height: 6),
            PostCard(key: ValueKey('detail-${p.id}'), post: p, detail: true),
          ]);
        },
      );
}
