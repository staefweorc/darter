import "dart:convert";

import "package:darter/darter.dart";
import "package:http/http.dart" as http;
import "package:http/testing.dart";
import "package:test/test.dart";

const record = {
  "id": "a/b",
  "name": "first",
  "tags": ["x"],
  "created_at": "2026-01-01T00:00:00Z",
};

ApiClient serving(
  Object? body, {
  int status = 200,
  void Function(http.Request)? onRequest,
}) => ApiClient(
  baseUrl: Uri.parse("https://api.test/v1"),
  httpClient: MockClient((request) async {
    onRequest?.call(request);
    return http.Response(jsonEncode(body), status);
  }),
);

void expectRecord(Example example) {
  expect(example.id, "a/b");
  expect(example.name, "first");
  expect(example.tags, ["x"]);
  expect(example.createdAt, DateTime.utc(2026));
}

void main() {
  group("listExamples", () {
    test("maps the filters to the API's wire names", () {
      final operation = listExamples(page: 2, perPage: 50, tags: ["x", "y"]);

      expect(operation.method, HttpMethod.get);
      expect(operation.path, "/examples");
      expect(operation.query, {
        "page": 2,
        "per_page": 50,
        "tag": ["x", "y"],
      });
    });

    test("with no filters sends no query string", () async {
      http.Request? sent;
      final client = serving({
        "data": [record],
        "meta": {"page": 1, "per_page": 25, "total": 1},
      }, onRequest: (r) => sent = r);

      final page = await client.request(listExamples());

      expect(sent?.url.toString(), "https://api.test/v1/examples");
      expect(page.page, 1);
      expect(page.perPage, 25);
      expect(page.total, 1);
      expectRecord(page.examples.single);
    });

    test("an empty page decodes to no examples", () async {
      final page = await serving({
        "data": <Object>[],
        "meta": {"page": 3, "per_page": 25, "total": 50},
      }).request(listExamples(page: 3));

      expect(page.examples, isEmpty);
      expect(page.total, 50);
    });

    test("a page with a missing meta field is a DecodeException", () async {
      final client = serving({
        "data": [record],
        "meta": {"page": 1, "total": 1},
      });

      await expectLater(
        client.request(listExamples()),
        throwsA(
          isA<DecodeException>().having(
            (e) => e.cause,
            "cause",
            isA<FormatException>(),
          ),
        ),
      );
    });

    test("one malformed example fails the whole page", () async {
      final client = serving({
        "data": [
          record,
          {...record, "id": 7},
        ],
        "meta": {"page": 1, "per_page": 25, "total": 2},
      });

      await expectLater(
        client.request(listExamples()),
        throwsA(isA<DecodeException>()),
      );
    });

    test("the decoded lists cannot be modified", () async {
      final page = await serving({
        "data": [record],
        "meta": {"page": 1, "per_page": 25, "total": 1},
      }).request(listExamples());

      expect(() => page.examples.clear(), throwsUnsupportedError);
      expect(() => page.examples.single.tags.add("y"), throwsUnsupportedError);
    });
  });

  group("getExample", () {
    test("escapes the id and unwraps the data envelope", () async {
      http.Request? sent;
      final client = serving({"data": record}, onRequest: (r) => sent = r);

      final example = await client.request(getExample("a/b"));

      expect(sent?.method, "GET");
      expect(sent?.url.toString(), "https://api.test/v1/examples/a%2Fb");
      expectRecord(example);
    });

    test("a response without the envelope is a DecodeException", () async {
      await expectLater(
        serving(record).request(getExample("a/b")),
        throwsA(isA<DecodeException>()),
      );
    });

    test("a tag that is not a string is a DecodeException", () async {
      await expectLater(
        serving({
          "data": {
            ...record,
            "tags": ["x", 1],
          },
        }).request(getExample("a/b")),
        throwsA(isA<DecodeException>()),
      );
    });

    test("a created_at that is not a date is a DecodeException", () async {
      await expectLater(
        serving({
          "data": {...record, "created_at": "yesterday"},
        }).request(getExample("a/b")),
        throwsA(isA<DecodeException>()),
      );
    });

    test("a 404 is an HttpStatusException with the API's error body", () async {
      await expectLater(
        serving({"error": "not found"}, status: 404).request(getExample("x")),
        throwsA(
          isA<HttpStatusException>()
              .having((e) => e.statusCode, "statusCode", 404)
              .having((e) => e.body, "body", '{"error":"not found"}'),
        ),
      );
    });
  });

  group("createExample", () {
    test("sends a JSON body and unwraps the envelope", () async {
      http.Request? sent;
      final client = serving(
        {"data": record},
        status: 201,
        onRequest: (r) => sent = r,
      );

      final created = await client.request(
        createExample(name: "first", tags: ["x"]),
      );

      expect(sent?.method, "POST");
      expect(sent?.url.toString(), "https://api.test/v1/examples");
      expect(sent?.headers["content-type"], "application/json");
      expect(jsonDecode(sent!.body), {
        "name": "first",
        "tags": ["x"],
      });
      expectRecord(created);
    });

    test("leaves tags out of the body when none are given", () {
      final operation = createExample(name: "first");

      expect(jsonDecode(operation.body! as String), {"name": "first"});
    });
  });

  group("deleteExample", () {
    test("sends DELETE to the escaped id and completes on 204", () async {
      http.Request? sent;
      final client = ApiClient(
        baseUrl: Uri.parse("https://api.test/v1"),
        httpClient: MockClient((request) async {
          sent = request;
          return http.Response("", 204);
        }),
      );

      await client.request(deleteExample("a/b"));

      expect(sent?.method, "DELETE");
      expect(sent?.url.toString(), "https://api.test/v1/examples/a%2Fb");
    });
  });
}
