import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'api/core/test_access.dart';
import 'app.dart';
import 'services/account/session.service.dart';
import 'services/post/post_preload.service.dart';
import 'services/timezone.service.dart';
import 'storage/storage_initializer.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (TestAccess.enabled) await TestAccess.init();
  await Hive.initFlutter();

  final postsReady = StorageInitializer.init();

  final timezoneReady = TimezoneService.init();
  await postsReady;
  // Start fetching before building the UI, while the native launch screen remains.
  PostPreloadService.start();
  await Future.wait([SessionService.instance.init(), timezoneReady]);
  runApp(TreeholeApp(key: appKey));
}
