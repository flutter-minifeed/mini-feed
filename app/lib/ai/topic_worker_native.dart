import 'dart:convert';
import 'dart:isolate';

import 'package:flutter/services.dart';
import 'package:minifeed/ai/topic_analysis.dart';
import 'package:minifeed/ai/topic_model.dart';
import 'package:minifeed/ai/topic_tagger.dart';

Future<void> startTopicWorker(SendPort events) async {
  final dictionary = await rootBundle.loadString('assets/ml/features.json');
  final bytes = await rootBundle.load(TopicModel.assetPath);
  await Isolate.spawn(
    _runModel,
    (
      dictionary: dictionary,
      bytes: Uint8List.sublistView(bytes),
      events: events,
    ),
    onError: events,
    onExit: events,
    errorsAreFatal: true,
  );
}

Future<void> _runModel(
  ({String dictionary, Uint8List bytes, SendPort events}) assets,
) async {
  final requests = ReceivePort();
  TopicModel? model;
  try {
    final dictionary = jsonDecode(assets.dictionary) as Map<String, dynamic>;
    final features = (dictionary['feats'] as List).cast<String>();
    final labels = (dictionary['labels'] as List).cast<String>();
    final threshold = (dictionary['threshold'] as num).toDouble();
    model = TopicModel.fromBuffer(assets.bytes);
    assets.events.send(requests.sendPort);
    await for (final message in requests) {
      if (message == null) break;
      final request = message as TopicRequest;
      TopicAnalysis? analysis;
      try {
        final encoded = buildTopicFeatures(request.input, features);
        final scores = model.score(encoded.vector);
        analysis = (
          scores: [
            for (var i = 0; i < labels.length; i++)
              (label: labels[i], value: scores[i]),
          ],
          candidates: selectTopicTags(
            matchedFeatureCount: encoded.matchedFeatureCount,
            labels: labels,
            scores: scores,
            threshold: threshold,
          ),
          threshold: threshold,
        );
      } catch (_) {
        analysis = null;
      }
      assets.events.send((requestId: request.requestId, analysis: analysis));
    }
  } finally {
    requests.close();
    model?.close();
  }
}
