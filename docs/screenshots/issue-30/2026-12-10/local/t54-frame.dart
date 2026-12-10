import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart' show debugPrintSynchronously;
import 'package:flutter/widgets.dart';

import 'main.dart' as app;

// 피드에 표시된 합성 본문이 포함된 첫 프레임의 종료만 기록한다.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp();
  await FirebaseAuth.instance.useAuthEmulator('127.0.0.1', 9099, automaticHostMapping: false);
  FirebaseFirestore.instance.useFirestoreEmulator('127.0.0.1', 8080, automaticHostMapping: false);
  final shown = <String>{};
  WidgetsBinding.instance.addPersistentFrameCallback((_) {
    void visit(Element element) {
      final widget = element.widget;
      if (widget is Offstage && widget.offstage) return;
      if (widget is Text) {
        final body = widget.data;
        if (body != null && body.startsWith('T54-') && !shown.contains(body)) {
          final box = element.findRenderObject();
          if (box is RenderBox && box.attached && box.hasSize) {
            final y = box.localToGlobal(box.size.center(Offset.zero)).dy;
            final view = View.of(element);
            if (y > 0 && y < view.physicalSize.height / view.devicePixelRatio) {
              shown.add(body);
              WidgetsBinding.instance.addPostFrameCallback((_) => debugPrintSynchronously('QA117_VISIBLE $body'));
            }
          }
        }
      }
      element.visitChildren(visit);
    }
    final root = WidgetsBinding.instance.rootElement;
    if (root != null) visit(root);
  });
  await app.main();
}

