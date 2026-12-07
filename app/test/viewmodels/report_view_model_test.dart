import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:minifeed/models/report_reason.dart';
import 'package:minifeed/repository/report/report_repository.dart';
import 'package:minifeed/viewmodels/report_view_model.dart';

class _PendingReports implements ReportRepository {
  final requests = <Completer<void>>[];

  @override
  Future<void> submitReport(
    String postId, {
    required ReportReason reason,
    String? detail,
  }) {
    final result = Completer<void>();
    requests.add(result);
    return result.future;
  }
}

void main() {
  testWidgets('전송 중 다시 눌러도 저장소 요청은 하나다', (tester) async {
    // given
    final reports = _PendingReports();
    final viewModel = ReportViewModel(repository: reports, postId: 'post-a');
    addTearDown(viewModel.dispose);
    // when
    final result = viewModel.submit(ReportReason.spam);
    await viewModel.submit(ReportReason.spam);
    reports.requests.single.complete();
    await tester.pump();
    // then
    expect(await result, ReportStatus.succeeded);
    expect(reports.requests, hasLength(1));
  });

  testWidgets('10초 뒤의 첫 응답은 재시도의 성공 상태를 덮지 않는다', (tester) async {
    // given
    final reports = _PendingReports();
    final viewModel = ReportViewModel(repository: reports, postId: 'post-a');
    addTearDown(viewModel.dispose);
    final first = viewModel.submit(ReportReason.spam);
    // when
    await tester.pump(const Duration(seconds: 10));
    final second = viewModel.submit(ReportReason.abuse);
    reports.requests.last.complete();
    await tester.pump();
    reports.requests.first.completeError(StateError('late failure'));
    await tester.pump();
    // then
    expect(await first, ReportStatus.timedOut);
    expect(await second, ReportStatus.succeeded);
    expect(viewModel.status, ReportStatus.succeeded);
  });

  testWidgets('화면을 닫으면 늦은 성공을 화면 상태에 반영하지 않는다', (tester) async {
    // given
    final reports = _PendingReports();
    final viewModel = ReportViewModel(repository: reports, postId: 'post-a');
    final result = viewModel.submit(ReportReason.spam);
    // when
    viewModel.dispose();
    reports.requests.single.complete();
    await tester.pump();
    // then
    expect(await result, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('새 요청이 없으면 시간 초과 뒤 확인된 삭제도 화면에 알린다', (tester) async {
    // given
    final reports = _PendingReports();
    final viewModel = ReportViewModel(repository: reports, postId: 'post-a');
    addTearDown(viewModel.dispose);
    final result = viewModel.submit(ReportReason.spam);
    await tester.pump(const Duration(seconds: 10));
    expect(await result, ReportStatus.timedOut);

    // when
    reports.requests.single.completeError(const ReportPostDeletedException());
    await tester.pump();

    // then
    expect(viewModel.status, ReportStatus.postDeleted);
  });
}
