import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:logger/logger.dart';

import '../repository/offline_exception.dart';

// logger의 기본 필터를 사용해 디버그 실행에서만 콘솔에 기록한다.
// 본문·닉네임·문서 ID나 예외 메시지 대신 정해진 상태와 개수만 기록한다.
final log = Logger(level: Level.debug, printer: _AppLogPrinter());

void logAppFailure(String operation, Object? error) {
  final cause = switch (error) {
    OfflineException() => 'offline',
    TimeoutException() => 'timeout',
    FirebaseException(code: 'permission-denied') => 'permissionDenied',
    FirebaseException(code: 'unavailable') => 'serverUnavailable',
    FirebaseException(code: 'deadline-exceeded') => 'timeout',
    FirebaseException() => 'firebaseError',
    _ => 'unexpected',
  };
  final message = '$operation result=failed cause=$cause';
  switch (cause) {
    case 'offline' || 'timeout' || 'serverUnavailable':
      log.w(message);
    default:
      log.e(message);
  }
}

class _AppLogPrinter extends LogPrinter {
  @override
  List<String> log(LogEvent event) => [
    '${DateTimeFormat.dateAndTime(event.time.toLocal())} '
        '[${event.level.name.toUpperCase()}] ${event.message}',
  ];
}
