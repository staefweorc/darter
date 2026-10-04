// Runs against a canned response so `dart run example/example.dart` works
// with no network. Against a real API, pass `http.Client()` instead of the
// MockClient and close it when you are done.

import "dart:convert";
import "dart:io";

import "package:darter/darter.dart";
import "package:http/http.dart" as http;
import "package:http/testing.dart";

Future<void> main() async {
  final httpClient = MockClient(
    (request) async => http.Response(
      jsonEncode({
        "data": [
          {
            "id": "1",
            "name": "first",
            "tags": ["x"],
            "created_at": "2026-01-01T00:00:00Z",
          },
        ],
        "meta": {"page": 1, "per_page": 50, "total": 1},
      }),
      200,
      headers: {"content-type": "application/json"},
    ),
  );

  final api = ApiClient(
    baseUrl: Uri.parse("https://api.example.com/v1"),
    httpClient: httpClient,
    headers: {"accept": "application/json"},
  );

  try {
    final page = await api.request(listExamples(perPage: 50));
    for (final example in page.examples) {
      stdout.writeln("${example.id} ${example.name} ${example.tags}");
    }
    stdout.writeln("${page.total} in total");
  } on HttpStatusException catch (error) {
    stderr.writeln("${error.statusCode}: ${error.body}");
    exitCode = 1;
  } finally {
    httpClient.close();
  }
}
