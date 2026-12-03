import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minifeed/ai/topic_analysis_input.dart';
import 'package:minifeed/ai/topic_model.dart';
import 'package:minifeed/ai/topic_tagger.dart';

import 'issue29_fixture.dart';
import 'issue29_device_test.dart' as original;
import 'topic_tagger_device_test.dart' as team;

void main() {
  original.main();
  team.main();
  testWidgets('실기기 점수 기록', (tester) async {
    final dictionary = jsonDecode(
      await rootBundle.loadString('assets/ml/features.json'),
    ) as Map;
    final features = (dictionary['feats'] as List).cast<String>();
    final labels = (dictionary['labels'] as List).cast<String>();
    final model = await TopicModel.load();
    addTearDown(model.close);
    final teamRef = utf8.decode(
      gzip.decode(
        base64Decode(const String.fromEnvironment('TOPIC_TAGGER_CASES_GZIP')),
      ),
    );
    for (final suite in {'PR89': referenceJson, 'team': teamRef}.entries) {
      final cases = jsonDecode(suite.value)['cases'] as List;
      for (var i = 0; i < cases.length; i++) {
        final example = cases[i];
        final inputText = example['manualTags'] == null
            ? example['body'] as String
            : buildTopicAnalysisInput(
                example['body'],
                manualTags: (example['manualTags'] as List).cast<String>(),
              );
        final input = buildTopicFeatures(inputText, features);
        final scores = model.score(input.vector);
        final tags = selectTopicTags(
          matchedFeatureCount: input.matchedFeatureCount,
          labels: labels,
          scores: scores,
          threshold: dictionary['threshold'],
        );
        final result = jsonEncode({
          'suite': suite.key,
          'case': i + 1,
          'scores': scores,
          'tags': tags,
        });
        debugPrintSynchronously('AUDIT_RESULT $result');
      }
    }
  });
}
