import 'dart:async';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:minifeed/ai/topic_analysis.dart';
import 'package:minifeed/ai/topic_worker.dart';

import '../utils/app_logger.dart';

enum TopicAnalysisStatus { idle, analyzing, ready, failed, timedOut }

class TopicAnalysisController extends ChangeNotifier {
  TopicAnalysisController({
    this.startWorker = startTopicWorker,
    this.timeout = const Duration(seconds: 5),
  });

  final StartTopicWorker startWorker;
  final Duration timeout;
  final _openWorkers = <ReceivePort>{};
  ReceivePort? _events;
  SendPort? _requests;
  TopicRequest? _active;
  TopicRequest? _pending;
  Timer? _deadline;
  int _revision = 0;
  String _input = '';
  bool _disposed = false;
  final _shutdown = Completer<void>();

  TopicAnalysisStatus _status = TopicAnalysisStatus.idle;
  TopicAnalysisStatus get status => _status;
  String? _completedInput;
  TopicAnalysis? _lastResult;
  TopicAnalysis? get lastResult => _lastResult;
  TopicAnalysis? get result =>
      _status == TopicAnalysisStatus.ready ? _lastResult : null;

  /// 화면 종료 후 모델 해제와 통신 포트 정리가 끝나면 완료된다.
  Future<void> get shutdownComplete => _shutdown.future;

  void updateInput(String input, {required bool keyboardVisible}) {
    if (_disposed) return;
    final changed = input != _input;
    if (changed) {
      _input = input;
      _revision++;
      _deadline?.cancel();
      _pending = null;
      _status = TopicAnalysisStatus.idle;
    }
    if (_status == TopicAnalysisStatus.idle &&
        !keyboardVisible &&
        input.trim().isNotEmpty) {
      _requestAnalysis(input);
      notifyListeners();
    } else if (changed) {
      notifyListeners();
    }
  }

  void _requestAnalysis(String input) {
    if (input == _completedInput) {
      _status = TopicAnalysisStatus.ready;
      return;
    }
    _status = TopicAnalysisStatus.analyzing;
    appLogger.d('topic.analysis start');
    final request = (requestId: _revision, input: input);
    _pending = request;
    // 로드와 이전 추론의 대기 시간도 화면의 5초 제한에 포함한다.
    _deadline = Timer(timeout, () => _handleTimeout(request.requestId));
    _startLatestInput();
  }

  Future<void> _ensureWorker() async {
    final events = ReceivePort();
    _openWorkers.add(events);
    _events = events;
    events.listen((message) => _handleEvent(events, message));
    try {
      await startWorker(events.sendPort);
    } catch (_) {
      _handleWorkerExit(events);
    }
  }

  void _handleEvent(ReceivePort source, dynamic message) {
    if (message == null) {
      _handleWorkerExit(source);
    } else if (!identical(_events, source)) {
      // 시간 초과나 화면 종료 뒤에야 준비된 작업자도 모델을 해제한다.
      if (message is SendPort) message.send(null);
    } else if (message is SendPort) {
      _requests = message;
      _startLatestInput();
    } else if (message is TopicReply) {
      _handleResponse(message);
    } else if (message is List) {
      // onError 뒤 onExit까지 받아 실제 종료와 포트 정리를 확인한다.
      _failCurrentRequest();
    }
  }

  void _startLatestInput() {
    final request = _pending;
    if (_disposed || request == null || _active != null) return;
    if (_events == null) {
      // 멈춘 작업자 하나를 대체하되, 연속 시간 초과로 모델이 계속 늘지 않게 한다.
      if (_openWorkers.length < 2) unawaited(_ensureWorker());
      return;
    }
    if (_requests == null) return;
    _pending = null;
    _active = request;
    _requests!.send(request);
  }

  void _handleResponse(TopicReply reply) {
    final active = _active;
    if (active == null || active.requestId != reply.requestId) return;
    _active = null;
    if (!_disposed &&
        reply.requestId == _revision &&
        _status == TopicAnalysisStatus.analyzing) {
      _deadline?.cancel();
      final analysis = reply.analysis;
      if (analysis == null) {
        _status = TopicAnalysisStatus.failed;
        appLogger.e('topic.analysis result=failed cause=model');
      } else {
        _lastResult = analysis;
        _completedInput = active.input;
        _status = TopicAnalysisStatus.ready;
        appLogger.i('topic.analysis result=ready');
      }
      notifyListeners();
    }
    _startLatestInput();
  }

  void _handleTimeout(int requestId) {
    if (_disposed || requestId != _revision) return;
    _pending = null;
    _retireWorker();
    _status = TopicAnalysisStatus.timedOut;
    appLogger.w('topic.analysis result=timedOut');
    notifyListeners();
  }

  void _failCurrentRequest() {
    _pending = null;
    _deadline?.cancel();
    if (!_disposed && _status == TopicAnalysisStatus.analyzing) {
      _status = TopicAnalysisStatus.failed;
      appLogger.e('topic.analysis result=failed cause=worker');
      notifyListeners();
    }
  }

  void _retireWorker() {
    // 네이티브 추론이 반환되면 기존 모델을 닫는다. 다음 입력은 독립적으로 시작한다.
    _requests?.send(null);
    _active = null;
    _requests = null;
    _events = null;
  }

  void _handleWorkerExit(ReceivePort source) {
    source.close();
    _openWorkers.remove(source);
    if (identical(_events, source)) {
      _events = null;
      _requests = null;
      _active = null;
      _failCurrentRequest();
    }
    _startLatestInput();
    if (_disposed && _openWorkers.isEmpty && !_shutdown.isCompleted) {
      _shutdown.complete();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _pending = null;
    _deadline?.cancel();
    _retireWorker();
    if (_openWorkers.isEmpty) _shutdown.complete();
    super.dispose();
  }
}
