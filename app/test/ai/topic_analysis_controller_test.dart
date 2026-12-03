import 'dart:async';
import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';
import 'package:minifeed/ai/topic_analysis_controller.dart';

import '../helpers/controlled_topic_worker.dart';

const _result = (
  candidates: ['공부'],
  scores: [(label: '공부', value: 0.9)],
  threshold: 0.3,
);

Future<void> _crashWorker(SendPort events) async {
  final requests = ReceivePort();
  events.send(requests.sendPort);
  await requests.first;
  requests.close();
  throw StateError('추론 isolate 오류');
}

void _exitBeforeReady(SendPort events) => Isolate.exit();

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
  test('준비 응답 전에 실제 isolate가 종료되어도 요청을 실패로 끝낸다', () async {
    // given
    final controller = TopicAnalysisController(
      startWorker: (events) async {
        await Isolate.spawn(
          _exitBeforeReady,
          events,
          onError: events,
          onExit: events,
        );
      },
    );

    // when
    controller.updateInput('시험 공부', keyboardVisible: false);
    await _status(controller, TopicAnalysisStatus.failed);
    controller.dispose();
    await controller.shutdownComplete;

    // then
    expect(controller.status, TopicAnalysisStatus.failed);
    expect(controller.result, isNull);
  });

  test('실제 isolate 오류와 종료 이벤트를 받으면 실패를 알리고 정리를 완료한다', () async {
    // given
    final controller = TopicAnalysisController(
      startWorker: (events) async {
        await Isolate.spawn(
          _crashWorker,
          events,
          onError: events,
          onExit: events,
          errorsAreFatal: true,
        );
      },
    );

    // when
    controller.updateInput('시험 공부', keyboardVisible: false);
    await _status(controller, TopicAnalysisStatus.failed);
    controller.dispose();
    await controller.shutdownComplete;

    // then
    expect(controller.status, TopicAnalysisStatus.failed);
    expect(controller.result, isNull);
  });

  test('추론 실패 응답 후 새 입력을 같은 작업 공간에서 다시 분석한다', () async {
    // given
    final worker = ControlledTopicWorker();
    final controller = TopicAnalysisController(startWorker: worker.start);
    controller.updateInput('A', keyboardVisible: false);
    worker.complete(await worker.nextRequest(), null);
    await _status(controller, TopicAnalysisStatus.failed);

    // when
    controller.updateInput('B', keyboardVisible: false);
    worker.complete(await worker.nextRequest(), _result);
    await _status(controller, TopicAnalysisStatus.ready);

    // then
    expect(worker.received.map((request) => request.input), ['A', 'B']);
    expect(controller.result, _result);
    controller.dispose();
    await controller.shutdownComplete;
  });

  test('A 실행 중 B와 C가 요청되면 A 뒤에 C만 실행한다', () async {
    // given
    final worker = ControlledTopicWorker();
    final controller = TopicAnalysisController(startWorker: worker.start);
    controller.updateInput('A', keyboardVisible: false);
    final first = await worker.nextRequest();

    // when
    controller.updateInput('B', keyboardVisible: false);
    controller.updateInput('C', keyboardVisible: false);
    worker.complete(first, _result);
    final latest = await worker.nextRequest();
    final previousVisible = controller.result;
    worker.complete(latest, _result);
    await _status(controller, TopicAnalysisStatus.ready);

    // then
    expect(worker.received.map((request) => request.input), ['A', 'C']);
    expect(previousVisible, isNull);
    expect(controller.result, _result);
    controller.dispose();
    await controller.shutdownComplete;
  });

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

  test('대기 입력이 시간 초과되면 앞 추론이 끝나도 실행하지 않는다', () async {
    // given
    final worker = ControlledTopicWorker();
    final controller = TopicAnalysisController(
      startWorker: worker.start,
      timeout: const Duration(milliseconds: 20),
    );
    controller.updateInput('A', keyboardVisible: false);
    final first = await worker.nextRequest();

    // when
    controller.updateInput('B', keyboardVisible: false);
    await _status(controller, TopicAnalysisStatus.timedOut);
    worker.complete(first, _result);
    controller.dispose();
    await controller.shutdownComplete;

    // then
    expect(worker.received.map((request) => request.input), ['A']);
    expect(controller.result, isNull);
    expect(controller.status, TopicAnalysisStatus.timedOut);
  });

  test('시간 초과된 첫 응답이 없어도 새 문장을 분석하고 늦은 응답을 무시한다', () async {
    // given
    final stalled = ControlledTopicWorker();
    final replacement = ControlledTopicWorker();
    var worker = stalled;
    final controller = TopicAnalysisController(
      startWorker: (events) => worker.start(events),
      timeout: const Duration(milliseconds: 200),
    );
    controller.updateInput('도서관에서 공부했어요', keyboardVisible: false);
    final first = await stalled.nextRequest();
    await _status(controller, TopicAnalysisStatus.timedOut);

    // when
    worker = replacement;
    controller.updateInput('친구랑 제주도에 다녀왔어요', keyboardVisible: false);
    final latest = await replacement.nextRequest().timeout(
      const Duration(seconds: 2),
    );
    replacement.complete(latest, _result);
    await _status(controller, TopicAnalysisStatus.ready);
    stalled.complete(first, null);
    await stalled.stopped.future;
    controller.dispose();
    await controller.shutdownComplete;

    // then
    expect(latest.input, '친구랑 제주도에 다녀왔어요');
    expect(controller.status, TopicAnalysisStatus.ready);
    expect(controller.result, _result);
  });

  test('준비 시간 초과 후 이전 작업자가 뒤늦게 시작하고 종료해도 새 분석을 완료한다', () async {
    // given
    final loading = Completer<void>();
    final old = ControlledTopicWorker();
    final current = ControlledTopicWorker();
    var starts = 0;
    final controller = TopicAnalysisController(
      startWorker: (events) async {
        if (++starts == 1) {
          await loading.future;
          await old.start(events);
        } else {
          await current.start(events);
        }
      },
      timeout: const Duration(milliseconds: 200),
    );
    controller.updateInput('A', keyboardVisible: false);
    await _status(controller, TopicAnalysisStatus.timedOut);

    // when
    controller.updateInput('B', keyboardVisible: false);
    final latest = await current.nextRequest();
    loading.complete();
    await old.stopped.future;
    current.complete(latest, _result);
    await _status(controller, TopicAnalysisStatus.ready);

    // then
    expect(old.received, isEmpty);
    expect(latest.input, 'B');
    expect(controller.result, _result);
    controller.dispose();
    await controller.shutdownComplete;
  });

  test('두 추론이 모두 멈추면 작업자 하나가 종료된 뒤 최신 입력만 실행한다', () async {
    // given
    final first = ControlledTopicWorker();
    final second = ControlledTopicWorker();
    final third = ControlledTopicWorker();
    final workers = [first, second, third];
    var starts = 0;
    final controller = TopicAnalysisController(
      startWorker: (events) => workers[starts++].start(events),
      timeout: const Duration(milliseconds: 200),
    );
    controller.updateInput('A', keyboardVisible: false);
    final requestA = await first.nextRequest();
    await _status(controller, TopicAnalysisStatus.timedOut);
    controller.updateInput('B', keyboardVisible: false);
    final requestB = await second.nextRequest();
    await _status(controller, TopicAnalysisStatus.timedOut);

    // when
    controller.updateInput('C', keyboardVisible: false);
    final startsWhileBlocked = starts;
    controller.updateInput('D', keyboardVisible: false);
    first.complete(requestA, null);
    final latest = await third.nextRequest();
    third.complete(latest, _result);
    await _status(controller, TopicAnalysisStatus.ready);
    second.complete(requestB, null);
    controller.dispose();
    await controller.shutdownComplete;

    // then
    expect(startsWhileBlocked, 2);
    expect(third.received.map((request) => request.input), ['D']);
    expect(controller.result, _result);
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

  test('isolate가 오류로 종료되면 대기 요청도 실패하고 다음 입력에서 새로 준비한다', () async {
    // given
    var worker = ControlledTopicWorker();
    final controller = TopicAnalysisController(
      startWorker: (events) => worker.start(events),
    );
    controller.updateInput('A', keyboardVisible: false);
    await worker.nextRequest();
    controller.updateInput('B', keyboardVisible: false);

    // when
    final old = worker;
    worker.crash();
    await old.stopped.future;
    // 종료 이벤트까지 처리한 뒤 다음 요청을 보낸다.
    await Future<void>(() {});
    worker = ControlledTopicWorker();
    controller.updateInput('C', keyboardVisible: false);
    worker.complete(await worker.nextRequest(), _result);
    await _status(controller, TopicAnalysisStatus.ready);

    // then
    expect(old.received.map((request) => request.input), ['A']);
    expect(worker.received.map((request) => request.input), ['C']);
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
