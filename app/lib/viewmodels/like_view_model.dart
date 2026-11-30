import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/post.dart';
import '../repository/like/like_repository.dart';

/// 서버가 확정한 한 게시글의 좋아요.
typedef LikeUpdate = ({String postId, LikeState state});

/// 좋아요를 서버에 반영하지 못하고 원래대로 되돌린 글과 이유.
/// [post]는 누르기 전 글이라, 다시 시도할 때 그대로 [LikeViewModel.toggle]에 넘긴다.
typedef LikeFailureEvent = ({Post post, LikeFailure reason});

/// 좋아요를 서버에 반영하지 못하고 원래대로 되돌린 이유. 화면은 이 값으로 안내 문구를 고른다.
enum LikeFailure {
  /// 서버가 요청을 거부했거나 저장하지 못했다.
  rejected,

  /// 보내는 사이 글이 삭제됐다.
  deleted,
}

/// 피드·상세의 하트를 누르면 서버 응답 전에 바뀐 상태를 먼저 보여주고(#18),
/// 저장하지 못하면 누르기 전 상태와 개수로 되돌린다.
///
/// 피드와 상세가 같은 객체를 써야 상세를 닫아도 보내던 요청의 결과가 피드에 반영된다.
/// 그래서 앱 전체에서 하나만 만들어 [LikeScope]로 나눠 준다.
abstract interface class LikeViewModel implements Listenable {
  /// [post]를 그릴 때 쓸 좋아요 상태. 보내는 중이면 누른 뒤 상태를, 아니면 [post]의 값을 돌려준다.
  LikeState stateOf(Post post);

  /// 하트를 누르면 부른다. 같은 글을 보내는 중이거나 어느 화면이든 글을 다시 읽는 중이면
  /// 누른 것을 무시한다.
  void toggle(Post post);

  /// 어느 화면이든 [guardRead]로 글을 다시 읽는 중이면 true. 화면은 그동안 하트를 막는다.
  bool get reading;

  /// 서버가 확정한 좋아요를 알린다. 화면은 들고 있는 글을 이 값으로 바꾼다.
  ///
  /// 확정 값을 이 객체가 계속 들고 있지 않고 화면의 글에 넣는 이유는, 나중에 서버에서
  /// 새로 읽은 글(다른 사용자의 좋아요 포함)이 그대로 화면에 보이게 하기 위해서다.
  Stream<LikeUpdate> get updates;

  /// 서버에 반영하지 못하고 되돌릴 때마다 알린다.
  Stream<LikeFailureEvent> get failures;

  /// 화면이 글을 서버에서 다시 읽을 때 [read]를 이것으로 감싼다.
  ///
  /// 보내는 중인 좋아요가 모두 끝난 뒤 읽기를 시작하고, 읽는 동안에는 모든 화면의 하트를 막는다.
  /// 그래서 읽기 전에 시작한 조회가 그 사이 확정한 좋아요를 누르기 전 값으로 덮지 않는다.
  /// 피드가 읽는 동안 상세에서 누르는 경우도 같이 막는다.
  Future<T> guardRead<T>(Future<T> Function() read);

  void dispose();
}

/// 화면이 카드에 넘길 글. 보내는 중이면 누른 뒤 상태로 바꾼 사본을 돌려준다.
extension LikeShownPost on LikeViewModel {
  Post shown(Post post) {
    final state = stateOf(post);
    return post.withLike(likedByMe: state.liked, likeCount: state.likeCount);
  }
}

class LikeViewModelImpl extends ChangeNotifier implements LikeViewModel {
  LikeViewModelImpl({required this._repository});

  final LikeRepository _repository;

  // 보내는 중인 글과, 그동안 화면에 보여줄 누른 뒤 상태.
  final _sending = <String, LikeState>{};

  // 화면이 확정 값을 받는 즉시 글을 바꿔야, 보내는 중 표시가 사라지는 사이에
  // 누르기 전 값이 한 프레임 보이지 않는다. 그래서 동기로 알린다.
  final _updates = StreamController<LikeUpdate>.broadcast(sync: true);
  final _failures = StreamController<LikeFailureEvent>.broadcast();
  Completer<void>? _idle;
  int _reads = 0;
  bool _disposed = false;

  @override
  Stream<LikeUpdate> get updates => _updates.stream;

  @override
  Stream<LikeFailureEvent> get failures => _failures.stream;

  @override
  LikeState stateOf(Post post) =>
      _sending[post.id] ?? (liked: post.likedByMe, likeCount: post.likeCount);

  @override
  bool get reading => _reads > 0;

  @override
  Future<T> guardRead<T>(Future<T> Function() read) async {
    // 화면을 그리는 중에 불려도 알림이 그 안에서 나가지 않게 한 번 넘긴다.
    await Future<void>.value();
    // 보내는 중인 좋아요가 없다고 확인한 순간 바로 읽기 표시를 올려, 그 사이 새로 누른
    // 좋아요가 끼어들지 못하게 한다.
    while (_sending.isNotEmpty) {
      await (_idle ??= Completer<void>()).future;
    }
    _reads++;
    if (!_disposed) notifyListeners();
    try {
      return await read();
    } finally {
      _reads--;
      if (!_disposed) notifyListeners();
    }
  }

  @override
  Future<void> toggle(Post post) async {
    if (_disposed || reading || _sending.containsKey(post.id)) return;
    final liked = !post.likedByMe;
    // 서버 값이 어긋나 있어도(눌렀는데 0개) 개수가 0 아래로 보이지 않게 한다.
    final count = post.likeCount + (liked ? 1 : -1);
    _sending[post.id] = (liked: liked, likeCount: count < 0 ? 0 : count);
    notifyListeners();

    final LikeState? result;
    try {
      result = await _repository.setLike(post.id, liked: liked);
    } catch (_) {
      _finish(post, failure: LikeFailure.rejected);
      return;
    }
    if (result == null) {
      _finish(post, failure: LikeFailure.deleted);
      return;
    }
    _finish(post, confirmed: result);
  }

  // 확정 값을 먼저 알려 화면의 글을 바꾼 뒤 보내는 중 표시를 지운다.
  // 실패면 보내는 중 표시만 지워 화면이 가진 누르기 전 글로 돌아가게 한다.
  void _finish(Post post, {LikeState? confirmed, LikeFailure? failure}) {
    if (_disposed) return;
    if (confirmed != null) _updates.add((postId: post.id, state: confirmed));
    _sending.remove(post.id);
    notifyListeners();
    if (failure != null) _failures.add((post: post, reason: failure));
    if (_sending.isEmpty) {
      _idle?.complete();
      _idle = null;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _idle?.complete();
    _updates.close();
    _failures.close();
    super.dispose();
  }
}
