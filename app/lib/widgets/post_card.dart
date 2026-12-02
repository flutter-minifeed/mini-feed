import 'package:flutter/material.dart';

import '../models/post.dart';
import '../theme/app_theme.dart';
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
            if (post.tags.isNotEmpty)
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final tag in post.tags)
                    Text(
                      '#$tag',
                      style: text.labelMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                spacing: 8,
                children: [
                  _LikeButton(post: post, onLike: onLike),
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

/// Figma PostAction(Kind=Like). 누른 글은 빨간 채운 하트와 빨간 개수에 배경을 깔고(State=On),
/// 누르는 동안은 진한 배경과 테두리(State=Pressed)를 보여준다. 누르는 순간 하트가
/// 1.0 → 1.2 → 1.0으로 살짝 커졌다 돌아온다(컴포넌트 설명).
class _LikeButton extends StatefulWidget {
  const _LikeButton({required this.post, required this.onLike});

  final Post post;
  final VoidCallback? onLike;

  @override
  State<_LikeButton> createState() => _LikeButtonState();
}

class _LikeButtonState extends State<_LikeButton>
    with SingleTickerProviderStateMixin {
  late final _pop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 200),
  );
  late final _scale = TweenSequence<double>([
    TweenSequenceItem(tween: Tween(begin: 1, end: 1.2), weight: 1),
    TweenSequenceItem(tween: Tween(begin: 1.2, end: 1), weight: 1),
  ]).animate(CurvedAnimation(parent: _pop, curve: Curves.easeOut));

  @override
  void dispose() {
    _pop.dispose();
    super.dispose();
  }

  void _press() {
    _pop.forward(from: 0);
    widget.onLike?.call();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final post = widget.post;
    final liked = post.likedByMe;
    // 누를 수 없을 때도 누른 상태와 개수는 그대로 보여준다.
    final foreground = liked ? likeColor : colors.onSurfaceVariant;
    final pressedStyle = ButtonStyle(
      backgroundColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.pressed)
            ? colors.surfaceContainerHighest
            : liked
            ? colors.surfaceContainerHigh
            : colors.surface,
      ),
      side: WidgetStateProperty.resolveWith(
        (states) => BorderSide(
          color: states.contains(WidgetState.pressed)
              ? colors.outline
              : colors.outlineVariant,
        ),
      ),
    );
    // 화면 낭독기에는 아이콘·숫자 대신 '좋아요 N개'를 읽고 누를 수 있게 한다.
    return Semantics(
      button: true,
      enabled: widget.onLike != null,
      toggled: liked,
      label: '좋아요 ${post.likeCount}개',
      onTap: widget.onLike == null ? null : _press,
      excludeSemantics: true,
      child: OutlinedButton.icon(
        key: ValueKey('like-${post.id}'),
        onPressed: widget.onLike == null ? null : _press,
        style: OutlinedButton.styleFrom(
          foregroundColor: foreground,
          disabledForegroundColor: foreground,
          shape: const StadiumBorder(),
          minimumSize: const Size(0, 32),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          textStyle: theme.textTheme.labelMedium,
        ).merge(pressedStyle),
        icon: ScaleTransition(
          scale: _scale,
          child: Icon(
            liked ? Icons.favorite : Icons.favorite_border,
            size: 20,
          ),
        ),
        label: Text('${post.likeCount}'),
      ),
    );
  }
}
