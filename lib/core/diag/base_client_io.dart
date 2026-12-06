import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

/// The real client under the logging wrapper (never http.Client(): that
/// would ask the zone factory again).
http.Client baseHttpClient() => IOClient();
