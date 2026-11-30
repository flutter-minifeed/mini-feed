import 'package:flutter/material.dart';

import '../models/post.dart';
import '../utils/relative_time.dart';
import 'author_tile.dart';

/// 피드의 게시글 한 건. 본문과 댓글은 서로 다른 상세 진입을 전달한다.
///
/// 상세 화면도 같은 카드를 쓰며, 이미 상세라서 [onOpen]을 넘기지 않는다.
class PostCard extends StatelessWidget {
  const PostCard({
    super.key,
    required this.post,
    required this.now,
    this.onOpen,
    required this.onComments,
    this.onLike,
    this.highlighted = false,
  });

  final Post post;
  final bool highlighted;
  final DateTime now;

  /// 본문을 눌렀을 때 할 일. null이면 본문을 눌러도 반응하지 않는다.
  final VoidCallback? onOpen;
  final VoidCallback onComments;

  /// 하트를 눌렀을 때 할 일. null이면 하트를 누를 수 없다.
  final VoidCallback? onLike;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final text = theme.textTheme;
    return Ink(
      decoration: BoxDecoration(
        color: highlighted ? colors.surfaceContainerLow : colors.surface,
        border: Border(bottom: BorderSide(color: colors.outlineVariant)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            Row(
              spacing: 12,
              children: [
                Expanded(
                  child: AuthorTile(
                    author: post.author,
                    subtitle: relativeTime(post.createdAt, now: now),
                  ),
                ),
                SizedBox(
                  width: 40,
                  height: 40,
                  child: Icon(
                    Icons.more_horiz,
                    color: colors.onSurfaceVariant,
                    semanticLabel: '더보기',
                  ),
                ),
              ],
            ),
            InkWell(
              key: ValueKey('body-${post.id}'),
              onTap: onOpen,
              child: SizedBox(
                width: double.infinity,
                child: Text(post.body, style: text.bodyLarge),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                spacing: 8,
                children: [
                  // 화면 낭독기에는 아이콘·숫자 대신 '좋아요 N개'를 읽고 누를 수 있게 한다.
                  Semantics(
                    button: true,
                    enabled: onLike != null,
                    toggled: post.likedByMe,
                    label: '좋아요 ${post.likeCount}개',
                    onTap: onLike,
                    excludeSemantics: true,
                    child: OutlinedButton.icon(
                      key: ValueKey('like-${post.id}'),
                      onPressed: onLike,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: post.likedByMe
                            ? colors.primary
                            : colors.onSurfaceVariant,
                        // 누를 수 없을 때도 누른 상태와 개수는 그대로 보여준다.
                        disabledForegroundColor: colors.onSurfaceVariant,
                        backgroundColor: post.likedByMe
                            ? colors.surfaceContainerHigh
                            : colors.surface,
                        disabledBackgroundColor: post.likedByMe
                            ? colors.surfaceContainerHigh
                            : colors.surface,
                        side: BorderSide(color: colors.outlineVariant),
                        shape: const StadiumBorder(),
                        minimumSize: const Size(0, 32),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        textStyle: text.labelMedium,
                      ),
                      icon: Icon(
                        post.likedByMe ? Icons.favorite : Icons.favorite_border,
                        size: 20,
                      ),
                      label: Text('${post.likeCount}'),
                    ),
                  ),
                  OutlinedButton.icon(
                    key: ValueKey('comments-${post.id}'),
                    onPressed: onComments,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: colors.onSurfaceVariant,
                      side: BorderSide(color: colors.outlineVariant),
                      shape: const StadiumBorder(),
                      minimumSize: const Size(0, 32),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      textStyle: text.labelMedium,
                    ),
                    icon: const Icon(Icons.chat_bubble_outline, size: 20),
                    label: Text('${post.commentCount}'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
