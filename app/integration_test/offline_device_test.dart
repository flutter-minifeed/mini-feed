import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:minifeed/main.dart';
import 'package:minifeed/repository/comment/firestore_comment_repository.dart';
import 'package:minifeed/repository/post/firestore_post_repository.dart';
import 'package:minifeed/repository/repository_scope.dart';
import 'package:minifeed/viewmodels/write_view_model.dart';

import 'support/emulator_client.dart';

const _feedOffline = '오프라인이에요. 이전에 불러온 글을 보여주고 있어요.';
const _detailOffline = '오프라인이에요. 저장된 글만 보여주고 있어요.';
const _commentsOffline = '오프라인이라 댓글을 불러올 수 없어요. 연결되면 자동으로 다시 불러와요.';
const _reconnected = '다시 연결됐어요. 최신 글을 불러왔어요.';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('USB 기기에서 연결을 끊고 다시 이을 때 피드·상세 오프라인 화면을 확인한다', (
    tester,
  ) async {
    // given: 로컬 데모 서버를 seed-repository-fixtures.mjs로 초기화한다.
    // USB에서는 adb reverse로 8080·9099 포트를 연결한다.
    // 비행기 모드는 USB 포트 연결을 끊지 않아서, 앱 쪽 연결만 disableNetwork로 끊는다.
    final reader = await openEmulatorClient('issue15-reader', persistent: true);
    final writer = await openEmulatorClient('issue15-writer');
    addTearDown(() async {
      await reader.firestore.enableNetwork();
      await reader.auth.signOut();
      await writer.auth.signOut();
      await reader.firestore.terminate();
      await writer.firestore.terminate();
    });
    final posts = FirestorePostRepository(
      firestore: reader.firestore,
      currentUser: reader.author,
    );
    final writerPosts = FirestorePostRepository(
      firestore: writer.firestore,
      currentUser: writer.author,
    );
    await tester.pumpWidget(
      RepositoryScope(
        postRepository: posts,
        commentRepository: FirestoreCommentRepository(
          firestore: reader.firestore,
        ),
        child: MyApp(
          createWriteViewModel: () => WriteViewModelImpl(repository: posts),
        ),
      ),
    );
    await settle(tester);
    expect(find.text('게시글 45'), findsOneWidget);
    await binding.convertFlutterSurfaceToImage();
    await tester.pumpAndSettle();

    // when: 피드를 읽은 뒤 연결을 끊고 당겨서 새로고침한다.
    await reader.firestore.disableNetwork();
    await tester.drag(find.byType(ListView), const Offset(0, 400));
    await settle(tester);

    // then: 실패 안내 대신 기기 캐시의 글과 오프라인 안내를 보여준다.
    expect(find.text(_feedOffline), findsOneWidget);
    expect(find.text('게시글 45'), findsOneWidget);
    await binding.takeScreenshot('01_feed_offline');
    debugPrint('[#15] offline refresh -> cached feed + banner');

    // when: 끊긴 동안 다른 기기가 글을 쓰고, 연결이 돌아온다.
    await writerPosts.addPost('연결이 끊긴 동안 다른 기기에서 쓴 글');
    await reader.firestore.enableNetwork();
    await waitFor(tester, find.text(_reconnected));

    // then: 다시 연결 안내와 새 글 칩을 띄우고 읽던 목록은 그대로 둔다.
    expect(find.text(_feedOffline), findsNothing);
    expect(find.text(_reconnected), findsOneWidget);
    expect(find.text('새 글 1개'), findsOneWidget);
    expect(find.text('연결이 끊긴 동안 다른 기기에서 쓴 글'), findsNothing);
    await binding.takeScreenshot('02_feed_reconnected');
    debugPrint('[#15] reconnect -> snackbar + new post chip, list kept');

    // when: 연결된 상태로 상세를 한 번 연 뒤, 연결을 끊고 다시 연다.
    await tester.tap(find.text('게시글 45'));
    await settle(tester);
    expect(find.text('먼저 쓴 댓글'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await settle(tester);
    await reader.firestore.disableNetwork();
    await tester.tap(find.text('게시글 45'));
    await settle(tester);

    // then: 저장된 본문만 보여주고 댓글 조회와 입력을 막는다.
    expect(find.text(_detailOffline), findsOneWidget);
    expect(find.text('게시글 45'), findsOneWidget);
    expect(find.text(_commentsOffline), findsOneWidget);
    expect(find.text(_reconnected), findsNothing); // 피드 안내가 상세에 남지 않는다
    expect(find.text('먼저 쓴 댓글'), findsNothing);
    expect(tester.widget<TextField>(find.byType(TextField)).enabled, isFalse);
    await binding.takeScreenshot('03_detail_offline');
    debugPrint('[#15] offline detail -> cached body, comments blocked');

    // when: 상세를 연 채로 연결이 돌아온다.
    await reader.firestore.enableNetwork();
    await waitFor(tester, find.text('먼저 쓴 댓글'));

    // then: 댓글을 자동으로 다시 불러오고 입력을 연다.
    expect(find.text(_detailOffline), findsNothing);
    expect(find.text('먼저 쓴 댓글'), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField)).enabled, isTrue);
    await binding.takeScreenshot('04_detail_reconnected');
    debugPrint('[#15] reconnect on detail -> comments reloaded, input enabled');
  }, timeout: const Timeout(Duration(minutes: 3)));
}
