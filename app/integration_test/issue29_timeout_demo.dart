import 'dart:isolate';

import 'package:flutter/foundation.dart' show debugPrintSynchronously;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minifeed/ai/live_topic_analysis.dart';
import 'package:minifeed/ai/topic_scores.dart';
import 'package:minifeed/ai/topic_worker.dart';

import '../test/helpers/controlled_topic_worker.dart';
import 'issue29_demo.dart' as model_demo;

void main() {
  model_demo.main();
  testWidgets('첫 분석이 멈춰도 다음 문장의 실제 모델 점수가 화면에 남는다', (tester) async {
    // given
    final stalled = ControlledTopicWorker();
    var starts = 0;
    Future<void> start(SendPort events) =>
        ++starts == 1 ? stalled.start(events) : startTopicWorker(events);
    Future<void> show(String input, {required bool keyboardVisible}) =>
        tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: LiveTopicAnalysis(
                  input: input,
                  keyboardVisible: keyboardVisible,
                  selected: const [],
                  onSelected: null,
                  startWorker: start,
                ),
              ),
            ),
          ),
        );
    await show('도서관에서 공부했어요', keyboardVisible: false);
    final first = await stalled.nextRequest();
    await _waitFor(tester, find.text('분석 시간이 초과됐어요.'));

    // when
    const nextInput = '친구랑 제주도에 다녀왔어요';
    await show(nextInput, keyboardVisible: true);
    await show(nextInput, keyboardVisible: false);
    final scores = find.byType(TopicScores);
    await _waitFor(tester, scores);
    final result = tester.widget<TopicScores>(scores).result;
    stalled.complete(first, null);
    await stalled.stopped.future;
    await tester.pumpAndSettle();

    // then
    expect(starts, 2);
    expect(result.scores, hasLength(8));
    final displayed = tester.widget<TopicScores>(scores).result;
    expect(displayed.scores, result.scores);
    expect(displayed.candidates, result.candidates);
    debugPrintSynchronously(
      '[#29] timeout recovery: ${result.scores.length} scores, tags=${result.candidates}',
    );
  });
}

Future<void> _waitFor(WidgetTester tester, Finder finder) async {
  final elapsed = Stopwatch()..start();
  while (finder.evaluate().isEmpty &&
      elapsed.elapsed < const Duration(seconds: 10)) {
    await tester.pump(const Duration(milliseconds: 50));
  }
  expect(finder, findsOneWidget);
}
