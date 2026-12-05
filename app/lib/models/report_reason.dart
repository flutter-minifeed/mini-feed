const maxReportDetailLength = 100;

enum ReportReason {
  spam('spam', '스팸 · 도배'),
  abuse('abuse', '욕설 · 혐오'),
  privacy('privacy', '개인정보 노출'),
  illegal('illegal', '음란 · 불법'),
  other('other', '기타');

  const ReportReason(this.code, this.label);

  final String code;
  final String label;
}
