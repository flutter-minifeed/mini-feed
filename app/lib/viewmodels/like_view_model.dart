import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/post.dart';
import '../repository/like/like_repository.dart';
import '../repository/offline_exception.dart';

// #15 오프라인 화면이 연결을 다시 확인하는 간격과 같다.
const _resendInterval = Duration(seconds: 10);

/// 좋아요를 서버에 반영하지 못하고 원래대로 되돌린 글, 보내려던 상태와 이유.
/// 다시 시도할 때 이 값을 그대로 [LikeViewModel.retry]에 넘긴다.
///
/// 다시 시도가 하트를 뒤집지 않고 [liked]를 보내야, 안내가 떠 있는 사이 하트를 직접 눌러
/// 바뀐 상태를 되돌리지 않는다.
typedef LikeFailureEvent = ({Post post, bool liked, LikeFailure reason});

/// 좋아요를 서버에 반영하지 못하고 원래대로 되돌린 이유. 화면은 이 값으로 안내 문구를 고른다.
enum LikeFailure {
  /// 서버가 요청을 거부했거나 저장하지 못했다.
  rejected,

  /// 보내는 사이 글이 삭제됐다.
  deleted,
}

/// 화면이 글을 읽기 시작할 때 받는 순번. 읽은 뒤 [LikeViewModel.applyRead]에 그대로 넘긴다.
typedef LikeReadTicket = int;

/// 피드·상세의 하트 상태와 개수를 글 ID별로 한 곳에서 관리한다(#18).
///
/// 하트를 누르면 서버 응답 전에 바뀐 상태를 먼저 보여주고, 저장하지 못하면 누르기 전 상태와
/// 개수로 되돌린다. 저장이 끝난 확정 값과 화면이 서버에서 읽은 값도 이 객체가 들고 있어서,
/// 피드와 상세는 각자 가진 글이 아니라 항상 [stateOf]로 같은 값을 그린다. 그래서 어느 화면이
/// 다른 일을 하던 중이어도 확정 값을 놓치지 않는다.
///
/// 앱 전체에서 하나만 만들어 [LikeScope]로 나눠 준다.
abstract interface class LikeViewModel implements Listenable {
  /// [post]를 그릴 때 쓸 좋아요 상태. 이 객체가 아는 마지막 값(처음 보는 글이면 [post]의
  /// 값)에, 서버가 아직 확정하지 않은 마지막으로 누른 상태를 얹는다.
  LikeState stateOf(Post post);

  /// 하트를 누르면 부른다. 화면에는 바로 반영하고, 한 글에는 한 번에 요청 하나만 보낸다.
  ///
  /// 보내는 중에 누르면 응답을 기다렸다가, 마지막으로 누른 상태가 확정 값과 다를 때만
  /// 이어서 보낸다. 연결이 없거나 시간 초과면 되돌리지 않고 기다렸다가, 10초마다 마지막으로
  /// 누른 상태만 다시 보낸다(#19).
  void toggle(Post post);

  /// 실패 안내에서 다시 시도를 누르면 부른다. [failure]의 보내려던 상태를 다시 보낸다.
  /// 같은 글을 보내는 중이거나, 그 실패 뒤 같은 글을 다시 눌렀거나, 연결을 기다리는 중이면
  /// 무시한다.
  void retry(LikeFailureEvent failure);

  /// 화면이 글을 읽기 시작할 때 부른다. 받은 순번을 읽은 뒤 [applyRead]에 넘긴다.
  LikeReadTicket startRead();

  /// 화면이 읽은 글의 좋아요를 반영한다.
  ///
  /// [ticket]을 받은 뒤에 확정된 좋아요는 이 결과로 덮지 않는다. 확정 전에 시작한 조회가
  /// 늦게 도착해도 방금 확정한 값을 유지하고, 확정 뒤에 시작한 새로고침은 다른 사용자가
  /// 바꾼 개수까지 그대로 보여준다.
  ///
  /// [fromServer]가 false(기기 캐시)면 처음 보는 글만 채운다. 캐시에는 내 좋아요 문서가
  /// 남지 않을 수 있어서, 서버에서 확인한 내 선택을 캐시 값으로 바꾸지 않는다.
  void applyRead(
    LikeReadTicket ticket,
    Iterable<Post> posts, {
    required bool fromServer,
  });

  /// 서버에 반영하지 못하고 되돌릴 때마다 알린다.
  Stream<LikeFailureEvent> get failures;

  void dispose();
}

/// 화면이 카드에 넘길 글. 이 객체가 아는 좋아요 상태로 바꾼 사본을 돌려준다.
extension LikeShownPost on LikeViewModel {
  Post shown(Post post) {
    final state = stateOf(post);
    return post.withLike(likedByMe: state.liked, likeCount: state.likeCount);
  }
}

// 마지막으로 누른 상태와 누르기 전 글.
typedef _Pressed = ({Post post, bool liked});

// 서버에서 확인한 좋아요와 그 시점. [version]은 확정·읽기 시작 순서를 비교하는 순번이다.
typedef _Known = ({LikeState state, int version});

class LikeViewModelImpl extends ChangeNotifier implements LikeViewModel {
  LikeViewModelImpl({required this._repository});

  // 캐시에서 채운 값은 서버에서 읽은 값이 언제 시작했든 바꿀 수 있도록 가장 낮은 순번을 쓴다.
  static const _cacheVersion = -1;

  final LikeRepository _repository;

  // 글 ID별로 서버가 확정했거나 서버에서 읽은 마지막 좋아요.
  final _known = <String, _Known>{};

  // 글 ID별 마지막 실패. 같은 글을 다시 보내면 지워서, 그 전 실패 안내의 다시 시도를 무시한다.
  final _failed = <String, LikeFailureEvent>{};

  // 서버가 아직 확정하지 않은 마지막으로 누른 상태와, 실패를 알릴 때 넘길 누르기 전 글.
  final _pressed = <String, _Pressed>{};

  // 응답을 기다리는 글. 한 글에는 요청을 하나만 보낸다.
  final _inFlight = <String>{};

  // 연결이 없거나 시간 초과로 다시 보내기를 기다리는 글(#19).
  final _waiting = <String>{};
  Timer? _resendTimer;

  final _failures = StreamController<LikeFailureEvent>.broadcast();

  // 확정과 읽기 시작에 차례로 붙이는 순번.
  int _clock = 0;
  bool _disposed = false;

  @override
  Stream<LikeFailureEvent> get failures => _failures.stream;

  @override
  LikeState stateOf(Post post) {
    final lastKnown = _lastKnownState(post);
    final pressed = _pressed[post.id];
    if (pressed == null) return lastKnown;
    return _stateWithLike(lastKnown, liked: pressed.liked);
  }

  LikeState _lastKnownState(Post post) =>
      _known[post.id]?.state ?? _stateOf(post);

  @override
  LikeReadTicket startRead() => ++_clock;

  @override
  void applyRead(
    LikeReadTicket ticket,
    Iterable<Post> posts, {
    required bool fromServer,
  }) {
    if (_disposed) return;
    var changed = false;
    for (final post in posts) {
      final known = _known[post.id];
      final keep = fromServer
          ? (known?.version ?? _cacheVersion) > ticket
          : known != null;
      if (keep) continue;
      final state = _stateOf(post);
      if (known?.state != state) changed = true;
      // 값이 같아도 순번은 올린다. 그래야 이보다 먼저 시작한 조회가 늦게 와서 덮지 못한다.
      _known[post.id] = (
        state: state,
        version: fromServer ? ticket : _cacheVersion,
      );
    }
    if (changed) notifyListeners();
  }

  @override
  void toggle(Post post) {
    if (_disposed) return;
    _pressed[post.id] = (
      post: _pressed[post.id]?.post ?? post,
      liked: !stateOf(post).liked,
    );
    notifyListeners();
    _sendLastPressed(post.id);
  }

  @override
  void retry(LikeFailureEvent failure) {
    final postId = failure.post.id;
    if (_disposed ||
        _inFlight.contains(postId) ||
        _waiting.contains(postId) ||
        _failed[postId] != failure) {
      return;
    }
    _pressed[postId] = (post: failure.post, liked: failure.liked);
    notifyListeners();
    _sendLastPressed(postId);
  }

  // 응답을 기다리거나 연결을 기다리는 중이면, 그 결과를 본 뒤 마지막 상태를 보낸다.
  void _sendLastPressed(String postId) {
    final pressed = _pressed[postId];
    if (pressed == null ||
        _inFlight.contains(postId) ||
        _waiting.contains(postId)) {
      return;
    }
    unawaited(_send(postId, pressed));
  }

  Future<void> _send(String postId, _Pressed sent) async {
    _failed.remove(postId);
    _inFlight.add(postId);
    final LikeState? result;
    try {
      result = await _repository.setLike(postId, liked: sent.liked);
    } on OfflineException {
      _waitForConnection(postId);
      return;
    } on TimeoutException {
      _waitForConnection(postId);
      return;
    } catch (_) {
      _finishFailed(postId, sent, LikeFailure.rejected);
      return;
    }
    if (result == null) {
      _finishFailed(postId, sent, LikeFailure.deleted);
    } else {
      _finishConfirmed(postId, result);
    }
  }

  void _finishConfirmed(String postId, LikeState confirmed) {
    if (_disposed) return;
    _inFlight.remove(postId);
    _known[postId] = (state: confirmed, version: ++_clock);
    if (_pressed[postId]?.liked == confirmed.liked) _pressed.remove(postId);
    notifyListeners();
    _sendLastPressed(postId);
  }

  // 보낸 뒤 다시 누르지 않았으면 누르기 전 값으로 되돌리고 알린다. 그사이 반대로 눌렀다면
  // 그 선택을 따른다. 삭제된 글은 더 보낼 곳이 없어 언제나 알린다.
  void _finishFailed(String postId, _Pressed sent, LikeFailure reason) {
    if (_disposed) return;
    _inFlight.remove(postId);
    final pressed = _pressed[postId]!;
    final changedMind = pressed.liked != sent.liked;
    if (changedMind && reason == LikeFailure.rejected) {
      if (pressed.liked == _lastKnownState(pressed.post).liked) {
        _pressed.remove(postId);
      }
      notifyListeners();
      _sendLastPressed(postId);
      return;
    }
    _pressed.remove(postId);
    notifyListeners();
    final failure = (post: pressed.post, liked: pressed.liked, reason: reason);
    _failed[postId] = failure;
    _failures.add(failure);
  }

  // 저장됐는지 모르므로 되돌리지 않는다.
  void _waitForConnection(String postId) {
    if (_disposed) return;
    _inFlight.remove(postId);
    _waiting.add(postId);
    if (!(_resendTimer?.isActive ?? false)) {
      _resendTimer = Timer(_resendInterval, _resendWaitingLikes);
    }
  }

  // 앞 요청이 저장됐을 수 있어 아는 값과 같아도 보낸다. 원하는 상태를 맞추는 요청이라
  // 다시 보내도 개수는 한 번만 바뀐다.
  void _resendWaitingLikes() {
    if (_disposed) return;
    final waiting = [..._waiting];
    _waiting.clear();
    waiting.forEach(_sendLastPressed);
  }

  @override
  void dispose() {
    _disposed = true;
    _resendTimer?.cancel();
    _failures.close();
    super.dispose();
  }
}

// 서버 값이 어긋나 있어도(눌렀는데 0개) 개수가 0 아래로 보이지 않게 한다.
LikeState _stateWithLike(LikeState base, {required bool liked}) {
  final change = liked == base.liked ? 0 : (liked ? 1 : -1);
  final count = base.likeCount + change;
  return (liked: liked, likeCount: count < 0 ? 0 : count);
}

LikeState _stateOf(Post post) =>
    (liked: post.likedByMe, likeCount: post.likeCount);
