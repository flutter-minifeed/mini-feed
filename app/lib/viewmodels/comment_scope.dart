import 'package:flutter/widgets.dart';

import 'comment_view_model.dart';

/// 세션의 댓글 등록 뷰모델을 화면에 나눠 준다(#20). 위에 없으면 상세는 댓글을 보낼 수 없다.
class CommentScope extends InheritedNotifier<CommentViewModel> {
  const CommentScope({
    super.key,
    required CommentViewModel viewModel,
    required super.child,
  }) : super(notifier: viewModel);

  static CommentViewModel? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<CommentScope>()?.notifier;
}
