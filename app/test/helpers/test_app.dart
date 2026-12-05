import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:minifeed/main.dart';
import 'package:minifeed/models/author.dart';
import 'package:minifeed/models/comment.dart';
import 'package:minifeed/models/post.dart';
import 'package:minifeed/repository/comment/comment_repository.dart';
import 'package:minifeed/repository/post/post_repository.dart';
import 'package:minifeed/repository/repository_scope.dart';
import 'package:minifeed/viewmodels/write_view_model.dart';

const testUser = Author(id: 'user-test', nickName: '테스트', colorIndex: 0);

/// 실제 메모리 저장소는 assets JSON을 읽어서 testWidgets 안에서 끝나지 않을 수 있다.
class FakePostRepository implements PostRepository {
  FakePostRepository({this.currentUser = testUser});

  final List<Post> posts = [];

  final List<String> addedBodies = [];
  final List<String?> requestIds = [];

  Completer<void>? blockAddUntil;

  @override
  final Author currentUser;

  @override
  Future<bool> deletePost(String id) async {
    final post = (await getPostById(id))?.post;
    if (post == null) return false;
    if (post.author.id != currentUser.id) throw StateError('본인 글만 삭제할 수 있어요.');
    return posts.remove(post);
  }

  @override
  Future<List<Post>> getPosts() async => List.unmodifiable(posts);

  @override
  Future<PostPage> getPostPage({PostCursor? after}) async {
    final ordered = [...posts]..sort(comparePostsNewestFirst);
    return PostPage.fromOrderedPosts(ordered, after: after);
  }

  @override
  Future<PostRead?> getPostById(String id) async {
    final post = posts.where((post) => post.id == id).firstOrNull;
    return post == null ? null : (post: post, fromCache: false);
  }

  @override
  Future<Post> addPost(
    String body, {
    String? requestId,
    List<String> tags = const [],
  }) async {
    addedBodies.add(body);
    requestIds.add(requestId);
    final id = requestId ?? 'fake-${addedBodies.length}';
    await blockAddUntil?.future;
    final saved = posts.where((post) => post.id == id).firstOrNull;
    if (saved != null) {
      return checkSameRequest(
        saved,
        author: currentUser,
        body: body,
        tags: tags,
      );
    }
    final post = Post(
      id: id,
      author: currentUser,
      body: body,
      tags: tags,
      createdAt: DateTime.now(),
      likeCount: 0,
      commentCount: 0,
      likedByMe: false,
    );
    posts.insert(0, post);
    return post;
  }
}

class FakeCommentRepository implements CommentRepository {
  /// 테스트가 넣어 두는 댓글. 넣은 순서(오래된 순)대로 돌려준다.
  final List<Comment> comments = [];

  @override
  Future<List<Comment>> getComments(String postId) async =>
      comments.where((comment) => comment.postId == postId).toList();

  @override
  Future<AddedComment?> addComment(
    String postId,
    String body, {
    required Author author,
    required String requestId,
  }) async {
    addRequestIds.add(requestId);
    await blockAddUntil?.future;
    final error = addError;
    if (error != null) throw error;
    final saved = comments
        .where((c) => c.postId == postId && c.id == requestId)
        .firstOrNull;
    final comment = saved != null
        ? checkSameComment(saved, author: author, body: body)
        : Comment(
            id: requestId,
            postId: postId,
            author: author,
            body: body,
            createdAt: DateTime.now(),
          );
    if (saved == null) comments.add(comment);
    final count = comments.where((c) => c.postId == postId).length;
    return (comment: comment, commentCount: count);
  }

  final List<String> addRequestIds = [];

  /// 있으면 등록 요청이 끝날 때까지 기다린다(응답 지연·중복 탭 재현).
  Completer<void>? blockAddUntil;

  /// 있으면 등록 요청이 저장하지 않고 이 오류를 던진다.
  Object? addError;
}

Future<FakePostRepository> pumpApp(WidgetTester tester) async {
  final postRepository = FakePostRepository();
  await tester.pumpWidget(
    RepositoryScope(
      postRepository: postRepository,
      commentRepository: FakeCommentRepository(),
      child: MyApp(
        createWriteViewModel: () =>
            WriteViewModelImpl(repository: postRepository),
      ),
    ),
  );
  return postRepository;
}
