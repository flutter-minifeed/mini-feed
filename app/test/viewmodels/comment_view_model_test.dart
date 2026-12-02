import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:minifeed/models/author.dart';
import 'package:minifeed/models/comment.dart';
import 'package:minifeed/models/post.dart';
import 'package:minifeed/repository/comment/comment_repository.dart';
import 'package:minifeed/repository/offline_exception.dart';
import 'package:minifeed/viewmodels/comment_view_model.dart';

const _author = Author(id: 'user-me', nickName: '조용한 곰', colorIndex: 1);
const _postId = 'post-1';

// 보낸 요청을 기록하고, 테스트가 응답 시점과 결과를 정한다.
class _FakeCommentRepository implements CommentRepository {
  final requestIds = <String>[];
  final replies = <Completer<AddedComment?>>[];

  @override
  Future<List<Comment>> getComments(String postId) async => const [];

  @override
  Future<AddedComment?> addComment(
    String postId,
    String body, {
    required Author author,
    required String requestId,
  }) {
    requestIds.add(requestId);
    final reply = Completer<AddedComment?>();
    replies.add(reply);
    return reply.future;
  }
}

Comment _comment(String id, {int minute = 0}) => Comment(
  id: id,
  postId: _postId,
  author: _author,
  body: '댓글',
  createdAt: DateTime(2026, 12, 1, 9, minute),
);

AddedComment _added(String id, {int count = 1, int minute = 0}) =>
    (comment: _comment(id, minute: minute), commentCount: count);

Post _post({required int commentCount}) => Post(
  id: _postId,
  author: _author,
  body: '본문',
  createdAt: DateTime(2026, 12, 1),
  likeCount: 0,
  commentCount: commentCount,
  likedByMe: false,
);

// 응답을 받은 뒤 이어지는 처리와 알림이 끝나기를 기다린다.
Future<void> _flush() => Future<void>.delayed(Duration.zero);

void main() {
  late _FakeCommentRepository repository;
  late CommentViewModelImpl viewModel;
  late List<CommentResult> results;

  // testWidgets는 가짜 시계 안에서 돌아서, 알림 구독도 각 테스트 안에서 만든다.
  void start() {
    repository = _FakeCommentRepository();
    viewModel = CommentViewModelImpl(repository: repository, author: _author);
    results = [];
    viewModel.events.listen((event) => results.add(event.result));
    addTearDown(viewModel.dispose);
  }

  test('등록에 성공하면 결과를 알리고 확정된 댓글과 개수를 보여준다', () async {
    start();

    // given
    viewModel.submit(_postId, '댓글');
    expect(viewModel.sendingOn(_postId), isTrue);

    // when
    repository.replies.single.complete(_added('c-1', count: 4));
    await _flush();

    // then
    expect(results, [CommentResult.sent]);
    expect(viewModel.sendingOn(_postId), isFalse);
    expect(viewModel.shown(_post(commentCount: 3)).commentCount, 4);
    expect(viewModel.commentsOf(_postId, const []).single.id, 'c-1');
  });

  test('같은 글을 보내는 중에 다시 보내면 무시하고 한 번만 요청한다', () async {
    start();

    // given
    viewModel.submit(_postId, '댓글');

    // when
    viewModel.submit(_postId, '댓글');

    // then
    expect(repository.requestIds, hasLength(1));
  });

  test('실패한 뒤 같은 본문을 다시 보내면 같은 요청 ID를 쓴다', () async {
    start();

    // given
    viewModel.submit(_postId, '댓글');
    repository.replies.single.completeError(StateError('권한 거부'));
    await _flush();
    expect(results, [CommentResult.failed]);

    // when
    viewModel.submit(_postId, '댓글');

    // then
    expect(repository.requestIds, hasLength(2));
    expect(repository.requestIds.last, repository.requestIds.first);
  });

  test('확정되기 전까지 본문을 남기고, 등록되면 지운다', () async {
    start();

    // given
    viewModel.submit(_postId, '댓글');
    expect(viewModel.unsentBodyOf(_postId), '댓글');
    repository.replies.single.completeError(StateError('권한 거부'));
    await _flush();
    expect(viewModel.unsentBodyOf(_postId), '댓글');

    // when
    viewModel.submit(_postId, '댓글');
    repository.replies.last.complete(_added('c-1'));
    await _flush();

    // then
    expect(viewModel.unsentBodyOf(_postId), isNull);
  });

  test('본문을 고치거나 등록에 성공한 뒤 보내면 새 요청 ID를 쓴다', () async {
    start();

    // given: 실패한 뒤 본문을 고쳐 보낸다.
    viewModel.submit(_postId, '댓글');
    repository.replies.last.completeError(StateError('권한 거부'));
    await _flush();
    viewModel.submit(_postId, '고친 댓글');
    repository.replies.last.complete(_added('c-2'));
    await _flush();

    // when: 성공한 뒤 같은 본문을 또 보낸다.
    viewModel.submit(_postId, '고친 댓글');

    // then
    expect(repository.requestIds.toSet(), hasLength(3));
  });

  test('연결이 없으면 오프라인으로, 글이 없으면 삭제됨으로 알린다', () async {
    start();

    // given
    viewModel.submit(_postId, '댓글');
    repository.replies.last.completeError(const OfflineException());
    await _flush();

    // when
    viewModel.submit(_postId, '댓글');
    repository.replies.last.complete(null);
    await _flush();

    // then
    expect(results, [CommentResult.offline, CommentResult.deleted]);
  });

  test('저장소가 시한 초과를 알리면 응답 없음으로 알린다', () async {
    start();

    // given
    viewModel.submit(_postId, '댓글');

    // when
    repository.replies.single.completeError(TimeoutException('응답 없음'));
    await _flush();

    // then
    expect(results, [CommentResult.timedOut]);
    expect(viewModel.sendingOn(_postId), isFalse);
  });

  testWidgets('10초가 지난 뒤 저장됐다는 응답이 오면 댓글과 개수를 반영하고 등록을 알린다', (tester) async {
    start();

    // given
    viewModel.submit(_postId, '댓글');
    await tester.pump(const Duration(seconds: 10));
    expect(results, [CommentResult.timedOut]);
    expect(viewModel.sendingOn(_postId), isFalse);

    // when
    repository.replies.single.complete(_added('c-1', count: 2));
    await tester.pump();

    // then: 등록됐으니 같은 본문을 또 보내면 새 댓글이다.
    expect(results, [CommentResult.timedOut, CommentResult.sent]);
    expect(viewModel.shown(_post(commentCount: 1)).commentCount, 2);
    viewModel.submit(_postId, '댓글');
    expect(repository.requestIds.toSet(), hasLength(2));
    repository.replies.last.complete(_added('c-2', count: 3));
    await tester.pump();
  });

  testWidgets('10초가 지난 뒤 연결이 없다는 응답이 오면 오프라인을 알린다', (tester) async {
    start();

    // given
    viewModel.submit(_postId, '댓글');
    await tester.pump(const Duration(seconds: 10));

    // when
    repository.replies.single.completeError(const OfflineException());
    await tester.pump();

    // then
    expect(results, [CommentResult.timedOut, CommentResult.offline]);
  });

  testWidgets('10초가 지난 뒤 다시 보내면 같은 요청 ID를 쓰고 앞 요청의 늦은 실패는 알리지 않는다', (
    tester,
  ) async {
    start();

    // given
    viewModel.submit(_postId, '댓글');
    await tester.pump(const Duration(seconds: 10));
    viewModel.submit(_postId, '댓글');

    // when: 앞 요청이 늦게 실패하고, 다시 보낸 요청이 저장된다.
    repository.replies.first.completeError(StateError('늦은 실패'));
    await tester.pump();
    repository.replies.last.complete(_added('c-1'));
    await tester.pump();

    // then
    expect(repository.requestIds.toSet(), hasLength(1));
    expect(results, [CommentResult.timedOut, CommentResult.sent]);
    expect(viewModel.sendingOn(_postId), isFalse);
  });

  testWidgets('같은 요청 ID 중 하나가 저장되면 남은 요청의 결과는 알리지 않는다', (tester) async {
    start();

    // given: 10초가 지나 같은 본문을 다시 보내 두 요청이 함께 떠 있다.
    viewModel.submit(_postId, '댓글');
    await tester.pump(const Duration(seconds: 10));
    viewModel.submit(_postId, '댓글');

    // when: 앞 요청이 저장된 뒤 다시 보낸 요청이 실패한다.
    repository.replies.first.complete(_added('c-1'));
    await tester.pump();
    repository.replies.last.completeError(StateError('늦은 실패'));
    await tester.pump();

    // then
    expect(results, [CommentResult.timedOut, CommentResult.sent]);
    expect(viewModel.sendingOn(_postId), isFalse);
  });

  test('읽은 목록에 없는 확정 댓글만 더하고 작성 시각 순서를 지킨다', () async {
    start();

    // given: 9시 5분에 등록한 댓글이 확정됐다.
    viewModel.submit(_postId, '댓글');
    repository.replies.single.complete(_added('c-mid', minute: 5));
    await _flush();

    // when: 등록 전에 시작한 읽기와 등록 뒤에 끝난 읽기를 각각 넘긴다.
    final before = viewModel.commentsOf(_postId, [
      _comment('c-old', minute: 0),
      _comment('c-new', minute: 9),
    ]);
    final after = viewModel.commentsOf(_postId, [
      _comment('c-old', minute: 0),
      _comment('c-mid', minute: 5),
      _comment('c-new', minute: 9),
    ]);

    // then
    expect(before.map((c) => c.id), ['c-old', 'c-mid', 'c-new']);
    expect(after.map((c) => c.id), ['c-old', 'c-mid', 'c-new']);
  });

  test('서버에서 읽은 개수가 확정 개수보다 크면 읽은 개수를 보여준다', () async {
    start();

    // given
    viewModel.submit(_postId, '댓글');
    repository.replies.single.complete(_added('c-1', count: 2));
    await _flush();

    // when
    final shown = viewModel.shown(_post(commentCount: 5));

    // then
    expect(shown.commentCount, 5);
  });
}
