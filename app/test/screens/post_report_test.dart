import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minifeed/main.dart';
import 'package:minifeed/models/author.dart';
import 'package:minifeed/models/post.dart';
import 'package:minifeed/models/report_reason.dart';
import 'package:minifeed/repository/report/report_repository.dart';
import 'package:minifeed/repository/repository_scope.dart';
import 'package:minifeed/screens/detail_screen.dart';
import 'package:minifeed/viewmodels/write_view_model.dart';

import '../helpers/test_app.dart';

const _postId = 'other-post';
const _postBody = '다른 작성자의 글';

void main() {
  testWidgets('피드의 타인 글을 신고하면 접수 후에도 글이 남는다', (tester) async {
    final reports = await _openFeed(tester);

    await _openReportSheet(tester);
    await tester.tap(find.text(ReportReason.spam.label));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, '신고하기'));
    await tester.pumpAndSettle();

    expect(reports.sent, [(postId: _postId, reason: ReportReason.spam)]);
    expect(find.text('신고가 접수됐어요'), findsOneWidget);
    await tester.tap(find.text('확인'));
    await tester.pumpAndSettle();
    expect(find.text(_postBody), findsOneWidget);
  });

  testWidgets('상세에서 신고를 취소하거나 접수해도 같은 글에 머문다', (tester) async {
    final reports = await _openFeed(tester);
    await tester.tap(find.text(_postBody));
    await tester.pumpAndSettle();

    await _openReportSheet(tester);
    await tester.tap(find.text(ReportReason.abuse.label));
    await tester.tapAt(const Offset(8, 8));
    await tester.pumpAndSettle();

    expect(reports.sent, isEmpty);
    expect(find.byType(DetailScreen), findsOneWidget);
    expect(find.text(_postBody), findsOneWidget);
    expect(find.text('신고 사유를 선택해 주세요'), findsNothing);

    await _openReportSheet(tester);
    await tester.tap(find.text(ReportReason.abuse.label));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, '신고하기'));
    await tester.pumpAndSettle();

    expect(reports.sent, [(postId: _postId, reason: ReportReason.abuse)]);
    expect(find.text('신고가 접수됐어요'), findsOneWidget);
    await tester.tap(find.text('확인'));
    await tester.pumpAndSettle();
    expect(find.byType(DetailScreen), findsOneWidget);
  });

  for (final fromDetail in [false, true]) {
    final screen = fromDetail ? '상세' : '피드';
    testWidgets('$screen에서 삭제된 글을 신고하면 삭제 안내 후 피드에서 글을 제거한다', (tester) async {
      // given
      (await _openFeed(tester)).failure = const ReportPostDeletedException();
      if (fromDetail) {
        await tester.tap(find.text(_postBody));
        await tester.pumpAndSettle();
      }
      await _openReportSheet(tester);
      await tester.tap(find.text(ReportReason.spam.label));
      await tester.pump();

      // when
      await tester.tap(find.widgetWithText(FilledButton, '신고하기'));
      await tester.pumpAndSettle();

      // then
      expect(find.text('삭제된 글이에요'), findsOneWidget);
      expect(find.text('다시 시도'), findsNothing);
      await tester.tap(find.text('확인'));
      await tester.pumpAndSettle();
      expect(find.text('미니피드'), findsOneWidget);
      expect(find.byType(DetailScreen), findsNothing);
      expect(find.text(_postBody), findsNothing);
    });
  }
}

Future<_RecordingReportRepository> _openFeed(WidgetTester tester) async {
  final reports = _RecordingReportRepository();
  final posts = FakePostRepository()
    ..posts.add(
      Post(
        id: _postId,
        author: const Author(id: 'other', nickName: '다른 작성자', colorIndex: 1),
        body: _postBody,
        createdAt: DateTime(2026, 1, 1),
        likeCount: 0,
        commentCount: 0,
        likedByMe: false,
      ),
    );
  await tester.pumpWidget(
    RepositoryScope(
      postRepository: posts,
      commentRepository: FakeCommentRepository(),
      reportRepository: reports,
      child: MyApp(
        createWriteViewModel: () => WriteViewModelImpl(repository: posts),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return reports;
}

Future<void> _openReportSheet(WidgetTester tester) async {
  await tester.tap(find.byTooltip('더보기'));
  await tester.pumpAndSettle();
  expect(find.text('내 글 삭제'), findsNothing);
  await tester.tap(find.text('이 글 신고하기'));
  await tester.pumpAndSettle();
  expect(find.text('신고 사유를 선택해 주세요'), findsOneWidget);
}

class _RecordingReportRepository implements ReportRepository {
  final sent = <({String postId, ReportReason reason})>[];
  Object? failure;

  @override
  Future<void> submitReport(
    String postId, {
    required ReportReason reason,
    String? detail,
  }) async {
    sent.add((postId: postId, reason: reason));
    final error = failure;
    if (error != null) throw error;
  }
}
