import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minifeed/models/report_reason.dart';
import 'package:minifeed/repository/report/report_repository.dart';
import 'package:minifeed/widgets/report_sheet.dart';

class _Reports implements ReportRepository {
  final requests = <({String postId, ReportReason reason, String? detail})>[];
  final pending = <Completer<void>>[];

  @override
  Future<void> submitReport(
    String postId, {
    required ReportReason reason,
    String? detail,
  }) {
    requests.add((postId: postId, reason: reason, detail: detail));
    final result = Completer<void>();
    pending.add(result);
    return result.future;
  }
}

final _send = find.widgetWithText(FilledButton, '신고하기');
final _input = find.byType(TextField);

Future<void> _openSheet(WidgetTester tester, _Reports reports) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () =>
                showReportSheet(context, postId: 'post-a', repository: reports),
            child: const Text('이 글 신고하기'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('이 글 신고하기'));
  await tester.pumpAndSettle();
}

Future<void> _select(WidgetTester tester, String reason) async {
  final option = find.text(reason);
  await tester.ensureVisible(option);
  await tester.tap(option);
  await tester.pumpAndSettle();
}

Future<void> _submit(WidgetTester tester) async {
  await tester.tap(_send);
  await tester.pump();
}

void main() {
  for (final firstReason in ['스팸 · 도배', '기타']) {
    testWidgets('$firstReason 신고 시간 초과 뒤 기타 설명을 고치면 늦은 접수 후에도 다시 보낼 수 있다', (
      tester,
    ) async {
      // given
      final reports = _Reports();
      await _openSheet(tester, reports);
      await _select(tester, firstReason);
      if (firstReason == '기타') await tester.enterText(_input, '기존 설명');
      await _submit(tester);
      await tester.pump(const Duration(seconds: 10));
      if (firstReason != '기타') await _select(tester, '기타');
      await tester.enterText(_input, '새 설명');

      // when
      reports.pending.single.complete();
      await tester.pumpAndSettle();

      // then
      expect(find.text('신고가 접수됐어요'), findsNothing);
      expect(tester.widget<TextField>(_input).controller!.text, '새 설명');
      await _submit(tester);
      expect(reports.requests, hasLength(2));
      expect(reports.requests.last, (
        postId: 'post-a',
        reason: ReportReason.other,
        detail: '새 설명',
      ));
      reports.pending.last.complete();
      await tester.pumpAndSettle();
      expect(find.text('신고가 접수됐어요'), findsOneWidget);
    });
  }

  testWidgets('사유 다섯 개가 보이고 선택 전에는 전송할 수 없다', (tester) async {
    // given
    final reports = _Reports();
    // when
    await _openSheet(tester, reports);
    // then
    for (final label in ['스팸 · 도배', '욕설 · 혐오', '개인정보 노출', '음란 · 불법', '기타']) {
      expect(find.text(label), findsOneWidget);
    }
    expect(tester.widget<FilledButton>(_send).onPressed, isNull);
    expect(_input, findsNothing);
  });

  testWidgets('기타는 선택 입력을 비워도 보낼 수 있다', (tester) async {
    // given
    final reports = _Reports();
    await _openSheet(tester, reports);
    await _select(tester, '기타');
    // when
    await _submit(tester);
    // then
    expect(reports.requests.single, (
      postId: 'post-a',
      reason: ReportReason.other,
      detail: null,
    ));
  });

  testWidgets('한글 조합 문자와 가족 이모지를 한 글자로 세고 100자에서 제한한다', (tester) async {
    // given
    await _openSheet(tester, _Reports());
    await _select(tester, '기타');
    const hangul = '\u1100\u1161';
    const family = '👨‍👩‍👧‍👦';
    final first99 = '가' * 98 + hangul;
    // when
    await tester.enterText(_input, '$first99$family나');
    await tester.pump();
    // then
    expect(find.text('100 / 100'), findsOneWidget);
    expect(
      tester.widget<TextField>(_input).controller!.text,
      '$first99$family',
    );
  });

  testWidgets('좁고 글자가 큰 화면에서 키보드 위의 입력과 전송 버튼을 사용할 수 있다', (tester) async {
    // given
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 600);
    tester.platformDispatcher.textScaleFactorTestValue = 1.4;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetViewInsets);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _openSheet(tester, _Reports());
    await _select(tester, '기타');
    // when
    tester.view.viewInsets = const FakeViewPadding(bottom: 260);
    await tester.pumpAndSettle();
    await tester.ensureVisible(_input);
    await tester.pumpAndSettle();
    // then
    expect(tester.getBottomRight(_send).dy, lessThanOrEqualTo(340));
    expect(_input.hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('저장이 아직 끝나지 않으면 접수 안내를 띄우지 않는다', (tester) async {
    // given
    await _openSheet(tester, _Reports());
    await _select(tester, '스팸 · 도배');
    // when
    await _submit(tester);
    // then
    expect(find.text('신고가 접수됐어요'), findsNothing);
  });

  testWidgets('저장이 완료되면 접수 안내가 한 번 나타난다', (tester) async {
    // given
    final reports = _Reports();
    await _openSheet(tester, reports);
    await _select(tester, '스팸 · 도배');
    await _submit(tester);
    // when
    reports.pending.single.complete();
    await tester.pumpAndSettle();
    // then
    expect(find.text('신고가 접수됐어요'), findsOneWidget);
  });

  testWidgets('실패 후 다시 시도하면 보존된 사유와 입력이 전달된다', (tester) async {
    // given
    final reports = _Reports();
    await _openSheet(tester, reports);
    await _select(tester, '기타');
    await tester.enterText(_input, '반복 광고예요');
    await tester.pump();
    await _submit(tester);
    reports.pending.single.completeError(StateError('offline'));
    await tester.pumpAndSettle();
    // when
    await tester.tap(find.text('다시 시도'));
    await tester.pump();
    // then
    expect(tester.widget<TextField>(_input).controller!.text, '반복 광고예요');
    expect(reports.requests, hasLength(2));
    expect(reports.requests.last, reports.requests.first);
    expect(find.text('신고가 접수됐어요'), findsNothing);
  });

  testWidgets('실패 후 사유를 변경하면 이전 다시 시도 안내가 사라진다', (tester) async {
    // given
    final reports = _Reports();
    await _openSheet(tester, reports);
    await _select(tester, '스팸 · 도배');
    await _submit(tester);
    reports.pending.single.completeError(StateError('offline'));
    await tester.pumpAndSettle();
    // when
    await _select(tester, '욕설 · 혐오');
    // then
    expect(find.text('다시 시도'), findsNothing);
    expect(reports.requests, hasLength(1));
  });

  testWidgets('시트 닫기 애니메이션 중 늦은 성공이 이전 화면을 닫지 않는다', (tester) async {
    // given
    final reports = _Reports();
    await _openSheet(tester, reports);
    await _select(tester, '스팸 · 도배');
    await _submit(tester);
    // when
    Navigator.of(tester.element(find.text('신고 사유를 선택해 주세요'))).pop();
    await tester.pump(const Duration(milliseconds: 20));
    reports.pending.single.complete();
    await tester.pumpAndSettle();
    // then
    expect(find.text('이 글 신고하기'), findsOneWidget);
    expect(find.text('신고가 접수됐어요'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('시간 초과 뒤 같은 시트가 열려 있으면 늦은 저장도 접수 안내를 띄운다', (tester) async {
    // given
    final reports = _Reports();
    await _openSheet(tester, reports);
    await _select(tester, '기타');
    await tester.enterText(_input, '반복 광고예요');
    await _submit(tester);
    await tester.pump(const Duration(seconds: 10));
    expect(find.text('다시 시도'), findsOneWidget);
    expect(find.text('신고가 접수됐어요'), findsNothing);
    expect(tester.widget<TextField>(_input).controller!.text, '반복 광고예요');

    // when
    reports.pending.single.complete();
    await tester.pumpAndSettle();

    // then
    expect(find.text('신고가 접수됐어요'), findsOneWidget);
    expect(find.text('다시 시도'), findsNothing);
    expect(reports.requests, hasLength(1));
  });

  testWidgets('재시도 중 첫 성공이 늦게 와도 새 요청의 응답을 기다린다', (tester) async {
    // given
    final reports = _Reports();
    await _openSheet(tester, reports);
    await _select(tester, '스팸 · 도배');
    await _submit(tester);
    await tester.pump(const Duration(seconds: 10));
    await tester.tap(find.text('다시 시도'));
    await tester.pump();

    // when
    reports.pending.first.complete();
    await tester.pumpAndSettle();

    // then
    expect(reports.requests, hasLength(2));
    expect(find.text('신고하는 중…'), findsOneWidget);
    expect(find.text('신고가 접수됐어요'), findsNothing);
  });

  testWidgets('시간 초과 뒤 시트를 닫으면 늦은 성공 안내를 띄우지 않는다', (tester) async {
    // given
    final reports = _Reports();
    await _openSheet(tester, reports);
    await _select(tester, '스팸 · 도배');
    await _submit(tester);
    await tester.pump(const Duration(seconds: 10));
    Navigator.of(tester.element(find.text('다시 시도'))).pop();
    await tester.pumpAndSettle();

    // when
    reports.pending.single.complete();
    await tester.pumpAndSettle();

    // then
    expect(find.text('이 글 신고하기'), findsOneWidget);
    expect(find.text('신고가 접수됐어요'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
