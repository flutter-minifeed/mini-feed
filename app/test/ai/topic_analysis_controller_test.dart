import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:minifeed/ai/topic_analysis_controller.dart';

import '../helpers/controlled_topic_worker.dart';

const _result = (
  candidates: ['공부'],
  scores: [(label: '공부', value: 0.9)],
  threshold: 0.3,
);

Future<void> _status(
  TopicAnalysisController controller,
  TopicAnalysisStatus status,
) {
  if (controller.status == status) return Future.value();
  final done = Completer<void>();
  void changed() {
    if (controller.status == status) {
      controller.removeListener(changed);
      done.complete();
    }
  }

  controller.addListener(changed);
  return done.future;
}

void main() {
  test('완료 입력을 수정했다가 복원하고 키보드를 다시 닫으면 결과를 재사용한다', () async {
    // given
    final worker = ControlledTopicWorker();
    var starts = 0;
    final controller = TopicAnalysisController(
      startWorker: (events) {
        starts++;
        return worker.start(events);
      },
    );
    controller.updateInput('시험 공부', keyboardVisible: true);
    expect(starts, 0);
    controller.updateInput('시험 공부', keyboardVisible: false);
    worker.complete(await worker.nextRequest(), _result);
    await _status(controller, TopicAnalysisStatus.ready);

    // when
    controller.updateInput('시험 공부 수정', keyboardVisible: true);
    controller.updateInput('시험 공부', keyboardVisible: true);
    controller.updateInput('시험 공부', keyboardVisible: false);
    controller.dispose();
    await controller.shutdownComplete;

    // then
    expect(starts, 1);
    expect(worker.received, hasLength(1));
    expect(controller.result, _result);
  });

  test('빈 입력으로 바꾸면 대기 요청과 이전 추천을 지운다', () async {
    // given
    final worker = ControlledTopicWorker();
    final controller = TopicAnalysisController(startWorker: worker.start);
    controller.updateInput('시험', keyboardVisible: false);
    final first = await worker.nextRequest();
    controller.updateInput('시험 공부', keyboardVisible: false);

    // when
    controller.updateInput('  ', keyboardVisible: false);
    worker.complete(first, _result);
    controller.dispose();
    await controller.shutdownComplete;

    // then
    expect(worker.received, hasLength(1));
    expect(controller.result, isNull);
    expect(controller.status, TopicAnalysisStatus.idle);
  });

  test('실행 중 요청이 시간 초과되어도 늦은 결과를 버리고 새 입력을 실행한다', () async {
    // given
    final worker = ControlledTopicWorker();
    final controller = TopicAnalysisController(
      startWorker: worker.start,
      timeout: const Duration(milliseconds: 20),
    );
    controller.updateInput('A', keyboardVisible: false);
    final first = await worker.nextRequest();
    await _status(controller, TopicAnalysisStatus.timedOut);

    // when
    controller.updateInput('C', keyboardVisible: false);
    worker.complete(first, _result);
    final latest = await worker.nextRequest();
    final previousVisible = controller.result;
    worker.complete(latest, _result);
    await _status(controller, TopicAnalysisStatus.ready);

    // then
    expect(previousVisible, isNull);
    expect(latest.input, 'C');
    expect(controller.result, _result);
    controller.dispose();
    await controller.shutdownComplete;
  });

  test('모델 준비가 실패한 뒤 입력을 바꾸면 다시 준비한다', () async {
    // given
    final worker = ControlledTopicWorker();
    var attempts = 0;
    final controller = TopicAnalysisController(
      startWorker: (events) async {
        if (++attempts == 1) throw StateError('로드 실패');
        await worker.start(events);
      },
    );
    controller.updateInput('A', keyboardVisible: false);
    await _status(controller, TopicAnalysisStatus.failed);

    // when
    controller.updateInput('B', keyboardVisible: false);
    worker.complete(await worker.nextRequest(), _result);
    await _status(controller, TopicAnalysisStatus.ready);

    // then
    expect(attempts, 2);
    expect(controller.result, _result);
    controller.dispose();
    await controller.shutdownComplete;
  });

  test('화면 종료 시 대기 입력을 제거하고 진행 중 추론 종료 후 정리를 완료한다', () async {
    // given
    final worker = ControlledTopicWorker();
    final controller = TopicAnalysisController(startWorker: worker.start);
    controller.updateInput('A', keyboardVisible: false);
    final first = await worker.nextRequest();
    controller.updateInput('B', keyboardVisible: false);
    var notifications = 0;
    controller.addListener(() => notifications++);

    // when
    controller.dispose();
    worker.complete(first, _result);
    await controller.shutdownComplete;

    // then
    expect(worker.received.map((request) => request.input), ['A']);
    expect(worker.stopped.isCompleted, isTrue);
    expect(controller.result, isNull);
    expect(notifications, 0);
  });

  test('화면 종료 뒤 모델 준비가 끝나면 추론 없이 종료한다', () async {
    // given
    final worker = ControlledTopicWorker();
    final loading = Completer<void>();
    final controller = TopicAnalysisController(
      startWorker: (events) async {
        await loading.future;
        await worker.start(events);
      },
    );
    controller.updateInput('A', keyboardVisible: false);

    // when
    controller.dispose();
    loading.complete();
    await controller.shutdownComplete;

    // then
    expect(worker.received, isEmpty);
    expect(worker.stopped.isCompleted, isTrue);
  });
}
