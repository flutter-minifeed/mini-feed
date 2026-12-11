import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/report_reason.dart';
import '../repository/report/report_repository.dart';
import '../utils/app_logger.dart';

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
    log.d('report.send start');
    _timer = Timer(_reportTimeout, () {
      // Firestore may still acknowledge this write after the UI stops waiting.
      log.w('report.send result=timedOut');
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
      }, error: error),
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

  void _finish(
    Completer<ReportStatus?> attempt,
    ReportStatus status, {
    Object? error,
  }) {
    if (_latestAttempt != attempt) return;

    _timer?.cancel();
    _latestAttempt = null;
    if (!attempt.isCompleted) {
      attempt.complete(status);
    } else if (status != ReportStatus.postDeleted) {
      if (status != ReportStatus.succeeded) return;
      // 지연 안내 후 사유나 설명을 고치면 시트는 새 초안을 편집하는 중이다.
      if (_status != ReportStatus.timedOut) {
        log.i('report.send result=succeeded late=true draft=preserved');
        return;
      }
    }
    if (status == ReportStatus.succeeded) {
      log.i('report.send result=succeeded');
    } else if (status == ReportStatus.postDeleted) {
      log.w('report.send result=postDeleted');
    } else {
      logAppFailure('report.send', error);
    }
    if (status == ReportStatus.succeeded) {
      log.i('report.send result=succeeded');
    } else if (status == ReportStatus.postDeleted) {
      log.w('report.send result=postDeleted');
    } else {
      logAppFailure('report.send', error);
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
