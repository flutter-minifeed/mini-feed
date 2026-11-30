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

// 응답을 받은 뒤 이어지는 비동기 처리와 실패 알림이 끝나기를 기다린다.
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
  late List<LikeFailure> failures;
  late StreamSubscription<LikeFailure> subscription;
  late bool disposed;

  setUp(() {
    repository = _FakeLikeRepository();
    viewModel = LikeViewModelImpl(repository: repository);
    failures = [];
    subscription = viewModel.failures.listen(failures.add);
    disposed = false;
  });

  tearDown(() async {
    await subscription.cancel();
    if (!disposed) viewModel.dispose();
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

  test('보내는 중에 켬→끔→켬을 누르면 처음 요청 하나만 보낸다', () async {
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

  test('보내는 중에 다시 누르면 응답 뒤 마지막 상태만 이어서 보낸다', () async {
    // given
    final post = _post();
    viewModel.toggle(post);

    // when
    viewModel.toggle(post);
    repository.replies[0].complete((liked: true, likeCount: 4));
    await _flush();
    repository.replies[1].complete((liked: false, likeCount: 3));
    await _flush();

    // then
    expect(repository.sent, [true, false]);
    expect(viewModel.stateOf(post), (liked: false, likeCount: 3));
  });

  testWidgets('오프라인에서 연타하면 재연결 뒤 마지막 상태만 한 번 보낸다', (tester) async {
    // given: 첫 요청이 연결이 없어 실패한 뒤 두 번 더 누른다.
    final post = _post();
    viewModel.toggle(post);
    repository.replies.single.completeError(const OfflineException());
    await tester.pump();
    viewModel.toggle(post);
    viewModel.toggle(post);

    // when
    await tester.pump(const Duration(seconds: 10));
    repository.replies.last.complete((liked: true, likeCount: 4));
    await tester.pump();

    // then
    expect(repository.sent, [true, true]);
    expect(viewModel.stateOf(post), (liked: true, likeCount: 4));
  });

  testWidgets('오프라인에서 켬→끔으로 돌아오면 재연결 뒤 끈 상태 하나만 보낸다', (tester) async {
    // given: 켠 요청이 연결 끊김으로 끝나 서버에 저장됐는지 모른다.
    final post = _post();
    viewModel.toggle(post);
    repository.replies.single.completeError(const OfflineException());
    await tester.pump();

    // when
    viewModel.toggle(post);
    await tester.pump(const Duration(seconds: 10));
    repository.replies.last.complete((liked: false, likeCount: 3));
    await tester.pump();

    // then
    expect(repository.sent, [true, false]);
    expect(viewModel.stateOf(post), (liked: false, likeCount: 3));
  });

  testWidgets('시한을 넘긴 요청은 되돌리지 않고 10초 뒤 마지막 상태를 다시 보낸다', (tester) async {
    // given: 서버에 저장됐는지 모르는 상태
    final post = _post();
    viewModel.toggle(post);

    // when
    repository.replies.single.completeError(TimeoutException('응답 없음'));
    await tester.pump();
    final whileWaiting = viewModel.stateOf(post);
    await tester.pump(const Duration(seconds: 10));
    repository.replies.last.complete((liked: true, likeCount: 4));
    await tester.pump();

    // then
    expect(whileWaiting, (liked: true, likeCount: 4));
    expect(repository.sent, [true, true]);
    expect(failures, isEmpty);
  });

  testWidgets('시한을 넘긴 뒤 원래 상태로 돌아와도 재확인 때 마지막 상태를 보낸다', (tester) async {
    // given: 켠 요청이 서버에 저장됐는지 모르는 채 끝난다.
    final post = _post();
    viewModel.toggle(post);
    repository.replies.single.completeError(TimeoutException('응답 없음'));
    await tester.pump();

    // when: 다시 보내기 전에 하트를 끈다.
    viewModel.toggle(post);
    await tester.pump(const Duration(seconds: 10));
    repository.replies.last.complete((liked: false, likeCount: 3));
    await tester.pump();

    // then: 서버에 남았을 수 있는 좋아요를 지우도록 끈 상태를 보낸다.
    expect(repository.sent, [true, false]);
    expect(viewModel.stateOf(post), (liked: false, likeCount: 3));
  });

  test('서버가 거부하면 변경 전 상태와 개수로 되돌리고 알린다', () async {
    // given
    final post = _post();
    viewModel.toggle(post);

    // when
    repository.replies.single.completeError(StateError('권한 거부'));
    await _flush();

    // then
    expect(viewModel.stateOf(post), (liked: false, likeCount: 3));
    expect(failures, [LikeFailure.rejected]);
  });

  test('보내는 사이 글이 삭제되면 변경 전 상태로 되돌리고 삭제를 알린다', () async {
    // given
    final post = _post(liked: true, likeCount: 1);
    viewModel.toggle(post);

    // when
    repository.replies.single.complete(null);
    await _flush();

    // then
    expect(viewModel.stateOf(post), (liked: true, likeCount: 1));
    expect(failures, [LikeFailure.deleted]);
  });

  test('보내는 중에 뷰모델을 해제해도 늦은 응답이 오류 없이 끝난다', () async {
    // given
    final post = _post();
    viewModel.toggle(post);

    // when
    viewModel.dispose();
    disposed = true;
    repository.replies.single.complete((liked: true, likeCount: 4));
    await _flush();

    // then
    expect(failures, isEmpty);
  });

  test('반영된 뒤 서버에서 새로 읽은 글을 넘기면 다른 화면의 이전 글도 새 값으로 보인다', () async {
    // given: 피드는 처음 읽은 글을 들고 있고, 상세가 나중에 서버에서 새로 읽는다.
    final feedPost = _post();
    viewModel.toggle(feedPost);
    repository.replies.single.complete((liked: true, likeCount: 4));
    await _flush();

    // when: 반영된 뒤 다시 읽어 보니 그사이 다른 사용자 두 명이 더 눌렀다.
    final read = viewModel.startRead();
    viewModel.refresh([_post(liked: true, likeCount: 6)], readStartedAt: read);

    // then
    expect(viewModel.stateOf(feedPost), (liked: true, likeCount: 6));
  });

  test('하트와 개수가 어긋난 글에서 좋아요를 꺼도 개수는 0 아래로 보이지 않는다', () {
    // given: 눌렀는데 0개로 읽힌 글
    final post = _post(liked: true, likeCount: 0);

    // when
    viewModel.toggle(post);

    // then
    expect(viewModel.stateOf(post), (liked: false, likeCount: 0));
  });

  test('누르기 전에 시작한 조회가 확정 뒤에 도착해도 확정한 좋아요를 덮지 않는다', () async {
    // given: 피드가 글을 읽으러 간 사이 좋아요를 눌러 서버가 확정한다.
    final post = _post();
    final read = viewModel.startRead();
    viewModel.toggle(post);
    repository.replies.single.complete((liked: true, likeCount: 4));
    await _flush();

    // when: 누르기 전 값을 담은 조회 결과가 늦게 도착한다.
    viewModel.refresh([_post()], readStartedAt: read);

    // then
    expect(viewModel.stateOf(post), (liked: true, likeCount: 4));
  });

  test('보낼 변경이 남은 글은 새로 읽은 값으로 덮지 않는다', () {
    // given
    final post = _post();
    viewModel.toggle(post);

    // when
    viewModel.refresh(
      [_post(likeCount: 5)],
      readStartedAt: viewModel.startRead(),
    );

    // then
    expect(viewModel.stateOf(post), (liked: true, likeCount: 4));
  });
}
