import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:minifeed/main.dart';
import 'package:minifeed/models/author.dart';
import 'package:minifeed/models/comment.dart';
import 'package:minifeed/models/post.dart';
import 'package:minifeed/repository/like/like_repository.dart';
import 'package:minifeed/repository/offline_exception.dart';
import 'package:minifeed/repository/post/post_repository.dart';
import 'package:minifeed/repository/repository_scope.dart';
import 'package:minifeed/theme/app_theme.dart';
import 'package:minifeed/viewmodels/like_scope.dart';
import 'package:minifeed/viewmodels/like_view_model.dart';
import 'package:minifeed/viewmodels/write_view_model.dart';

import '../helpers/test_app.dart';

// 서버처럼 게시글 저장소의 글에 좋아요를 반영한다. 응답 시점과 실패는 테스트가 정한다.
class _FakeLikeRepository implements LikeRepository {
  _FakeLikeRepository(this._posts);

  final FakePostRepository _posts;
  Completer<void>? hold;
  Object? error;
  int calls = 0;

  @override
  Future<LikeState?> setLike(String postId, {required bool liked}) async {
    calls++;
    await hold?.future;
    final error = this.error;
    if (error != null) throw error;
    final index = _posts.posts.indexWhere((post) => post.id == postId);
    if (index < 0) return null;
    final post = _posts.posts[index];
    if (post.likedByMe != liked) {
      _posts.posts[index] = post.withLike(
        likedByMe: liked,
        likeCount: post.likeCount + (liked ? 1 : -1),
      );
    }
    final saved = _posts.posts[index];
    return (liked: saved.likedByMe, likeCount: saved.likeCount);
  }
}

// 피드 페이지 조회를 [hold]가 끝날 때까지 늦춘다(새로고침이 겹치는 상황).
class _HeldPostRepository extends FakePostRepository {
  Completer<void>? hold;

  @override
  Future<PostPage> getPostPage({PostCursor? after}) async {
    await hold?.future;
    return super.getPostPage(after: after);
  }
}

// 댓글 조회를 [hold]가 끝날 때까지 늦춘다(상세가 댓글을 다시 읽는 중인 상황).
class _HeldCommentRepository extends FakeCommentRepository {
  Completer<void>? hold;

  @override
  Future<List<Comment>> getComments(String postId) async {
    await hold?.future;
    return super.getComments(postId);
  }
}

const _postId = 'post-1';
final _like = find.byKey(const ValueKey('like-$_postId'));

Future<({FakePostRepository posts, _FakeLikeRepository likes})> _pumpFeed(
  WidgetTester tester, {
  FakePostRepository? postRepository,
  FakeCommentRepository? commentRepository,
}) async {
  final posts = (postRepository ?? FakePostRepository())
    ..posts.add(
      Post(
        id: _postId,
        author: const Author(id: 'user-1', nickName: '졸린 판다', colorIndex: 2),
        body: '좋아요 화면 테스트 글',
        createdAt: DateTime.now().subtract(const Duration(minutes: 12)),
        likeCount: 3,
        commentCount: 0,
        likedByMe: false,
      ),
    );
  final likes = _FakeLikeRepository(posts);
  await tester.pumpWidget(
    RepositoryScope(
      postRepository: posts,
      commentRepository: commentRepository ?? FakeCommentRepository(),
      child: LikeScope(
        viewModel: LikeViewModelImpl(repository: likes),
        child: MyApp(
          createWriteViewModel: () => WriteViewModelImpl(repository: posts),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return (posts: posts, likes: likes);
}

// 하트에 붙인 화면 낭독기 정보(눌림 여부·개수)로 확인한다. 모양은 아래 Figma 테스트에서 따로 본다.
void _expectHeart(
  WidgetTester tester, {
  required bool liked,
  required int count,
}) {
  final heart = tester.widget<Semantics>(
    find.byWidgetPredicate(
      (widget) =>
          widget is Semantics && widget.properties.label == '좋아요 $count개',
    ),
  );
  expect(heart.properties.toggled, liked);
}

void main() {
  testWidgets('피드의 오프라인 좋아요를 재전송할 때 글이 삭제됐으면 카드를 제거한다', (tester) async {
    // given
    final app = await _pumpFeed(tester);
    app.likes.error = const OfflineException();
    await tester.tap(_like);
    await tester.pumpAndSettle();
    _expectHeart(tester, liked: true, count: 4);

    // when
    app.posts.posts.removeWhere((post) => post.id == _postId);
    app.likes.error = null;
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();

    // then
    expect(find.text('삭제된 글이라 좋아요를 반영하지 못했어요.'), findsOneWidget);
    expect(find.byKey(const ValueKey('body-$_postId')), findsNothing);
  });

  testWidgets('상세에서 좋아요 전송 중 글이 삭제되면 안내를 닫은 뒤 피드에서 제거한다', (tester) async {
    // given
    final app = await _pumpFeed(tester);
    await tester.tap(find.byKey(const ValueKey('body-$_postId')));
    await tester.pumpAndSettle();
    final hold = app.likes.hold = Completer<void>();

    // when
    await tester.tap(_like);
    await tester.pump();
    app.posts.posts.clear();
    hold.complete();
    await tester.pumpAndSettle();

    // then
    expect(find.text('삭제된 글이에요'), findsOneWidget);
    await tester.tap(find.text('확인'));
    await tester.pumpAndSettle();
    expect(find.text('미니피드'), findsOneWidget);
    expect(_like, findsNothing);
  });

  testWidgets('피드에서 하트를 누르면 저장 응답 전에 채워진 하트와 늘어난 개수가 보인다', (tester) async {
    // given
    final app = await _pumpFeed(tester);
    final hold = app.likes.hold = Completer<void>();

    // when
    await tester.tap(_like);
    await tester.pump();

    // then
    _expectHeart(tester, liked: true, count: 4);
    hold.complete();
    await tester.pumpAndSettle();
    _expectHeart(tester, liked: true, count: 4);
  });

  testWidgets('좋아요를 저장하지 못하면 누르기 전 하트와 개수로 돌아가고 안내가 뜬다', (tester) async {
    // given
    final app = await _pumpFeed(tester);
    app.likes.error = StateError('권한 거부');

    // when
    await tester.tap(_like);
    await tester.pumpAndSettle();

    // then
    _expectHeart(tester, liked: false, count: 3);
    expect(find.text('좋아요를 반영하지 못했어요. 누르기 전 상태로 돌아갔어요.'), findsOneWidget);
  });

  testWidgets('연결이 없을 때 누른 좋아요는 그대로 보이고 연결되면 서버에 반영된다', (tester) async {
    // given
    final app = await _pumpFeed(tester);
    app.likes.error = const OfflineException();

    // when
    await tester.tap(_like);
    await tester.pumpAndSettle();
    _expectHeart(tester, liked: true, count: 4);
    expect(find.text('좋아요를 반영하지 못했어요. 누르기 전 상태로 돌아갔어요.'), findsNothing);
    app.likes.error = null;
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();

    // then
    _expectHeart(tester, liked: true, count: 4);
    expect(app.posts.posts.single.likedByMe, isTrue);
  });

  testWidgets('연결이 돌아와 다시 보내는 중에 취소하면 취소까지 서버에 반영된다', (tester) async {
    // given: 연결이 없을 때 켠 좋아요를 10초 뒤 다시 보내는 중이다.
    final app = await _pumpFeed(tester);
    app.likes.error = const OfflineException();
    await tester.tap(_like);
    await tester.pumpAndSettle();
    app.likes.error = null;
    final hold = app.likes.hold = Completer<void>();
    await tester.pump(const Duration(seconds: 10));

    // when: 응답 전에 취소한다.
    await tester.tap(_like);
    await tester.pump();
    _expectHeart(tester, liked: false, count: 3);
    hold.complete();
    await tester.pumpAndSettle();

    // then
    _expectHeart(tester, liked: false, count: 3);
    expect(app.posts.posts.single.likedByMe, isFalse);
    expect(app.likes.calls, 3);
  });

  testWidgets('연결이 없을 때 상세에서 누르고 나가도 연결되면 서버에 반영되고 피드에 보인다', (tester) async {
    // given: 상세에서 연결 없이 하트를 눌렀다.
    final app = await _pumpFeed(tester);
    await tester.tap(find.byKey(const ValueKey('body-$_postId')));
    await tester.pumpAndSettle();
    app.likes.error = const OfflineException();
    await tester.tap(_like);
    await tester.pumpAndSettle();

    // when: 상세를 나간 뒤 연결이 돌아온다.
    await tester.pageBack();
    await tester.pumpAndSettle();
    app.likes.error = null;
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();

    // then
    expect(tester.takeException(), isNull);
    _expectHeart(tester, liked: true, count: 4);
    expect(app.posts.posts.single.likedByMe, isTrue);
  });

  testWidgets('실패 안내에서 다시 시도를 누르면 같은 좋아요를 다시 보낸다', (tester) async {
    // given
    final app = await _pumpFeed(tester);
    app.likes.error = StateError('일시 오류');
    await tester.tap(_like);
    await tester.pumpAndSettle();

    // when
    app.likes.error = null;
    await tester.tap(find.text('다시 시도'));
    await tester.pumpAndSettle();

    // then
    _expectHeart(tester, liked: true, count: 4);
  });

  testWidgets('상세에서 좋아요를 누르고 돌아오면 피드에도 같은 하트와 개수가 보인다', (tester) async {
    // given
    await _pumpFeed(tester);
    await tester.tap(find.byKey(const ValueKey('body-$_postId')));
    await tester.pumpAndSettle();

    // when
    await tester.tap(_like);
    await tester.pumpAndSettle();
    _expectHeart(tester, liked: true, count: 4);
    await tester.pageBack();
    await tester.pumpAndSettle();

    // then
    _expectHeart(tester, liked: true, count: 4);
  });

  testWidgets('다른 기기에서 바뀐 좋아요는 새로고침하면 피드와 상세에 같게 보인다', (tester) async {
    // given: 같은 계정의 다른 기기에서 누르고, 다른 사용자도 한 명 더 눌렀다.
    final app = await _pumpFeed(tester);
    app.posts.posts[0] = app.posts.posts[0].withLike(
      likedByMe: true,
      likeCount: 5,
    );

    // when
    final refreshed = tester
        .state<RefreshIndicatorState>(find.byType(RefreshIndicator))
        .show();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    await refreshed;

    // then
    _expectHeart(tester, liked: true, count: 5);
    await tester.tap(find.byKey(const ValueKey('body-$_postId')));
    await tester.pumpAndSettle();
    _expectHeart(tester, liked: true, count: 5);
  });

  testWidgets('상세에서 댓글을 다시 읽는 중 누른 하트는 피드로 돌아와도 두 화면이 같다', (tester) async {
    // given: 상세를 연 뒤, 입력이 바뀌어 글·댓글을 다시 읽는 중이고 댓글 응답이 늦다.
    final comments = _HeldCommentRepository();
    await _pumpFeed(tester, commentRepository: comments);
    await tester.tap(find.byKey(const ValueKey('body-$_postId')));
    await tester.pumpAndSettle();
    final hold = comments.hold = Completer<void>();
    await tester.enterText(find.byType(TextField), '쓰는 중');
    await tester.pump(const Duration(seconds: 10));
    await tester.pump();

    // when: 글은 다시 읽었고 댓글을 기다리는 사이 하트를 누르고, 저장이 끝난 뒤 댓글이 온다.
    await tester.tap(_like);
    await tester.pump();
    hold.complete();
    await tester.pumpAndSettle();

    // then
    _expectHeart(tester, liked: true, count: 4);
    await tester.pageBack();
    await tester.pumpAndSettle();
    _expectHeart(tester, liked: true, count: 4);
  });

  testWidgets('새 글 알림이 떠 있어도 다른 기기에서 바뀐 기존 글 개수가 상세와 같다', (tester) async {
    // given: 다른 기기에서 기존 글에 좋아요를 누르고 새 글도 올렸다.
    final app = await _pumpFeed(tester);
    app.posts.posts[0] = app.posts.posts[0].withLike(
      likedByMe: false,
      likeCount: 5,
    );
    app.posts.posts.add(
      Post(
        id: 'post-new',
        author: const Author(id: 'user-2', nickName: '새벽 수달', colorIndex: 3),
        body: '다른 기기에서 올린 새 글',
        createdAt: DateTime.now(),
        likeCount: 0,
        commentCount: 0,
        likedByMe: false,
      ),
    );

    // when
    final refreshed = tester
        .state<RefreshIndicatorState>(find.byType(RefreshIndicator))
        .show();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    await refreshed;

    // then: 새 글은 알림 뒤에 기다리고, 기존 카드는 상세와 같은 개수다.
    expect(find.text('새 글 1개'), findsOneWidget);
    _expectHeart(tester, liked: false, count: 5);
    await tester.tap(find.byKey(const ValueKey('body-$_postId')));
    await tester.pumpAndSettle();
    _expectHeart(tester, liked: false, count: 5);
  });

  testWidgets('실패 안내의 다시 시도와 새로고침이 겹쳐도 다시 시도가 전달된다', (tester) async {
    // given: 좋아요가 실패해 안내가 떠 있고, 피드를 새로고침하는 중이다.
    final posts = _HeldPostRepository();
    final app = await _pumpFeed(tester, postRepository: posts);
    app.likes.error = StateError('일시 오류');
    await tester.tap(_like);
    await tester.pumpAndSettle();
    app.likes.error = null;
    final hold = posts.hold = Completer<void>();
    final refreshed = tester
        .state<RefreshIndicatorState>(find.byType(RefreshIndicator))
        .show();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    // when
    await tester.tap(find.text('다시 시도'));
    await tester.pump();

    // then: 새로고침 중에도 다시 보내고, 늦게 끝난 새로고침이 확정 값을 덮지 않는다.
    expect(app.likes.calls, 2);
    hold.complete();
    await tester.pumpAndSettle();
    await refreshed;
    _expectHeart(tester, liked: true, count: 4);
  });

  testWidgets('누른 글의 하트는 Figma처럼 빨갛게 채워지고 누르지 않은 글은 빈 하트다', (tester) async {
    // given
    await _pumpFeed(tester);
    final emptyBefore = find.descendant(
      of: _like,
      matching: find.byIcon(Icons.favorite_border),
    );
    expect(emptyBefore, findsOneWidget);

    // when
    await tester.tap(_like);
    await tester.pumpAndSettle();

    // then
    final filled = find.descendant(
      of: _like,
      matching: find.byIcon(Icons.favorite),
    );
    expect(filled, findsOneWidget);
    expect(IconTheme.of(tester.element(filled)).color, likeColor);
  });
}
