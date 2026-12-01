import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:minifeed/models/author.dart';
import 'package:minifeed/models/post.dart';
import 'package:minifeed/repository/like/like_repository.dart';
import 'package:minifeed/viewmodels/like_view_model.dart';

// 보낸 요청을 기록하고, 테스트가 응답 시점과 결과를 정한다.
class _FakeLikeRepository implements LikeRepository {
  final sent = <bool>[];
  final replies = <Completer<LikeState?>>[];

  @override
  Future<LikeState?> setLike(String postId, {required bool liked}) {
    sent.add(liked);
    final reply = Completer<LikeState?>();
    replies.add(reply);
    return reply.future;
  }
}

// 응답을 받은 뒤 이어지는 처리와 알림이 끝나기를 기다린다.
Future<void> _flush() => Future<void>.delayed(Duration.zero);

Post _post({bool liked = false, int likeCount = 3}) => Post(
  id: 'post-1',
  author: const Author(id: 'writer', nickName: '밤산책 고양이', colorIndex: 4),
  body: '좋아요 테스트 글',
  createdAt: DateTime(2026, 11, 30),
  likeCount: likeCount,
  commentCount: 0,
  likedByMe: liked,
);

void main() {
  late _FakeLikeRepository repository;
  late LikeViewModelImpl viewModel;
  late List<LikeFailureEvent> failures;

  setUp(() {
    repository = _FakeLikeRepository();
    viewModel = LikeViewModelImpl(repository: repository);
    failures = [];
    viewModel.failures.listen(failures.add);
  });

  test('하트를 누르면 서버 응답 전에 상태와 개수가 먼저 바뀐다', () {
    // given
    final post = _post();

    // when
    viewModel.toggle(post);

    // then
    expect(viewModel.stateOf(post), (liked: true, likeCount: 4));
    expect(repository.sent, [true]);
  });

  test('보내는 중에 다시 누르면 응답이 올 때까지 무시한다', () {
    // given
    final post = _post();
    viewModel.toggle(post);

    // when
    viewModel.toggle(post);

    // then
    expect(repository.sent, [true]);
    expect(viewModel.stateOf(post), (liked: true, likeCount: 4));
  });

  test('저장되면 화면이 가진 글이 누르기 전 값이어도 확정 값이 보인다', () async {
    // given: 그사이 다른 사용자가 한 명 더 눌렀다.
    final post = _post();
    viewModel.toggle(post);

    // when
    repository.replies.single.complete((liked: true, likeCount: 5));
    await _flush();

    // then: 피드·상세가 각자 누르기 전 글을 들고 있어도 같은 확정 값을 그린다.
    expect(viewModel.stateOf(post), (liked: true, likeCount: 5));
  });

  test('저장 전에 시작한 조회가 늦게 도착해도 확정한 값을 유지한다', () async {
    // given: 글을 읽기 시작한 뒤 하트를 누르고, 저장이 먼저 끝난다.
    final ticket = viewModel.startRead();
    final post = _post();
    viewModel.toggle(post);
    repository.replies.single.complete((liked: true, likeCount: 4));
    await _flush();

    // when: 누르기 전 서버 값을 담은 조회 결과가 늦게 도착한다.
    viewModel.applyRead(ticket, [post], fromServer: true);

    // then: 읽는 중에도 누른 것이 전달됐고, 확정 값이 풀리지 않는다.
    expect(repository.sent, [true]);
    expect(viewModel.stateOf(post), (liked: true, likeCount: 4));
  });

  test('저장 뒤 시작한 새로고침은 다른 사용자가 바꾼 개수를 보여준다', () async {
    // given
    final post = _post();
    viewModel.toggle(post);
    repository.replies.single.complete((liked: true, likeCount: 4));
    await _flush();

    // when: 그 뒤 다른 사용자 두 명이 더 누른 글을 서버에서 읽는다.
    final ticket = viewModel.startRead();
    viewModel.applyRead(
      ticket,
      [_post(liked: true, likeCount: 6)],
      fromServer: true,
    );

    // then
    expect(viewModel.stateOf(post), (liked: true, likeCount: 6));
  });

  test('같은 값을 다시 읽은 뒤에는 그보다 먼저 시작한 조회가 늦게 와도 덮지 못한다', () {
    // given: 서버에서 읽은 값을 알고 있고, 조회 두 개가 차례로 시작한다.
    final first = viewModel.startRead();
    viewModel.applyRead(
      first,
      [_post(liked: true, likeCount: 4)],
      fromServer: true,
    );
    final older = viewModel.startRead();
    final newer = viewModel.startRead();

    // when: 나중 조회가 같은 값으로 먼저 오고, 앞 조회가 옛 값으로 늦게 온다.
    viewModel.applyRead(
      newer,
      [_post(liked: true, likeCount: 4)],
      fromServer: true,
    );
    viewModel.applyRead(older, [_post()], fromServer: true);

    // then
    expect(viewModel.stateOf(_post()), (liked: true, likeCount: 4));
  });

  test('캐시에서 읽은 글은 서버에서 확인한 내 선택을 바꾸지 않는다', () {
    // given: 온라인에서 내가 누른 글을 확인했다.
    final online = viewModel.startRead();
    viewModel.applyRead(
      online,
      [_post(liked: true, likeCount: 4)],
      fromServer: true,
    );

    // when: 연결이 끊긴 뒤 내 좋아요 문서가 없는 캐시에서 같은 글을 읽는다.
    final offline = viewModel.startRead();
    viewModel.applyRead(offline, [_post(likeCount: 4)], fromServer: false);

    // then
    expect(viewModel.stateOf(_post()), (liked: true, likeCount: 4));
  });

  test('저장하지 못하면 누르기 전 상태와 개수로 돌아가고 알린다', () async {
    // given
    final post = _post();
    viewModel.toggle(post);

    // when
    repository.replies.single.completeError(StateError('권한 거부'));
    await _flush();

    // then
    expect(viewModel.stateOf(post), (liked: false, likeCount: 3));
    expect(failures, [
      (post: post, liked: true, reason: LikeFailure.rejected),
    ]);
  });

  test('실패한 뒤 하트를 직접 눌러 저장되면 남아 있던 실패 안내의 다시 시도는 무시한다', () async {
    // given: 켜기가 실패하고, 안내가 떠 있는 사이 하트를 다시 눌러 켜기가 저장됐다.
    final post = _post();
    viewModel.toggle(post);
    repository.replies.single.completeError(StateError('일시 오류'));
    await _flush();
    viewModel.toggle(post);
    repository.replies.last.complete((liked: true, likeCount: 4));
    await _flush();

    // when: 남아 있던 안내의 다시 시도를 누른다.
    viewModel.retry(failures.single);

    // then: 다시 보내지 않고 저장된 상태를 유지한다.
    expect(repository.sent, [true, true]);
    expect(viewModel.stateOf(post), (liked: true, likeCount: 4));
  });

  test('실패 안내의 다시 시도는 하트를 뒤집지 않고 보내려던 상태를 보낸다', () async {
    // given
    final post = _post();
    viewModel.toggle(post);
    repository.replies.single.completeError(StateError('일시 오류'));
    await _flush();

    // when
    viewModel.retry(failures.single);
    repository.replies.last.complete((liked: true, likeCount: 4));
    await _flush();

    // then
    expect(repository.sent, [true, true]);
    expect(viewModel.stateOf(post), (liked: true, likeCount: 4));
  });

  test('보내는 사이 글이 삭제되면 누르기 전 상태로 돌아가고 삭제를 알린다', () async {
    // given
    final post = _post(liked: true, likeCount: 1);
    viewModel.toggle(post);

    // when
    repository.replies.single.complete(null);
    await _flush();

    // then
    expect(viewModel.stateOf(post), (liked: true, likeCount: 1));
    expect(failures, [
      (post: post, liked: false, reason: LikeFailure.deleted),
    ]);
  });

  test('하트와 개수가 어긋난 글에서 좋아요를 꺼도 개수는 0 아래로 보이지 않는다', () {
    // given: 눌렀는데 0개로 읽힌 글
    final post = _post(liked: true, likeCount: 0);

    // when
    viewModel.toggle(post);

    // then
    expect(viewModel.stateOf(post), (liked: false, likeCount: 0));
  });

  test('보내는 중에 뷰모델을 해제해도 늦은 응답이 오류 없이 끝난다', () async {
    // given
    final post = _post();
    viewModel.toggle(post);

    // when
    viewModel.dispose();
    repository.replies.single.complete((liked: true, likeCount: 4));
    await _flush();

    // then
    expect(failures, isEmpty);
  });
}
