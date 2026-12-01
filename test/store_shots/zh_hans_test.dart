@Skip('store screenshots, not a check: how to run them is in store_shots.dart')
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/app_language.dart';

import 'store_shots.dart';

void main() => storeShots(AppLanguage.zhHans);
