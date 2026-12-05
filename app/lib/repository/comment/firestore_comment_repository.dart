import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../../models/author.dart';
import '../../models/comment.dart';
import '../offline_exception.dart';
import 'comment_repository.dart';

class FirestoreCommentRepository implements CommentRepository {
  FirestoreCommentRepository({required this._firestore});

  static const _server = GetOptions(source: Source.server);
  final FirebaseFirestore _firestore;

  @override
  Future<List<Comment>> getComments(String postId) async {
    final post = _firestore.collection('posts').doc(postId);
    try {
      final result = await post
          .collection('comments')
          .orderBy('createdAt')
          .orderBy(FieldPath.documentId)
          .get(_server);
      return List.unmodifiable(
        result.docs.map((comment) => _toComment(comment, postId)),
      );
    } on FirebaseException catch (error) {
      // #15 연결이 없거나 서버가 제때 답하지 않으면 캐시에 남은 예전 댓글 대신 조회 불가를 알린다.
      if (_isServerUnreachable(error)) throw const OfflineException();
      if (error.code != 'permission-denied') rethrow;
      // #16 가드가 원본 글이 없는 하위 경로의 조회를 차단한다.
      // 부모도 읽지 못하거나 실제로 존재하면 실패를 그대로 전달한다.
      final DocumentSnapshot<Map<String, dynamic>> parent;
      try {
        parent = await post.get(_server);
      } on FirebaseException catch (parentError) {
        // 부모 글을 확인하는 사이 연결이 끊겨도 같은 오프라인 계약으로 알린다(#15).
        if (_isServerUnreachable(parentError)) throw const OfflineException();
        rethrow;
      }
      if (!parent.exists) return const [];
      rethrow;
    }
  }

  @override
  Future<AddedComment?> addComment(
    String postId,
    String body, {
    required Author author,
    required String requestId,
  }) async {
    final post = _firestore.collection('posts').doc(postId);
    final ref = post.collection('comments').doc(requestId);
    try {
      final saved = await _firestore.runTransaction<_SaveResult?>((
        transaction,
      ) async {
        final postSnapshot = await transaction.get(post);
        if (!postSnapshot.exists) return null;
        final count = postSnapshot.data()!['commentCount'] as int;
        if ((await transaction.get(ref)).exists) {
          return (created: false, count: count);
        }

        transaction.set(ref, {
          'authorId': author.id,
          'nickName': author.nickName,
          'colorIndex': author.colorIndex,
          'body': body,
          'createdAt': FieldValue.serverTimestamp(),
        });
        // 규칙은 lastCommentId로 새 댓글을 확인한다. 동시 등록과 겹쳐도 맞도록 increment.
        transaction.update(post, {
          'commentCount': FieldValue.increment(1),
          'lastCommentId': requestId,
        });
        return (created: true, count: count + 1);
      });
      if (saved == null) return null;

      // 서버가 정한 작성 시각을 읽어 돌려준다.
      final DocumentSnapshot<Map<String, dynamic>> snapshot;
      try {
        snapshot = await ref.get(_server);
      } on FirebaseException catch (error) {
        // 댓글 저장 직후 글이 삭제되면 서버가 댓글 다시 읽기도 거부한다.
        if (error.code == 'permission-denied' &&
            !(await post.get(_server)).exists) {
          return null;
        }
        rethrow;
      }
      final comment = _toComment(snapshot, postId);
      if (!saved.created) {
        checkSameComment(comment, author: author, body: body);
      }
      return (comment: comment, commentCount: saved.count);
    } on FirebaseException catch (error) {
      final connectionError = _connectionErrorOf(error);
      if (connectionError == null) rethrow;
      throw connectionError;
    }
  }
}

typedef _SaveResult = ({bool created, int count});

// #15·#14 계약대로 연결 없음과 저장됐는지 모르는 시한 초과를 거부와 구분한다.
Object? _connectionErrorOf(FirebaseException error) => switch (error.code) {
  'unavailable' => const OfflineException(),
  'deadline-exceeded' => TimeoutException(error.message),
  _ => null,
};

// 연결이 없거나 서버가 시한 안에 답하지 않으면 서버에 닿지 못한 것으로 본다(#15).
bool _isServerUnreachable(FirebaseException error) =>
    error.code == 'unavailable' || error.code == 'deadline-exceeded';

Comment _toComment(
  DocumentSnapshot<Map<String, dynamic>> snapshot,
  String postId,
) {
  final data = snapshot.data();
  if (data == null) {
    throw StateError('댓글 ${snapshot.id}의 데이터가 없습니다.');
  }
  return Comment(
    id: snapshot.id,
    postId: postId,
    author: Author(
      id: data['authorId'] as String,
      nickName: data['nickName'] as String,
      colorIndex: data['colorIndex'] as int,
    ),
    body: data['body'] as String,
    createdAt: (data['createdAt'] as Timestamp).toDate().toLocal(),
  );
}
