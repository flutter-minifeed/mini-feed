import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/post.dart';
import '../repository/like/like_repository.dart';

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
  /// [post]를 그릴 때 쓸 좋아요 상태. 보내는 중이면 누른 뒤 상태를, 아니면 이 객체가 아는
  /// 마지막 값을, 처음 보는 글이면 [post]의 값을 돌려준다.
  LikeState stateOf(Post post);

  /// 하트를 누르면 부른다. 같은 글을 보내는 중이면 무시한다.
  void toggle(Post post);

  /// 실패 안내에서 다시 시도를 누르면 부른다. [failure]의 보내려던 상태를 다시 보낸다.
  /// 같은 글을 보내는 중이거나, 그 실패 뒤 같은 글을 다시 보냈으면 오래된 안내라 무시한다.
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

// 서버에서 확인한 좋아요와 그 시점. [version]은 확정·읽기 시작 순서를 비교하는 순번이다.
typedef _Known = ({LikeState state, int version});

class LikeViewModelImpl extends ChangeNotifier implements LikeViewModel {
  LikeViewModelImpl({required this._repository});

  // 캐시에서 채운 값은 서버에서 읽은 값이 언제 시작했든 바꿀 수 있도록 가장 낮은 순번을 쓴다.
  static const _cacheVersion = -1;

  final LikeRepository _repository;

  // 보내는 중인 글과, 그동안 화면에 보여줄 누른 뒤 상태.
  final _sending = <String, LikeState>{};

  // 글 ID별로 서버가 확정했거나 서버에서 읽은 마지막 좋아요.
  final _known = <String, _Known>{};

  // 글 ID별 마지막 실패. 같은 글을 다시 보내면 지워서, 그 전 실패 안내의 다시 시도를 무시한다.
  final _failed = <String, LikeFailureEvent>{};

  final _failures = StreamController<LikeFailureEvent>.broadcast();

  // 확정과 읽기 시작에 차례로 붙이는 순번.
  int _clock = 0;
  bool _disposed = false;

  @override
  Stream<LikeFailureEvent> get failures => _failures.stream;

  @override
  LikeState stateOf(Post post) =>
      _sending[post.id] ?? _known[post.id]?.state ?? _stateOf(post);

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
  Future<void> toggle(Post post) async {
    if (_disposed || _sending.containsKey(post.id)) return;
    // 화면이 가진 글이 아니라 이 객체가 아는 마지막 값에서 뒤집는다.
    await _send(post, liked: !stateOf(post).liked);
  }

  @override
  Future<void> retry(LikeFailureEvent failure) async {
    final post = failure.post;
    if (_disposed ||
        _sending.containsKey(post.id) ||
        _failed[post.id] != failure) {
      return;
    }
    await _send(post, liked: failure.liked);
  }

  Future<void> _send(Post post, {required bool liked}) async {
    _failed.remove(post.id);
    final current = stateOf(post);
    // 서버 값이 어긋나 있어도(눌렀는데 0개) 개수가 0 아래로 보이지 않게 한다.
    final change = liked == current.liked ? 0 : (liked ? 1 : -1);
    final count = current.likeCount + change;
    _sending[post.id] = (liked: liked, likeCount: count < 0 ? 0 : count);
    notifyListeners();

    final LikeState? result;
    try {
      result = await _repository.setLike(post.id, liked: liked);
    } catch (_) {
      _finish(
        post,
        failure: (post: post, liked: liked, reason: LikeFailure.rejected),
      );
      return;
    }
    if (result == null) {
      _finish(
        post,
        failure: (post: post, liked: liked, reason: LikeFailure.deleted),
      );
      return;
    }
    _finish(post, confirmed: result);
  }

  // 확정이면 그 값을 기억하고 보내는 중 표시를 지운다. 실패면 보내는 중 표시만 지워
  // 누르기 전에 알던 값으로 돌아가게 한다.
  void _finish(Post post, {LikeState? confirmed, LikeFailureEvent? failure}) {
    if (_disposed) return;
    if (confirmed != null) {
      _known[post.id] = (state: confirmed, version: ++_clock);
    }
    _sending.remove(post.id);
    notifyListeners();
    if (failure != null) {
      _failed[post.id] = failure;
      _failures.add(failure);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _failures.close();
    super.dispose();
  }
}

LikeState _stateOf(Post post) =>
    (liked: post.likedByMe, likeCount: post.likeCount);
