import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:minifeed/main.dart';
import 'package:minifeed/models/author.dart';
import 'package:minifeed/models/comment.dart';
import 'package:minifeed/repository/comment/comment_repository.dart';
import 'package:minifeed/repository/comment/firestore_comment_repository.dart';
import 'package:minifeed/repository/post/firestore_post_repository.dart';
import 'package:minifeed/repository/repository_scope.dart';
import 'package:minifeed/viewmodels/comment_scope.dart';
import 'package:minifeed/viewmodels/comment_view_model.dart';
import 'package:minifeed/viewmodels/write_view_model.dart';

import 'support/emulator_client.dart';

const _timedOut = '응답이 늦어요. 입력한 내용은 그대로 있고, 요청한 댓글은 나중에 등록될 수 있어요.';
const _failed = '댓글을 등록하지 못했어요. 입력한 내용은 그대로 있어요.';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('USB 기기에서 댓글이 10초 넘게 걸리거나 서버가 거부하면 입력을 남기고 안내한다', (
    tester,
  ) async {
    // given: seed-repository-fixtures.mjs로 댓글 0개인 fixture-44를 준비했다.
    final reader = await openEmulatorClient('issue20-commenter');
    addTearDown(() async {
      await reader.auth.signOut();
      await reader.firestore.terminate();
    });
    final posts = FirestorePostRepository(
      firestore: reader.firestore,
      currentUser: reader.author,
    );
    final comments = _SlowCommentRepository(
      FirestoreCommentRepository(firestore: reader.firestore),
    );
    await tester.pumpWidget(
      RepositoryScope(
        postRepository: posts,
        commentRepository: comments,
        child: CommentScope(
          viewModel: CommentViewModelImpl(
            repository: comments,
            author: reader.author,
          ),
          child: MyApp(
            createWriteViewModel: () => WriteViewModelImpl(repository: posts),
          ),
        ),
      ),
    );
    await settle(tester);
    await binding.convertFlutterSurfaceToImage();
    await tester.pumpAndSettle();
    await showOnScreen(tester, 'comments-fixture-44');
    await tester.tap(find.byKey(const ValueKey('comments-fixture-44')));
    await settle(tester);

    // when: 서버에 닿기 전 12초를 기다리는 댓글을 보낸다.
    comments.delay = const Duration(seconds: 12);
    await _send(tester, '늦게 도착한 댓글');
    await waitFor(tester, find.text(_timedOut));

    // then: 10초에 안내하고 입력을 남긴다. 서버에는 아직 없다.
    expect(find.text(_timedOut), findsOneWidget);
    expect(_input('늦게 도착한 댓글'), findsOneWidget);
    expect(await _commentCountOf('fixture-44'), 0);
    await binding.takeScreenshot('09_send_timeout');

    // when: 새 초안을 쓰는 사이 앞 댓글이 늦게 서버에 저장된다.
    await tester.enterText(find.byType(TextField), '새 초안');
    await tester.pump();
    await waitFor(tester, find.text('댓글 1'));

    // then: 댓글 하나가 보이고 안내가 닫힌다. 새 초안은 보내지 않고 입력에 남는다.
    expect(find.text('늦게 도착한 댓글'), findsOneWidget);
    expect(find.text('다시 시도'), findsNothing);
    expect(_input('새 초안'), findsOneWidget);
    expect(await _commentCountOf('fixture-44'), 1);
    expect(await _commentDocumentsOf('fixture-44'), 1);
    await binding.takeScreenshot('10_timeout_late_sent');
    debugPrint('[#20] late save closes notice, new draft kept');

    // when: 앞 안내가 전송 버튼을 가리지 않게 닫고, 서버 규칙이 쓰기를 거부하게 바뀐 뒤 댓글을 보낸다.
    ScaffoldMessenger.of(
      tester.element(find.byType(TextField)),
    ).removeCurrentSnackBar();
    await settle(tester);
    comments.delay = Duration.zero;
    await denyEmulatorWrites();
    await _send(tester, '거부될 댓글');
    await waitFor(tester, find.text(_failed));

    // then: 실패를 안내하고 입력을 남긴다. 서버 기록은 그대로다.
    expect(find.text(_failed), findsOneWidget);
    expect(_input('거부될 댓글'), findsOneWidget);
    expect(await _commentCountOf('fixture-44'), 1);
    expect(await _commentDocumentsOf('fixture-44'), 1);
    await binding.takeScreenshot('08_send_failed');
    debugPrint('[#20] rules deny -> failure notice, input kept');
  }, timeout: const Timeout(Duration(minutes: 3)));
}

// 실제 서버에 보내기 전 [delay]만큼 기다려 응답 없음을 만든다.
class _SlowCommentRepository implements CommentRepository {
  _SlowCommentRepository(this._server);

  final CommentRepository _server;
  Duration delay = Duration.zero;

  @override
  Future<List<Comment>> getComments(String postId) =>
      _server.getComments(postId);

  @override
  Future<AddedComment?> addComment(
    String postId,
    String body, {
    required Author author,
    required String requestId,
  }) async {
    await Future<void>.delayed(delay);
    return _server.addComment(
      postId,
      body,
      author: author,
      requestId: requestId,
    );
  }
}

Future<void> _send(WidgetTester tester, String body) async {
  await tester.enterText(find.byType(TextField), body);
  await tester.pump();
  await tester.tap(find.byTooltip('댓글 보내기'));
  await tester.pump();
}

Finder _input(String text) => find.byWidgetPredicate(
  (widget) => widget is TextField && widget.controller?.text == text,
);

Future<int> _commentCountOf(String postId) async {
  final document = await emulatorDocument('posts/$postId');
  final fields = document!['fields']! as Map<String, Object?>;
  final count = fields['commentCount']! as Map<String, Object?>;
  return int.parse(count['integerValue']! as String);
}

Future<int> _commentDocumentsOf(String postId) async {
  final list = await emulatorDocument('posts/$postId/comments');
  return (list?['documents'] as List<Object?>?)?.length ?? 0;
}
