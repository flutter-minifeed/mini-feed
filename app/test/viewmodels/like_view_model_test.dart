import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:minifeed/models/author.dart';
import 'package:minifeed/models/post.dart';
import 'package:minifeed/repository/like/like_repository.dart';
import 'package:minifeed/repository/offline_exception.dart';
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

  test('보내는 중에 다시 누르면 바로 보이고 응답 뒤 마지막 선택을 이어서 보낸다', () async {
    // given
    final post = _post();
    viewModel.toggle(post);

    // when: 켜기 응답 전에 끈다.
    viewModel.toggle(post);
    final shown = viewModel.stateOf(post);
    repository.replies.single.complete((liked: true, likeCount: 4));
    await _flush();
    repository.replies.last.complete((liked: false, likeCount: 3));
    await _flush();

    // then: 한 글에는 하나씩 보내고, 마지막 선택으로 끝난다.
    expect(shown, (liked: false, likeCount: 3));
    expect(repository.sent, [true, false]);
    expect(viewModel.stateOf(post), (liked: false, likeCount: 3));
  });

  test('보내는 중에 두 번 눌러 처음 선택으로 돌아오면 더 보내지 않는다', () async {
    // given
    final post = _post();
    viewModel.toggle(post);

    // when
    viewModel.toggle(post);
    viewModel.toggle(post);
    repository.replies.single.complete((liked: true, likeCount: 4));
    await _flush();

    // then
    expect(repository.sent, [true]);
    expect(viewModel.stateOf(post), (liked: true, likeCount: 4));
  });

  test('보낸 뒤 원래대로 다시 눌렀는데 그 요청이 거부되면 안내 없이 누른 대로 둔다', () async {
    // given: 켜기를 보낸 뒤 응답 전에 다시 껐다.
    final post = _post();
    viewModel.toggle(post);
    viewModel.toggle(post);

    // when
    repository.replies.single.completeError(StateError('권한 거부'));
    await _flush();

    // then: 바라던 꺼진 상태가 서버와 같아서 더 보내거나 알리지 않는다.
    expect(failures, isEmpty);
    expect(repository.sent, [true]);
    expect(viewModel.stateOf(post), (liked: false, likeCount: 3));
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

  test('연결이 없어 보내지 못하면 되돌리지 않고 누른 상태를 유지한다', () async {
    // given
    final post = _post();
    viewModel.toggle(post);

    // when
    repository.replies.single.completeError(const OfflineException());
    await _flush();

    // then
    expect(viewModel.stateOf(post), (liked: true, likeCount: 4));
    expect(failures, isEmpty);
    viewModel.dispose();
  });

  testWidgets('연결을 기다리는 동안 여러 번 누르면 10초 뒤 마지막 상태만 보낸다', (tester) async {
    // given: 켠 요청이 연결이 없어 기다리는 중이다.
    final post = _post();
    viewModel.toggle(post);
    repository.replies.single.completeError(const OfflineException());
    await tester.pump();

    // when: 끄고 다시 켠 뒤 연결이 돌아온다.
    viewModel.toggle(post);
    viewModel.toggle(post);
    final shownWhileWaiting = viewModel.stateOf(post);
    await tester.pump(const Duration(seconds: 10));
    repository.replies.last.complete((liked: true, likeCount: 4));
    await tester.pump();

    // then
    expect(shownWhileWaiting, (liked: true, likeCount: 4));
    expect(repository.sent, [true, true]);
    expect(viewModel.stateOf(post), (liked: true, likeCount: 4));
  });

  testWidgets('시간 초과 뒤 원래 상태로 돌아와도 10초 뒤 그 상태를 보낸다', (tester) async {
    // given: 켠 요청이 서버에 저장됐는지 모르는 채 끝난다.
    final post = _post();
    viewModel.toggle(post);
    repository.replies.single.completeError(TimeoutException('응답 없음'));
    await tester.pump();

    // when: 다시 보내기 전에 하트를 끈다.
    viewModel.toggle(post);
    final shownWhileWaiting = viewModel.stateOf(post);
    await tester.pump(const Duration(seconds: 10));
    repository.replies.last.complete((liked: false, likeCount: 3));
    await tester.pump();

    // then: 서버에 남았을 수 있는 좋아요를 지우도록 끈 상태를 보낸다.
    expect(shownWhileWaiting, (liked: false, likeCount: 3));
    expect(repository.sent, [true, false]);
  });

  testWidgets('글을 다시 읽는 중에도 기다리던 좋아요를 10초 뒤 다시 보낸다', (tester) async {
    // given: 켠 요청이 연결이 없어 기다리는 중이고, 화면이 글을 다시 읽기 시작했다.
    final post = _post();
    viewModel.toggle(post);
    repository.replies.single.completeError(const OfflineException());
    await tester.pump();
    final ticket = viewModel.startRead();

    // when: 다시 보내 확정된 뒤, 그 전에 시작한 조회가 누르기 전 값으로 늦게 온다.
    await tester.pump(const Duration(seconds: 10));
    repository.replies.last.complete((liked: true, likeCount: 4));
    await tester.pump();
    viewModel.applyRead(ticket, [post], fromServer: true);

    // then
    expect(repository.sent, [true, true]);
    expect(viewModel.stateOf(post), (liked: true, likeCount: 4));
  });

  testWidgets('다시 보냈는데 서버가 거부하면 누르기 전 상태로 돌아가고 알린다', (tester) async {
    // given
    final post = _post();
    viewModel.toggle(post);
    repository.replies.single.completeError(const OfflineException());
    await tester.pump();

    // when
    await tester.pump(const Duration(seconds: 10));
    repository.replies.last.completeError(StateError('권한 거부'));
    await tester.pump();

    // then
    expect(viewModel.stateOf(post), (liked: false, likeCount: 3));
    expect(failures, [
      (post: post, liked: true, reason: LikeFailure.rejected),
    ]);
  });

  testWidgets('기다리는 사이 글이 삭제되면 다시 보낼 때 누르기 전 상태로 돌아가고 삭제를 알린다', (tester) async {
    // given: 켠 요청이 연결이 없어 기다리는 중이다.
    final post = _post();
    viewModel.toggle(post);
    repository.replies.single.completeError(const OfflineException());
    await tester.pump();

    // when: 다시 보냈을 때 글이 이미 삭제돼 있다.
    await tester.pump(const Duration(seconds: 10));
    repository.replies.last.complete(null);
    await tester.pump();

    // then
    expect(viewModel.stateOf(post), (liked: false, likeCount: 3));
    expect(failures, [
      (post: post, liked: true, reason: LikeFailure.deleted),
    ]);
  });

  testWidgets('자동으로 다시 보내는 중에 취소하면 응답 뒤 취소를 이어서 보낸다', (tester) async {
    // given: 켠 요청이 연결이 없어 기다리다가, 10초 뒤 다시 보내는 중이다.
    final post = _post();
    viewModel.toggle(post);
    repository.replies.single.completeError(const OfflineException());
    await tester.pump();
    await tester.pump(const Duration(seconds: 10));

    // when: 다시 보낸 켜기의 응답 전에 취소한다.
    viewModel.toggle(post);
    final shown = viewModel.stateOf(post);
    repository.replies.last.complete((liked: true, likeCount: 4));
    await tester.pump();
    repository.replies.last.complete((liked: false, likeCount: 3));
    await tester.pump();

    // then
    expect(shown, (liked: false, likeCount: 3));
    expect(repository.sent, [true, true, false]);
    expect(viewModel.stateOf(post), (liked: false, likeCount: 3));
  });

  test('기다리는 동안 글을 새로 읽으면 새로 읽은 값에 마지막 상태를 얹어 보여준다', () async {
    // given: 켠 요청이 연결이 없어 기다리는 중이다.
    final post = _post();
    viewModel.toggle(post);
    repository.replies.single.completeError(const OfflineException());
    await _flush();

    // when: 다른 사용자가 2명 더 누른 글을 읽고, 이어서 앞 요청이 저장돼 있던 글을 읽는다.
    viewModel.applyRead(
      viewModel.startRead(),
      [_post(likeCount: 5)],
      fromServer: true,
    );
    final othersLiked = viewModel.stateOf(post);
    viewModel.applyRead(
      viewModel.startRead(),
      [_post(liked: true, likeCount: 5)],
      fromServer: true,
    );
    final saved = viewModel.stateOf(post);

    // then
    expect(othersLiked, (liked: true, likeCount: 6));
    expect(saved, (liked: true, likeCount: 5));
    viewModel.dispose();
  });

  testWidgets('원래 상태로 되돌린 좋아요가 거부되면 다시 시도는 보내려던 상태를 보낸다', (tester) async {
    // given: 켠 요청이 시간 초과로 끝나고, 기다리는 동안 다시 끈다.
    final post = _post();
    viewModel.toggle(post);
    repository.replies.single.completeError(TimeoutException('응답 없음'));
    await tester.pump();
    viewModel.toggle(post);
    await tester.pump(const Duration(seconds: 10));

    // when: 끈 상태를 다시 보냈는데 거부돼, 안내에서 다시 시도를 누른다.
    repository.replies.last.completeError(StateError('일시 오류'));
    await tester.pump();
    viewModel.retry(failures.single);

    // then: 누르기 전 글의 반대(켬)가 아니라 보내려던 끈 상태를 보낸다.
    expect(failures.single.liked, isFalse);
    expect(repository.sent, [true, false, false]);
    expect(viewModel.stateOf(post), (liked: false, likeCount: 3));
  });
}
