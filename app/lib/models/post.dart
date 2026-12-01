import 'author.dart';

/// 게시글 한 건. 화면과 저장소가 함께 쓰는 데이터라 저장 방식(JSON·Firestore)을 모른다.
///
/// 저장 형식에서 Post로 바꾸는 일은 각 저장소 구현이 맡는다.
class Post {
  Post({
    required this.id,
    required this.author,
    required this.body,
    List<String> tags = const [],
    required this.createdAt,
    required this.likeCount,
    required this.commentCount,
    required this.likedByMe,
  }) : tags = List.unmodifiable(tags);

  final String id;
  final Author author;
  final String body;
  final List<String> tags;

  /// 기기 시간대 기준 작성 시각.
  final DateTime createdAt;

  final int likeCount;
  final int commentCount;

  /// 현재 사용자가 좋아요를 눌렀는지. 서버 공용 게시글 필드로 저장하지 않는다.
  final bool likedByMe;

  /// 좋아요 여부와 개수만 바꾼 사본. 화면이 들고 있는 글에 서버가 확정한 좋아요를 반영할 때 쓴다.
  Post withLike({required bool likedByMe, required int likeCount}) => Post(
    id: id,
    author: author,
    body: body,
    tags: tags,
    createdAt: createdAt,
    likeCount: likeCount,
    commentCount: commentCount,
    likedByMe: likedByMe,
  );

  /// 댓글 수만 바꾼 사본. 댓글을 등록한 뒤 서버가 확정한 개수를 화면의 글에 반영할 때 쓴다(#20).
  Post withCommentCount(int commentCount) => Post(
    id: id,
    author: author,
    body: body,
    tags: tags,
    createdAt: createdAt,
    likeCount: likeCount,
    commentCount: commentCount,
    likedByMe: likedByMe,
  );
}
