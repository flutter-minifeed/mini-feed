import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../models/author.dart';
import '../models/comment.dart';
import '../models/post.dart';
import '../repository/comment/comment_repository.dart';
import '../repository/offline_exception.dart';
import '../utils/app_logger.dart';

// 글쓰기(#14)와 같이 10초 안에 답이 없으면 응답이 없는 것으로 본다.
const _sendTimeout = Duration(seconds: 10);

/// 댓글 등록 결과. 10초가 지난 뒤 늦게 온 저장·연결 없음도 알린다.
enum CommentResult { sent, failed, timedOut, offline, deleted }

typedef CommentEvent = ({String postId, String body, CommentResult result});

/// 글 ID별 댓글 등록 상태. 서버 요청은 상세를 나가도 이어지므로 세션에 하나만 둔다.
/// 상세를 다시 열어도 같은 본문은 같은 요청 ID로 보내고, 늦게 온 결과도 반영한다.
abstract interface class CommentViewModel implements Listenable {
  /// 응답을 기다리는 중인지. 10초가 지나면 false가 되어 다시 보낼 수 있다.
  bool sendingOn(String postId);

  /// 아직 확정되지 않은 본문. 보내는 중이거나 실패·응답 없음으로 끝나도 남는다.
  String? unsentBodyOf(String postId);

  /// 등록하며 확정된 댓글 수가 더 크면 그 값을 쓴 사본. 댓글은 지우지 않아 줄지 않는다.
  Post shown(Post post);

  /// 서버에서 읽은 [read]에 확정된 댓글 중 빠진 것을 더해 오래된 순으로 돌려준다.
  List<Comment> commentsOf(String postId, List<Comment> read);

  /// 검증된 [body]를 등록한다. 같은 글을 보내는 중이면 무시하고, 결과는 [events]로 알린다.
  void submit(String postId, String body);

  Stream<CommentEvent> get events;

  void dispose();
}

typedef _Request = ({String body, String requestId});

// 순번으로 그 글의 마지막 시도인지 가린다.
typedef _Attempt = ({int number, _Request request});

class CommentViewModelImpl extends ChangeNotifier implements CommentViewModel {
  CommentViewModelImpl({required this._repository, required this._author});

  final CommentRepository _repository;
  final Author _author;
  final _events = StreamController<CommentEvent>.broadcast();

  // 실패해도 이미 저장됐을 수 있어서, 확정될 때까지 요청 ID를 남겨 둔다.
  final _pending = <String, _Request>{};
  final _latest = <String, _Attempt>{};
  // 시한이 남아 있는 동안이 보내는 중이다.
  final _timers = <String, Timer>{};
  // 글 ID → 댓글 ID → 확정된 댓글.
  final _added = <String, Map<String, Comment>>{};
  final _counts = <String, int>{};
  // 같은 ID로 다시 보낸 요청이 아직 떠 있을 수 있어, 확정 뒤 결과는 무시한다.
  final _confirmedRequestIds = <String>{};
  int _attempts = 0;
  bool _disposed = false;

  @override
  bool sendingOn(String postId) => _timers.containsKey(postId);

  @override
  String? unsentBodyOf(String postId) => _pending[postId]?.body;

  @override
  Post shown(Post post) {
    final count = _counts[post.id];
    if (count == null || count <= post.commentCount) return post;
    return post.withCommentCount(count);
  }

  @override
  List<Comment> commentsOf(String postId, List<Comment> read) {
    final added = _added[postId];
    if (added == null) return read;
    final readIds = {for (final comment in read) comment.id};
    final missing = added.values.where((c) => !readIds.contains(c.id));
    if (missing.isEmpty) return read;
    final merged = [...read, ...missing]..sort(compareCommentsOldestFirst);
    return List.unmodifiable(merged);
  }

  @override
  Stream<CommentEvent> get events => _events.stream;

  @override
  void submit(String postId, String body) {
    if (_disposed || sendingOn(postId)) return;
    final request = _requestFor(postId, body);
    final attempt = (number: ++_attempts, request: request);
    _latest[postId] = attempt;
    appLogger.d('comment.send start');
    _timers[postId] = Timer(_sendTimeout, () {
      _timers.remove(postId);
      _emit(postId, body, CommentResult.timedOut);
    });
    notifyListeners();
    unawaited(_send(postId, attempt));
  }

  Future<void> _send(String postId, _Attempt attempt) async {
    final request = attempt.request;
    final AddedComment? added;
    try {
      added = await _repository.addComment(
        postId,
        request.body,
        author: _author,
        requestId: request.requestId,
      );
    } on OfflineException {
      _fail(postId, attempt, CommentResult.offline);
      return;
    } on TimeoutException {
      _fail(postId, attempt, CommentResult.timedOut);
      return;
    } catch (error) {
      _fail(postId, attempt, CommentResult.failed, error: error);
      return;
    }
    // 저장소는 글이 없으면 null을 돌려준다. 다른 기기에서 삭제된 글이다.
    if (added == null) {
      _fail(postId, attempt, CommentResult.deleted);
    } else {
      _confirm(postId, attempt, added);
    }
  }

  // 본문이 바뀌면 다른 댓글이라 새 요청 ID를 쓴다.
  _Request _requestFor(String postId, String body) {
    final pending = _pending[postId];
    if (pending != null && pending.body == body) return pending;
    final request = (body: body, requestId: _newRequestId());
    _pending[postId] = request;
    return request;
  }

  // 서버에 이미 있는 댓글이라 시한이 지났거나 더 새 시도가 있어도 반영한다.
  void _confirm(String postId, _Attempt attempt, AddedComment added) {
    if (_disposed) return;
    (_added[postId] ??= {})[added.comment.id] = added.comment;
    _counts[postId] = max(_counts[postId] ?? 0, added.commentCount);
    final requestId = attempt.request.requestId;
    if (!_confirmedRequestIds.add(requestId)) return;
    if (_pending[postId]?.requestId == requestId) _pending.remove(postId);
    if (_latest[postId]?.request.requestId == requestId) _settle(postId);
    _emit(postId, attempt.request.body, CommentResult.sent);
  }

  void _fail(
    String postId,
    _Attempt attempt,
    CommentResult result, {
    Object? error,
  }) {
    if (_disposed) return;
    if (_confirmedRequestIds.contains(attempt.request.requestId)) return;
    final latest = _latest[postId]?.number == attempt.number;
    // 더 새 시도가 안내를 정한다. 연결 없음·글 삭제는 늦게 알아도 알려 상세가 따르게 한다.
    final always =
        result == CommentResult.offline || result == CommentResult.deleted;
    if (!latest && !always) return;
    final wasSending = latest && _settle(postId);
    // 응답 없음은 시한이 지날 때 이미 알렸다.
    if (result == CommentResult.timedOut && !wasSending) return;
    _emit(postId, attempt.request.body, result, error: error);
  }

  // 시한이 지나 이미 끝났으면 false다.
  bool _settle(String postId) {
    final timer = _timers.remove(postId);
    timer?.cancel();
    return timer != null;
  }

  void _emit(
    String postId,
    String body,
    CommentResult result, {
    Object? error,
  }) {
    final message = 'comment.send result=${result.name}';
    switch (result) {
      case CommentResult.sent:
        appLogger.i(message);
      case CommentResult.failed:
        logAppFailure('comment.send', error);
      case CommentResult.timedOut ||
          CommentResult.offline ||
          CommentResult.deleted:
        appLogger.w(message);
    }
    _events.add((postId: postId, body: body, result: result));
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    for (final timer in _timers.values) {
      timer.cancel();
    }
    _timers.clear();
    _events.close();
    super.dispose();
  }
}

// 글쓰기(#14)와 같은 128비트 난수.
String _newRequestId() {
  final random = Random.secure();
  return List.generate(
    16,
    (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
}
