import 'package:flutter_test/flutter_test.dart';
import 'package:printer_hub/core_util.dart';
import 'package:printer_hub/moonraker.dart';

PrintJob _job(String f, String status, DateTime start) => PrintJob(f, status, start, 60, 100, true);

void main() {
  test('keep-awake stays on while any screen holds it', () {
    final calls = <bool>[];
    Awake.apply = calls.add;
    Awake.hold('wall');
    Awake.hold('printer.a');
    Awake.hold('wall'); // twice is still once
    Awake.release('wall');
    expect(Awake.on, isTrue, reason: 'the printer page still holds it');
    Awake.release('printer.a');
    Awake.release('printer.a');
    expect(calls, [true, false]);
    expect(Awake.on, isFalse);
  });

  test('the running print matches by file and start, not an older print of the same file', () {
    final now = DateTime(2026, 6, 1, 12);
    final jobs = [
      _job('cube.gcode', 'in_progress', now.subtract(const Duration(minutes: 20))),
      _job('cube.gcode', 'completed', now.subtract(const Duration(days: 1))),
    ];
    final since = now.subtract(const Duration(hours: 1));
    expect(matchRunning(jobs, 'cube.gcode', since), same(jobs[0]));
    expect(matchRunning(jobs.sublist(1), 'cube.gcode', since), isNull, reason: 'stale history');
    expect(matchRunning(jobs, 'other.gcode', since), isNull);
    expect(matchRunning(jobs, null, since), isNull);
    expect(matchFinished([_job('cube.gcode', 'completed', now.subtract(const Duration(days: 1)))], 'cube.gcode', since), isNull,
        reason: 'yesterday\'s print of the same file gets no rating from today');
  });

  test('pause at layer refuses layers already printed or past the end', () {
    expect(pauseLayerError(0, 40, 100), isNull);
    expect(pauseLayerError(41, 40, 100), isNull);
    expect(pauseLayerError(40, 40, 100), contains('already started'));
    expect(pauseLayerError(3, 40, null), contains('already started'));
    expect(pauseLayerError(120, 40, 100), contains('100 layers'));
  });

  testWidgets('one reminder per printer, cancellable', (t) async {
    {
      var fired = 0;
      Reminders.set('k2', const Duration(minutes: 10), () => fired++);
      Reminders.set('k2', const Duration(minutes: 30), () => fired++); // replaces
      expect(Reminders.at('k2'), isNotNull);
      await t.pump(const Duration(minutes: 15));
      expect(fired, 0);
      await t.pump(const Duration(minutes: 20));
      expect(fired, 1);
      expect(Reminders.at('k2'), isNull);
      Reminders.set('u1', const Duration(minutes: 5), () => fired++);
      Reminders.cancel('u1');
      await t.pump(const Duration(minutes: 10));
      expect(fired, 1);
    }
  });
}
