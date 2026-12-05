import '../../models/author.dart';
import '../../models/comment.dart';

/// 댓글 저장소 인터페이스. 상세 화면은 구현이 아니라 이 타입에만 의존한다.
///
/// MP1은 메모리 구현, MP2는 Firestore 구현으로 바꿔 끼운다.
/// 피드·글쓰기는 댓글을 쓰지 않아서 PostRepository와 나눴다.
abstract interface class CommentRepository {
  /// postId 게시글의 댓글을 [compareCommentsOldestFirst] 순서로 돌려준다.
  /// 댓글이 없거나 게시글의 부재가 확인되면 빈 목록을 돌려준다.
  /// 조회 자체가 실패하면 오류를 전달한다. 상세 화면은 게시글을 먼저 읽는다.
  /// 서버에 연결할 수 없거나 제때 답하지 않으면 캐시를 쓰지 않고 `OfflineException`을 던진다(#15).
  Future<List<Comment>> getComments(String postId);

  /// 검증된 [body] 댓글을 저장하고, 저장된 댓글과 서버가 확정한 댓글 수를 돌려준다.
  /// 게시글이 없으면 null이다. 게시글 목록을 모르는 메모리 구현은 항상 저장한다.
  ///
  /// [requestId]는 댓글 ID다. 같은 요청을 다시 보내면 기존 댓글을 돌려주고 개수는
  /// 다시 올리지 않는다. 시한 초과는 `TimeoutException`, 연결 없음은 `OfflineException`이고,
  /// 실패해도 이미 저장됐을 수 있으니 다시 보낼 때는 같은 [requestId]를 넘긴다.
  Future<AddedComment?> addComment(
    String postId,
    String body, {
    required Author author,
    required String requestId,
  });
}

/// 저장된 댓글과 그 시점에 서버가 확정한 게시글의 댓글 수.
typedef AddedComment = ({Comment comment, int commentCount});

/// 오래된 순. 작성 시각이 같으면 문서 ID 순이다(Firestore 조회 순서).
int compareCommentsOldestFirst(Comment left, Comment right) {
  final byTime = left.createdAt.compareTo(right.createdAt);
  return byTime == 0 ? left.id.compareTo(right.id) : byTime;
}

/// 같은 요청 ID로 저장된 댓글이 이번 요청과 같은 작성자·본문인지 확인한다.
Comment checkSameComment(
  Comment saved, {
  required Author author,
  required String body,
}) {
  if (saved.author.id != author.id || saved.body != body) {
    throw ArgumentError('같은 요청 ID로 다른 댓글을 저장할 수 없습니다.');
  }
  return saved;
}
