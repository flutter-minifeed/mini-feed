// Firebase SDK의 sealed 타입은 테스트 대역에서만 사용한다.
// ignore_for_file: subtype_of_sealed_class

import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:minifeed/repository/like/firestore_like_repository.dart';
import 'package:minifeed/repository/like/like_repository.dart';
import 'package:minifeed/repository/offline_exception.dart';

class _Firestore extends Mock implements FirebaseFirestore {}

class _Collection extends Mock
    implements CollectionReference<Map<String, dynamic>> {}

class _DocRef extends Mock implements DocumentReference<Map<String, dynamic>> {}

const _server = GetOptions(source: Source.server);

void main() {
  late _Firestore firestore;
  late FirestoreLikeRepository repository;

  setUpAll(() {
    registerFallbackValue((Transaction _) async => null as LikeState?);
  });

  setUp(() {
    firestore = _Firestore();
    final posts = _Collection();
    final post = _DocRef();
    final likes = _Collection();
    when(() => firestore.collection('posts')).thenReturn(posts);
    when(() => posts.doc('test-post')).thenReturn(post);
    when(() => post.collection('likes')).thenReturn(likes);
    when(() => likes.doc('u')).thenReturn(_DocRef());
    repository = FirestoreLikeRepository(firestore: firestore, userId: 'u');
  });

  test('서버에 연결할 수 없으면 좋아요 저장 실패를 오프라인으로 알린다', () async {
    // given
    when(() => firestore.runTransaction<LikeState?>(any())).thenAnswer(
      (_) async => throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'unavailable',
      ),
    );

    // when, then
    await expectLater(
      repository.setLike('test-post', liked: true),
      throwsA(isA<OfflineException>()),
    );
  });

  test('서버가 시한 안에 답하지 않으면 좋아요 저장을 시한 초과로 알린다', () async {
    // given
    when(() => firestore.runTransaction<LikeState?>(any())).thenAnswer(
      (_) async => throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'deadline-exceeded',
      ),
    );

    // when, then
    await expectLater(
      repository.setLike('test-post', liked: true),
      throwsA(isA<TimeoutException>()),
    );
  });

  test('좋아요를 저장하면 글과 내 좋아요를 서버에서 다시 읽어 기기 캐시를 맞춘다', () async {
    // given: 저장은 성공하고, 캐시를 맞추는 조회는 연결이 끊겨 실패한다.
    final posts = _Collection();
    final post = _DocRef();
    final likes = _Collection();
    final like = _DocRef();
    when(() => firestore.collection('posts')).thenReturn(posts);
    when(() => posts.doc('test-post')).thenReturn(post);
    when(() => post.collection('likes')).thenReturn(likes);
    when(() => likes.doc('u')).thenReturn(like);
    when(
      () => firestore.runTransaction<LikeState?>(any()),
    ).thenAnswer((_) async => (liked: true, likeCount: 1));
    final offline = FirebaseException(
      plugin: 'cloud_firestore',
      code: 'unavailable',
    );
    when(() => post.get(_server)).thenAnswer((_) async => throw offline);
    when(() => like.get(_server)).thenAnswer((_) async => throw offline);

    // when
    final result = await repository.setLike('test-post', liked: true);
    await Future<void>.delayed(Duration.zero);

    // then: 캐시를 맞추지 못해도 저장 결과는 그대로 돌려준다.
    expect(result, (liked: true, likeCount: 1));
    verify(() => post.get(_server)).called(1);
    verify(() => like.get(_server)).called(1);
  });

  test('좋아요 저장 권한 오류는 오프라인으로 바뀌지 않는다', () async {
    // given
    final error = FirebaseException(
      plugin: 'cloud_firestore',
      code: 'permission-denied',
    );
    when(
      () => firestore.runTransaction<LikeState?>(any()),
    ).thenAnswer((_) async => throw error);

    // when, then
    await expectLater(
      repository.setLike('test-post', liked: true),
      throwsA(same(error)),
    );
  });
}
