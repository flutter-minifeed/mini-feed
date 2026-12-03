import 'dart:async';
import 'dart:isolate';

import 'package:minifeed/ai/topic_analysis.dart';

class ControlledTopicWorker {
  final received = <TopicRequest>[];
  final _requests = ReceivePort();
  final _received = StreamController<TopicRequest>();
  late final _iterator = StreamIterator(_received.stream);
  late SendPort events;
  final stopped = Completer<void>();
  bool _busy = false;
  bool _stopping = false;

  Future<void> start(SendPort events) async {
    this.events = events;
    _requests.listen((message) {
      if (message == null) {
        _stopping = true;
        if (!_busy) _stop();
      } else {
        final request = message as TopicRequest;
        _busy = true;
        received.add(request);
        _received.add(request);
      }
    });
    events.send(_requests.sendPort);
  }

  Future<TopicRequest> nextRequest() async {
    if (!await _iterator.moveNext()) throw StateError('작업이 이미 종료됐어요.');
    return _iterator.current;
  }

  void complete(TopicRequest request, TopicAnalysis? analysis) {
    _busy = false;
    events.send((requestId: request.requestId, analysis: analysis));
    if (_stopping) _stop();
  }

  void _stop() {
    _requests.close();
    unawaited(_received.close());
    events.send(null);
    stopped.complete();
  }

  void crash() {
    events.send(['모델 isolate 오류', '테스트 스택']);
    _stop();
  }
}
