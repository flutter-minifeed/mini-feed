import 'package:flutter/material.dart';

/// 상세 화면 맨 아래 댓글 입력줄. Figma CommentInput과 이름을 맞춘다(R10).
///
/// 입력이 비었거나 공백뿐이면(D4), 또는 200자를 넘으면 전송 버튼을 끈다.
/// 201자 이상도 입력은 그대로 받는다(#20). 잘라내지 않아야 붙여 넣은 글을 고쳐 줄일 수 있다.
/// 오프라인이면 [enabled]를 false로 받아 입력칸과 전송 버튼을 모두 끈다(#15).
/// 보내는 중이면 [sending]을 true로 받아, 응답 전에 고친 내용이 등록 뒤 지워지지 않게
/// 입력을 고정하고 전송 버튼을 끈다(중복 탭 방지).
/// 입력 내용과 포커스는 상세 화면이 가진다. 댓글 아이콘으로 열 때 포커스를 주고,
/// 등록이 끝난 뒤 입력을 지우는 것도 상세 화면이 정하기 때문이다.
class CommentInput extends StatelessWidget {
  const CommentInput({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.onSend,
    this.enabled = true,
    this.sending = false,
  });

  /// 댓글 최대 글자 수. Figma 안내 문구의 "(200자)"와 같다.
  static const maxLength = 200;

  /// 앞뒤 공백을 지운 [body]를 보낼 수 있는지. 글자 수는 화면에 보이는 글자 묶음으로 센다.
  static bool canSend(String body) =>
      body.isNotEmpty && body.characters.length <= maxLength;

  final TextEditingController controller;
  final FocusNode focusNode;

  /// 전송 버튼을 누르면 앞뒤 공백을 지운 댓글 내용을 넘긴다.
  /// null이면 등록할 곳이 없는 것이라 입력은 받되 전송 버튼을 끈다.
  final ValueChanged<String>? onSend;

  /// false면 입력과 전송을 막고 연결되면 쓸 수 있다고 안내한다.
  final bool enabled;

  /// true면 입력 내용을 고정하고 전송 버튼을 끈다.
  final bool sending;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Container(
      height: 64,
      padding: const EdgeInsets.only(left: 16, right: 8),
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(top: BorderSide(color: colors.outlineVariant)),
      ),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: controller,
              focusNode: focusNode,
              enabled: enabled,
              readOnly: sending,
              style: textTheme.bodyMedium,
              decoration: InputDecoration(
                hintText: enabled ? '댓글 달기… ($maxLength자)' : '연결되면 댓글을 쓸 수 있어요',
                hintStyle: textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
                filled: true,
                fillColor: colors.surfaceContainerHigh,
                isDense: true,
                // 글자 높이 20 + 위아래 12 = Figma 입력칸 높이 44
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                border: const OutlineInputBorder(
                  borderRadius: BorderRadius.all(Radius.circular(999)),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          // 입력이 바뀔 때마다 전송 버튼만 다시 그린다.
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: controller,
            builder: (context, value, _) {
              final body = value.text.trim();
              final send = onSend;
              final sendable = enabled && !sending && canSend(body);
              return IconButton(
                icon: const Icon(Icons.send),
                color: colors.primary,
                tooltip: '댓글 보내기',
                // null이면 버튼이 꺼지고 Figma의 disabledContent(38% 회색)가 된다.
                onPressed: send != null && sendable ? () => send(body) : null,
              );
            },
          ),
        ],
      ),
    );
  }
}
