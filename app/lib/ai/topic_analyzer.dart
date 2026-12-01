import 'topic_analyzer_unsupported.dart'
    if (dart.library.io) 'topic_analyzer_native.dart';

import 'topic_analysis.dart';

export 'topic_analysis.dart';

abstract interface class TopicAnalyzer {
  Future<TopicAnalysis> analyze(String input);
  void close();

  static Future<TopicAnalyzer> load() => loadTopicAnalyzer();
}
