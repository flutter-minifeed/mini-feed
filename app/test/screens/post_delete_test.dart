import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minifeed/main.dart';
import 'package:minifeed/models/author.dart';
import 'package:minifeed/models/comment.dart';
import 'package:minifeed/models/post.dart';
import 'package:minifeed/models/report_reason.dart';
import 'package:minifeed/repository/comment/comment_repository.dart';
import 'package:minifeed/repository/report/report_repository.dart';
import 'package:minifeed/repository/repository_scope.dart';
import 'package:minifeed/screens/detail_screen.dart';
import 'package:minifeed/viewmodels/comment_scope.dart';
import 'package:minifeed/viewmodels/comment_view_model.dart';
import 'package:minifeed/viewmodels/write_view_model.dart';

import '../helpers/test_app.dart';

void main() {
  testWidgets('삭제 확인창 바깥을 누르면 글을 그대로 둔다', (tester) async {
    // given
    final repo = await _openFeed(tester);
    await _confirmScreen(tester);

    // when
    await tester.tapAt(const Offset(8, 8));
    await tester.pumpAndSettle();

    // then
    expect(find.byType(AlertDialog), findsNothing);
    expect(repo.calls, 0);
    expect(find.text('글 0'), findsOneWidget);
  });

  testWidgets('댓글 상세를 여는 중 글이 삭제되면 안내 후 카드를 제거한다', (tester) async {
    // given
    final comments = _DelayedComments();
    final repo = await _openFeed(
      tester,
      own: false,
      commentRepository: comments,
    );
    await tester.tap(find.byKey(const ValueKey('comments-p0')));
    await tester.pump();
    expect(comments.requestedId, 'p0');

    // when
    repo.posts.clear();
    comments.result.complete([]);
    await tester.pumpAndSettle();

    // then
    expect(find.text('삭제된 글이에요'), findsOneWidget);
    await tester.tapAt(const Offset(8, 8));
    await tester.pumpAndSettle();
    expect(find.byType(DetailScreen), findsNothing);
    expect(find.text('글 0'), findsNothing);
  });

  testWidgets('내 글 삭제를 취소하면 서버 요청 없이 글이 남는다', (tester) async {
    // given
    final repo = await _openFeed(tester);
    await _confirmScreen(tester);

    // when
    await tester.tap(find.text('취소'));
    await tester.pumpAndSettle();

    // then
    expect(repo.calls, 0);
    expect(find.text('글 0'), findsOneWidget);
  });

  testWidgets('피드 중간에서 삭제하면 해당 카드만 사라지고 위치가 유지된다', (tester) async {
    // given
    final repo = await _openFeed(tester, count: 30);
    final list = tester.widget<ListView>(find.byType(ListView)).controller!;
    list.jumpTo(900);
    await tester.pumpAndSettle();
    final menu = find.byTooltip('더보기').hitTestable().at(1);
    final offset = list.offset;
    final count = repo.posts.length;

    // when
    await _confirmScreen(tester, menu: menu);
    await tester.tap(find.text('삭제'));
    await tester.pumpAndSettle();

    // then
    expect(repo.posts.length, count - 1);
    expect(find.byKey(ValueKey(repo.deletedId)), findsNothing);
    expect(list.offset, offset);
  });

  testWidgets('삭제 거부 후 재시도가 가능하고 연속 탭은 한 번만 전송한다', (tester) async {
    // given
    final repo = await _openFeed(tester);
    repo.pending = Completer<bool>();
    await tester.tap(find.text('글 0'));
    await tester.pumpAndSettle();
    await _confirmScreen(tester);

    // when
    await tester.tap(find.text('삭제'));
    await tester.tap(find.text('삭제'));
    await tester.pump();
    expect(repo.calls, 1);
    await tester.tapAt(const Offset(8, 8));
    await tester.pumpAndSettle();
    expect(find.text('삭제 중…'), findsOneWidget);
    repo.pending!.completeError(StateError('거부'));
    await tester.pumpAndSettle();

    // then
    expect(find.textContaining('글을 삭제하지 못했어요'), findsOneWidget);
    expect(repo.posts, hasLength(1));
    repo.pending = null;
    await tester.tap(find.text('삭제'));
    await tester.pumpAndSettle();
    expect(repo.calls, 2);
    expect(find.byType(DetailScreen), findsNothing);
    expect(find.text('아직 게시글이 없습니다.'), findsOneWidget);
  });

  testWidgets('타인 글의 더보기에는 신고만 표시한다', (tester) async {
    // given
    await _openFeed(tester, own: false);

    // when
    await tester.tap(find.byTooltip('더보기'));
    await tester.pumpAndSettle();

    // then
    expect(find.text('내 글 삭제'), findsNothing);
    expect(find.text('이 글 신고하기'), findsOneWidget);
  });

  testWidgets('삭제된 타인 글에서 댓글 전송 시 안내를 확인하면 피드로 복귀한다', (tester) async {
    // given
    final repo = await _openFeed(tester, own: false);
    await tester.tap(find.text('글 0'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('더보기'));
    await tester.pumpAndSettle();
    expect(find.text('내 글 삭제'), findsNothing);
    expect(find.text('이 글 신고하기'), findsOneWidget);
    await tester.tap(find.text('이 글 신고하기'));
    await tester.pumpAndSettle();
    repo.posts.clear();

    // when
    await tester.enterText(find.byType(TextField), '댓글');
    await tester.pump();
    await tester.tap(find.byTooltip('댓글 보내기'));
    await tester.pumpAndSettle();

    // then
    expect(find.text('삭제된 글이에요'), findsOneWidget);
    await tester.tap(find.text('확인'));
    await tester.pumpAndSettle();
    expect(find.byType(DetailScreen), findsNothing);
    expect(find.text('글 0'), findsNothing);
  });

  testWidgets('댓글 응답을 기다리는 동안 더보기를 열어 둔 사이 글이 삭제되면 메뉴를 닫을 때 안내 후 피드로 복귀한다', (tester) async {
    // given
    final repo = _DeleteRepository();
    final comments = _HeldComments(repo);
    await _openFeed(
      tester,
      own: false,
      posts: repo,
      commentRepository: comments,
    );
    await _sendHeldComment(tester);
    await tester.tap(find.byTooltip('더보기'));
    await tester.pumpAndSettle();
    expect(find.text('이 글 신고하기'), findsOneWidget);

    // when
    repo.posts.clear();
    comments.release.complete();
    await tester.pumpAndSettle();
    expect(find.text('삭제된 글이에요'), findsNothing);
    await tester.tapAt(const Offset(8, 8));
    await tester.pumpAndSettle();

    // then
    expect(find.text('이 글 신고하기'), findsNothing);
    expect(find.text('삭제된 글이에요'), findsOneWidget);
    await tester.tap(find.text('확인'));
    await tester.pumpAndSettle();
    expect(find.byType(DetailScreen), findsNothing);
    expect(find.text('글 0'), findsNothing);
    expect(find.text('삭제된 글이에요'), findsNothing);
  });

  testWidgets('댓글 응답을 기다리는 동안 더보기를 열었다 닫아도 글이 남아 있으면 상세에 머문다', (tester) async {
    // given
    final repo = _DeleteRepository();
    final comments = _HeldComments(repo);
    await _openFeed(
      tester,
      own: false,
      posts: repo,
      commentRepository: comments,
    );
    await _sendHeldComment(tester);
    await tester.tap(find.byTooltip('더보기'));
    await tester.pumpAndSettle();

    // when
    comments.release.complete();
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(8, 8));
    await tester.pumpAndSettle();

    // then
    expect(find.text('삭제된 글이에요'), findsNothing);
    expect(find.byType(DetailScreen), findsOneWidget);
    expect(find.text('댓글 1'), findsOneWidget);
  });

  testWidgets('댓글 응답을 기다리며 연 신고 창을 글 삭제 뒤 닫으면 안내 후 피드로 복귀한다', (tester) async {
    // given
    final repo = _DeleteRepository();
    final comments = _HeldComments(repo);
    await _openFeed(
      tester,
      own: false,
      posts: repo,
      commentRepository: comments,
      reportRepository: _PostAwareReports(repo),
    );
    await _sendHeldComment(tester);
    await _openReportSheet(tester);

    // when
    repo.posts.clear();
    comments.release.complete();
    await tester.pumpAndSettle();
    expect(find.text('삭제된 글이에요'), findsNothing);
    await tester.tapAt(const Offset(8, 8));
    await tester.pumpAndSettle();

    // then
    expect(find.text('신고 사유를 선택해 주세요'), findsNothing);
    expect(find.text('삭제된 글이에요'), findsOneWidget);
    await tester.tap(find.text('확인'));
    await tester.pumpAndSettle();
    expect(find.byType(DetailScreen), findsNothing);
    expect(find.text('글 0'), findsNothing);
    expect(find.text('삭제된 글이에요'), findsNothing);
  });

  testWidgets('댓글 응답을 기다리며 연 신고 창에서 삭제된 글을 신고하면 안내가 한 번만 뜬다', (tester) async {
    // given
    final repo = _DeleteRepository();
    final comments = _HeldComments(repo);
    final reports = _PostAwareReports(repo);
    await _openFeed(
      tester,
      own: false,
      posts: repo,
      commentRepository: comments,
      reportRepository: reports,
    );
    await _sendHeldComment(tester);
    await _openReportSheet(tester);
    repo.posts.clear();
    comments.release.complete();
    await tester.pumpAndSettle();

    // when
    await tester.tap(find.text(ReportReason.abuse.label));
    await tester.pump();
    await tester.tap(find.text('신고하기'));
    await tester.pumpAndSettle();

    // then
    expect(reports.calls, 1);
    expect(find.text('삭제된 글이에요'), findsOneWidget);
    await tester.tap(find.text('확인'));
    await tester.pumpAndSettle();
    expect(find.byType(DetailScreen), findsNothing);
    expect(find.text('글 0'), findsNothing);
    expect(find.text('삭제된 글이에요'), findsNothing);
  });

  testWidgets('신고 창이 닫히는 동안 댓글 삭제 응답이 오면 안내 한 번으로 피드에 복귀한다', (
    tester,
  ) async {
    // given
    final repo = _DeleteRepository();
    final comments = _HeldComments(repo);
    final reports = _HeldReports();
    await _openFeed(
      tester,
      own: false,
      posts: repo,
      commentRepository: comments,
      reportRepository: reports,
    );
    await _sendHeldComment(tester);
    await _openReportSheet(tester);
    await tester.tap(find.text(ReportReason.abuse.label));
    await tester.pump();
    await tester.tap(find.text('신고하기'));
    await tester.pump();
    expect(reports.calls, 1);

    // when
    repo.posts.clear();
    comments.release.complete();
    // 응답을 연이어 전달해 댓글 삭제 이벤트가 신고 창의 닫힘과 겹치게 한다.
    scheduleMicrotask(
      () => reports.release.completeError(const ReportPostDeletedException()),
    );
    await tester.pumpAndSettle();

    // then
    final notice = find.text('삭제된 글이에요', skipOffstage: false);
    expect(notice, findsOneWidget);
    await tester.tap(find.text('확인'));
    await tester.pumpAndSettle();
    expect(notice, findsNothing);
    expect(find.byType(DetailScreen), findsNothing);
    expect(find.text('미니피드'), findsOneWidget);
    expect(find.text('글 0'), findsNothing);
  });
}

// 상세를 열고 댓글을 보낸 뒤, 응답이 오기 전 상태로 둔다.
Future<void> _sendHeldComment(WidgetTester tester) async {
  await tester.tap(find.text('글 0'));
  await tester.pumpAndSettle();
  await tester.enterText(find.byType(TextField), '댓글');
  await tester.pump();
  await tester.tap(find.byTooltip('댓글 보내기'));
  await tester.pump();
}

Future<void> _openReportSheet(WidgetTester tester) async {
  await tester.tap(find.byTooltip('더보기'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('이 글 신고하기'));
  await tester.pumpAndSettle();
  expect(find.text('신고 사유를 선택해 주세요'), findsOneWidget);
}

Future<void> _confirmScreen(WidgetTester tester, {Finder? menu}) async {
  await tester.tap(menu ?? find.byTooltip('더보기').first);
  await tester.pumpAndSettle();
  expect(find.text('이 글 신고하기'), findsNothing);
  await tester.tap(find.text('내 글 삭제'));
  await tester.pumpAndSettle();
  expect(find.text('이 글을 삭제할까요?'), findsOneWidget);
}

class _DelayedComments extends FakeCommentRepository {
  final result = Completer<List<Comment>>();
  String? requestedId;

  @override
  Future<List<Comment>> getComments(String postId) {
    requestedId = postId;
    return result.future;
  }
}

class _DeleteRepository extends FakePostRepository {
  int calls = 0;
  String? deletedId;
  Completer<bool>? pending;

  @override
  Future<bool> deletePost(String id) async {
    calls++;
    if (pending != null) return pending!.future;
    deletedId = id;
    posts.removeWhere((post) => post.id == id);
    return true;
  }
}

Future<_DeleteRepository> _openFeed(
  WidgetTester tester, {
  int count = 1,
  bool own = true,
  _DeleteRepository? posts,
  FakeCommentRepository? commentRepository,
  ReportRepository? reportRepository,
}) async {
  final repo = posts ?? _DeleteRepository();
  final author = own
      ? testUser
      : const Author(id: 'other', nickName: '다른 작성자', colorIndex: 1);
  for (var index = 0; index < count; index++) {
    repo.posts.add(
      Post(
        id: 'p$index',
        author: author,
        body: '글 $index',
        createdAt: DateTime(2026, 1, 1).subtract(Duration(minutes: index)),
        likeCount: 0,
        commentCount: 0,
        likedByMe: false,
      ),
    );
  }
  final comments = commentRepository ?? _PostAwareComments(repo);
  await tester.pumpWidget(
    RepositoryScope(
      postRepository: repo,
      commentRepository: comments,
      reportRepository: reportRepository,
      child: CommentScope(
        viewModel: CommentViewModelImpl(repository: comments, author: testUser),
        child: MyApp(
          createWriteViewModel: () => WriteViewModelImpl(repository: repo),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return repo;
}

// Firestore 저장소처럼 글이 없으면 댓글을 저장하지 않고 null을 돌려준다.
class _PostAwareComments extends FakeCommentRepository {
  _PostAwareComments(this._posts);

  final FakePostRepository _posts;

  @override
  Future<AddedComment?> addComment(
    String postId,
    String body, {
    required Author author,
    required String requestId,
  }) async {
    if (!_posts.posts.any((post) => post.id == postId)) return null;
    return super.addComment(postId, body, author: author, requestId: requestId);
  }
}

// 댓글 저장 응답을 테스트가 [release]를 완료할 때까지 붙잡아 둔다.
class _HeldComments extends _PostAwareComments {
  _HeldComments(super.posts);

  final release = Completer<void>();

  @override
  Future<AddedComment?> addComment(
    String postId,
    String body, {
    required Author author,
    required String requestId,
  }) async {
    await release.future;
    return super.addComment(
      postId,
      body,
      author: author,
      requestId: requestId,
    );
  }
}

// 신고 요청의 응답 시점을 테스트에서 제어한다.
class _HeldReports implements ReportRepository {
  int calls = 0;
  final release = Completer<void>();

  @override
  Future<void> submitReport(
    String postId, {
    required ReportReason reason,
    String? detail,
  }) {
    calls++;
    return release.future;
  }
}

// Firestore 저장소처럼 글이 없으면 신고를 저장하지 않고 삭제를 알린다(#101).
class _PostAwareReports implements ReportRepository {
  _PostAwareReports(this._posts);

  final FakePostRepository _posts;
  int calls = 0;

  @override
  Future<void> submitReport(
    String postId, {
    required ReportReason reason,
    String? detail,
  }) async {
    calls++;
    if (!_posts.posts.any((post) => post.id == postId)) {
      throw const ReportPostDeletedException();
    }
  }
}
