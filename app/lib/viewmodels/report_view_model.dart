import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/report_reason.dart';
import '../repository/report/report_repository.dart';

const _reportTimeout = Duration(seconds: 10);

enum ReportStatus { idle, sending, succeeded, failed, timedOut }

class ReportViewModel extends ChangeNotifier {
  ReportViewModel({required this._repository, required this._postId});

  final ReportRepository _repository;
  final String _postId;
  ReportStatus _status = ReportStatus.idle;
  Timer? _timer;
  Completer<ReportStatus?>? _pending;

  ReportStatus get status => _status;

  Future<ReportStatus?> submit(ReportReason reason, {String? detail}) {
    if (_pending != null || _status == ReportStatus.succeeded) {
      return Future.value();
    }

    final attempt = Completer<ReportStatus?>();
    _pending = attempt;
    _timer = Timer(
      _reportTimeout,
      () => _finish(attempt, ReportStatus.timedOut),
    );
    _setStatus(ReportStatus.sending);

    Future.sync(
      () => _repository.submitReport(_postId, reason: reason, detail: detail),
    ).then(
      (_) => _finish(attempt, ReportStatus.succeeded),
      onError: (Object error, StackTrace _) => _finish(
        attempt,
        error is TimeoutException ? ReportStatus.timedOut : ReportStatus.failed,
      ),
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
    if (_pending != attempt) return;

    _timer?.cancel();
    _pending = null;
    attempt.complete(status);
    _setStatus(status);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _pending?.complete();
    _pending = null;
    super.dispose();
  }
}
