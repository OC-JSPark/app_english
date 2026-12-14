import 'dart:io';

import 'package:factory_core/factory_core.dart';
import 'package:factory_data/factory_data.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import 'src/app.dart';
import 'src/data/data.dart';
import 'src/recordings/json_recording_store.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final env = AppEnv.fromEnvironment();
  final indexFile = getApplicationDocumentsDirectory()
      .then((dir) => File('${dir.path}/recordings/index.json'));
  runApp(
    ProviderScope(
      overrides: [
        appEnvProvider.overrideWithValue(env),
        // 녹음 메타데이터는 기기 로컬 JSON 파일에 저장 (PRD 6.2)
        recordingStoreProvider.overrideWithValue(JsonFileRecordingStore(indexFile)),
      ],
      child: const WorkoutApp(),
    ),
  );
}
