import 'dart:async';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:minifeed/ai/topic_analysis.dart';
import 'package:minifeed/ai/topic_worker.dart';

enum TopicAnalysisStatus { idle, analyzing, ready, failed, timedOut }

class TopicAnalysisController extends ChangeNotifier {
  TopicAnalysisController({
    this.startWorker = startTopicWorker,
    this.timeout = const Duration(seconds: 5),
  });

  final StartTopicWorker startWorker;
  final Duration timeout;
  ReceivePort? _events;
  StreamSubscription<dynamic>? _subscription;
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
    final request = (requestId: _revision, input: input);
    _pending = request;
    // 로드와 이전 추론의 대기 시간도 화면의 5초 제한에 포함한다.
    _deadline = Timer(timeout, () => _handleTimeout(request.requestId));
    if (_events == null) unawaited(_ensureWorker());
    _startLatestInput();
  }

  Future<void> _ensureWorker() async {
    final events = ReceivePort();
    _events = events;
    _subscription = events.listen((message) => _handleEvent(events, message));
    try {
      await startWorker(events.sendPort);
    } catch (_) {
      if (identical(_events, events)) _handleWorkerExit();
    }
  }

  void _handleEvent(ReceivePort source, dynamic message) {
    if (!identical(_events, source)) return;
    if (message is SendPort) {
      _requests = message;
      if (_disposed) {
        message.send(null);
      } else {
        _startLatestInput();
      }
    } else if (message is TopicReply) {
      _handleResponse(message);
    } else if (message == null) {
      _handleWorkerExit();
    } else if (message is List) {
      // onError 뒤 onExit까지 받아 실제 종료와 포트 정리를 확인한다.
      _failCurrentRequest();
    }
  }

  void _startLatestInput() {
    if (_disposed || _requests == null || _active != null) return;
    final request = _pending;
    if (request == null) return;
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
      } else {
        _lastResult = analysis;
        _completedInput = active.input;
        _status = TopicAnalysisStatus.ready;
      }
      notifyListeners();
    }
    _startLatestInput();
  }

  void _handleTimeout(int requestId) {
    if (_disposed || requestId != _revision) return;
    _pending = null;
    _status = TopicAnalysisStatus.timedOut;
    notifyListeners();
  }

  void _failCurrentRequest() {
    _pending = null;
    _deadline?.cancel();
    if (!_disposed && _status == TopicAnalysisStatus.analyzing) {
      _status = TopicAnalysisStatus.failed;
      notifyListeners();
    }
  }

  void _handleWorkerExit() {
    _active = null;
    _requests = null;
    _events?.close();
    _events = null;
    final subscription = _subscription;
    _subscription = null;
    _failCurrentRequest();
    unawaited(_finishShutdown(subscription));
  }

  Future<void> _finishShutdown(
    StreamSubscription<dynamic>? subscription,
  ) async {
    await subscription?.cancel();
    if (_disposed && _events == null && !_shutdown.isCompleted) {
      _shutdown.complete();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _pending = null;
    _deadline?.cancel();
    // 종료 요청은 실행 중 네이티브 추론 뒤에 처리되어 모델을 안전하게 닫는다.
    _requests?.send(null);
    if (_events == null && !_shutdown.isCompleted) _shutdown.complete();
    super.dispose();
  }
}
