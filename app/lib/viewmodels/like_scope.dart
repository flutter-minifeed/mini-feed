import 'package:flutter/widgets.dart';

import 'like_view_model.dart';

/// 앱 전체가 좋아요 뷰모델 하나를 함께 쓰게 하는 통로(#18).
///
/// 뷰모델이 바뀌었다고 알리면 [maybeOf]로 꺼낸 화면을 다시 그린다.
/// 좋아요 기능 없이 피드·상세만 확인하는 테스트처럼 위에 없을 수도 있어서,
/// 그때 화면은 하트를 누를 수 없게 그린다.
class LikeScope extends InheritedNotifier<LikeViewModel> {
  const LikeScope({
    super.key,
    required LikeViewModel viewModel,
    required super.child,
  }) : super(notifier: viewModel);

  static LikeViewModel? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LikeScope>()?.notifier;
}
