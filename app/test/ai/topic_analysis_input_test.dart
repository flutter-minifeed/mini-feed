import 'package:flutter_test/flutter_test.dart';
import 'package:minifeed/ai/topic_analysis_input.dart';

void main() {
  test('태그 앞의 #과 공백을 정리하고 같은 직접 태그의 첫 입력 순서를 유지한다', () {
    // given
    const tags = [' #제주여행 ', '게임', '제주여행', ' ## ', '#Game', 'game'];

    // when, then
    expect(
      buildTopicAnalysisInput('본문 #해시', manualTags: tags),
      '본문 #해시 제주여행 게임 game',
    );
  });

  test('마지막 직접 태그를 제거하면 본문만 있을 때의 입력으로 돌아간다', () {
    // given
    final tags = ['제주여행'];
    final combined = buildTopicAnalysisInput('게임', manualTags: tags);

    // when
    tags.clear();

    // then
    expect(combined, '게임 제주여행');
    expect(buildTopicAnalysisInput('게임', manualTags: tags), '게임');
  });
}
