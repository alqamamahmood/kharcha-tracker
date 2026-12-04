import 'package:flutter_test/flutter_test.dart';
import 'package:kharcha_tracker/main.dart';

void main() {
  test('dateKey formats correctly', () {
    expect(dateKey(DateTime(2026, 12, 4)), '2026-12-04');
  });

  test('rs formats with commas', () {
    expect(rs(1699), 'Rs 1,699');
  });
}
