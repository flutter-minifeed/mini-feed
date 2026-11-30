import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../models/comment.dart';
import '../models/post.dart';
import '../repository/comment/comment_repository.dart';
import '../repository/offline_exception.dart';
import '../repository/repository_scope.dart';
import '../viewmodels/comment_view_model.dart';
import '../viewmodels/like_scope.dart';
import '../viewmodels/like_view_model.dart';
import '../widgets/comment_input.dart';
import '../widgets/comment_tile.dart';
import '../widgets/offline_banner.dart';
import '../widgets/post_card.dart';

// 상세 화면이 한 번에 불러오는 글과 댓글 목록.
// 오프라인이면 저장된 글만 보여주고 댓글은 null로 둔다(#15).
typedef _DetailData = ({Post post, List<Comment>? comments});

/// 게시글 상세 화면 (#9).
///
/// 피드 카드 본문을 누르면 [postId]만 넘겨 열고,
/// 댓글 아이콘을 누르면 [focusComment]를 true로 넘겨 댓글 입력창에 바로 포커스를 준다.
class DetailScreen extends StatefulWidget {
  const DetailScreen({
    super.key,
    required this.postId,
    this.focusComment = false,
    this.onCommentCount,
  });

  final String postId;
  final bool focusComment;

  /// 댓글을 등록하면 서버가 확정한 댓글 수로 부른다(#20).
  /// 피드는 이 값으로 같은 글 카드의 개수를 바꿔, 돌아왔을 때 다시 읽지 않아도 맞게 보인다.
  final ValueChanged<int>? onCommentCount;

  @override
  State<DetailScreen> createState() => _DetailScreenState();
}

class _DetailScreenState extends State<DetailScreen> {
  final _commentController = TextEditingController();
  final _commentFocus = FocusNode();

  // 글·댓글을 불러오는 작업. 화면을 다시 그려도 새로 부르지 않게 한 번만 만든다.
  // 오프라인에서 다시 불러올 때만 새 작업으로 바꾼다.
  Future<_DetailData?>? _data;
  Timer? _offlineRetry;

  // 다시 읽기가 겹치면 마지막으로 시작한 읽기의 결과만 상태에 반영한다.
  int _loadGeneration = 0;

  // 마지막으로 화면에 보여준 결과. 입력 중 연결 확인 같은 다시 읽기가 오프라인이 아닌
  // 오류로 실패하면, 쓰던 화면을 오류 안내로 바꾸지 않고 이 결과를 그대로 둔다.
  _DetailData? _shown;

  // 온라인으로 연 상세에서 댓글을 쓰는 사이 연결이 끊겨도 입력을 막아야 한다(#15).
  // 상세는 연결이 끊긴 것을 따로 알 수 없어서, 댓글을 입력하면 다시 읽어 확인한다.
  // 마지막 확인 뒤 재확인 간격이 지나기 전에는 다시 읽지 않고, 그 사이 입력이 있었으면
  // 간격이 끝날 때 한 번 확인한다.
  bool _commentsLoaded = false;
  bool _draftChangedDuringCooldown = false;
  Timer? _draftCheckCooldown;

  // #18 피드와 함께 쓰는 좋아요 뷰모델. 테스트처럼 위에 없으면 하트를 누를 수 없다.
  LikeViewModel? _likes;
  StreamSubscription<LikeUpdate>? _likeUpdates;

  // 글을 다시 읽는 중인 횟수. 읽는 중에 확정된 좋아요는 그 읽기 결과가 반영하므로 따로 넣지 않는다.
  int _reading = 0;

  // #20 이 화면의 댓글 등록. 같은 본문의 재시도가 같은 요청 ID를 쓰도록 화면과 수명을 같이 한다.
  CommentViewModel? _commentViewModel;

  @override
  void initState() {
    super.initState();
    // 입력창은 글을 다 불러온 뒤에 화면에 붙는다. 아직 붙지 않은 FocusNode에
    // 포커스를 요청하면 Flutter가 기억해 뒀다가, 붙는 순간 포커스를 주고 키보드를 연다.
    if (widget.focusComment) _commentFocus.requestFocus();
    _commentController.addListener(_checkConnectionWhileWriting);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final likes = LikeScope.maybeOf(context);
    if (likes != _likes) {
      _likeUpdates?.cancel();
      _likes = likes;
      _likeUpdates = likes?.updates.listen(_applyLike);
    }
    // RepositoryScope.of는 initState에서 부를 수 없어서, 여기서 처음 한 번만 부른다.
    final repositories = RepositoryScope.of(context);
    _data ??= _load(repositories);
    _commentViewModel ??= CommentViewModel(
      repository: repositories.commentRepository,
      author: repositories.postRepository.currentUser,
      postId: widget.postId,
    );
  }

  @override
  void dispose() {
    _commentViewModel?.dispose();
    _likeUpdates?.cancel();
    _offlineRetry?.cancel();
    _draftCheckCooldown?.cancel();
    _commentController.dispose();
    _commentFocus.dispose();
    super.dispose();
  }

  Future<_DetailData?> _load(RepositoryScope repositories) async {
    final generation = ++_loadGeneration;
    // 늦게 끝난 이전 읽기가 최신 결과의 상태나 재확인 예약을 덮어쓰지 않게 한다.
    bool isLatest() => mounted && generation == _loadGeneration;
    final shown = _shown;
    _reading++;
    try {
      final result = await _read(repositories, isLatest);
      if (isLatest()) _shown = result;
      return result;
    } on OfflineException {
      rethrow;
    } catch (_) {
      if (shown == null) rethrow;
      // 오류가 이어져도 입력할 때마다 다시 읽지 않도록 확인 간격을 다시 걸고,
      // 오프라인 화면이었다면 자동 재확인도 이어 간다.
      if (isLatest()) {
        final online = shown.comments != null;
        _markCommentsLoaded(online);
        if (!online) _scheduleOfflineRetry();
      }
      return shown;
    } finally {
      _reading--;
    }
  }

  Future<_DetailData?> _read(
    RepositoryScope repositories,
    bool Function() isLatest,
  ) async {
    // 보내는 중인 좋아요가 끝난 뒤 읽고, 읽는 동안 모든 화면의 하트를 막는다(#18).
    Future<Post?> read() =>
        repositories.postRepository.getPostById(widget.postId);
    final Post? post;
    try {
      post = await (_likes?.guardRead(read) ?? read());
    } on OfflineException {
      // 캐시에도 없는 글이면 보여줄 본문이 없다. 안내를 띄우고 연결되면 다시 읽는다.
      if (isLatest()) {
        _markCommentsLoaded(false);
        _scheduleOfflineRetry();
      }
      rethrow;
    }
    if (post == null) return null;
    try {
      final comments = await repositories.commentRepository.getComments(
        post.id,
      );
      if (isLatest()) _markCommentsLoaded(true);
      return (post: post, comments: comments);
    } on OfflineException {
      if (isLatest()) {
        _markCommentsLoaded(false);
        _scheduleOfflineRetry();
      }
      return (post: post, comments: null);
    }
  }

  void _markCommentsLoaded(bool loaded) {
    _commentsLoaded = loaded;
    _draftChangedDuringCooldown = false;
    _draftCheckCooldown?.cancel();
    if (loaded) {
      _draftCheckCooldown = Timer(offlineRetryInterval, () {
        if (_draftChangedDuringCooldown) _checkConnectionWhileWriting();
      });
    }
  }

  // 작성 중인 초안은 컨트롤러에 남아서, 오프라인으로 바뀌어 입력을 막아도 지워지지 않는다.
  void _checkConnectionWhileWriting() {
    if (!_commentsLoaded) return;
    if (_draftCheckCooldown?.isActive ?? false) {
      _draftChangedDuringCooldown = true;
      return;
    }
    _markCommentsLoaded(true);
    _reload();
  }

  // 연결되면 자동으로 다시 불러온다는 안내(M14)대로 일정 시간 뒤 다시 읽는다.
  // 읽는 사이 화면이 닫혔으면 타이머를 남기지 않는다.
  void _scheduleOfflineRetry() {
    if (!mounted) return;
    _offlineRetry?.cancel();
    _offlineRetry = Timer(offlineRetryInterval, _reload);
  }

  // 이전 결과를 화면에 둔 채로 글·댓글을 다시 읽는다.
  void _reload() {
    if (!mounted) return;
    _offlineRetry?.cancel();
    // 화살표 함수로 쓰면 대입한 Future가 반환돼 setState가 거부한다.
    setState(() {
      _data = _load(RepositoryScope.of(context));
    });
  }

  // 서버가 확정한 좋아요를 보여주던 글에 넣는다(#18). 다시 읽는 중이면 그 결과가
  // 확정 뒤의 서버 값을 가져오므로 그대로 둔다.
  void _applyLike(LikeUpdate update) {
    final shown = _shown;
    if (!mounted || _reading > 0 || shown == null) return;
    if (shown.post.id != update.postId) return;
    final patched = (
      post: shown.post.withLike(
        likedByMe: update.state.liked,
        likeCount: update.state.likeCount,
      ),
      comments: shown.comments,
    );
    _shown = patched;
    // 이미 끝난 결과라 FutureBuilder가 기다리는 표시 없이 바로 그린다.
    setState(() {
      _data = SynchronousFuture(patched);
    });
  }

  // 상세 안의 댓글 버튼. 입력창을 직접 누른 것과 같게 처리한다(#49 글쓰기와 같은 방식).
  // 포커스가 없으면 포커스를 주고, Android 뒤로가기로 키보드만 내린 상태(포커스는 남음)면
  // 키보드를 다시 올린다.
  void _focusCommentInput() {
    _commentFocus.context
        ?.findAncestorStateOfType<EditableTextState>()
        ?.requestKeyboard();
  }

  // #20 댓글 등록. 보내는 동안 입력을 고정하므로, 성공한 뒤 지우는 내용은 보낸 댓글과 같다.
  // 실패하면 입력을 그대로 두고 안내한다. 연결이 끊겼으면 다시 읽어 오프라인 화면으로 바꾼다.
  Future<void> _sendComment(String body) async {
    final viewModel = _commentViewModel;
    if (viewModel == null) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    final added = await viewModel.submit(body);
    if (!mounted) return;
    if (added != null) {
      _applyAddedComment(added);
      _commentController.clear();
      return;
    }
    switch (viewModel.status) {
      case CommentStatus.offline:
        // 오프라인 화면은 입력을 막고 연결되면 자동으로 다시 읽는다(#15). 입력은 컨트롤러에 남는다.
        _reload();
      case CommentStatus.failed:
        _showCommentFailure(messenger, '댓글을 등록하지 못했어요. 입력한 내용은 그대로 있어요.');
      case CommentStatus.timedOut:
        _showCommentFailure(
          messenger,
          '응답이 늦어요. 입력한 내용은 그대로 있고, 요청한 댓글은 나중에 등록될 수 있어요.',
        );
      case CommentStatus.idle || CommentStatus.sending:
        break;
    }
  }

  // Figma '댓글 등록 실패'와 같이 오류 아이콘, 문구, 다시 시도를 띄운다.
  // 다시 시도는 지금 입력칸의 내용을 보낸다. 같은 내용이면 같은 요청 ID라 두 번 등록되지 않는다.
  void _showCommentFailure(ScaffoldMessengerState messenger, String message) {
    messenger.showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Row(
          children: [
            const Icon(Icons.error_outline, color: Colors.white),
            const SizedBox(width: 12),
            Expanded(child: Text(message)),
          ],
        ),
        action: SnackBarAction(label: '다시 시도', onPressed: _retryComment),
      ),
    );
  }

  void _retryComment() {
    final body = _commentController.text.trim();
    // 그사이 오프라인이 됐거나 내용을 지웠으면 보내지 않는다.
    if (!mounted || _shown?.comments == null || !CommentInput.canSend(body)) {
      return;
    }
    _sendComment(body);
  }

  // 등록한 댓글을 목록 끝(오래된 순의 마지막)에 붙이고 글의 댓글 수를 서버 값으로 바꾼다.
  void _applyAddedComment(AddedComment added) {
    final shown = _shown;
    final comments = shown?.comments;
    if (shown == null || comments == null) return;
    final patched = (
      post: shown.post.withCommentCount(added.commentCount),
      comments: [
        // 재시도가 이미 저장된 댓글을 돌려받았으면 같은 댓글을 두 번 넣지 않는다.
        ...comments.where((comment) => comment.id != added.comment.id),
        added.comment,
      ],
    );
    // 등록 전에 시작한 다시 읽기가 늦게 끝나 이 댓글이 없는 목록으로 덮지 않게 한다.
    _loadGeneration++;
    _shown = patched;
    setState(() {
      _data = SynchronousFuture(patched);
    });
    widget.onCommentCount?.call(added.commentCount);
    // 그사이 다른 사용자도 댓글을 달았으면 서버 개수가 목록보다 많다. 목록도 서버와 맞춘다.
    if (added.commentCount != patched.comments.length) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _reload());
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('게시글')),
      body: FutureBuilder<_DetailData?>(
        future: _data,
        builder: (context, snapshot) {
          // 다시 불러오는 동안에는 이전 결과를 그대로 보여준다.
          if (snapshot.connectionState != ConnectionState.done &&
              !snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.error is OfflineException) {
            // 자동 재확인을 기다리지 않고 바로 확인할 수 있게 다시 시도를 둔다(배너와 같은 방식).
            return _Message(
              '오프라인이라 게시글을 불러올 수 없어요. 연결되면 자동으로 다시 불러와요.',
              onRetry: _reload,
            );
          }
          if (snapshot.hasError) {
            return const _Message('게시글을 불러오지 못했어요.');
          }
          final data = snapshot.data;
          if (data == null) {
            return const _Message('삭제되었거나 없는 게시글이에요.');
          }
          // 글과 댓글의 상대 시간을 같은 시각 기준으로 센다.
          final now = DateTime.now();
          final likes = _likes;
          final comments = data.comments;
          return Column(
            children: [
              if (comments == null)
                OfflineBanner(
                  message: '오프라인이에요. 저장된 글만 보여주고 있어요.',
                  onRetry: _reload,
                ),
              Expanded(
                child: ListView(
                  children: [
                    PostCard(
                      post: likes?.shown(data.post) ?? data.post,
                      now: now,
                      onComments: _focusCommentInput,
                      onLike: likes == null || likes.reading
                          ? null
                          : () => likes.toggle(data.post),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                      child: Text(
                        // 오프라인이면 저장된 글의 댓글 수를 보여준다.
                        '댓글 ${comments?.length ?? data.post.commentCount}',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                    ),
                    if (comments == null)
                      const _OfflineComments()
                    else
                      for (final comment in comments)
                        CommentTile(
                          key: ValueKey(comment.id),
                          comment: comment,
                          now: now,
                        ),
                  ],
                ),
              ),
              // 키보드가 올라오면 Scaffold가 body 높이를 줄여서 입력창이 키보드 바로 위에 온다.
              // 키보드가 없을 때는 SafeArea가 시스템 내비게이션 바만큼 띄운다.
              SafeArea(
                top: false,
                child: ListenableBuilder(
                  listenable: _commentViewModel!,
                  builder: (context, _) => CommentInput(
                    controller: _commentController,
                    focusNode: _commentFocus,
                    onSend: _sendComment,
                    enabled: comments != null,
                    sending: _commentViewModel!.sending,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

// 오프라인이라 댓글 대신 보여주는 안내(M14).
class _OfflineComments extends StatelessWidget {
  const _OfflineComments();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          Icon(Icons.wifi_off, size: 20, color: colors.onSurfaceVariant),
          Expanded(
            child: Text(
              '오프라인이라 댓글을 불러올 수 없어요. 연결되면 자동으로 다시 불러와요.',
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }
}

// 글을 불러오지 못했거나 없을 때 가운데에 띄우는 안내 문구.
class _Message extends StatelessWidget {
  const _Message(this.text, {this.onRetry});

  final String text;

  /// 있으면 안내 아래에 다시 시도 버튼을 둔다.
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final retry = onRetry;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              text,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            if (retry != null)
              TextButton(onPressed: retry, child: const Text('다시 시도')),
          ],
        ),
      ),
    );
  }
}
