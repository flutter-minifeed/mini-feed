// Firebase SDK의 sealed 타입은 테스트 대역에서만 사용한다.
// ignore_for_file: subtype_of_sealed_class

import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:minifeed/models/author.dart';
import 'package:minifeed/repository/comment/firestore_comment_repository.dart';
import 'package:minifeed/repository/offline_exception.dart';

class _Firestore extends Mock implements FirebaseFirestore {}

class _Collection extends Mock
    implements CollectionReference<Map<String, dynamic>> {}

class _PostRef extends Mock
    implements DocumentReference<Map<String, dynamic>> {}

class _PostSnapshot extends Mock
    implements DocumentSnapshot<Map<String, dynamic>> {}

class _Query extends Mock implements Query<Map<String, dynamic>> {}

// FirestoreCommentRepository의 트랜잭션 결과 타입과 같은 기록 타입.
typedef _SaveResult = ({bool created, int count});

const _server = GetOptions(source: Source.server);
const _me = Author(id: 'u', nickName: '테스트 펭귄', colorIndex: 1);

void main() {
  late _Firestore firestore;
  late _PostRef post;
  late _PostRef comment;
  late _Query ordered;
  late FirestoreCommentRepository repository;

  setUpAll(() {
    // orderBy(FieldPath.documentId)의 인자를 any()로 받기 위한 대체값.
    registerFallbackValue(FieldPath.documentId);
    registerFallbackValue(const GetOptions());
    registerFallbackValue((Transaction _) async => null as _SaveResult?);
  });

  setUp(() {
    firestore = _Firestore();
    final posts = _Collection();
    final comments = _Collection();
    final byTime = _Query();
    post = _PostRef();
    comment = _PostRef();
    ordered = _Query();
    when(() => firestore.collection('posts')).thenReturn(posts);
    when(() => posts.doc('test-post')).thenReturn(post);
    when(() => post.collection('comments')).thenReturn(comments);
    when(() => comments.orderBy('createdAt')).thenReturn(byTime);
    when(() => byTime.orderBy(any())).thenReturn(ordered);
    when(() => comments.doc('request-1')).thenReturn(comment);
    repository = FirestoreCommentRepository(firestore: firestore);
  });

  test('서버에 연결할 수 없으면 캐시 댓글 대신 오프라인으로 알린다', () async {
    // given
    when(() => ordered.get(_server)).thenThrow(
      FirebaseException(plugin: 'cloud_firestore', code: 'unavailable'),
    );

    // when, then
    await expectLater(
      repository.getComments('test-post'),
      throwsA(isA<OfflineException>()),
    );
    // 오프라인을 없는 게시글로 오해해 빈 목록을 돌려주지 않는다.
    verifyNever(() => post.get(any()));
  });

  test('서버가 시한 안에 답하지 않으면 댓글 조회를 오프라인으로 알린다', () async {
    // given
    when(() => ordered.get(_server)).thenThrow(
      FirebaseException(plugin: 'cloud_firestore', code: 'deadline-exceeded'),
    );

    // when, then
    await expectLater(
      repository.getComments('test-post'),
      throwsA(isA<OfflineException>()),
    );
  });

  test('부모 글을 확인하는 사이 연결이 끊기면 댓글 조회를 오프라인으로 알린다', () async {
    // given: 댓글 조회가 부모 글 가드에 막히고, 부모 글을 다시 읽을 때 연결이 끊긴다
    when(() => ordered.get(_server)).thenThrow(
      FirebaseException(plugin: 'cloud_firestore', code: 'permission-denied'),
    );
    when(() => post.get(_server)).thenThrow(
      FirebaseException(plugin: 'cloud_firestore', code: 'unavailable'),
    );

    // when, then
    await expectLater(
      repository.getComments('test-post'),
      throwsA(isA<OfflineException>()),
    );
  });

  Future<Object?> addComment() => repository.addComment(
    'test-post',
    '새 댓글',
    author: _me,
    requestId: 'request-1',
  );

  test('Firestore가 마감 시간 오류를 보내면 댓글 저장 시한 초과로 전달한다', () async {
    // given
    when(() => firestore.runTransaction<_SaveResult?>(any())).thenAnswer(
      (_) async => throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'deadline-exceeded',
      ),
    );

    // when, then
    await expectLater(addComment(), throwsA(isA<TimeoutException>()));
  });

  test('서버에 연결할 수 없으면 댓글 저장 실패를 오프라인으로 알린다', () async {
    // given
    when(() => firestore.runTransaction<_SaveResult?>(any())).thenAnswer(
      (_) async => throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'unavailable',
      ),
    );

    // when, then
    await expectLater(addComment(), throwsA(isA<OfflineException>()));
  });

  test('Firestore 댓글 저장 권한 오류는 시한 초과로 바뀌지 않는다', () async {
    // given
    final error = FirebaseException(
      plugin: 'cloud_firestore',
      code: 'permission-denied',
    );
    when(() => firestore.runTransaction<_SaveResult?>(any()))
        .thenAnswer((_) async => throw error);

    // when, then
    await expectLater(addComment(), throwsA(same(error)));
  });

  test('댓글 저장 이후 글이 삭제되면 댓글 재조회 대신 글 부재를 알린다', () async {
    // given
    final deletedPost = _PostSnapshot();
    when(() => firestore.runTransaction<_SaveResult?>(any()))
        .thenAnswer((_) async => (created: true, count: 1));
    when(() => comment.get(_server)).thenThrow(
      FirebaseException(plugin: 'cloud_firestore', code: 'permission-denied'),
    );
    when(() => post.get(_server)).thenAnswer((_) async => deletedPost);
    when(() => deletedPost.exists).thenReturn(false);

    // when
    final result = await addComment();

    // then
    expect(result, isNull);
  });
}
