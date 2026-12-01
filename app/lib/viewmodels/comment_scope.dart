import 'package:flutter/widgets.dart';

import 'comment_view_model.dart';

/// 앱 전체가 댓글 등록 뷰모델 하나를 함께 쓰게 하는 통로(#20).
///
/// 뷰모델이 바뀌었다고 알리면 [maybeOf]로 꺼낸 화면을 다시 그린다.
/// 등록 없이 피드·상세만 확인하는 테스트처럼 위에 없을 수도 있어서,
/// 그때 상세는 입력은 받되 댓글을 보낼 수 없게 그린다.
class CommentScope extends InheritedNotifier<CommentViewModel> {
  const CommentScope({
    super.key,
    required CommentViewModel viewModel,
    required super.child,
  }) : super(notifier: viewModel);

  static CommentViewModel? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<CommentScope>()?.notifier;
}
