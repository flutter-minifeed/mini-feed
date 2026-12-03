import 'package:flutter_test/flutter_test.dart';
import 'package:minifeed/models/author.dart';
import 'package:minifeed/models/post.dart';

void main() {
  test('좋아요만 바꾼 사본은 태그와 나머지 값을 그대로 둔다', () {
    // given
    final post = Post(
      id: 'post-1',
      author: const Author(id: 'writer', nickName: '밤산책 고양이', colorIndex: 4),
      body: '태그 있는 글',
      tags: const ['Jeju', '여행'],
      createdAt: DateTime(2026, 12, 1),
      likeCount: 3,
      commentCount: 2,
      likedByMe: false,
    );

    // when
    final liked = post.withLike(likedByMe: true, likeCount: 4);

    // then
    expect(liked.tags, ['Jeju', '여행']);
    expect(liked.body, post.body);
    expect(liked.commentCount, 2);
    expect((liked.likedByMe, liked.likeCount), (true, 4));
  });

  test('댓글 수만 바꾼 사본은 태그와 나머지 값을 그대로 둔다', () {
    // given
    final post = Post(
      id: 'post-1',
      author: const Author(id: 'writer', nickName: '밤산책 고양이', colorIndex: 4),
      body: '태그 있는 글',
      tags: const ['Jeju', '여행'],
      createdAt: DateTime(2026, 12, 1),
      likeCount: 3,
      commentCount: 2,
      likedByMe: true,
    );

    // when
    final counted = post.withCommentCount(3);

    // then
    expect(counted.tags, ['Jeju', '여행']);
    expect(counted.commentCount, 3);
    expect((counted.likedByMe, counted.likeCount), (true, 3));
  });
}
