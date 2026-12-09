import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/data/remote/kampus_api.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Phone session 8 Dec: get_module_resources (7x) / get_my_exam_attempts
/// (6x) answered 400 not_in_module. That is "none", not an error.
void main() {
  test('not_in_module = empty answer', () async {
    final rows = await KampusApi.notInModuleIsEmpty(
      'get_my_exam_attempts',
      3001,
      () async => throw const PostgrestException(
        message: 'not_in_module',
        code: 'P0001',
      ),
    );
    expect(rows, isEmpty);
  });

  test('other server errors still fail', () async {
    expect(
      KampusApi.notInModuleIsEmpty(
        'get_module_resources',
        3001,
        () async => throw const PostgrestException(message: 'boom'),
      ),
      throwsA(isA<PostgrestException>()),
    );
  });

  test('a normal answer passes through', () async {
    final rows = await KampusApi.notInModuleIsEmpty(
      'get_module_resources',
      3005,
      () async => [
        {'id': 1},
      ],
    );
    expect(rows, hasLength(1));
  });
}
