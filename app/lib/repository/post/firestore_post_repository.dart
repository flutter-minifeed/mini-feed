import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';

import '../../models/author.dart';
import '../../models/post.dart';
import '../offline_exception.dart';
import 'post_repository.dart';

class FirestorePostRepository implements PostRepository {
  FirestorePostRepository({
    required this._firestore,
    required this.currentUser,
  });

  static const _server = GetOptions(source: Source.server);
  static const _cache = GetOptions(source: Source.cache);

  final FirebaseFirestore _firestore;

  @override
  final Author currentUser;

  CollectionReference<Map<String, dynamic>> get _posts =>
      _firestore.collection('posts');

  Query<Map<String, dynamic>> get _newestFirst => _posts
      .orderBy('createdAt', descending: true)
      .orderBy(FieldPath.documentId, descending: true);

  @override
  Future<List<Post>> getPosts() async {
    final snapshot = await _newestFirst.get(_server);
    return List.unmodifiable(await _readPageWithLikes(snapshot.docs));
  }

  @override
  Future<PostPage> getPostPage({PostCursor? after}) async {
    var query = _newestFirst;
    if (after != null) {
      query = query.startAfter([
        Timestamp.fromDate(after.createdAt),
        after.postId,
      ]);
    }
    final snapshot = await _serverOrCache(query.limit(PostPage.pageSize).get);
    if (!snapshot.metadata.isFromCache) {
      try {
        final posts = await _readPageWithLikes(snapshot.docs);
        return PostPage(posts, fromCache: false);
      } on FirebaseException catch (error) {
        if (!_isServerUnreachable(error)) rethrow;
      }
    }
    // 목록을 서버에서 받았어도 좋아요를 캐시에서 읽었다면 캐시 결과로 알린다.
    // 피드가 오프라인 안내와 재조회를 예약해, 연결이 돌아오면 서버 값으로 바뀐다.
    return PostPage(await _withCachedLikes(snapshot.docs), fromCache: true);
  }

  @override
  Future<PostRead?> getPostById(String id) async {
    // 목록과 같이 글을 먼저 #15 순서(서버 → 캐시)로 읽어 오프라인 판단을 그대로 따른다.
    // 트랜잭션은 SDK의 연결 끊김 상태를 일반 조회처럼 따르지 않아, 서버에서 읽혔을 때만 쓴다.
    final snapshot = await _serverOrCache(_posts.doc(id).get);
    if (!snapshot.exists) return null;
    if (!snapshot.metadata.isFromCache) {
      try {
        final post = (await _readWithLikes([snapshot.reference])).firstOrNull;
        return post == null ? null : (post: post, fromCache: false);
      } on FirebaseException catch (error) {
        if (!_isServerUnreachable(error)) rethrow;
      }
    }
    // 글을 캐시에서 읽었거나, 서버에서 읽었어도 좋아요를 캐시에서 읽었으면 캐시 결과로 알린다.
    final post = _toPost(
      snapshot,
      likedByMe: await _isLikedInCache(snapshot.reference),
    );
    return (post: post, fromCache: true);
  }

  // likedByMe는 공용 게시글 필드가 아니라 내 좋아요 문서가 있는지로 정한다(#18).
  // 규칙상 다른 사용자의 좋아요 문서는 읽을 수 없어서 글마다 내 문서만 확인한다.
  DocumentReference<Map<String, dynamic>> _myLike(
    DocumentReference<Map<String, dynamic>> post,
  ) => post.collection('likes').doc(currentUser.id);

  // 글과 내 좋아요를 한 트랜잭션에서 읽어 하트와 개수가 같은 시점의 값이 되게 한다.
  // 따로 읽으면 그 사이 저장된 좋아요 때문에 '눌렀는데 0개' 같은 조합이 나올 수 있다.
  // 트랜잭션은 읽은 문서가 커밋 전에 바뀌면 처음부터 다시 읽는다.
  // 트랜잭션은 서버에서만 읽으므로 서버에 닿지 못하면 FirebaseException이 그대로 전달된다.
  // 그사이 삭제된 글은 결과에서 뺀다.
  // [listed]가 있으면 다시 읽는 사이 삭제된 글을 빼지 않고 목록에서 받은 값으로 둔다.
  Future<List<Post>> _readWithLikes(
    List<DocumentReference<Map<String, dynamic>>> refs, {
    List<DocumentSnapshot<Map<String, dynamic>>>? listed,
  }) {
    return _firestore.runTransaction<List<Post>>((transaction) async {
      final posts = await Future.wait(refs.map((ref) => transaction.get(ref)));
      final likedByMe = await Future.wait(
        posts.map(
          (post) async =>
              post.exists &&
              (await transaction.get(_myLike(post.reference))).exists,
        ),
      );
      return [
        for (var i = 0; i < refs.length; i++)
          if (posts[i].exists)
            _toPost(posts[i], likedByMe: likedByMe[i])
          else if (listed != null)
            _toPost(listed[i], likedByMe: likedByMe[i]),
      ];
    });
  }

  // 목록에서 받은 글 수를 그대로 유지한다. 빼면 20개짜리 페이지가 짧아져 다음 페이지가
  // 없는 것으로 보이기 때문이다. 삭제된 글은 다음 새로고침에서 사라진다.
  Future<List<Post>> _readPageWithLikes(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
  ) async {
    // 좋아요 읽기 규칙이 글마다 부모 문서를 확인하므로 한 요청의 규칙 조회 수를 제한한다.
    const batchSize = 10;
    final posts = <Post>[];
    for (var start = 0; start < docs.length; start += batchSize) {
      final batch = docs.sublist(
        start,
        math.min(start + batchSize, docs.length),
      );
      posts.addAll(await _readWithLikes(_refsOf(batch), listed: batch));
    }
    return posts;
  }

  // 서버에 닿지 못할 때는 내 좋아요도 캐시에서 읽는다(#15).
  // 캐시에 없는 좋아요 문서는 누르지 않은 것으로 보고, 글 조회 자체는 실패시키지 않는다.
  Future<bool> _isLikedInCache(
    DocumentReference<Map<String, dynamic>> post,
  ) async {
    try {
      return (await _cacheOrOffline(_myLike(post).get)).exists;
    } on OfflineException {
      return false;
    }
  }

  // Future.wait는 넘긴 순서대로 결과를 돌려주므로 조회 순서가 유지된다.
  Future<List<Post>> _withCachedLikes(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
  ) {
    return Future.wait(
      docs.map(
        (doc) async =>
            _toPost(doc, likedByMe: await _isLikedInCache(doc.reference)),
      ),
    );
  }

  static List<DocumentReference<Map<String, dynamic>>> _refsOf(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
  ) => [for (final doc in docs) doc.reference];

  // 서버에 연결할 수 없거나 제때 답하지 않을 때만 기기 캐시에서 다시 읽는다(#15).
  // 복구를 확인하는 조회가 시간 초과로 끝나도 오프라인 상태와 재확인이 이어지게 한다.
  // 권한 거부 같은 다른 오류는 캐시 값으로 가리지 않고 그대로 전달한다.
  static Future<T> _serverOrCache<T>(
    Future<T> Function(GetOptions options) read,
  ) async {
    try {
      return await read(_server);
    } on FirebaseException catch (error) {
      if (!_isServerUnreachable(error)) rethrow;
    }
    return _cacheOrOffline(read);
  }

  // 캐시에도 없는 문서면 OfflineException으로 알린다.
  static Future<T> _cacheOrOffline<T>(
    Future<T> Function(GetOptions options) read,
  ) async {
    try {
      return await read(_cache);
    } on FirebaseException catch (error) {
      if (error.code != 'unavailable') rethrow;
      throw const OfflineException();
    }
  }

  @override
  Future<bool> deletePost(String id) async {
    final post = _posts.doc(id);
    final marker = _firestore.collection('deletedPosts').doc(id);
    final bool deleted;
    try {
      deleted = await _firestore.runTransaction((transaction) async {
        if (!(await transaction.get(post)).exists) return false;
        transaction.delete(post);
        transaction.set(marker, {'deletedAt': FieldValue.serverTimestamp()});
        return true;
      }, timeout: const Duration(seconds: 10));
    } on FirebaseException catch (error) {
      if (error.code != 'permission-denied') rethrow;
      // 먼저 끝난 삭제로 작성자 문서가 사라지면 두 번째 커밋은 규칙에서 거부될 수 있다.
      if (!(await post.get(_server)).exists) return false;
      rethrow;
    }
    await _refreshDeletedPostCache(post);
    return deleted;
  }

  Future<void> _refreshDeletedPostCache(
    DocumentReference<Map<String, dynamic>> post,
  ) async {
    // 트랜잭션에서 지운 문서는 기기 캐시에 남을 수 있다. 서버의 부재 결과로 갱신한다.
    try {
      await post.get(_server).timeout(const Duration(seconds: 2));
    } on FirebaseException {
      // 후속 조회가 실패해도 이미 확정된 삭제 결과는 유지한다.
    } on TimeoutException {
      // 캐시 갱신 때문에 삭제 화면을 계속 붙잡지 않는다.
    }
  }

  @override
  Future<Post> addPost(
    String body, {
    String? requestId,
    List<String> tags = const [],
  }) async {
    final savedTags = List<String>.unmodifiable(tags);
    final ref = _posts.doc(requestId);
    final fields = <String, Object>{
      'authorId': currentUser.id,
      'nickName': currentUser.nickName,
      'colorIndex': currentUser.colorIndex,
      'body': body,
      if (savedTags.isNotEmpty) 'tags': savedTags,
      'createdAt': FieldValue.serverTimestamp(),
      'likeCount': 0,
      'commentCount': 0,
    };
    _checkPostSize(ref.path, fields);
    try {
      // 같은 문서를 동시에 읽고 생성해도 커밋은 한 번만 성공한다.
      // 재시도된 트랜잭션은 기존 문서를 읽고 쓰기 없이 끝난다.
      final existing = await _firestore.runTransaction<Post?>((
        transaction,
      ) async {
        final snapshot = await transaction.get(ref);
        if (snapshot.exists) {
          // 앞선 요청이 이미 저장됐다면 그사이 좋아요를 눌렀을 수 있어 내 문서도 같이 읽는다.
          final like = await transaction.get(_myLike(ref));
          return _toPost(snapshot, likedByMe: like.exists);
        }

        transaction.set(ref, fields);
        return null;
      });

      if (existing != null) {
        return checkSameRequest(
          existing,
          author: currentUser,
          body: body,
          tags: savedTags,
        );
      }

      // 최초 생성은 서버가 확정한 작성 시각까지 읽고 나서 성공으로 반환한다.
      // 방금 만든 글이라 내 좋아요는 아직 없다.
      return _toPost(await ref.get(_server), likedByMe: false);
    } on FirebaseException catch (error) {
      if (error.code == 'deadline-exceeded') {
        throw TimeoutException(error.message);
      }
      rethrow;
    }
  }
}

// Firestore 문서명에는 16바이트, 문서에는 별도로 32바이트가 더해진다.
// https://firebase.google.com/docs/firestore/storage-size
void _checkPostSize(String path, Map<String, Object> fields) {
  int stringBytes(String value) => utf8.encode(value).length + 1;
  int stringsBytes(Iterable<String> values) =>
      values.fold<int>(0, (bytes, value) => bytes + stringBytes(value));

  var bytes = 16 + stringsBytes(path.split('/')) + 32;
  for (final entry in fields.entries) {
    bytes += stringBytes(entry.key);
    bytes += switch (entry.value) {
      String value => stringBytes(value),
      List<String> tags => stringsBytes(tags),
      int() || FieldValue() => 8, // 정수와 서버 작성 시각
      _ => throw StateError('크기 계산이 필요한 게시글 필드: ${entry.key}'),
    };
  }
  if (bytes > 1024 * 1024) throw const PostTooLargeException();
}

// 연결이 없거나 서버가 시한 안에 답하지 않으면 서버에 닿지 못한 것으로 본다(#15).
bool _isServerUnreachable(FirebaseException error) =>
    error.code == 'unavailable' || error.code == 'deadline-exceeded';

Post _toPost(
  DocumentSnapshot<Map<String, dynamic>> snapshot, {
  required bool likedByMe,
}) {
  final data = snapshot.data();
  if (data == null) {
    throw StateError('게시글 ${snapshot.id}의 데이터가 없습니다.');
  }
  return Post(
    id: snapshot.id,
    author: Author(
      id: data['authorId'] as String,
      nickName: data['nickName'] as String,
      colorIndex: data['colorIndex'] as int,
    ),
    body: data['body'] as String,
    tags: (data['tags'] as List?)?.cast<String>() ?? const [],
    createdAt: (data['createdAt'] as Timestamp).toDate().toLocal(),
    likeCount: data['likeCount'] as int,
    commentCount: data['commentCount'] as int,
    likedByMe: likedByMe,
  );
}
