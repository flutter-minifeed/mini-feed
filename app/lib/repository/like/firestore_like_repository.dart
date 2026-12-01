import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../offline_exception.dart';
import 'like_repository.dart';

/// `posts/{postId}/likes/{uid}` 문서 하나가 좋아요 하나다.
/// 문서 ID가 누른 사람의 UID라서 같은 사람은 한 글에 한 문서만 가진다.
class FirestoreLikeRepository implements LikeRepository {
  FirestoreLikeRepository({required this._firestore, required this._userId});

  static const _server = GetOptions(source: Source.server);

  final FirebaseFirestore _firestore;

  /// 좋아요 문서 ID로 쓰는 현재 사용자 UID.
  final String _userId;

  @override
  Future<LikeState?> setLike(String postId, {required bool liked}) async {
    try {
      final result = await _setLike(postId, liked: liked);
      if (result != null) unawaited(_refreshCache(postId));
      return result;
    } on FirebaseException catch (error) {
      // 트랜잭션은 서버 연결이 필요하다. #15의 오프라인 계약대로 바꿔, 오프라인 좋아요
      // 전송(#19)이 Firestore 코드를 몰라도 실패 이유를 구분하게 한다.
      if (error.code == 'unavailable') throw const OfflineException();
      // 시한 초과는 저장됐는지 모르는 상태라 거부와 구분한다(#14 addPost와 같은 계약).
      if (error.code == 'deadline-exceeded') {
        throw TimeoutException(error.message);
      }
      rethrow;
    }
  }

  // 트랜잭션은 서버에만 쓰고 기기 캐시는 바꾸지 않는다(#19). 앱을 켜 둔 동안에는 좋아요
  // 뷰모델이 확정 값을 들고 있지만, 앱을 오프라인으로 다시 켜면 캐시만 남아 누른 글이
  // 누르지 않은 것으로 보인다. 저장한 글과 내 좋아요를 일반 조회로 한 번 더 읽어 캐시를
  // 서버 값으로 맞춘다. 익명 계정은 기기마다 달라 내 좋아요는 이 기기의 저장으로만 생기므로,
  // 글을 읽을 때마다 내 좋아요를 다시 읽지 않아도 된다. 저장은 끝났으므로 실패는 무시한다.
  Future<void> _refreshCache(String postId) async {
    try {
      final post = _firestore.collection('posts').doc(postId);
      await Future.wait([
        post.get(_server),
        post.collection('likes').doc(_userId).get(_server),
      ]);
    } catch (_) {}
  }

  Future<LikeState?> _setLike(String postId, {required bool liked}) {
    final post = _firestore.collection('posts').doc(postId);
    final like = post.collection('likes').doc(_userId);

    // 글과 내 좋아요를 같은 트랜잭션에서 읽는다.
    // 다른 사용자가 그사이 개수를 바꾸면 커밋이 거절되고 새 값으로 다시 실행된다.
    return _firestore.runTransaction<LikeState?>((transaction) async {
      final postSnapshot = await transaction.get(post);
      if (!postSnapshot.exists) return null;
      final likeCount = postSnapshot.data()!['likeCount'] as int;

      final likeSnapshot = await transaction.get(like);
      // 이미 원하는 상태면 쓰지 않아서 중복 설정·취소가 개수를 바꾸지 않는다.
      if (likeSnapshot.exists == liked) {
        return (liked: liked, likeCount: likeCount);
      }

      final change = liked ? 1 : -1;
      if (liked) {
        transaction.set(like, {'createdAt': FieldValue.serverTimestamp()});
      } else {
        transaction.delete(like);
      }
      // 읽은 개수를 그대로 쓰면, 다른 사용자가 먼저 커밋했을 때 규칙의 ±1 검사에
      // 걸려 재시도 없이 권한 거부가 난다. 서버가 현재 값에 더하도록 increment를 쓴다.
      transaction.update(post, {'likeCount': FieldValue.increment(change)});
      return (liked: liked, likeCount: likeCount + change);
    });
  }
}
