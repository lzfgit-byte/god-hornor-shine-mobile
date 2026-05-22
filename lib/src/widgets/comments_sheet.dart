import 'package:flutter/material.dart';

import '../api/ghs_api.dart';
import '../models.dart';
import 'proxy_image.dart';

class CommentsButton extends StatelessWidget {
  const CommentsButton({
    super.key,
    required this.api,
    required this.comments,
    this.color,
  });

  final GhsApi api;
  final List<GhsComment> comments;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: '评论',
      visualDensity: VisualDensity.compact,
      color: color,
      onPressed: comments.isEmpty
          ? null
          : () => showCommentsSheet(context, api: api, comments: comments),
      icon: Badge.count(
        count: comments.length,
        isLabelVisible: comments.isNotEmpty,
        child: const Icon(Icons.mode_comment_outlined),
      ),
    );
  }
}

Future<void> showCommentsSheet(
  BuildContext context, {
  required GhsApi api,
  required List<GhsComment> comments,
}) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    backgroundColor: Theme.of(context).colorScheme.surface,
    builder: (context) {
      return SafeArea(
        top: false,
        child: DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.58,
          minChildSize: 0.28,
          maxChildSize: 0.88,
          builder: (context, controller) {
            if (comments.isEmpty) {
              return const Center(
                child: Text('暂无评论', style: TextStyle(color: Colors.grey)),
              );
            }
            return ListView.separated(
              controller: controller,
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 18),
              itemCount: comments.length,
              separatorBuilder: (context, index) => const Divider(height: 18),
              itemBuilder: (context, index) {
                final item = comments[index];
                return _CommentTile(api: api, comment: item);
              },
            );
          },
        ),
      );
    },
  );
}

class _CommentTile extends StatelessWidget {
  const _CommentTile({required this.api, required this.comment});

  final GhsApi api;
  final GhsComment comment;

  @override
  Widget build(BuildContext context) {
    final datetime = comment.datetime.trim();
    final text = comment.comment.trim();
    final image = comment.image.trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (datetime.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(
              datetime,
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                color: Theme.of(context).colorScheme.primary,
              ),
            ),
          ),
        if (text.isNotEmpty)
          Text(text, style: Theme.of(context).textTheme.bodyMedium),
        if (image.isNotEmpty) ...[
          const SizedBox(height: 10),
          _LazyCommentImage(api: api, url: image),
        ],
      ],
    );
  }
}

class _LazyCommentImage extends StatefulWidget {
  const _LazyCommentImage({required this.api, required this.url});

  final GhsApi api;
  final String url;

  @override
  State<_LazyCommentImage> createState() => _LazyCommentImageState();
}

class _LazyCommentImageState extends State<_LazyCommentImage>
    with AutomaticKeepAliveClientMixin {
  bool _visible = false;

  @override
  bool get wantKeepAlive => _visible;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (!_visible) {
      return Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton.icon(
          onPressed: () {
            setState(() {
              _visible = true;
              updateKeepAlive();
            });
          },
          icon: const Icon(Icons.image_outlined, size: 18),
          label: const Text('查看图片'),
        ),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 280),
        child: ProxyImage(
          api: widget.api,
          url: widget.url,
          fit: BoxFit.contain,
        ),
      ),
    );
  }
}
