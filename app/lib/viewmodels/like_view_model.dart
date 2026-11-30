import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/post.dart';
import '../repository/like/like_repository.dart';
import '../repository/offline_exception.dart';

// #15 피드·상세가 오프라인일 때 서버 연결을 다시 확인하는 간격과 같다.
const _retryInterval = Duration(seconds: 10);

/// 좋아요를 서버에 반영하지 못하고 되돌린 이유. 화면은 이 값으로 안내 문구를 고른다.
enum LikeFailure {
  /// 서버가 요청을 거부했다.
  rejected,

  /// 보내는 사이 글이 삭제됐다.
  deleted,
}

/// 게시글별 좋아요를 화면에 먼저 반영하고, 마지막으로 원한 상태만 서버에 보낸다(#19).
///
/// 피드와 상세가 같은 객체를 써야 상세를 닫아도 보내던 요청과 오프라인 동안 바꾼 상태가
/// 이어진다. 그래서 앱 전체에서 하나만 만든다.
abstract interface class LikeViewModel implements Listenable {
  /// [post]를 그릴 때 쓸 좋아요 상태. 바꾼 적 없는 글은 [post]의 값을 그대로 돌려준다.
  LikeState stateOf(Post post);

  /// 하트를 누르면 부른다. 바뀐 상태는 서버 응답 전에 [stateOf]에 바로 반영된다.
  void toggle(Post post);

  /// 화면이 서버에 글을 읽으러 가기 직전에 부른다. 받은 값을 [refresh]에 그대로 넘긴다.
  int startRead();

  /// 화면이 서버에서 새로 읽은 글을 넘긴다. 누른 적 있는 글 중 보낼 변경이 없는 글은
  /// 이 값을 새 기준으로 쓴다. 누른 적 없는 글은 [stateOf]가 화면이 가진 글 값을 그대로
  /// 쓰므로 기록하지 않는다. 화면 사이 글 값 동기화는 이 객체의 역할이 아니다.
  ///
  /// 새로 읽은 값에는 다른 사용자의 좋아요까지 들어 있어서다. 피드·상세가 글을 읽는 시점이
  /// 달라 값만 보고는 어느 쪽이 최신인지 알 수 없으므로, 캐시에서 읽은 글은 넘기지 않는다.
  /// [readStartedAt]은 그 조회 전에 받은 [startRead] 값이다. 조회를 시작한 뒤 누르거나
  /// 서버가 확정한 글은 조회 결과가 더 오래된 값이라 덮지 않는다.
  /// 화면을 그리는 중이 아닐 때 부른다.
  void refresh(Iterable<Post> posts, {required int readStartedAt});

  /// 서버에 반영하지 못하고 서버가 확정한 상태로 되돌릴 때마다 알린다.
  Stream<LikeFailure> get failures;

  void dispose();
}

class LikeViewModelImpl extends ChangeNotifier implements LikeViewModel {
  LikeViewModelImpl({required this._repository});

  final LikeRepository _repository;
  final _changes = <String, _LikeChange>{};
  final _failures = StreamController<LikeFailure>.broadcast();
  Timer? _retry;
  bool _disposed = false;
  // 누르기·확정·조회 시작의 선후를 비교하는 순번.
  int _clock = 0;

  @override
  Stream<LikeFailure> get failures => _failures.stream;

  @override
  LikeState stateOf(Post post) => _changes[post.id]?.shown ?? _stateIn(post);

  @override
  void toggle(Post post) {
    if (_disposed) return;
    final change = _changes[post.id] ??= _LikeChange(_stateIn(post));
    change.desired = !change.desired;
    change.version = ++_clock;
    notifyListeners();
    // 연결이 없다고 확인한 동안에는 누를 때마다 보내지 않고 다음 재확인 때 한 번에 보낸다.
    if (!(_retry?.isActive ?? false)) unawaited(_send(post.id, change));
  }

  @override
  int startRead() => ++_clock;

  @override
  void refresh(Iterable<Post> posts, {required int readStartedAt}) {
    if (_disposed) return;
    var changed = false;
    for (final post in posts) {
      final change = _changes[post.id];
      if (change == null || change.pending) continue;
      if (readStartedAt < change.version) continue;
      // 누른 적 있는 글은 화면마다 가진 글 값이 달라도 같은 상태가 보이도록,
      // 변경 기록을 지우지 않고 기준값만 바꾼다.
      change.confirmed = _stateIn(post);
      change.desired = post.likedByMe;
      change.version = readStartedAt;
      changed = true;
    }
    if (changed) notifyListeners();
  }

  // 같은 글의 요청은 하나씩 보낸다. 보내는 사이 다시 누르면 응답 뒤 그때의 마지막 상태만 보낸다.
  // 켬→끔처럼 서버 상태로 돌아왔으면 보내지 않는다. 다만 앞 요청이 저장됐는지 모르면
  // 서버 상태도 모르는 것이라, 확정한 상태와 같아도 마지막 상태를 보낸다.
  Future<void> _send(String postId, _LikeChange change) async {
    if (change.sending) return;
    if (!change.uncertain && change.desired == change.confirmed.liked) return;
    change.sending = true;
    final LikeState? result;
    try {
      result = await _repository.setLike(postId, liked: change.desired);
    } catch (error) {
      if (_disposed) return;
      change.sending = false;
      // 연결이 없거나 시한을 넘긴 요청은 저장됐는지 모르므로 되돌리지 않고 다시 보낸다.
      if (error is OfflineException || error is TimeoutException) {
        change.uncertain = true;
        _scheduleRetry();
      } else {
        _restore(change, LikeFailure.rejected);
      }
      return;
    }
    if (_disposed) return;
    change.sending = false;
    if (result == null) {
      _restore(change, LikeFailure.deleted);
      return;
    }
    change.confirmed = result;
    change.uncertain = false;
    change.version = ++_clock;
    notifyListeners();
    unawaited(_send(postId, change));
  }

  // 연결이 없거나 시한을 넘기면 일정 시간 뒤 아직 반영하지 못한 글을 다시 보낸다.
  // setLike는 원하는 상태를 맞추는 요청이라 같은 상태를 다시 보내도 개수는 한 번만 바뀐다.
  void _scheduleRetry() {
    if (_retry?.isActive ?? false) return;
    _retry = Timer(_retryInterval, () {
      for (final MapEntry(key: postId, value: change) in _changes.entries) {
        unawaited(_send(postId, change));
      }
    });
  }

  // 서버가 마지막으로 확정한 상태·개수로 되돌린다.
  void _restore(_LikeChange change, LikeFailure failure) {
    change.desired = change.confirmed.liked;
    change.uncertain = false;
    change.version = ++_clock;
    notifyListeners();
    _failures.add(failure);
  }

  @override
  void dispose() {
    _disposed = true;
    _retry?.cancel();
    _failures.close();
    super.dispose();
  }
}

LikeState _stateIn(Post post) =>
    (liked: post.likedByMe, likeCount: post.likeCount);

// 한 게시글의 좋아요 변경. [confirmed]는 서버에서 알게 된 가장 최근 상태이고,
// [desired]는 사용자가 마지막으로 원한 상태다.
class _LikeChange {
  _LikeChange(this.confirmed) : desired = confirmed.liked;

  LikeState confirmed;
  bool desired;
  bool sending = false;

  // 앞 요청이 연결 끊김·시한 초과로 끝나 서버에 저장됐는지 모른다.
  bool uncertain = false;

  // 마지막으로 누르거나 확정하거나 새 값을 받은 순번. 이보다 먼저 시작한 조회는 덮지 않는다.
  int version = 0;

  // 서버에 보내는 중이거나 아직 보내지 못한 변경이 있다.
  bool get pending => sending || uncertain || desired != confirmed.liked;

  // 서버 값이 어긋나 있어도(눌렀는데 0개) 개수가 0 아래로 보이지 않게 한다.
  LikeState get shown {
    if (desired == confirmed.liked) return confirmed;
    final count = confirmed.likeCount + (desired ? 1 : -1);
    return (liked: desired, likeCount: count < 0 ? 0 : count);
  }
}
