import 'dart:async';

import 'package:flutter/material.dart';

import '../models/comment.dart';
import '../models/post.dart';
import '../repository/offline_exception.dart';
import '../repository/post/post_repository.dart';
import '../repository/repository_scope.dart';
import '../utils/app_logger.dart';
import '../viewmodels/comment_scope.dart';
import '../viewmodels/comment_view_model.dart';
import '../viewmodels/like_scope.dart';
import '../viewmodels/like_view_model.dart';
import '../widgets/comment_input.dart';
import '../widgets/comment_tile.dart';
import '../widgets/offline_banner.dart';
import '../widgets/post_actions.dart';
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
    this.onRemoved,
  });

  final String postId;
  final bool focusComment;
  final VoidCallback? onRemoved;

  @override
  State<DetailScreen> createState() => _DetailScreenState();
}

class _DetailScreenState extends State<DetailScreen> {
  final _commentController = TextEditingController();
  final _commentFocus = FocusNode();

  // 글·댓글을 불러오는 작업. 화면을 다시 그려도 새로 부르지 않게 한 번만 만든다.
  // 오프라인에서 다시 불러올 때만 새 작업으로 바꾼다.
  Future<_DetailData?>? _data;
  bool _actionPending = false;
  bool _leaving = false;
  // 메뉴를 닫는 동안에도 신고 결과가 삭제 안내를 띄울 수 있다.
  // 메뉴 처리가 끝날 때까지 댓글의 삭제 응답을 기억한다.
  bool _deletedWhileCovered = false;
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

  // #20 세션의 댓글 등록 뷰모델. 테스트처럼 위에 없으면 댓글을 보낼 수 없다.
  CommentViewModel? _commentViewModel;
  StreamSubscription<CommentEvent>? _commentEvents;
  // 떠 있는 실패 안내와 다시 보낼 내용. 늦게라도 등록되면 그 안내를 닫는다.
  ({String body, Object notice})? _failure;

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
    _likes = LikeScope.maybeOf(context);
    final comments = CommentScope.maybeOf(context);
    if (comments != _commentViewModel) {
      _commentEvents?.cancel();
      _commentViewModel = comments;
      _commentEvents = comments?.events
          .where((event) => event.postId == widget.postId)
          .listen(_onCommentEvent);
      // 나가 있던 사이의 결과는 받지 못하므로, 확정되지 않은 본문을 입력에 되살린다.
      final unsent = comments?.unsentBodyOf(widget.postId);
      if (unsent != null && _commentController.text.isEmpty) {
        _commentController.text = unsent;
      }
    }
    // RepositoryScope.of는 initState에서 부를 수 없어서, 여기서 처음 한 번만 부른다.
    _data ??= _load(RepositoryScope.of(context));
  }

  @override
  void dispose() {
    _commentEvents?.cancel();
    _offlineRetry?.cancel();
    _draftCheckCooldown?.cancel();
    _commentController.dispose();
    _commentFocus.dispose();
    super.dispose();
  }

  Future<_DetailData?> _load(RepositoryScope repositories) async {
    final generation = ++_loadGeneration;
    final elapsed = Stopwatch()..start();
    log.d('detail.load start');
    // 늦게 끝난 이전 읽기가 최신 결과의 상태나 재확인 예약을 덮어쓰지 않게 한다.
    bool isLatest() => mounted && generation == _loadGeneration;
    final shown = _shown;
    try {
      final result = await _read(repositories, isLatest);
      if (isLatest()) {
        _shown = result;
        if (result == null) {
          log.i('detail.load result=missing');
        } else {
          final comments = result.comments;
          final availability = comments == null ? 'unavailable' : 'available';
          log.i(
            'detail.load result=loaded comments=$availability '
            'commentCount=${comments?.length ?? 0} elapsedMs=${elapsed.elapsedMilliseconds}',
          );
        }
      }
      return result;
    } on OfflineException catch (error) {
      if (isLatest()) logAppFailure('detail.load', error);
      rethrow;
    } catch (error) {
      if (isLatest()) logAppFailure('detail.load', error);
      if (shown == null) rethrow;
      // 오류가 이어져도 입력할 때마다 다시 읽지 않도록 확인 간격을 다시 걸고,
      // 오프라인 화면이었다면 자동 재확인도 이어 간다.
      if (isLatest()) {
        final online = shown.comments != null;
        _markCommentsLoaded(online);
        if (!online) _scheduleOfflineRetry();
      }
      return shown;
    }
  }

  Future<_DetailData?> _read(
    RepositoryScope repositories,
    bool Function() isLatest,
  ) async {
    // 읽기 시작 순번을 받아 두었다가 결과의 좋아요를 뷰모델에 넣는다(#18). 그 사이 확정된
    // 좋아요는 뷰모델이 지켜서, 댓글을 기다리는 동안 누른 하트도 풀리지 않는다.
    final likes = _likes;
    final ticket = likes?.startRead();
    List<Comment>? comments;
    try {
      comments = await repositories.commentRepository.getComments(
        widget.postId,
      );
      if (isLatest()) _markCommentsLoaded(true);
    } on OfflineException {
      if (isLatest()) {
        _markCommentsLoaded(false);
        _scheduleOfflineRetry();
      }
    }
    final PostRead? read;
    try {
      read = await repositories.postRepository.getPostById(widget.postId);
    } on OfflineException {
      // 캐시에도 없는 글이면 보여줄 본문이 없다. 안내를 띄우고 연결되면 다시 읽는다.
      if (isLatest()) {
        _markCommentsLoaded(false);
        _scheduleOfflineRetry();
      }
      rethrow;
    }
    if (read == null) {
      if (mounted &&
          isLatest() &&
          widget.onRemoved != null &&
          ModalRoute.of(context)?.isCurrent == true) {
        unawaited(_noticeAndLeave());
      }
      return null;
    }
    if (isLatest()) {
      final source = read.fromCache ? 'cache' : 'server';
      log.d('detail.post source=$source');
    }
    var post = read.post;
    // 목록을 읽은 뒤 글을 읽기 전에 다른 사용자의 댓글이 등록되면 개수만 늘고 목록에는
    // 없다(#109). 서버 목록이 개수보다 적으면 목록만 한 번 다시 읽고, 실패하면 처음 목록을 둔다.
    if (comments != null && post.commentCount > comments.length) {
      try {
        comments = await repositories.commentRepository.getComments(
          widget.postId,
        );
      } on Exception {
        // 다시 읽기는 맞추기 위한 보조 조회라 실패해도 처음 읽은 화면을 유지한다.
      }
    }
    // 다시 읽는 사이 댓글이 또 등록되면 목록이 개수보다 많다. 카드 수를 목록에 맞춘다.
    if (comments != null && comments.length > post.commentCount) {
      post = post.withCommentCount(comments.length);
    }
    // 출처는 글을 읽은 시점 기준이다. 댓글을 서버에서 읽었어도 글이 캐시에서 왔으면 캐시 값이다.
    if (ticket != null) {
      likes!.applyRead(ticket, [post], fromServer: !read.fromCache);
    }
    return (post: post, comments: comments);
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

  // 상세 안의 댓글 버튼. 입력창을 직접 누른 것과 같게 처리한다(#49 글쓰기와 같은 방식).
  // 포커스가 없으면 포커스를 주고, Android 뒤로가기로 키보드만 내린 상태(포커스는 남음)면
  // 키보드를 다시 올린다.
  void _focusCommentInput() {
    _commentFocus.context
        ?.findAncestorStateOfType<EditableTextState>()
        ?.requestKeyboard();
  }

  void _sendComment(String body) {
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    _failure = null;
    _commentViewModel?.submit(widget.postId, body);
  }

  // 다시 연 화면이나 늦게 온 결과도 받는다. 입력칸에 보낸 내용이 그대로 있을 때만
  // 입력을 지우거나 실패를 안내한다. 고쳤거나 다시 연 화면의 입력은 그 결과와 상관없다.
  void _onCommentEvent(CommentEvent event) {
    if (!mounted) return;
    final holdsBody = _commentController.text.trim() == event.body;
    switch (event.result) {
      case CommentResult.sent:
        if (holdsBody) _commentController.clear();
        if (_failure?.body == event.body) {
          ScaffoldMessenger.of(context).hideCurrentSnackBar();
        }
        _syncCommentsWithCount();
      case CommentResult.offline:
        _reload();
      case CommentResult.failed:
        if (holdsBody) {
          _showCommentFailure('댓글을 등록하지 못했어요. 입력한 내용은 그대로 있어요.', event.body);
        }
      case CommentResult.deleted:
        if (!_actionPending && ModalRoute.of(context)?.isCurrent == true) {
          unawaited(_noticeAndLeave());
        } else {
          _deletedWhileCovered = true;
        }
      case CommentResult.timedOut:
        if (holdsBody) {
          _showCommentFailure(
            '응답이 늦어요. 입력한 내용은 그대로 있고, 요청한 댓글은 나중에 등록될 수 있어요.',
            event.body,
          );
        }
    }
  }

  // 다른 사용자의 댓글로 확정 개수가 목록보다 많으면 다시 읽는다.
  void _syncCommentsWithCount() {
    final viewModel = _commentViewModel;
    final shown = _shown;
    final read = shown?.comments;
    if (viewModel == null || shown == null || read == null) return;
    final count = viewModel.shown(shown.post).commentCount;
    if (count > viewModel.commentsOf(widget.postId, read).length) _reload();
  }

  // Figma '댓글 등록 실패'. 다시 시도는 실패한 내용을 같은 요청 ID로 보낸다.
  void _showCommentFailure(String message, String body) {
    final notice = ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Row(
          children: [
            const Icon(Icons.error_outline, color: Colors.white),
            const SizedBox(width: 12),
            Expanded(child: Text(message)),
          ],
        ),
        action: SnackBarAction(
          label: '다시 시도',
          onPressed: () => _retryComment(body),
        ),
      ),
    );
    _failure = (body: body, notice: notice);
    notice.closed.then((_) {
      if (identical(_failure?.notice, notice)) _failure = null;
    });
  }

  // 입력을 고쳤으면 새 댓글이라 전송 버튼으로만 보낸다.
  void _retryComment(String body) {
    if (!mounted || _shown?.comments == null) return;
    if (_commentController.text.trim() != body) return;
    _sendComment(body);
  }

  void _leaveDeletedPost() {
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
    widget.onRemoved?.call();
    Navigator.of(context).pop();
  }

  Future<void> _noticeAndLeave() async {
    if (_leaving) return;
    _leaving = true;
    await showDeletedPostNotice(context);
    _leaveDeletedPost();
  }

  Future<void> _openMenu(Post post) async {
    if (_actionPending) return;
    _actionPending = true;
    final repository = RepositoryScope.of(context).postRepository;
    try {
      final removed = await handlePostMenu(
        context,
        own: post.author.id == repository.currentUser.id,
        postId: post.id,
        deletePost: () => repository.deletePost(post.id),
      );
      if (removed) {
        _leaveDeletedPost();
      } else if (_deletedWhileCovered && mounted) {
        unawaited(_noticeAndLeave());
      }
    } finally {
      _actionPending = false;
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
          final commentViewModel = _commentViewModel;
          final read = data.comments;
          final comments = read == null
              ? null
              : commentViewModel?.commentsOf(widget.postId, read) ?? read;
          final liked = likes?.shown(data.post) ?? data.post;
          final post = commentViewModel?.shown(liked) ?? liked;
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
                      post: post,
                      now: now,
                      onMore: () => _openMenu(data.post),
                      onComments: _focusCommentInput,
                      onLike: likes == null
                          ? null
                          : () => likes.toggle(data.post),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                      child: Text(
                        // 오프라인이면 저장된 글의 댓글 수를 보여준다.
                        '댓글 ${comments?.length ?? post.commentCount}',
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
                child: CommentInput(
                  controller: _commentController,
                  focusNode: _commentFocus,
                  onSend: commentViewModel == null ? null : _sendComment,
                  enabled: comments != null,
                  sending: commentViewModel?.sendingOn(widget.postId) ?? false,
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
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(color: colors.onSurfaceVariant),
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
