import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:minifeed/main.dart';
import 'package:minifeed/models/author.dart';
import 'package:minifeed/models/comment.dart';
import 'package:minifeed/models/post.dart';
import 'package:minifeed/repository/offline_exception.dart';
import 'package:minifeed/repository/repository_scope.dart';
import 'package:minifeed/screens/detail_screen.dart';
import 'package:minifeed/viewmodels/comment_scope.dart';
import 'package:minifeed/viewmodels/comment_view_model.dart';
import 'package:minifeed/viewmodels/write_view_model.dart';
import 'package:minifeed/widgets/offline_banner.dart';

import '../helpers/test_app.dart';

void main() {
  testWidgets('게시글 ID로 열면 같은 글의 작성자·상대 시간·본문·개수와 댓글이 보인다', (tester) async {
    // when
    await _openDetail(tester);

    // then: 게시글
    expect(find.text('졸'), findsOneWidget); // 아바타 첫 글자
    expect(find.text('졸린 판다'), findsOneWidget);
    expect(find.text('12분 전'), findsOneWidget);
    expect(find.text('테스트 본문'), findsOneWidget);
    expect(find.text('3'), findsOneWidget); // 좋아요 수

    // then: 댓글
    expect(find.text('댓글 1'), findsOneWidget);
    expect(find.text('낮'), findsOneWidget);
    expect(find.text('낮잠 자는 물개'), findsOneWidget);
    expect(find.text('10분 전'), findsOneWidget);
    expect(find.text('테스트 댓글'), findsOneWidget);
  });

  testWidgets('댓글이 없는 게시글의 상세를 열면 본문과 댓글 0이 표시된다', (tester) async {
    // when
    await _openDetail(tester, hasComments: false);

    // then
    expect(find.text('테스트 본문'), findsOneWidget);
    expect(find.text('댓글 0'), findsOneWidget);
    expect(find.text('테스트 댓글'), findsNothing);
  });

  testWidgets('상세에서 본문을 눌러도 다른 화면이 열리지 않는다', (tester) async {
    // given
    await _openDetail(tester);

    // when
    await tester.tap(find.text('테스트 본문'));
    await tester.pumpAndSettle();

    // then
    expect(find.byType(DetailScreen), findsOneWidget);
    expect(tester.testTextInput.isVisible, isFalse);
  });

  testWidgets('카드 본문으로 열면 댓글 입력창에 포커스가 가지 않는다', (tester) async {
    // when
    await _openDetail(tester);

    // then
    expect(_commentField(tester).focusNode!.hasFocus, isFalse);
    expect(tester.testTextInput.isVisible, isFalse);
  });

  testWidgets('댓글 아이콘으로 열면 댓글 입력창에 포커스가 가고 키보드가 열린다', (tester) async {
    // when
    await _openDetail(tester, focusComment: true);

    // then
    expect(_commentField(tester).focusNode!.hasFocus, isTrue);
    expect(tester.testTextInput.isVisible, isTrue);
  });

  testWidgets('키보드만 내린 뒤 댓글 버튼을 누르면 키보드가 다시 열린다', (tester) async {
    // given: 댓글 아이콘으로 열고 Android 뒤로가기로 키보드만 내린 상태
    await _openDetail(tester, focusComment: true);
    await SystemChannels.textInput.invokeMethod<void>('TextInput.hide');
    expect(tester.testTextInput.isVisible, isFalse);

    // when
    await tester.tap(find.byIcon(Icons.chat_bubble_outline));
    await tester.pump();

    // then
    expect(tester.testTextInput.isVisible, isTrue);
  });

  testWidgets('없는 게시글 ID로 열면 안내 문구만 보인다', (tester) async {
    // when
    await _openDetail(tester, postId: 'post-none');

    // then
    expect(find.text('삭제되었거나 없는 게시글이에요.'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('댓글을 공백만 입력하면 전송 버튼이 꺼져 있다', (tester) async {
    // given
    await _openDetail(tester);

    // when
    await tester.enterText(find.byType(TextField), '   ');
    await tester.pump();

    // then
    expect(_sendButton(tester).onPressed, isNull);
  });

  testWidgets('댓글에 글자를 입력하면 전송 버튼이 켜진다', (tester) async {
    // given
    await _openDetail(tester);

    // when
    await tester.enterText(find.byType(TextField), '안녕');
    await tester.pump();

    // then
    expect(_sendButton(tester).onPressed, isNotNull);
  });

  testWidgets('201자를 입력하면 그대로 남고 전송 버튼만 꺼진다', (tester) async {
    // given
    await _openDetail(tester);

    // when
    await tester.enterText(find.byType(TextField), '가' * 201);
    await tester.pump();
    final textAt201 = _commentField(tester).controller!.text;
    final sendAt201 = _sendButton(tester).onPressed;
    await tester.enterText(find.byType(TextField), '가' * 200);
    await tester.pump();

    // then: 201자는 잘리지 않고 보낼 수 없으며, 200자는 보낼 수 있다.
    expect(textAt201, hasLength(201));
    expect(sendAt201, isNull);
    expect(_sendButton(tester).onPressed, isNotNull);
  });

  testWidgets('댓글을 보내면 입력이 비고 목록 끝에 붙으며 댓글 수가 서버 값으로 바뀐다', (tester) async {
    // given
    await _openDetail(tester);

    // when
    await _send(tester, '  새로 쓴 댓글  ');
    await tester.pumpAndSettle();

    // then: 앞뒤 공백을 지워 저장하고, 오래된 댓글 아래에 보인다.
    expect(_commentField(tester).controller!.text, isEmpty);
    expect(find.text('댓글 2'), findsOneWidget);
    expect(find.text('2'), findsOneWidget); // 글 카드의 댓글 수
    expect(
      tester.getTopLeft(find.text('새로 쓴 댓글')).dy,
      greaterThan(tester.getTopLeft(find.text('테스트 댓글')).dy),
    );
  });

  testWidgets('보내는 동안 입력이 고정되고 전송 버튼이 꺼져 한 번만 등록된다', (tester) async {
    // given
    final comments = FakeCommentRepository()..blockAddUntil = Completer<void>();
    await _openDetail(tester, comments: comments);

    // when: 응답을 기다리는 동안 다시 누른다.
    await _send(tester, '한 번만');
    await tester.tap(find.byIcon(Icons.send));
    await tester.pump();

    // then
    expect(_commentField(tester).readOnly, isTrue);
    expect(_sendButton(tester).onPressed, isNull);
    expect(comments.addRequestIds, hasLength(1));

    // when: 응답이 온다.
    comments.blockAddUntil!.complete();
    await tester.pumpAndSettle();

    // then
    expect(find.text('한 번만'), findsOneWidget);
    expect(_commentField(tester).controller!.text, isEmpty);
    expect(_commentField(tester).readOnly, isFalse);
  });

  testWidgets('등록에 실패하면 입력이 남고 다시 시도하면 같은 요청으로 한 번만 등록된다', (tester) async {
    // given
    final comments = FakeCommentRepository()..addError = StateError('권한 거부');
    await _openDetail(tester, comments: comments);

    // when
    await _send(tester, '다시 보낼 댓글');
    await tester.pumpAndSettle();

    // then
    expect(find.text('댓글을 등록하지 못했어요. 입력한 내용은 그대로 있어요.'), findsOneWidget);
    expect(_commentField(tester).controller!.text, '다시 보낼 댓글');

    // when
    comments.addError = null;
    await tester.tap(find.text('다시 시도'));
    await tester.pumpAndSettle();

    // then
    expect(comments.addRequestIds, hasLength(2));
    expect(comments.addRequestIds.toSet(), hasLength(1));
    expect(find.text('다시 보낼 댓글'), findsOneWidget); // 목록에만 남고 입력은 비었다
    expect(_commentField(tester).controller!.text, isEmpty);
  });

  testWidgets('보낼 때 연결이 끊겨 있으면 오프라인 화면으로 바뀌어 입력이 막히고 쓴 내용은 남는다', (tester) async {
    // given: 연결된 상태에서 쓴 뒤 연결이 끊긴다.
    final comments = _OfflineCommentRepository();
    await _openDetail(tester, comments: comments);
    await tester.enterText(find.byType(TextField), '끊긴 뒤 보낸 댓글');
    await tester.pump();
    comments
      ..offline = true
      ..addError = const OfflineException();

    // when
    await tester.tap(find.byIcon(Icons.send));
    await tester.pumpAndSettle();

    // then
    expect(find.text('오프라인이에요. 저장된 글만 보여주고 있어요.'), findsOneWidget);
    expect(_commentField(tester).enabled, isFalse);
    expect(_commentField(tester).controller!.text, '끊긴 뒤 보낸 댓글');
  });

  testWidgets('상세에서 댓글을 등록하고 돌아오면 피드 카드의 댓글 수가 바뀌어 있다', (tester) async {
    // given
    final posts = FakePostRepository()..posts.add(_testPost(commentCount: 0));
    await _openApp(tester, posts: posts, comments: FakeCommentRepository());
    await tester.tap(find.byKey(const ValueKey('comments-$_postId')));
    await tester.pumpAndSettle();

    // when
    await _send(tester, '피드에도 보일 댓글');
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();

    // then
    final count = find.descendant(
      of: find.byKey(const ValueKey('comments-$_postId')),
      matching: find.text('1'),
    );
    expect(count, findsOneWidget);
  });

  testWidgets('보내는 중 상세를 나갔다 다시 열면 입력이 고정돼 있고 응답이 오면 댓글이 한 번만 보인다', (tester) async {
    // given
    final posts = FakePostRepository()..posts.add(_testPost(commentCount: 0));
    final comments = FakeCommentRepository()..blockAddUntil = Completer<void>();
    await _openApp(tester, posts: posts, comments: comments);
    await tester.tap(find.byKey(const ValueKey('comments-$_postId')));
    await tester.pumpAndSettle();
    await _send(tester, '나갔다 와도 한 번');

    // when: 응답 전에 나갔다가 다시 연다.
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('comments-$_postId')));
    await tester.pumpAndSettle();

    // then: 앞 요청을 기다리는 중이라 새 화면에서도 보낼 수 없고, 보낸 내용이 보인다.
    expect(_commentField(tester).controller!.text, '나갔다 와도 한 번');
    expect(_commentField(tester).readOnly, isTrue);
    expect(_sendButton(tester).onPressed, isNull);

    // when: 앞 요청이 저장된다.
    comments.blockAddUntil!.complete();
    await tester.pumpAndSettle();

    // then
    expect(find.text('나갔다 와도 한 번'), findsOneWidget);
    expect(find.text('댓글 1'), findsOneWidget);
    expect(comments.addRequestIds, hasLength(1));
  });

  testWidgets('나가 있는 사이 등록에 실패하면 다시 열었을 때 입력이 되살아나 같은 요청으로 다시 보낸다', (tester) async {
    // given: 보내는 중에 상세를 나갔고, 그사이 등록에 실패했다.
    final posts = FakePostRepository()..posts.add(_testPost(commentCount: 0));
    final comments = FakeCommentRepository()
      ..blockAddUntil = Completer<void>()
      ..addError = StateError('권한 거부');
    await _openApp(tester, posts: posts, comments: comments);
    await tester.tap(find.byKey(const ValueKey('comments-$_postId')));
    await tester.pumpAndSettle();
    await _send(tester, '나가 있는 사이 실패');
    await tester.pageBack();
    await tester.pumpAndSettle();
    comments.blockAddUntil!.complete();
    await tester.pumpAndSettle();

    // when: 다시 열어 되살아난 내용을 보낸다.
    await tester.tap(find.byKey(const ValueKey('comments-$_postId')));
    await tester.pumpAndSettle();
    expect(_commentField(tester).controller!.text, '나가 있는 사이 실패');
    comments.addError = null;
    await tester.tap(find.byIcon(Icons.send));
    await tester.pumpAndSettle();

    // then
    expect(comments.addRequestIds, hasLength(2));
    expect(comments.addRequestIds.toSet(), hasLength(1));
    expect(find.text('댓글 1'), findsOneWidget);
  });

  testWidgets('10초 안에 답이 없으면 늦다고 안내하고, 나갔다 와서 같은 내용을 보내도 한 번만 등록된다', (tester) async {
    // given: 10초가 지나도록 답이 없다.
    final posts = FakePostRepository()..posts.add(_testPost(commentCount: 0));
    final comments = FakeCommentRepository()..blockAddUntil = Completer<void>();
    await _openApp(tester, posts: posts, comments: comments);
    await tester.tap(find.byKey(const ValueKey('comments-$_postId')));
    await tester.pumpAndSettle();
    await _send(tester, '늦게 간 댓글');
    await tester.pump(const Duration(seconds: 10));
    await tester.pump();
    expect(
      find.text('응답이 늦어요. 입력한 내용은 그대로 있고, 요청한 댓글은 나중에 등록될 수 있어요.'),
      findsOneWidget,
    );
    expect(_commentField(tester).controller!.text, '늦게 간 댓글');
    expect(_commentField(tester).readOnly, isFalse);
    await tester.pageBack();
    await tester.pumpAndSettle();

    // when: 다시 열어 같은 내용을 보내고, 두 요청이 모두 끝난다.
    await tester.tap(find.byKey(const ValueKey('comments-$_postId')));
    await tester.pumpAndSettle();
    await _send(tester, '늦게 간 댓글');
    comments.blockAddUntil!.complete();
    await tester.pumpAndSettle();

    // then
    expect(comments.addRequestIds, hasLength(2));
    expect(comments.addRequestIds.toSet(), hasLength(1));
    expect(find.text('늦게 간 댓글'), findsOneWidget); // 목록에만 남고 입력은 비었다
    expect(find.text('댓글 1'), findsOneWidget);
  });

  testWidgets('10초 뒤 앞 댓글이 늦게 등록되면 안내가 닫히고 새로 쓴 초안은 보내지 않는다', (tester) async {
    // given: 앞 댓글이 10초 넘게 걸려 응답 없음 안내가 떠 있고, 새 초안을 쓰고 있다.
    final posts = FakePostRepository()..posts.add(_testPost(commentCount: 0));
    final comments = FakeCommentRepository()..blockAddUntil = Completer<void>();
    await _openApp(tester, posts: posts, comments: comments);
    await tester.tap(find.byKey(const ValueKey('comments-$_postId')));
    await tester.pumpAndSettle();
    await _send(tester, '앞 댓글');
    await tester.pump(const Duration(seconds: 10));
    await tester.pump();
    await tester.enterText(find.byType(TextField), '새 초안');
    await tester.pump();

    // when
    comments.blockAddUntil!.complete();
    await tester.pumpAndSettle();

    // then
    expect(find.text('다시 시도'), findsNothing);
    expect(find.text('앞 댓글'), findsOneWidget);
    expect(_commentField(tester).controller!.text, '새 초안');
    expect(comments.addRequestIds, hasLength(1));
  });

  testWidgets('실패 안내 뒤 입력을 고치고 다시 시도를 누르면 고친 내용을 보내지 않는다', (tester) async {
    // given
    final posts = FakePostRepository()..posts.add(_testPost(commentCount: 0));
    final comments = FakeCommentRepository()..addError = StateError('권한 거부');
    await _openApp(tester, posts: posts, comments: comments);
    await tester.tap(find.byKey(const ValueKey('comments-$_postId')));
    await tester.pumpAndSettle();
    await _send(tester, '실패한 댓글');
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '고친 댓글');
    await tester.pump();

    // when
    comments.addError = null;
    await tester.tap(find.text('다시 시도'));
    await tester.pumpAndSettle();

    // then
    expect(comments.addRequestIds, hasLength(1));
    expect(_commentField(tester).controller!.text, '고친 댓글');
    expect(find.text('댓글 0'), findsOneWidget);
  });

  testWidgets('10초가 지난 뒤 연결이 없다는 응답이 오면 오프라인 화면으로 바뀌어 입력이 막힌다', (tester) async {
    // given
    final comments = _OfflineCommentRepository()
      ..blockAddUntil = Completer<void>()
      ..addError = const OfflineException();
    await _openDetail(tester, comments: comments);
    await _send(tester, '늦게 끊긴 댓글');
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
    expect(_commentField(tester).enabled, isTrue);

    // when
    comments.offline = true;
    comments.blockAddUntil!.complete();
    await tester.pumpAndSettle();

    // then
    expect(find.text('오프라인이에요. 저장된 글만 보여주고 있어요.'), findsOneWidget);
    expect(_commentField(tester).enabled, isFalse);
    expect(_commentField(tester).controller!.text, '늦게 끊긴 댓글');
    comments.offline = false;
    await tester.pump(offlineRetryInterval);
    await tester.pumpAndSettle();
  });

  testWidgets('보내는 사이 상세가 오프라인으로 바뀌어도 저장되면 입력이 비고 개수가 바뀌며 연결되면 목록에 보인다', (tester) async {
    // given: 초안을 써서 연결 확인이 예약된 채로 보내고, 응답 전에 연결이 끊긴다.
    final comments = _OfflineCommentRepository()
      ..blockAddUntil = Completer<void>();
    await _openDetail(tester, comments: comments);
    await _send(tester, '끊긴 사이 저장된 댓글');
    comments.offline = true;
    await tester.pump(offlineRetryInterval);
    await tester.pumpAndSettle();
    expect(find.text('오프라인이에요. 저장된 글만 보여주고 있어요.'), findsOneWidget);

    // when: 보낸 댓글은 저장됐다.
    comments.blockAddUntil!.complete();
    await tester.pumpAndSettle();

    // then
    expect(_commentField(tester).controller!.text, isEmpty);
    expect(find.text('댓글 2'), findsOneWidget);

    // when: 연결되어 다시 읽는다.
    comments.offline = false;
    await tester.pump(offlineRetryInterval);
    await tester.pumpAndSettle();

    // then
    expect(find.text('끊긴 사이 저장된 댓글'), findsOneWidget);
    expect(find.text('댓글 2'), findsOneWidget);
  });

  testWidgets('본문으로 다시 여는 사이 다른 사용자의 첫 댓글이 등록되면 바로 카드·제목·목록이 1개로 맞는다', (tester) async {
    // given: 댓글 없는 글을 한 번 열었다 닫은 뒤, 다음 상세 조회의 두 읽기 사이에 B가 첫 댓글을 쓴다
    final posts = FakePostRepository()..posts.add(_testPost(commentCount: 0));
    final comments = _RacingCommentRepository(posts);
    await _openApp(tester, posts: posts, comments: comments);
    await _openAndLeave(tester, find.text('테스트 본문'));
    comments.afterRead[comments.reads + 1] = () =>
        comments.addFromOther('B가 쓴 첫 댓글');

    // when
    await tester.tap(find.text('테스트 본문'));
    await tester.pumpAndSettle();

    // then: 나갔다 오거나 입력하지 않아도 세 곳이 같은 수를 보여준다
    expect(_detailCardCount('1'), findsOneWidget);
    expect(find.text('댓글 1'), findsOneWidget);
    expect(find.text('B가 쓴 첫 댓글'), findsOneWidget);
  });

  testWidgets('댓글 아이콘으로 다시 여는 사이 다른 사용자의 첫 댓글이 등록되면 바로 카드·제목·목록이 1개로 맞는다', (tester) async {
    // given
    final posts = FakePostRepository()..posts.add(_testPost(commentCount: 0));
    final comments = _RacingCommentRepository(posts);
    await _openApp(tester, posts: posts, comments: comments);
    await _openAndLeave(
      tester,
      find.byKey(const ValueKey('comments-$_postId')),
    );
    comments.afterRead[comments.reads + 1] = () =>
        comments.addFromOther('B가 쓴 첫 댓글');

    // when
    await tester.tap(find.byKey(const ValueKey('comments-$_postId')));
    await tester.pumpAndSettle();

    // then
    expect(_detailCardCount('1'), findsOneWidget);
    expect(find.text('댓글 1'), findsOneWidget);
    expect(find.text('B가 쓴 첫 댓글'), findsOneWidget);
  });

  testWidgets('다시 여는 사이 다른 사용자가 댓글을 쓰지 않으면 카드와 목록이 0개로 남고 한 번만 읽는다', (tester) async {
    // given
    final posts = FakePostRepository()..posts.add(_testPost(commentCount: 0));
    final comments = _RacingCommentRepository(posts);
    await _openApp(tester, posts: posts, comments: comments);
    await _openAndLeave(tester, find.text('테스트 본문'));
    final reads = comments.reads;

    // when
    await tester.tap(find.text('테스트 본문'));
    await tester.pumpAndSettle();

    // then
    expect(_detailCardCount('0'), findsOneWidget);
    expect(find.text('댓글 0'), findsOneWidget);
    expect(comments.reads, reads + 1);
  });

  testWidgets('목록을 다시 읽는 사이 댓글이 또 등록되면 카드 수를 다시 읽은 목록에 맞춘다', (tester) async {
    // given: 첫 읽기 뒤 첫 댓글, 다시 읽기 직전에 두 번째 댓글이 등록된다
    final posts = FakePostRepository()..posts.add(_testPost(commentCount: 0));
    final comments = _RacingCommentRepository(posts);
    await _openApp(tester, posts: posts, comments: comments);
    final next = comments.reads + 1;
    comments.afterRead[next] = () => comments.addFromOther('B가 쓴 첫 댓글');
    comments.beforeRead[next + 1] = () =>
        comments.addFromOther('B가 쓴 두 번째 댓글');

    // when
    await tester.tap(find.text('테스트 본문'));
    await tester.pumpAndSettle();

    // then
    expect(_detailCardCount('2'), findsOneWidget);
    expect(find.text('댓글 2'), findsOneWidget);
    expect(find.text('B가 쓴 첫 댓글'), findsOneWidget);
    expect(find.text('B가 쓴 두 번째 댓글'), findsOneWidget);
  });

  testWidgets('읽을 때마다 댓글이 늘어도 목록은 한 번만 다시 읽고 더 읽지 않는다', (tester) async {
    // given: 목록을 읽을 때마다 직후에 댓글이 하나씩 더 등록된다
    final posts = FakePostRepository()..posts.add(_testPost(commentCount: 0));
    final comments = _RacingCommentRepository(posts)
      ..addAfterEveryRead = true;
    await _openApp(tester, posts: posts, comments: comments);
    final reads = comments.reads;

    // when
    await tester.tap(find.text('테스트 본문'));
    await tester.pumpAndSettle();
    await tester.pump(offlineRetryInterval * 2);
    await tester.pumpAndSettle();

    // then: 조회 한 번에 처음 읽기와 다시 읽기 두 번만 하고, 보이는 수는 서로 맞는다
    expect(comments.reads, reads + 2);
    expect(_detailCardCount('1'), findsOneWidget);
    expect(find.text('댓글 1'), findsOneWidget);
  });

  testWidgets('목록을 다시 읽다 실패하면 처음 읽은 화면을 그대로 두고 더 읽지 않는다', (tester) async {
    // given: 첫 읽기 뒤 첫 댓글이 등록되고, 다시 읽기는 실패한다
    final posts = FakePostRepository()..posts.add(_testPost(commentCount: 0));
    final comments = _RacingCommentRepository(posts);
    await _openApp(tester, posts: posts, comments: comments);
    final next = comments.reads + 1;
    comments.afterRead[next] = () => comments.addFromOther('B가 쓴 첫 댓글');
    comments.failRead[next + 1] = const OfflineException();

    // when
    await tester.tap(find.text('테스트 본문'));
    await tester.pumpAndSettle();
    await tester.pump(offlineRetryInterval * 2);
    await tester.pumpAndSettle();

    // then: 오류 화면이나 오프라인 화면으로 바꾸지 않고 본문과 입력을 유지한다
    expect(comments.reads, next + 1);
    expect(find.text('테스트 본문'), findsOneWidget);
    expect(find.text('게시글을 불러오지 못했어요.'), findsNothing);
    expect(find.byType(OfflineBanner), findsNothing);
    expect(_commentField(tester).enabled, isTrue);
    expect(_detailCardCount('0'), findsOneWidget);
    expect(find.text('댓글 0'), findsOneWidget);

    // 다음 상세 조회가 성공하면 카드와 목록 모두 서버에서 읽은 첫 댓글을 반영한다.
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('테스트 본문'));
    await tester.pumpAndSettle();
    expect(_detailCardCount('1'), findsOneWidget);
    expect(find.text('댓글 1'), findsOneWidget);
    expect(find.text('B가 쓴 첫 댓글'), findsOneWidget);
  });
}

// 상세를 열었다가 피드로 돌아온다.
Future<void> _openAndLeave(WidgetTester tester, Finder entry) async {
  await tester.tap(entry);
  await tester.pumpAndSettle();
  expect(find.text('댓글 0'), findsOneWidget);
  await tester.pageBack();
  await tester.pumpAndSettle();
}

// 상세 화면 카드의 댓글 수. 피드 화면은 상세 뒤에 가려져 찾지 않는다.
Finder _detailCardCount(String count) => find.descendant(
  of: find.byKey(const ValueKey('comments-$_postId')),
  matching: find.text(count),
);

// 상세 조회의 댓글 목록 읽기 앞뒤에 다른 사용자의 등록을 끼워 넣는다. 등록하면
// Firestore처럼 댓글과 글의 commentCount가 함께 바뀐다.
class _RacingCommentRepository extends FakeCommentRepository {
  _RacingCommentRepository(this._posts);

  final FakePostRepository _posts;
  int reads = 0;
  bool addAfterEveryRead = false;

  /// 해당 순번의 읽기가 목록을 만들기 전·후에 실행한다.
  final Map<int, void Function()> beforeRead = {};
  final Map<int, void Function()> afterRead = {};

  /// 해당 순번의 읽기를 이 오류로 실패시킨다.
  final Map<int, Exception> failRead = {};

  @override
  Future<List<Comment>> getComments(String postId) async {
    final number = ++reads;
    beforeRead.remove(number)?.call();
    final error = failRead.remove(number);
    if (error != null) throw error;
    final read = await super.getComments(postId);
    afterRead.remove(number)?.call();
    if (addAfterEveryRead) addFromOther('B가 쓴 댓글 $number');
    return read;
  }

  void addFromOther(String body) {
    comments.add(
      Comment(
        id: 'other-${comments.length + 1}',
        postId: _postId,
        author: const Author(id: 'user-2', nickName: '낮잠 자는 물개', colorIndex: 3),
        body: body,
        createdAt: DateTime.now(),
      ),
    );
    final index = _posts.posts.indexWhere((post) => post.id == _postId);
    final count = comments.where((c) => c.postId == _postId).length;
    _posts.posts[index] = _posts.posts[index].withCommentCount(count);
  }
}

const _postId = 'post-1';

// 댓글 목록 조회만 연결 끊김을 흉내 낸다. 등록 실패는 FakeCommentRepository.addError로 정한다.
class _OfflineCommentRepository extends FakeCommentRepository {
  bool offline = false;

  @override
  Future<List<Comment>> getComments(String postId) async {
    if (offline) throw const OfflineException();
    return super.getComments(postId);
  }
}

Post _testPost({required int commentCount}) => Post(
  id: _postId,
  author: const Author(id: 'user-1', nickName: '졸린 판다', colorIndex: 2),
  body: '테스트 본문',
  createdAt: DateTime.now().subtract(const Duration(minutes: 12)),
  likeCount: 3,
  commentCount: commentCount,
  likedByMe: false,
);

Future<FakeCommentRepository> _openDetail(
  WidgetTester tester, {
  String postId = _postId,
  bool focusComment = false,
  bool hasComments = true,
  FakeCommentRepository? comments,
}) async {
  final now = DateTime.now();
  final postRepository = FakePostRepository()
    ..posts.add(_testPost(commentCount: hasComments ? 1 : 0));
  final commentRepository = comments ?? FakeCommentRepository();
  if (hasComments) {
    commentRepository.comments.add(
      Comment(
        id: 'comment-1',
        postId: _postId,
        author: const Author(id: 'user-2', nickName: '낮잠 자는 물개', colorIndex: 3),
        body: '테스트 댓글',
        createdAt: now.subtract(const Duration(minutes: 10)),
      ),
    );
  }

  await tester.pumpWidget(
    RepositoryScope(
      postRepository: postRepository,
      commentRepository: commentRepository,
      child: CommentScope(
        viewModel: CommentViewModelImpl(
          repository: commentRepository,
          author: postRepository.currentUser,
        ),
        child: MaterialApp(
          home: DetailScreen(postId: postId, focusComment: focusComment),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return commentRepository;
}

// main.dart처럼 저장소와 댓글 뷰모델을 세션 하나로 묶어 피드부터 연다.
Future<void> _openApp(
  WidgetTester tester, {
  required FakePostRepository posts,
  required FakeCommentRepository comments,
}) async {
  await tester.pumpWidget(
    RepositoryScope(
      postRepository: posts,
      commentRepository: comments,
      child: CommentScope(
        viewModel: CommentViewModelImpl(
          repository: comments,
          author: posts.currentUser,
        ),
        child: MyApp(
          createWriteViewModel: () => WriteViewModelImpl(repository: posts),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _send(WidgetTester tester, String body) async {
  await tester.enterText(find.byType(TextField), body);
  await tester.pump();
  await tester.tap(find.byIcon(Icons.send));
  await tester.pump();
}

TextField _commentField(WidgetTester tester) =>
    tester.widget<TextField>(find.byType(TextField));

IconButton _sendButton(WidgetTester tester) =>
    tester.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.send));
