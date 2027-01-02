import 'package:flutter_test/flutter_test.dart';

import '../../tool/near_analysis.dart';

/// 관제 2027-01-02: what a lane is analyzed in before it is firm. The land's
/// own analysis is of everything (`gates`, tool/lane.sh).
void main() {
  final graph = {
    'lib/a.dart': <String>{},
    'lib/b.dart': {'lib/a.dart'},
    'lib/c.dart': {'lib/b.dart'},
    'test/a_test.dart': {'lib/a.dart'},
    'test/c_test.dart': {'lib/c.dart'},
  };

  test('what changed, and what imports it — one that went too', () {
    expect(
      nearAnalysis({'lib/a.dart', 'docs/x.md'}, graph),
      ['lib/a.dart', 'lib/b.dart', 'test/a_test.dart'],
    );
    expect(nearAnalysis({'test/c_test.dart'}, graph), ['test/c_test.dart']);
    expect(
      nearAnalysis({'lib/gone.dart'}, {
        ...graph,
        'lib/d.dart': {'lib/gone.dart'},
      }),
      ['lib/d.dart'],
    );
    expect(nearAnalysis({'docs/x.md'}, graph), isEmpty);
  });

  test('🚨the whole, where how everything is read changed, or too much did',
      () {
    for (final file in ['pubspec.yaml', 'analysis_options.yaml',
        'packages/gpu_engine/pubspec.lock']) {
      expect(nearAnalysis({file}, graph), isNull, reason: file);
    }
    Map<String, Set<String>> read(int by) => {
      for (var i = 0; i < by; i++) 'test/t$i.dart': {'lib/a.dart'},
    };
    expect(
      nearAnalysis({'lib/a.dart'}, read(kNearAnalysisMost)),
      hasLength(kNearAnalysisMost),
    );
    expect(nearAnalysis({'lib/a.dart'}, read(kNearAnalysisMost + 1)), isNull);
  });
}
