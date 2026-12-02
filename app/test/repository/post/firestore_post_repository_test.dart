// Firebase SDK의 sealed 타입은 테스트 대역에서만 사용한다.
// ignore_for_file: subtype_of_sealed_class

import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:minifeed/models/author.dart';
import 'package:minifeed/models/post.dart';
import 'package:minifeed/repository/offline_exception.dart';
import 'package:minifeed/repository/post/firestore_post_repository.dart';
import 'package:minifeed/repository/post/post_repository.dart';

class _Firestore extends Mock implements FirebaseFirestore {}

class _Posts extends Mock
    implements CollectionReference<Map<String, dynamic>> {}

class _PostRef extends Mock
    implements DocumentReference<Map<String, dynamic>> {}

class _Snapshot extends Mock
    implements DocumentSnapshot<Map<String, dynamic>> {}

class _Likes extends Mock
    implements CollectionReference<Map<String, dynamic>> {}

class _Metadata extends Mock implements SnapshotMetadata {}

class _Transaction extends Mock implements Transaction {}

class _Query extends Mock implements Query<Map<String, dynamic>> {}

class _QuerySnapshot extends Mock
    implements QuerySnapshot<Map<String, dynamic>> {}

class _QueryDoc extends Mock
    implements QueryDocumentSnapshot<Map<String, dynamic>> {}

const _server = GetOptions(source: Source.server);
const _cache = GetOptions(source: Source.cache);

FirebaseException _firebaseError(String code) =>
    FirebaseException(plugin: 'cloud_firestore', code: code);

_Metadata _metadata({required bool fromCache}) {
  final metadata = _Metadata();
  when(() => metadata.isFromCache).thenReturn(fromCache);
  return metadata;
}

// 캐시에서 읽은 문서 한 건. 저장소가 읽는 필드와 캐시 표시만 채운다.
_Snapshot _cachedSnapshot(Map<String, dynamic> data, {_PostRef? reference}) {
  final snapshot = _Snapshot();
  final metadata = _metadata(fromCache: true);
  when(() => snapshot.metadata).thenReturn(metadata);
  when(() => snapshot.exists).thenReturn(true);
  when(() => snapshot.data()).thenReturn(data);
  when(() => snapshot.id).thenReturn('test-post');
  if (reference != null) when(() => snapshot.reference).thenReturn(reference);
  return snapshot;
}

// [post] 아래 현재 사용자(u)의 좋아요 문서 참조를 만든다(#18).
_PostRef _myLike(_PostRef post) {
  final likes = _Likes();
  final like = _PostRef();
  when(() => post.collection('likes')).thenReturn(likes);
  when(() => likes.doc('u')).thenReturn(like);
  return like;
}

// 캐시에 내 좋아요 문서가 있거나([exists]) 없다고 기록된 상태.
void _cacheLike(_PostRef like, {required bool exists}) {
  final snapshot = _Snapshot();
  when(() => snapshot.exists).thenReturn(exists);
  when(() => like.get(_cache)).thenAnswer((_) async => snapshot);
}

void main() {
  late _Firestore firestore;
  late _Posts posts;
  late _PostRef post;
  late FirestorePostRepository repository;

  setUpAll(() {
    registerFallbackValue((Transaction _) async => null as Post?);
    registerFallbackValue((Transaction _) async => <Post>[]);
    // orderBy(FieldPath.documentId)의 인자를 any()로 받기 위한 대체값.
    registerFallbackValue(FieldPath.documentId);
  });

  setUp(() {
    firestore = _Firestore();
    posts = _Posts();
    post = _PostRef();
    when(() => post.path).thenReturn('posts/test-post');
    when(() => firestore.collection('posts')).thenReturn(posts);
    when(() => posts.doc('test-post')).thenReturn(post);
    repository = FirestorePostRepository(
      firestore: firestore,
      currentUser: const Author(id: 'u', nickName: '테스트 펭귄', colorIndex: 1),
    );
  });

  test('UTF-8로 저장할 태그가 문서 용량을 넘으면 쓰기 전에 안내한다', () async {
    // 태그 하나는 한글 15자와 숫자 5자, 문자열 끝 1바이트로 총 51바이트다.
    final tags = List.generate(
      21000,
      (index) => '${'가' * 15}${index.toString().padLeft(5, '0')}',
    );
    await expectLater(
      repository.addPost('새 글', requestId: 'test-post', tags: tags),
      throwsA(isA<PostTooLargeException>()),
    );
    verifyNever(() => firestore.runTransaction<Post?>(any()));
  });

  test('Firestore가 마감 시간 오류를 보내면 저장 시한 초과로 전달한다', () async {
    // given
    when(() => firestore.runTransaction<Post?>(any())).thenAnswer(
      (_) async => throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'deadline-exceeded',
      ),
    );

    // when, then
    await expectLater(
      repository.addPost('새 글', requestId: 'test-post'),
      throwsA(isA<TimeoutException>()),
    );
  });

  test('Firestore 저장 권한 오류는 시한 초과로 바뀌지 않는다', () async {
    // given
    final error = FirebaseException(
      plugin: 'cloud_firestore',
      code: 'permission-denied',
    );
    when(() => firestore.runTransaction<Post?>(any()))
        .thenAnswer((_) async => throw error);

    // when, then
    await expectLater(
      repository.addPost('새 글', requestId: 'test-post'),
      throwsA(same(error)),
    );
  });

  // 서버 조회는 글과 내 좋아요를 한 트랜잭션에서 읽는다(#18 리뷰).
  Future<List<Post>> readOnServer() =>
      firestore.runTransaction<List<Post>>(any());

  group('#15 오프라인 조회', () {
    final cachedPost = {
      'authorId': 'writer',
      'nickName': '밤산책 고양이',
      'colorIndex': 4,
      'body': '캐시된 글',
      'createdAt': Timestamp.fromMillisecondsSinceEpoch(1000),
      'likeCount': 1,
      'commentCount': 0,
    };

    test('서버에 연결할 수 없으면 글 목록을 캐시에서 읽고 오프라인 페이지로 알린다', () async {
      // given
      final byTime = _Query();
      final ordered = _Query();
      final limited = _Query();
      final page = _QuerySnapshot();
      final doc = _QueryDoc();
      final metadata = _metadata(fromCache: true);
      when(
        () => posts.orderBy('createdAt', descending: true),
      ).thenReturn(byTime);
      when(
        () => byTime.orderBy(any(), descending: any(named: 'descending')),
      ).thenReturn(ordered);
      when(() => ordered.limit(20)).thenReturn(limited);
      when(() => limited.get(_server)).thenThrow(_firebaseError('unavailable'));
      when(() => limited.get(_cache)).thenAnswer((_) async => page);
      when(() => page.metadata).thenReturn(metadata);
      when(() => page.docs).thenReturn([doc]);
      when(() => doc.id).thenReturn('test-post');
      when(() => doc.data()).thenReturn(cachedPost);
      when(() => doc.metadata).thenReturn(metadata);
      when(() => doc.reference).thenReturn(post);
      _cacheLike(_myLike(post), exists: false);

      // when
      final result = await repository.getPostPage();

      // then
      expect(result.posts.single.body, '캐시된 글');
      expect(result.fromCache, isTrue);
    });

    test('목록을 받은 뒤 좋아요를 서버에서 읽지 못하면 캐시 결과로 알려 재조회하게 한다', () async {
      // given: 목록은 서버에서 받았지만 글·좋아요를 읽는 사이 연결이 끊긴다.
      final byTime = _Query();
      final ordered = _Query();
      final limited = _Query();
      final page = _QuerySnapshot();
      final doc = _QueryDoc();
      final metadata = _metadata(fromCache: false);
      when(
        () => posts.orderBy('createdAt', descending: true),
      ).thenReturn(byTime);
      when(
        () => byTime.orderBy(any(), descending: any(named: 'descending')),
      ).thenReturn(ordered);
      when(() => ordered.limit(20)).thenReturn(limited);
      when(() => limited.get(_server)).thenAnswer((_) async => page);
      when(() => page.metadata).thenReturn(metadata);
      when(() => page.docs).thenReturn([doc]);
      when(() => doc.id).thenReturn('test-post');
      when(() => doc.data()).thenReturn(cachedPost);
      when(() => doc.reference).thenReturn(post);
      when(readOnServer).thenThrow(_firebaseError('unavailable'));
      _cacheLike(_myLike(post), exists: true);

      // when
      final result = await repository.getPostPage();

      // then
      expect(result.posts.single.likedByMe, isTrue);
      expect(result.fromCache, isTrue);
    });

    test('다시 읽는 사이 삭제된 글은 목록에서 받은 값으로 남겨 페이지 길이를 유지한다', () async {
      // given: 목록은 서버에서 받았지만 글·좋아요를 다시 읽을 때는 글이 지워졌다.
      final byTime = _Query();
      final ordered = _Query();
      final limited = _Query();
      final page = _QuerySnapshot();
      final doc = _QueryDoc();
      final metadata = _metadata(fromCache: false);
      when(
        () => posts.orderBy('createdAt', descending: true),
      ).thenReturn(byTime);
      when(
        () => byTime.orderBy(any(), descending: any(named: 'descending')),
      ).thenReturn(ordered);
      when(() => ordered.limit(20)).thenReturn(limited);
      when(() => limited.get(_server)).thenAnswer((_) async => page);
      when(() => page.metadata).thenReturn(metadata);
      when(() => page.docs).thenReturn([doc]);
      when(() => doc.id).thenReturn('test-post');
      when(() => doc.data()).thenReturn(cachedPost);
      when(() => doc.reference).thenReturn(post);
      final like = _myLike(post);
      final gone = _Snapshot();
      when(() => gone.exists).thenReturn(false);
      final transaction = _Transaction();
      when(
        () => transaction.get<Map<String, dynamic>>(post),
      ).thenAnswer((_) async => gone);
      when(
        () => transaction.get<Map<String, dynamic>>(like),
      ).thenAnswer((_) async => gone);
      when(readOnServer).thenAnswer((invocation) {
        final read =
            invocation.positionalArguments.first
                as TransactionHandler<List<Post>>;
        return read(transaction);
      });

      // when
      final result = await repository.getPostPage();

      // then
      expect(result.posts.single.body, '캐시된 글');
      expect(result.fromCache, isFalse);
    });

    test('서버에 연결할 수 없으면 캐시에 남은 글 상세를 돌려준다', () async {
      // given
      when(() => post.get(_server)).thenThrow(_firebaseError('unavailable'));
      when(
        () => post.get(_cache),
      ).thenAnswer((_) async => _cachedSnapshot(cachedPost, reference: post));
      _cacheLike(_myLike(post), exists: false);

      // when
      final result = await repository.getPostById('test-post');

      // then
      expect(result?.post.body, '캐시된 글');
      expect(result?.fromCache, isTrue);
    });

    test('서버가 시한 안에 답하지 않으면 캐시에 남은 글 상세를 돌려준다', () async {
      // given
      when(
        () => post.get(_server),
      ).thenThrow(_firebaseError('deadline-exceeded'));
      when(
        () => post.get(_cache),
      ).thenAnswer((_) async => _cachedSnapshot(cachedPost, reference: post));
      _cacheLike(_myLike(post), exists: false);

      // when
      final result = (await repository.getPostById('test-post'))?.post;

      // then
      expect(result?.body, '캐시된 글');
    });

    test('글을 서버에서 읽은 뒤 좋아요를 서버에서 읽지 못하면 캐시 좋아요로 표시하고 캐시 결과로 알린다', () async {
      // given: 글은 서버에서 읽었지만 글·좋아요를 함께 읽는 사이 연결이 끊긴다.
      final online = _Snapshot();
      final metadata = _metadata(fromCache: false);
      when(() => online.metadata).thenReturn(metadata);
      when(() => online.exists).thenReturn(true);
      when(() => online.data()).thenReturn(cachedPost);
      when(() => online.id).thenReturn('test-post');
      when(() => online.reference).thenReturn(post);
      when(() => post.get(_server)).thenAnswer((_) async => online);
      when(readOnServer).thenThrow(_firebaseError('unavailable'));
      _cacheLike(_myLike(post), exists: true);

      // when
      final result = await repository.getPostById('test-post');

      // then: 글은 서버에서 받았어도 좋아요가 캐시 값이라 화면이 서버 값으로 믿지 않게 한다.
      expect(result?.post.body, '캐시된 글');
      expect(result?.post.likedByMe, isTrue);
      expect(result?.fromCache, isTrue);
    });

    test('글과 내 좋아요를 서버에서 읽으면 서버 결과로 알린다', () async {
      // given
      final online = _Snapshot();
      final metadata = _metadata(fromCache: false);
      when(() => online.metadata).thenReturn(metadata);
      when(() => online.exists).thenReturn(true);
      when(() => online.reference).thenReturn(post);
      when(() => post.get(_server)).thenAnswer((_) async => online);
      when(readOnServer).thenAnswer(
        (_) async => [
          Post(
            id: 'test-post',
            author: const Author(
              id: 'writer',
              nickName: '밤산책 고양이',
              colorIndex: 4,
            ),
            body: '서버 글',
            createdAt: DateTime.fromMillisecondsSinceEpoch(1000),
            likeCount: 1,
            commentCount: 0,
            likedByMe: true,
          ),
        ],
      );

      // when
      final result = await repository.getPostById('test-post');

      // then
      expect(result?.post.likedByMe, isTrue);
      expect(result?.fromCache, isFalse);
    });

    test('서버와 캐시 모두에서 글을 읽지 못하면 없는 글이 아니라 오프라인으로 알린다', () async {
      // given
      when(() => post.get(_server)).thenThrow(_firebaseError('unavailable'));
      when(() => post.get(_cache)).thenThrow(_firebaseError('unavailable'));

      // when, then
      await expectLater(
        repository.getPostById('test-post'),
        throwsA(isA<OfflineException>()),
      );
    });

    test('캐시에서 읽은 글은 내 좋아요도 서버를 거치지 않고 캐시에서 읽어 표시한다', () async {
      // given
      final like = _myLike(post);
      when(() => post.get(_server)).thenThrow(_firebaseError('unavailable'));
      when(
        () => post.get(_cache),
      ).thenAnswer((_) async => _cachedSnapshot(cachedPost, reference: post));
      _cacheLike(like, exists: true);

      // when
      final result = (await repository.getPostById('test-post'))?.post;

      // then
      expect(result?.likedByMe, isTrue);
      verifyNever(() => like.get(_server));
    });

    test('캐시에 내 좋아요 문서가 없으면 글 상세를 누르지 않은 상태로 돌려준다', () async {
      // given
      final like = _myLike(post);
      when(() => post.get(_server)).thenThrow(_firebaseError('unavailable'));
      when(
        () => post.get(_cache),
      ).thenAnswer((_) async => _cachedSnapshot(cachedPost, reference: post));
      when(() => like.get(_cache)).thenThrow(_firebaseError('unavailable'));

      // when
      final result = (await repository.getPostById('test-post'))?.post;

      // then
      expect(result?.body, '캐시된 글');
      expect(result?.likedByMe, isFalse);
    });

    test('서버 권한 오류는 캐시 값으로 바꾸지 않고 그대로 전달한다', () async {
      // given
      final error = _firebaseError('permission-denied');
      when(() => post.get(_server)).thenThrow(error);

      // when, then
      await expectLater(
        repository.getPostById('test-post'),
        throwsA(same(error)),
      );
      verifyNever(() => post.get(_cache));
    });
  });
}
