import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../models/author.dart';
import '../repository/comment/comment_repository.dart';
import '../repository/offline_exception.dart';

// 글쓰기(#14)와 같이 10초 안에 답이 없으면 응답이 없는 것으로 본다.
const _sendTimeout = Duration(seconds: 10);

/// 댓글 등록 상태. 상세 화면은 이 값으로 입력을 막거나 안내 문구를 고른다.
enum CommentStatus {
  idle,
  sending,

  /// 서버가 거부했거나 글이 없어 저장하지 못했다.
  failed,

  /// 10초 안에 답이 없었다. 요청한 댓글은 나중에 저장될 수 있다.
  timedOut,

  /// 서버에 연결할 수 없었다. 상세 화면은 오프라인 화면으로 바꿔 입력을 막는다(#15).
  offline,
}

/// 상세 화면 하나의 댓글 등록(#20).
///
/// 같은 본문을 다시 보내면 같은 요청 ID를 써서, 응답을 못 받은 앞 요청이 저장됐더라도
/// 댓글이 두 번 생기지 않는다. 등록에 성공하거나 본문이 바뀌면 새 요청 ID를 만든다.
/// 상세 화면에서만 쓰여 테스트도 저장소 대역으로 하므로 인터페이스를 따로 두지 않는다.
class CommentViewModel extends ChangeNotifier {
  CommentViewModel({
    required this._repository,
    required this._author,
    required this._postId,
  });

  final CommentRepository _repository;
  final Author _author;
  final String _postId;

  CommentStatus _status = CommentStatus.idle;
  String? _submittedBody;
  String? _requestId;
  int _attempt = 0;
  bool _disposed = false;
  Timer? _timer;
  Completer<AddedComment?>? _pendingResult;

  CommentStatus get status => _status;

  bool get sending => _status == CommentStatus.sending;

  /// 앞뒤 공백을 지우고 길이를 확인한 [body]를 등록한다.
  ///
  /// 성공하면 저장된 댓글과 서버가 확정한 댓글 수를 돌려준다. 실패·응답 없음·연결 없음이면
  /// null을 돌려주고 [status]로 이유를 알린다. 보내는 중에 다시 부르면 무시하고 null을 돌려준다.
  Future<AddedComment?> submit(String body) {
    if (_disposed || sending) return Future.value();

    if (_requestId == null || body != _submittedBody) {
      _requestId = _newRequestId();
      _submittedBody = body;
    }

    final attempt = ++_attempt;
    final result = Completer<AddedComment?>();
    _pendingResult = result;
    _status = CommentStatus.sending;
    _timer = Timer(
      _sendTimeout,
      () => _finish(attempt, CommentStatus.timedOut),
    );
    notifyListeners();

    Future.sync(
      () => _repository.addComment(
        _postId,
        body,
        author: _author,
        requestId: _requestId!,
      ),
    ).then(
      (added) {
        // 글이 없으면(null) 저장하지 못한 것이다. 삭제된 글 안내는 #21에서 다룬다.
        if (added == null) {
          _finish(attempt, CommentStatus.failed);
          return;
        }
        _finish(attempt, CommentStatus.idle, added);
      },
      onError: (Object error, StackTrace stack) {
        _finish(attempt, switch (error) {
          OfflineException() => CommentStatus.offline,
          TimeoutException() => CommentStatus.timedOut,
          _ => CommentStatus.failed,
        });
      },
    );
    return result.future;
  }

  // 시한이 지난 뒤 늦게 온 응답은 무시하고 요청 ID도 그대로 둔다. 같은 본문을 다시 보내면
  // 같은 요청 ID라, 앞 요청이 저장됐어도 새 댓글을 만들지 않고 기존 댓글을 돌려받는다.
  void _finish(int attempt, CommentStatus status, [AddedComment? added]) {
    if (_disposed || attempt != _attempt || !sending) return;
    _timer?.cancel();
    // 등록한 요청 ID는 다시 쓰지 않는다. 같은 본문을 또 써도 새 댓글이다.
    if (added != null) _requestId = null;
    _status = status;
    _pendingResult?.complete(added);
    _pendingResult = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _pendingResult?.complete();
    _pendingResult = null;
    super.dispose();
  }
}

// 글쓰기(#14)와 같이 화면을 다시 열거나 기기가 달라도 겹치지 않도록 128비트 난수를 쓴다.
String _newRequestId() {
  final random = Random.secure();
  return List.generate(
    16,
    (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
}
