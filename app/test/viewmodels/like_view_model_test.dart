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
  late List<LikeUpdate> updates;
  late List<LikeFailureEvent> failures;

  setUp(() {
    repository = _FakeLikeRepository();
    viewModel = LikeViewModelImpl(repository: repository);
    updates = [];
    failures = [];
    viewModel.updates.listen(updates.add);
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

  test('저장되면 서버가 확정한 값을 알리고 화면의 글 값을 따른다', () async {
    // given: 그사이 다른 사용자가 한 명 더 눌렀다.
    final post = _post();
    viewModel.toggle(post);

    // when
    repository.replies.single.complete((liked: true, likeCount: 5));
    await _flush();

    // then: 화면이 확정 값으로 바꾼 글을 넘기면 그대로 보인다.
    expect(updates, [(postId: 'post-1', state: (liked: true, likeCount: 5))]);
    final updated = _post(liked: true, likeCount: 5);
    expect(viewModel.stateOf(updated), (liked: true, likeCount: 5));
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
    expect(updates, isEmpty);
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

  test('보내는 중인 좋아요가 끝난 뒤에 다시 읽기를 시작한다', () async {
    // given
    final post = _post();
    viewModel.toggle(post);
    var started = false;
    unawaited(viewModel.guardRead(() async => started = true));
    await _flush();
    final startedWhileSending = started;

    // when
    repository.replies.single.complete((liked: true, likeCount: 4));
    await _flush();

    // then
    expect(startedWhileSending, isFalse);
    expect(started, isTrue);
  });

  test('어느 화면이든 다시 읽는 동안에는 하트를 눌러도 무시한다', () async {
    // given: 피드가 글을 다시 읽는 중이다.
    final read = Completer<void>();
    unawaited(viewModel.guardRead(() => read.future));
    await _flush();
    final readingWhileLoading = viewModel.reading;

    // when: 그 사이 상세에서 하트를 누른다.
    viewModel.toggle(_post());
    read.complete();
    await _flush();

    // then
    expect(readingWhileLoading, isTrue);
    expect(repository.sent, isEmpty);
    expect(viewModel.reading, isFalse);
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
    expect(updates, isEmpty);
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
    expect(updates.single.state, (liked: true, likeCount: 4));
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

  test('기다리는 동안 글을 새로 읽으면 새로 읽은 값에 마지막 상태를 얹어 보여준다', () async {
    // given: 켠 요청이 연결이 없어 기다리는 중이다.
    final post = _post();
    viewModel.toggle(post);
    repository.replies.single.completeError(const OfflineException());
    await _flush();

    // when: 화면이 글을 새로 읽는다. 다른 사용자가 2명 더 눌렀거나, 앞 요청이 저장돼 있었다.
    final othersLiked = viewModel.stateOf(_post(likeCount: 5));
    final saved = viewModel.stateOf(_post(liked: true, likeCount: 5));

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
