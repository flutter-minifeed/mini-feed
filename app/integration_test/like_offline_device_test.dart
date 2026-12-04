import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:minifeed/main.dart';
import 'package:minifeed/repository/comment/firestore_comment_repository.dart';
import 'package:minifeed/repository/like/firestore_like_repository.dart';
import 'package:minifeed/repository/like/like_repository.dart';
import 'package:minifeed/repository/offline_exception.dart';
import 'package:minifeed/repository/post/firestore_post_repository.dart';
import 'package:minifeed/repository/repository_scope.dart';
import 'package:minifeed/viewmodels/like_scope.dart';
import 'package:minifeed/viewmodels/like_view_model.dart';
import 'package:minifeed/viewmodels/write_view_model.dart';

import 'support/emulator_client.dart';

const _deleted = '삭제된 글이라 좋아요를 반영하지 못했어요.';
const _rejected = '좋아요를 반영하지 못했어요. 누르기 전 상태로 돌아갔어요.';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('USB 기기에서 연결을 기다리던 좋아요가 글 삭제·서버 거부를 만나면 꺼지지 않고 되돌린다', (
    tester,
  ) async {
    // given: seed-repository-fixtures.mjs로 좋아요 0인 글 45개를 준비했다.
    // 비행기 모드를 켜도 adb reverse 연결은 유지되므로 [_Connection]으로 앱 쪽 연결만 끊는다.
    final reader = await openEmulatorClient('issue19-reader', persistent: true);
    final likes = _SwitchableLikeRepository(
      FirestoreLikeRepository(
        firestore: reader.firestore,
        userId: reader.author.id,
      ),
    );
    final connection = _Connection(reader.firestore, likes);
    addTearDown(() async {
      await connection.restore();
      await reader.auth.signOut();
      await reader.firestore.terminate();
    });
    final posts = FirestorePostRepository(
      firestore: reader.firestore,
      currentUser: reader.author,
    );
    await tester.pumpWidget(
      RepositoryScope(
        postRepository: posts,
        commentRepository: FirestoreCommentRepository(
          firestore: reader.firestore,
        ),
        child: LikeScope(
          viewModel: LikeViewModelImpl(repository: likes),
          child: MyApp(
            createWriteViewModel: () => WriteViewModelImpl(repository: posts),
          ),
        ),
      ),
    );
    await settle(tester);
    await binding.convertFlutterSurfaceToImage();
    await tester.pumpAndSettle();

    // when: 연결을 끊고 상세에서 하트를 누른 뒤 바로 피드로 나온다.
    final myLike44 = 'posts/fixture-44/likes/${reader.author.id}';
    await connection.cut();
    await showOnScreen(tester, 'body-fixture-44');
    await tester.tap(find.byKey(const ValueKey('body-fixture-44')));
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('like-fixture-44')));
    await settle(tester);
    expect(_heart('fixture-44', Icons.favorite), findsOneWidget);
    await binding.takeScreenshot('01_detail_waiting');
    await tester.tap(find.byType(BackButton));
    await settle(tester);

    // then: 피드에서도 누른 상태로 기다리고, 서버에는 아직 보내지 않았다.
    expect(_heart('fixture-44', Icons.favorite), findsOneWidget);
    expect(_count('fixture-44', '1'), findsOneWidget);
    expect(await emulatorDocument(myLike44), isNull);
    await binding.takeScreenshot('02_feed_waiting_after_leave');

    // when: 기다리는 사이 글이 삭제되고 연결이 돌아온다.
    await emulatorRequest('DELETE', emulatorDocumentPath('posts/fixture-44'));
    await connection.restore();
    await waitFor(tester, find.text(_deleted));

    // then: 누르기 전 상태로 돌아가며 삭제를 알리고, 지운 글에 좋아요를 남기지 않는다.
    expect(find.text(_deleted), findsOneWidget);
    expect(_heart('fixture-44', Icons.favorite_border), findsOneWidget);
    expect(_count('fixture-44', '0'), findsOneWidget);
    expect(await emulatorDocument(myLike44), isNull);
    await binding.takeScreenshot('03_deleted_restored');
    debugPrint('[#19] leave detail -> post deleted -> restored');

    // when: 연결을 끊고 다른 글의 하트를 누른다.
    await connection.cut();
    await showOnScreen(tester, 'like-fixture-45');
    await tester.tap(find.byKey(const ValueKey('like-fixture-45')));
    await settle(tester);

    // then: 되돌아가지 않고 누른 상태로 기다린다.
    expect(_heart('fixture-45', Icons.favorite), findsOneWidget);
    expect(_count('fixture-45', '1'), findsOneWidget);
    await binding.takeScreenshot('04_offline_waiting');

    // when: 서버 규칙이 쓰기를 거부하게 바뀐 뒤 연결이 돌아온다.
    await denyEmulatorWrites();
    await connection.restore();
    await waitFor(tester, find.text(_rejected));

    // then: 누르기 전 상태와 개수로 돌아가 알리고, 서버 기록과 화면이 같다.
    expect(find.text(_rejected), findsOneWidget);
    expect(_heart('fixture-45', Icons.favorite_border), findsOneWidget);
    expect(_count('fixture-45', '0'), findsOneWidget);
    expect(_likeCountOf(await emulatorDocument('posts/fixture-45')), 0);
    expect(
      await emulatorDocument('posts/fixture-45/likes/${reader.author.id}'),
      isNull,
    );
    await binding.takeScreenshot('05_rejected_restored');
    debugPrint('[#19] rules deny resend -> restored with notice');
  }, timeout: const Timeout(Duration(minutes: 3)));
}

// disableNetwork는 읽기만 막고 좋아요 트랜잭션은 그대로 서버에 보낸다. 끊긴 동안에는
// Firestore 저장소가 연결 없음에서 던지는 OfflineException을 대신 던진다.
class _SwitchableLikeRepository implements LikeRepository {
  _SwitchableLikeRepository(this._server);

  final LikeRepository _server;
  bool offline = false;

  @override
  Future<LikeState?> setLike(String postId, {required bool liked}) async {
    if (offline) throw const OfflineException();
    return _server.setLike(postId, liked: liked);
  }
}

class _Connection {
  _Connection(this._firestore, this._likes);

  final FirebaseFirestore _firestore;
  final _SwitchableLikeRepository _likes;

  Future<void> cut() async {
    _likes.offline = true;
    await _firestore.disableNetwork();
  }

  Future<void> restore() async {
    _likes.offline = false;
    await _firestore.enableNetwork();
  }
}

Finder _heart(String postId, IconData icon) => find.descendant(
  of: find.byKey(ValueKey('like-$postId')),
  matching: find.byIcon(icon),
);

Finder _count(String postId, String count) => find.descendant(
  of: find.byKey(ValueKey('like-$postId')),
  matching: find.text(count),
);

int _likeCountOf(Map<String, Object?>? document) {
  final fields = document!['fields']! as Map<String, Object?>;
  final likeCount = fields['likeCount']! as Map<String, Object?>;
  return int.parse(likeCount['integerValue']! as String);
}
