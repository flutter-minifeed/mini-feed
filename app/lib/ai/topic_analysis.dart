typedef TopicScore = ({String label, double value});
typedef TopicAnalysis = ({
  List<TopicScore> scores,
  List<String> candidates,
  double threshold,
});
