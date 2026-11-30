import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:minifeed/main.dart';
import 'package:minifeed/models/author.dart';
import 'package:minifeed/models/post.dart';
import 'package:minifeed/repository/like/like_repository.dart';
import 'package:minifeed/repository/offline_exception.dart';
import 'package:minifeed/repository/repository_scope.dart';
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

  @override
  Future<LikeState?> setLike(String postId, {required bool liked}) async {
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

const _postId = 'post-1';
final _like = find.byKey(const ValueKey('like-$_postId'));

Future<({FakePostRepository posts, _FakeLikeRepository likes})> _pumpFeed(
  WidgetTester tester,
) async {
  final posts = FakePostRepository()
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
      commentRepository: FakeCommentRepository(),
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

// Figma대로 누른 상태는 배경으로만 구분해서, 하트에 붙인 화면 낭독기 정보(눌림 여부·개수)로 확인한다.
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
}
