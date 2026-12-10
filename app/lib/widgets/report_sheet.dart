import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/report_reason.dart';
import '../repository/report/report_repository.dart';
import '../viewmodels/report_view_model.dart';

/// Returns true if the server confirmed that the reported post was deleted.
Future<bool> showReportSheet(
  BuildContext context, {
  required String postId,
  required ReportRepository repository,
}) async {
  FocusManager.instance.primaryFocus?.unfocus();
  final status = await showModalBottomSheet<ReportStatus>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => _ReportSheet(postId: postId, repository: repository),
  );
  if (status == ReportStatus.postDeleted) return true;
  if (status != ReportStatus.succeeded || !context.mounted) return false;

  await showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      icon: const Icon(Icons.check_circle),
      title: const Text('신고가 접수됐어요'),
      content: const Text(
        '처리 결과는 따로 알려드리지 않아요. 커뮤니티 가이드라인에 따라 검토해요.',
        textAlign: TextAlign.center,
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('확인'),
        ),
      ],
    ),
  );
  return false;
}

class _ReportSheet extends StatefulWidget {
  const _ReportSheet({required this.postId, required this.repository});

  final String postId;
  final ReportRepository repository;

  @override
  State<_ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends State<_ReportSheet> {
  final _detail = TextEditingController();
  final _detailFocus = FocusNode();
  late final ReportViewModel _viewModel;
  ReportReason? _reason;

  @override
  void initState() {
    super.initState();
    _viewModel = ReportViewModel(
      repository: widget.repository,
      postId: widget.postId,
    )..addListener(_closeAfterSubmission);
  }

  void _selectReason(ReportReason? value) {
    if (value == _reason || _viewModel.status == ReportStatus.sending) return;

    if (value != ReportReason.other) _detailFocus.unfocus();
    _viewModel.clearFailure();
    setState(() => _reason = value);
  }

  void _submit() {
    final reason = _reason;
    if (reason == null) return;

    final text = _detail.text.trim();
    _detailFocus.unfocus();
    unawaited(
      _viewModel.submit(
        reason,
        detail: reason == ReportReason.other && text.isNotEmpty ? text : null,
      ),
    );
  }

  void _closeAfterSubmission() {
    final status = _viewModel.status;
    if ((status == ReportStatus.succeeded ||
            status == ReportStatus.postDeleted) &&
        mounted &&
        ModalRoute.isCurrentOf(context) == true) {
      Navigator.pop(context, status);
    }
  }

  @override
  void dispose() {
    _viewModel.dispose();
    _detailFocus.dispose();
    _detail.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final keyboardHeight = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: keyboardHeight),
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(24, 0, 24, 16),
        child: ListenableBuilder(
          listenable: _viewModel,
          builder: (context, _) {
            final status = _viewModel.status;
            final sending = status == ReportStatus.sending;
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Flexible(
                  child: SingleChildScrollView(
                    child: _buildOptions(context, sending: sending),
                  ),
                ),
                if (status == ReportStatus.failed ||
                    status == ReportStatus.timedOut)
                  _ReportFailure(
                    timedOut: status == ReportStatus.timedOut,
                    onRetry: _submit,
                  ),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: sending || _reason == null ? null : _submit,
                  child: Text(sending ? '신고하는 중…' : '신고하기'),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildOptions(BuildContext context, {required bool sending}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('신고 사유를 선택해 주세요', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 6),
        const Text('신고는 익명으로 기록되고, 작성자에게 누가 신고했는지 알리지 않아요.'),
        const SizedBox(height: 8),
        RadioGroup<ReportReason>(
          groupValue: _reason,
          onChanged: _selectReason,
          child: Column(
            children: [
              for (final reason in ReportReason.values)
                RadioListTile<ReportReason>(
                  value: reason,
                  enabled: !sending,
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: Row(
                    children: [
                      Icon(switch (reason) {
                        ReportReason.spam => Icons.block,
                        ReportReason.abuse => Icons.mood_bad,
                        ReportReason.privacy => Icons.privacy_tip_outlined,
                        ReportReason.illegal => Icons.gavel,
                        ReportReason.other => Icons.help_outline,
                      }),
                      const SizedBox(width: 12),
                      Expanded(child: Text(reason.label)),
                    ],
                  ),
                ),
            ],
          ),
        ),
        if (_reason == ReportReason.other)
          TextField(
            controller: _detail,
            focusNode: _detailFocus,
            enabled: !sending,
            maxLength: maxReportDetailLength,
            maxLengthEnforcement: MaxLengthEnforcement.enforced,
            buildCounter:
                (
                  context, {
                  required currentLength,
                  maxLength,
                  required isFocused,
                }) => Text(
                  '$currentLength / $maxLength',
                  semanticsLabel: '$maxLength자 중 $currentLength자',
                ),
            minLines: 1,
            maxLines: 3,
            onChanged: (_) => _viewModel.clearFailure(),
            decoration: const InputDecoration(
              hintText: '어떤 점이 문제인지 적어 주세요 (선택)',
              border: OutlineInputBorder(),
            ),
          ),
      ],
    );
  }
}

class _ReportFailure extends StatelessWidget {
  const _ReportFailure({required this.timedOut, required this.onRetry});

  final bool timedOut;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.errorContainer,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 4, 0),
        child: Row(
          children: [
            Expanded(
              child: Text(
                timedOut
                    ? '응답이 늦어 접수를 확인하지 못했어요. 고른 사유는 그대로예요.'
                    : '신고를 보내지 못했어요. 고른 사유는 그대로예요.',
                style: TextStyle(color: colors.onErrorContainer),
              ),
            ),
            TextButton(onPressed: onRetry, child: const Text('다시 시도')),
          ],
        ),
      ),
    );
  }
}
