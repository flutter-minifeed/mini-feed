import 'dart:async';

import 'package:flutter/material.dart';

import '../models/post.dart';
import '../repository/post/post_repository.dart';
import '../repository/repository_scope.dart';
import '../utils/app_logger.dart';
import '../viewmodels/comment_scope.dart';
import '../viewmodels/comment_view_model.dart';
import '../viewmodels/like_scope.dart';
import '../viewmodels/like_view_model.dart';
import '../viewmodels/write_view_model.dart';
import '../widgets/offline_banner.dart';
import '../widgets/post_actions.dart';
import '../widgets/post_card.dart';
import 'detail_screen.dart';
import 'write_screen.dart';

class FeedScreen extends StatefulWidget {
  const FeedScreen({super.key, required this.createWriteViewModel});

  final WriteViewModel Function() createWriteViewModel;

  @override
  State<FeedScreen> createState() => _FeedScreenState();
}

class _FeedScreenState extends State<FeedScreen> {
  final _scrollController = ScrollController();
  PostRepository? _repository;
  final _removedIds = <String>{};
  List<Post> _posts = const [];
  // 게시 결과로 먼저 표시했지만 아직 페이지 조회로 확인하지 않은 글.
  final _unpagedPostIds = <String>{};
  PostPage? _pendingPage;
  PostCursor? _nextCursor;
  int _newPostCount = 0;
  int _highlightedPostCount = 0;
  Post? _highlightBoundary;
  bool _loading = true;
  bool _failed = false;
  bool _refreshing = false;
  bool _loadingMore = false;
  bool _moreFailed = false;
  // #15 서버에 닿지 못해 기기 캐시의 글을 보여주는 중이면 true다.
  bool _offline = false;
  // 오프라인으로 시작해 지금 목록이 기기 캐시에서만 온 상태인지 나타낸다(#15).
  // 캐시는 일부 글만 남아 있을 수 있어서, 서버 페이지가 오면 이어 붙이지 않고 바꾼다.
  bool _listFromCache = false;
  Timer? _offlineRetry;
  bool _menuOpen = false;
  MaterialPageRoute<void>? _detailRoute;
  int _requestId = 0;
  // #18 피드와 상세가 함께 쓰는 좋아요 뷰모델. 테스트처럼 위에 없으면 하트를 누를 수 없다.
  LikeViewModel? _likes;
  StreamSubscription<LikeFailureEvent>? _likeFailures;
  // #20 상세에서 등록한 댓글 수. 테스트처럼 위에 없을 수 있다.
  CommentViewModel? _comments;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final likes = LikeScope.maybeOf(context);
    if (likes != _likes) {
      _likeFailures?.cancel();
      _likes = likes;
      _likeFailures = likes?.failures.listen(_showLikeFailure);
    }
    _comments = CommentScope.maybeOf(context);
    final repository = RepositoryScope.of(context).postRepository;
    if (repository != _repository) {
      _repository = repository;
      _removedIds.clear();
      _posts = const [];
      _unpagedPostIds.clear();
      _nextCursor = null;
      _pendingPage = null;
      _newPostCount = 0;
      _highlightedPostCount = 0;
      _highlightBoundary = null;
      _offline = false;
      _listFromCache = false;
      _loadPosts();
    }
  }

  Future<void> _loadPosts({
    bool revealNewPost = false,
    bool isRefresh = false,
  }) async {
    final requestId = ++_requestId;
    final operation = isRefresh ? 'feed.refresh' : 'feed.firstPage';
    final elapsed = Stopwatch()..start();
    log.d('$operation start');
    final repository = _repository!;
    _offlineRetry?.cancel();
    setState(() {
      // 새로고침 동안 기존 목록과 스크롤 위치를 유지한다.
      _loading = !isRefresh;
      _refreshing = isRefresh;
      _loadingMore = false;
      _moreFailed = false;
      if (!isRefresh) _failed = false;
    });

    try {
      final page = await _readPage(repository.getPostPage);
      final posts = page.posts
          .where((post) => !_removedIds.contains(post.id))
          .toList();
      if (!mounted || requestId != _requestId) return;

      final previousFirst = _posts.firstOrNull;
      final newPostCount = previousFirst == null
          ? posts.length
          : posts
                .takeWhile(
                  (post) => comparePostsNewestFirst(post, previousFirst) < 0,
                )
                .length;
      final showChip =
          isRefresh &&
          !revealNewPost &&
          _posts.isNotEmpty &&
          !_listFromCache &&
          newPostCount > 0;
      final showTop = revealNewPost && newPostCount > 0;
      final offline = page.fromCache;
      // 처음부터 캐시가 비어 있으면 보여줄 글이 없으니 불러오지 못한 것으로 안내한다.
      final nothingCached = offline && posts.isEmpty && _posts.isEmpty;
      // 재연결 안내는 실제로 오프라인이었다가 서버에 다시 닿았을 때만 띄운다.
      // 권한 오류 같은 다른 실패 뒤 새로고침에 성공한 것은 연결 복구가 아니다(#15).
      final recovered = !offline && _offline;
      if (offline && !_offline) log.w('feed.connection state=offline');
      if (recovered) log.i('feed.connection state=recovered');
      // 오프라인 새로고침의 캐시 페이지는 읽던 글보다 적을 수 있다(캐시에서 지워졌거나
      // 한 번도 저장되지 않은 글). 이미 보이던 목록을 줄이지 않도록 그대로 둔다(#15).
      final keepList = offline && isRefresh && _posts.isNotEmpty;
      setState(() {
        _loading = false;
        _refreshing = false;
        _failed = nothingCached;
        _offline = offline;
        _pendingPage = showChip ? page : null;
        _newPostCount = showChip ? newPostCount : 0;
        if (!showChip && !keepList) {
          // 캐시에서만 온 목록은 중간 글이 빠졌을 수 있어 뒷부분을 잇지 않는다.
          // 다음 페이지는 서버가 확인한 마지막 글부터 읽는다.
          _applyFirstPage(page, keepTail: isRefresh && !_listFromCache);
          _listFromCache = offline;
          _highlightedPostCount = 0;
          _highlightBoundary = null;
        }
      });
      final source = offline ? 'cache' : 'server';
      if (nothingCached) {
        log.w('$operation result=unavailable source=cache count=0');
      } else {
        log.i(
          '$operation result=loaded source=$source '
          'count=${posts.length} retained=$keepList newPosts=${showChip ? newPostCount : 0} '
          'elapsedMs=${elapsed.elapsedMilliseconds}',
        );
      }
      if (offline) _scheduleOfflineRetry();
      // 상세가 위에 열려 있으면 띄우지 않는다. 스낵바는 앱 전체가 같이 써서 상세 위에 뜬다(#15).
      if (recovered && (ModalRoute.isCurrentOf(context) ?? true)) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Row(
              spacing: 12,
              children: [
                Icon(Icons.wifi, size: 20),
                Expanded(child: Text('다시 연결됐어요. 최신 글을 불러왔어요.')),
              ],
            ),
          ),
        );
      }
      if (showTop) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted &&
              requestId == _requestId &&
              _scrollController.hasClients) {
            _scrollController.jumpTo(0);
          }
        });
      }
    } catch (error) {
      if (!mounted || requestId != _requestId) return;
      // 복구를 확인하는 도중 한 번 시간 초과가 나도 연결이 불안정한 것뿐이라,
      // 오프라인 안내를 유지하고 재확인을 이어 간다. 그래야 연결이 돌아왔을 때
      // 직접 당기지 않아도 새 글 칩과 재연결 안내가 뜬다(#15).
      if (_offline && error is TimeoutException) {
        log.w('$operation result=retrying cause=timeout');
        setState(() {
          _loading = false;
          _refreshing = false;
        });
        _scheduleOfflineRetry();
        return;
      }
      logAppFailure(operation, error);
      setState(() {
        _loading = false;
        _refreshing = false;
        if (!isRefresh) _failed = true;
        // 오프라인이면 저장소가 오류 대신 캐시 페이지를 돌려준다. 시간 초과가 아닌 오류는
        // 권한 거부처럼 오프라인이 아닌 실패라서, 오프라인 안내를 끄고 새로고침 실패로 알린다.
        _offline = false;
      });
      if (isRefresh) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('새로고침하지 못했습니다. 다시 시도해 주세요.')),
        );
      }
    }
  }

  // 오프라인이면 같은 새로고침을 일정 시간 뒤 다시 보내 서버 연결 복구를 확인한다(#15).
  // 새로고침은 읽던 목록과 위치를 유지하고, 새 글은 칩으로만 알린다.
  void _scheduleOfflineRetry() {
    _offlineRetry?.cancel();
    _offlineRetry = Timer(offlineRetryInterval, () {
      if (mounted) _loadPosts(isRefresh: true);
    });
  }

  // 새 첫 페이지와 겹치는 기존 뒷부분은 유지한다.
  // 연결점이 없으면 새 커서부터 읽어 중간 글을 건너뛰지 않는다.
  void _applyFirstPage(PostPage page, {bool keepTail = false}) {
    final ids = page.posts.map((post) => post.id).toSet();
    final pagedPosts = _posts.where(
      (post) => !_unpagedPostIds.contains(post.id),
    );
    final overlaps = pagedPosts.any((post) => ids.contains(post.id));
    final last = page.posts.lastOrNull;
    final tail = keepTail && overlaps && last != null && page.nextCursor != null
        ? pagedPosts
              .where(
                (post) =>
                    !ids.contains(post.id) &&
                    comparePostsNewestFirst(post, last) > 0,
              )
              .toList()
        : <Post>[];
    _posts = [
      ...page.posts.where((post) => !_removedIds.contains(post.id)),
      ...tail,
    ];
    _unpagedPostIds.clear();
    if (tail.isEmpty) _nextCursor = page.nextCursor;
  }

  void _onScroll() {
    if (_scrollController.position.extentAfter < 300) _loadMore();
  }

  Future<void> _loadMore() async {
    final repository = _repository;
    final cursor = _nextCursor;
    if (repository == null ||
        cursor == null ||
        _loading ||
        _refreshing ||
        _loadingMore ||
        _moreFailed) {
      return;
    }
    final requestId = _requestId;
    // 예약된 오프라인 재확인이 이 요청 도중 첫 페이지를 다시 읽으면 요청 번호가 바뀌어
    // 받은 다음 페이지를 버리게 된다. 이 요청이 연결 상태를 대신 확인하므로 예약을 멈춘다(#15).
    _offlineRetry?.cancel();
    setState(() => _loadingMore = true);
    final elapsed = Stopwatch()..start();
    log.d('feed.nextPage start');
    try {
      final page = await _readPage(() => repository.getPostPage(after: cursor));
      if (!mounted || requestId != _requestId) return;
      if (page.fromCache) {
        if (!_offline) log.w('feed.connection state=offline');
        log.w('feed.nextPage result=deferred source=cache');
        // 캐시로 만든 다음 페이지는 읽은 적 없는 중간 글이 빠질 수 있어 붙이지 않는다(#15).
        // 커서는 그대로 두고, 첫 페이지처럼 오프라인 안내와 재확인으로 복구를 기다린다.
        setState(() {
          _loadingMore = false;
          _moreFailed = true;
          _offline = true;
        });
        _scheduleOfflineRetry();
        return;
      }
      final ids = _posts.map((post) => post.id).toSet();
      final wasOffline = _offline;
      setState(() {
        _posts = [
          ..._posts,
          ...page.posts.where(
            (post) => !_removedIds.contains(post.id) && ids.add(post.id),
          ),
        ];
        _highlightedPostCount = _countHighlightedPosts();
        _nextCursor = page.nextCursor;
        _loadingMore = false;
      });
      // 오프라인이던 피드가 서버에서 다음 페이지를 받았으면 연결된 것이다.
      // 10초 재확인을 기다리지 않고 바로 첫 페이지를 다시 읽어, 오프라인 동안 올라온
      // 새 글 칩과 재연결 안내를 보여주고 오프라인 안내를 끈다(#15).
      log.i(
        'feed.nextPage result=loaded source=server '
        'count=${page.posts.length} elapsedMs=${elapsed.elapsedMilliseconds}',
      );
      if (wasOffline) _loadPosts(isRefresh: true);
    } catch (error) {
      if (!mounted || requestId != _requestId) return;
      logAppFailure('feed.nextPage', error);
      setState(() {
        _loadingMore = false;
        _moreFailed = true;
      });
      // 위에서 멈춘 재확인을 오프라인인 동안에는 다시 이어 간다.
      if (_offline) _scheduleOfflineRetry();
    }
  }

  // 읽은 글의 좋아요를 좋아요 뷰모델에 넣는다(#18). 카드는 뷰모델 값으로 그려서, 새 글 칩 뒤에
  // 대기하는 페이지의 값도 기존 카드에 바로 보인다. 읽기 시작 뒤 확정된 좋아요는 뷰모델이 지킨다.
  Future<PostPage> _readPage(Future<PostPage> Function() read) async {
    final likes = _likes;
    final ticket = likes?.startRead();
    final page = await read();
    if (ticket != null) {
      likes!.applyRead(ticket, page.posts, fromServer: !page.fromCache);
    }
    return page;
  }

  // 스낵바는 앱 전체가 같이 써서 상세에서 누른 좋아요의 실패도 이 안내로 뜬다.
  // Figma 메시지 목록에 좋아요 실패 문구가 없어 게시·댓글 실패(M3·M4)와 같은 형식으로 띄운다.
  void _showLikeFailure(LikeFailureEvent failure) {
    if (!mounted) return;
    final deleted = failure.reason == LikeFailure.deleted;
    final detail = _detailRoute;
    if (deleted) _removePost(_repository!, failure.post.id);
    log.w(
      'feed.likeFailure reason=${failure.reason.name} '
      'action=${deleted ? 'removeCard' : 'keepCard'}',
    );
    if (deleted &&
        detail != null &&
        detail.isCurrent &&
        detail.settings.name == '/posts/${failure.post.id}') {
      unawaited(_leaveMissingDetail(detail));
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Row(
          children: [
            const Icon(Icons.error_outline, color: Colors.white),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                deleted
                    ? '삭제된 글이라 좋아요를 반영하지 못했어요.'
                    : '좋아요를 반영하지 못했어요. 누르기 전 상태로 돌아갔어요.',
              ),
            ),
          ],
        ),
        action: deleted
            ? null
            : SnackBarAction(
                label: '다시 시도',
                onPressed: () => _likes?.retry(failure),
              ),
      ),
    );
  }

  Future<void> _leaveMissingDetail(MaterialPageRoute<void> detail) async {
    await showDeletedPostNotice(context);
    if (!mounted || !detail.isCurrent) return;
    Navigator.of(context).pop();
  }

  void _showNewPosts() {
    final page = _pendingPage;
    if (page == null) return;
    ++_requestId; // 이전 목록의 늦은 추가 조회는 새 목록에 적용하지 않는다.
    setState(() {
      _highlightBoundary = _posts.firstOrNull;
      _applyFirstPage(page, keepTail: true);
      _pendingPage = null;
      _highlightedPostCount = _countHighlightedPosts();
      _newPostCount = 0;
      _refreshing = false;
      _loadingMore = false;
      _moreFailed = false;
    });
    if (_scrollController.hasClients) _scrollController.jumpTo(0);
    log.i('feed.newPosts result=shown count=$_highlightedPostCount');
  }

  int _countHighlightedPosts() {
    final boundary = _highlightBoundary;
    return boundary == null
        ? 0
        : _posts
              .takeWhile((post) => comparePostsNewestFirst(post, boundary) < 0)
              .length;
  }

  String get _newPostsLabel {
    final page = _pendingPage!;
    // 한 페이지가 모두 새 글이면 전체 개수를 단정하지 않는다.
    final visibleCount = page.posts
        .where((post) => !_removedIds.contains(post.id))
        .length;
    return page.nextCursor != null && _newPostCount == visibleCount
        ? '새 글 $_newPostCount개 이상'
        : '새 글 $_newPostCount개';
  }

  Future<void> _openWrite() async {
    final viewModel = widget.createWriteViewModel();
    final post = await Navigator.of(context).push<Post>(
      MaterialPageRoute<Post>(
        fullscreenDialog: true,
        builder: (_) => WriteScreen(viewModel: viewModel),
      ),
    );
    if (!mounted) return;
    if (post == null) {
      // 시간 초과 뒤 실제 저장이 끝났을 수 있다. 일반 취소는 읽던 상태를 유지한다.
      if (viewModel.status == WriteStatus.timedOut) {
        await _loadPosts(isRefresh: true, revealNewPost: true);
      }
      return;
    }

    setState(() {
      _unpagedPostIds.add(post.id);
      _posts = [post, ..._posts.where((item) => item.id != post.id)];
      _pendingPage = null;
      _newPostCount = 0;
      _highlightedPostCount = 0;
      _highlightBoundary = null;
      _loading = false;
      _failed = false;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scrollController.hasClients) {
        _scrollController.jumpTo(0);
      }
    });
    await _loadPosts(isRefresh: true);
  }

  void _openDetail(Post post, {bool focusComment = false}) {
    // 피드의 재연결 안내가 상세로 넘어가 상세 오프라인 안내와 겹치지 않게 닫는다(#15).
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    final repository = _repository!;
    final route = MaterialPageRoute<void>(
      settings: RouteSettings(name: '/posts/${post.id}'),
      builder: (_) => DetailScreen(
        postId: post.id,
        focusComment: focusComment,
        onRemoved: () => _removePost(repository, post.id),
      ),
    );
    _detailRoute = route;
    Navigator.of(context).push(route).whenComplete(() {
      if (_detailRoute == route) _detailRoute = null;
    });
  }

  void _removePost(PostRepository repository, String id) {
    if (!mounted || _repository != repository) return;
    setState(() {
      _removedIds.add(id);
      _posts = _posts.where((post) => post.id != id).toList();
      _unpagedPostIds.remove(id);
      _highlightedPostCount = _countHighlightedPosts();
    });
  }

  Future<void> _openMenu(Post post) async {
    if (_menuOpen) return;
    _menuOpen = true;
    final repository = _repository!;
    try {
      final removed = await handlePostMenu(
        context,
        own: post.author.id == repository.currentUser.id,
        postId: post.id,
        deletePost: () => repository.deletePost(post.id),
      );
      if (removed) _removePost(repository, post.id);
    } finally {
      _menuOpen = false;
    }
  }

  @override
  void dispose() {
    _likeFailures?.cancel();
    _offlineRetry?.cancel();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return RefreshIndicator(
      displacement: 36,
      onRefresh: () => _loadPosts(isRefresh: true),
      child: Scaffold(
        appBar: AppBar(
          title: const Text('미니피드'),
          centerTitle: true,
          toolbarHeight: 64,
          backgroundColor: theme.colorScheme.surfaceContainer,
        ),
        body: SafeArea(
          top: false,
          child: Column(
            children: [
              // 불러오지 못함 안내와 겹치지 않게, 캐시 글을 보여줄 때만 띄운다.
              if (_offline && !_failed)
                OfflineBanner(
                  message: '오프라인이에요. 이전에 불러온 글을 보여주고 있어요.',
                  onRetry: () => _loadPosts(isRefresh: true),
                ),
              Expanded(
                child: Stack(
                  children: [
                    _buildBody(DateTime.now()),
                    if (_pendingPage != null)
                      Positioned(
                        top: 12,
                        left: 16,
                        right: 16,
                        child: Align(
                          alignment: Alignment.topCenter,
                          child: FilledButton(
                            onPressed: _showNewPosts,
                            style: FilledButton.styleFrom(
                              minimumSize: const Size(0, 36),
                              padding: const EdgeInsets.fromLTRB(14, 8, 16, 8),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              elevation: 3,
                              shadowColor: theme.colorScheme.scrim.withValues(
                                alpha: 0.25,
                              ),
                              textStyle: theme.textTheme.labelLarge,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              spacing: 6,
                              children: [
                                const Icon(Icons.arrow_upward, size: 18),
                                Text(_newPostsLabel),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        floatingActionButton: FloatingActionButton(
          tooltip: '글쓰기',
          backgroundColor: theme.colorScheme.primaryContainer,
          foregroundColor: theme.colorScheme.onPrimaryContainer,
          elevation: 0,
          onPressed: _loading ? null : _openWrite,
          child: const Icon(Icons.edit),
        ),
      ),
    );
  }

  Widget _buildBody(DateTime now) {
    if (_loading && _posts.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_failed || (_posts.isEmpty && _nextCursor == null)) {
      return CustomScrollView(
        controller: _scrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: _failed
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text('게시글을 불러오지 못했습니다.'),
                        TextButton(
                          onPressed: _loadPosts,
                          child: const Text('다시 시도'),
                        ),
                      ],
                    )
                  : const Text('아직 게시글이 없습니다.'),
            ),
          ),
        ],
      );
    }
    final showDivider =
        _highlightedPostCount > 0 && _highlightedPostCount < _posts.length;
    return ListView.builder(
      key: const PageStorageKey('feed'),
      controller: _scrollController,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.only(bottom: 88),
      itemCount:
          _posts.length + (showDivider ? 1 : 0) + (_nextCursor != null ? 1 : 0),
      itemBuilder: (context, index) {
        if (index == _posts.length + (showDivider ? 1 : 0)) return _buildMore();
        if (showDivider && index == _highlightedPostCount) {
          final theme = Theme.of(context);
          return Container(
            color: theme.colorScheme.surfaceContainer,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Text(
              '여기까지 새 글 · 이전에 보던 글',
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          );
        }
        final postIndex = showDivider && index > _highlightedPostCount
            ? index - 1
            : index;
        final post = _posts[postIndex];
        final likes = _likes;
        final liked = likes?.shown(post) ?? post;
        return PostCard(
          key: ValueKey(post.id),
          post: _comments?.shown(liked) ?? liked,
          now: now,
          highlighted: postIndex < _highlightedPostCount,
          onMore: () => _openMenu(post),
          onOpen: () => _openDetail(post),
          onComments: () => _openDetail(post, focusComment: true),
          onLike: likes == null ? null : () => likes.toggle(post),
        );
      },
    );
  }

  Widget _buildMore() {
    if (_loadingMore) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    return TextButton(
      onPressed: () {
        _moreFailed = false;
        _loadMore();
      },
      child: Text(_moreFailed ? '다시 불러오기' : '더 불러오기'),
    );
  }
}
