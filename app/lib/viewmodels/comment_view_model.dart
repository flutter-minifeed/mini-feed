import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../models/author.dart';
import '../models/comment.dart';
import '../models/post.dart';
import '../repository/comment/comment_repository.dart';
import '../repository/offline_exception.dart';

// 글쓰기(#14)와 같이 10초 안에 답이 없으면 응답이 없는 것으로 본다.
const _sendTimeout = Duration(seconds: 10);

/// 댓글 등록 결과. 상세 화면은 이 값으로 입력을 지우거나 안내 문구를 고른다.
enum CommentResult {
  /// 서버에 저장됐다. 10초가 지난 뒤 늦게 저장된 것도 알린다.
  sent,

  /// 서버가 거부했거나 글이 없어 저장하지 못했다.
  failed,

  /// 10초 안에 답이 없었다. 요청한 댓글은 나중에 저장될 수 있다.
  timedOut,

  /// 서버에 연결할 수 없었다. 10초가 지난 뒤 늦게 알게 된 것도 알린다.
  /// 상세 화면은 다시 읽어 오프라인 화면으로 바꾸고 입력을 막는다(#15).
  offline,
}

/// [postId] 글에 보낸 [body]의 등록 결과.
typedef CommentEvent = ({String postId, String body, CommentResult result});

/// 댓글 등록 상태를 글 ID별로 한 곳에서 관리한다(#20).
///
/// 서버 요청은 상세 화면을 나가도 취소되지 않는다. 그래서 요청 ID, 보내는 중 상태,
/// 등록을 확인한 댓글과 개수를 화면이 아니라 이 객체가 들고 있다. 상세를 닫았다 다시 열어도
/// 같은 본문은 같은 요청 ID로 보내 댓글이 두 번 생기지 않고, 10초가 지난 뒤 늦게 온 결과도
/// 놓치지 않는다. 피드와 상세는 각자 고친 사본이 아니라 [shown]·[commentsOf]로 같은 값을 그린다.
///
/// 앱 전체에서 하나만 만들어 [CommentScope]로 나눠 준다.
abstract interface class CommentViewModel implements Listenable {
  /// [postId] 글에 보낸 댓글의 응답을 기다리는 중인지. 10초가 지나면 false가 되어 다시 보낼 수 있다.
  bool sendingOn(String postId);

  /// [post]를 그릴 때 쓸 사본. 등록하며 서버가 확정한 댓글 수가 더 크면 그 값으로 바꾼다.
  /// 댓글은 지우는 기능이 없어 개수가 줄지 않으므로, 둘 중 큰 값이 더 최근 값이다.
  Post shown(Post post);

  /// 상세가 서버에서 읽은 [read]에 등록을 확인한 댓글 중 빠진 것을 더해
  /// [compareCommentsOldestFirst] 순서로 돌려준다. 등록 전에 시작한 읽기가 늦게 끝나도
  /// 방금 등록한 댓글이 목록에서 빠지지 않는다.
  List<Comment> commentsOf(String postId, List<Comment> read);

  /// 앞뒤 공백을 지우고 길이를 확인한 [body]를 [postId] 글에 등록한다. 결과는 [events]로 알린다.
  ///
  /// 같은 글에 같은 본문을 다시 보내면 등록을 확인하기 전까지 같은 요청 ID를 쓴다.
  /// 같은 글을 보내는 중이면 무시한다.
  void submit(String postId, String body);

  /// 등록 결과. 상세 화면을 나갔다 다시 열어도 같은 글의 결과를 받는다.
  Stream<CommentEvent> get events;

  void dispose();
}

// 한 번의 등록 요청. 같은 본문을 다시 보낼 때 [requestId]를 그대로 쓴다.
typedef _Request = ({String body, String requestId});

// 보낸 순번과 요청. 순번으로 그 글의 마지막 시도인지 가린다.
typedef _Attempt = ({int number, _Request request});

class CommentViewModelImpl extends ChangeNotifier implements CommentViewModel {
  CommentViewModelImpl({required this._repository, required this._author});

  final CommentRepository _repository;
  final Author _author;
  final _events = StreamController<CommentEvent>.broadcast();

  // 등록을 확인하지 못한 요청. 실패·응답 없음·연결 없음이어도 이미 저장됐을 수 있어서 남겨 둔다.
  final _pending = <String, _Request>{};
  // 글마다 마지막으로 보낸 시도. 이 시도만 보내는 중 상태와 실패 안내를 정한다.
  final _latest = <String, _Attempt>{};
  final _sending = <String>{};
  final _timers = <String, Timer>{};
  // 등록을 확인한 댓글(글 ID → 댓글 ID → 댓글)과 그때 서버가 확정한 댓글 수.
  final _added = <String, Map<String, Comment>>{};
  final _counts = <String, int>{};
  int _attempts = 0;
  bool _disposed = false;

  @override
  bool sendingOn(String postId) => _sending.contains(postId);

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
    _sending.add(postId);
    _timers[postId] = Timer(_sendTimeout, () {
      _timers.remove(postId);
      _sending.remove(postId);
      _emit(postId, body, CommentResult.timedOut);
    });
    notifyListeners();

    Future.sync(
      () => _repository.addComment(
        postId,
        body,
        author: _author,
        requestId: request.requestId,
      ),
    ).then(
      (added) {
        // 글이 없으면 저장하지 못한 것이다. 삭제된 글 안내는 #21에서 다룬다.
        if (added == null) {
          _fail(postId, attempt, CommentResult.failed);
        } else {
          _confirm(postId, attempt, added);
        }
      },
      onError: (Object error) {
        _fail(postId, attempt, switch (error) {
          OfflineException() => CommentResult.offline,
          TimeoutException() => CommentResult.timedOut,
          _ => CommentResult.failed,
        });
      },
    );
  }

  // 등록을 확인하기 전까지 같은 본문은 같은 요청 ID로 보낸다. 앞 요청이 이미 저장됐어도
  // 저장소가 기존 댓글을 돌려줘서 두 번 생기지 않는다. 본문이 바뀌면 다른 댓글이다.
  _Request _requestFor(String postId, String body) {
    final pending = _pending[postId];
    if (pending != null && pending.body == body) return pending;
    final request = (body: body, requestId: _newRequestId());
    _pending[postId] = request;
    return request;
  }

  // 등록을 확인한 결과는 시한이 지났거나 더 새 시도가 있어도 반영한다. 서버에 이미 있는 댓글이다.
  void _confirm(String postId, _Attempt attempt, AddedComment added) {
    if (_disposed) return;
    (_added[postId] ??= {})[added.comment.id] = added.comment;
    _counts[postId] = max(_counts[postId] ?? 0, added.commentCount);
    final requestId = attempt.request.requestId;
    // 등록한 요청 ID는 다시 쓰지 않는다. 같은 본문을 또 써도 새 댓글이다.
    if (_pending[postId]?.requestId == requestId) _pending.remove(postId);
    // 같은 요청을 다시 보내 기다리는 중이었다면 그 요청도 이 댓글로 끝난 것이다.
    if (_latest[postId]?.request.requestId == requestId) _settle(postId);
    _emit(postId, attempt.request.body, CommentResult.sent);
  }

  void _fail(String postId, _Attempt attempt, CommentResult result) {
    if (_disposed) return;
    final latest = _latest[postId]?.number == attempt.number;
    // 더 새 시도가 있으면 그 결과가 안내를 정한다. 연결 없음은 예외로, 늦게 알았어도
    // 알려야 상세가 다시 읽어 입력을 막는다.
    if (!latest && result != CommentResult.offline) return;
    final wasSending = latest && _settle(postId);
    // 시한이 지나 응답 없음을 이미 알렸으면 같은 안내를 다시 띄우지 않는다.
    if (result == CommentResult.timedOut && !wasSending) return;
    _emit(postId, attempt.request.body, result);
  }

  // 보내는 중 상태를 끝낸다. 시한이 지나 이미 끝났으면 false를 돌려준다.
  bool _settle(String postId) {
    _timers.remove(postId)?.cancel();
    return _sending.remove(postId);
  }

  void _emit(String postId, String body, CommentResult result) {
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

// 글쓰기(#14)와 같이 화면을 다시 열거나 기기가 달라도 겹치지 않도록 128비트 난수를 쓴다.
String _newRequestId() {
  final random = Random.secure();
  return List.generate(
    16,
    (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
}
