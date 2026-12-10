import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/report_reason.dart';
import '../repository/report/report_repository.dart';

const _reportTimeout = Duration(seconds: 10);

enum ReportStatus { idle, sending, succeeded, failed, timedOut, postDeleted }

class ReportViewModel extends ChangeNotifier {
  ReportViewModel({required this._repository, required this._postId});

  final ReportRepository _repository;
  final String _postId;
  ReportStatus _status = ReportStatus.idle;
  Timer? _timer;
  Completer<ReportStatus?>? _latestAttempt;

  ReportStatus get status => _status;

  Future<ReportStatus?> submit(ReportReason reason, {String? detail}) {
    if (_status == ReportStatus.sending ||
        _status == ReportStatus.succeeded ||
        _status == ReportStatus.postDeleted) {
      return Future.value();
    }

    final attempt = Completer<ReportStatus?>();
    _latestAttempt = attempt;
    _timer = Timer(_reportTimeout, () {
      // Firestore may still acknowledge this write after the UI stops waiting.
      attempt.complete(ReportStatus.timedOut);
      _setStatus(ReportStatus.timedOut);
    });
    _setStatus(ReportStatus.sending);

    Future.sync(
      () => _repository.submitReport(_postId, reason: reason, detail: detail),
    ).then(
      (_) => _finish(attempt, ReportStatus.succeeded),
      onError: (Object error, StackTrace _) => _finish(attempt, switch (error) {
        TimeoutException() => ReportStatus.timedOut,
        ReportPostDeletedException() => ReportStatus.postDeleted,
        _ => ReportStatus.failed,
      }),
    );
    return attempt.future;
  }

  void clearFailure() {
    if (_status == ReportStatus.failed || _status == ReportStatus.timedOut) {
      _setStatus(ReportStatus.idle);
    }
  }

  void _setStatus(ReportStatus status) {
    _status = status;
    notifyListeners();
  }

  void _finish(Completer<ReportStatus?> attempt, ReportStatus status) {
    if (_latestAttempt != attempt) return;

    _timer?.cancel();
    _latestAttempt = null;
    if (!attempt.isCompleted) {
      attempt.complete(status);
    } else if (status != ReportStatus.postDeleted) {
      // 사유나 설명을 고치면 clearFailure가 timedOut을 idle로 바꾼다.
      // 글 삭제는 계속 알리고, 늦은 접수는 전송 당시 초안을 기다리는 동안만 알린다.
      if (status != ReportStatus.succeeded ||
          _status != ReportStatus.timedOut) {
        return;
      }
    }
    _setStatus(status);
  }

  @override
  void dispose() {
    _timer?.cancel();
    final attempt = _latestAttempt;
    _latestAttempt = null;
    if (attempt != null && !attempt.isCompleted) attempt.complete();
    super.dispose();
  }
}
