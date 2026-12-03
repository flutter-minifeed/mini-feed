import 'dart:isolate';

typedef TopicScore = ({String label, double value});
typedef TopicAnalysis = ({
  List<TopicScore> scores,
  List<String> candidates,
  double threshold,
});
typedef TopicRequest = ({int requestId, String input});
typedef TopicReply = ({int requestId, TopicAnalysis? analysis});
typedef StartTopicWorker = Future<void> Function(SendPort events);
