import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:minifeed/models/author.dart';
import 'package:minifeed/models/comment.dart';
import 'package:minifeed/repository/comment/comment_repository.dart';
import 'package:minifeed/repository/offline_exception.dart';
import 'package:minifeed/viewmodels/comment_view_model.dart';

const _author = Author(id: 'user-me', nickName: '조용한 곰', colorIndex: 1);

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

AddedComment _added(String id, {int count = 1}) => (
  comment: Comment(
    id: id,
    postId: 'post-1',
    author: _author,
    body: '댓글',
    createdAt: DateTime(2026, 12, 1),
  ),
  commentCount: count,
);

// 응답을 받은 뒤 이어지는 처리와 알림이 끝나기를 기다린다.
Future<void> _flush() => Future<void>.delayed(Duration.zero);

void main() {
  late _FakeCommentRepository repository;
  late CommentViewModel viewModel;

  setUp(() {
    repository = _FakeCommentRepository();
    viewModel = CommentViewModel(
      repository: repository,
      author: _author,
      postId: 'post-1',
    );
  });

  tearDown(() => viewModel.dispose());

  test('등록에 성공하면 저장된 댓글과 서버 댓글 수를 돌려준다', () async {
    // given
    final result = viewModel.submit('댓글');
    expect(viewModel.sending, isTrue);

    // when
    repository.replies.single.complete(_added('c-1', count: 4));

    // then
    expect((await result)?.commentCount, 4);
    expect(viewModel.status, CommentStatus.idle);
  });

  test('보내는 중에 다시 보내면 무시하고 한 번만 요청한다', () async {
    // given
    viewModel.submit('댓글');

    // when
    final second = await viewModel.submit('댓글');

    // then
    expect(second, isNull);
    expect(repository.requestIds, hasLength(1));
  });

  test('실패한 뒤 같은 본문을 다시 보내면 같은 요청 ID를 쓴다', () async {
    // given
    final first = viewModel.submit('댓글');
    repository.replies.single.completeError(StateError('권한 거부'));
    expect(await first, isNull);
    expect(viewModel.status, CommentStatus.failed);

    // when
    viewModel.submit('댓글');

    // then
    expect(repository.requestIds, hasLength(2));
    expect(repository.requestIds.last, repository.requestIds.first);
  });

  test('본문을 고치거나 등록에 성공한 뒤 보내면 새 요청 ID를 쓴다', () async {
    // given: 실패한 뒤 본문을 고쳐 보낸다.
    final first = viewModel.submit('댓글');
    repository.replies.last.completeError(StateError('권한 거부'));
    await first;
    final edited = viewModel.submit('고친 댓글');
    repository.replies.last.complete(_added('c-2'));
    await edited;

    // when: 성공한 뒤 같은 본문을 또 보낸다.
    viewModel.submit('고친 댓글');

    // then
    expect(repository.requestIds.toSet(), hasLength(3));
  });

  test('연결이 없으면 오프라인으로, 글이 없으면 실패로 알린다', () async {
    // given
    final offline = viewModel.submit('댓글');
    repository.replies.last.completeError(const OfflineException());
    await offline;
    final offlineStatus = viewModel.status;

    // when
    final missing = viewModel.submit('댓글');
    repository.replies.last.complete(null);
    await missing;

    // then
    expect(offlineStatus, CommentStatus.offline);
    expect(viewModel.status, CommentStatus.failed);
  });

  testWidgets('10초 안에 답이 없으면 응답 없음으로 끝내고 늦게 온 결과는 무시한다', (tester) async {
    // given
    AddedComment? result = _added('placeholder');
    viewModel.submit('댓글').then((added) => result = added);

    // when: 10초가 지난 뒤 앞 요청이 저장됐다는 응답이 온다.
    await tester.pump(const Duration(seconds: 10));
    final statusAtTimeout = viewModel.status;
    repository.replies.single.complete(_added('c-1'));
    await tester.pump();

    // then: 응답 없음 상태를 유지하고, 같은 본문을 다시 보내면 같은 요청 ID를 쓴다.
    expect(statusAtTimeout, CommentStatus.timedOut);
    expect(result, isNull);
    expect(viewModel.status, CommentStatus.timedOut);
    viewModel.submit('댓글');
    expect(repository.requestIds.last, repository.requestIds.first);
    repository.replies.last.complete(_added('c-1'));
    await tester.pump();
  });

  test('저장소가 시한 초과를 알리면 응답 없음으로 알린다', () async {
    // given
    final result = viewModel.submit('댓글');

    // when
    repository.replies.single.completeError(TimeoutException('응답 없음'));
    await result;
    await _flush();

    // then
    expect(viewModel.status, CommentStatus.timedOut);
  });
}
