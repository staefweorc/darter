import "dart:async";
import "dart:convert";

import "package:darter/darter.dart";
import "package:http/http.dart" as http;
import "package:http/testing.dart";
import "package:test/test.dart";

typedef Recorder = ({http.Client client, List<http.Request> requests});

Recorder recording(FutureOr<http.Response> Function(http.Request) respond) {
  final requests = <http.Request>[];
  return (
    client: MockClient((request) async {
      requests.add(request);
      return respond(request);
    }),
    requests: requests,
  );
}

http.Response json(Object? body, {int status = 200}) => http.Response(
  jsonEncode(body),
  status,
  headers: {"content-type": "application/json"},
);

ApiClient apiClient(
  http.Client httpClient, {
  String baseUrl = "https://api.test",
  Map<String, String> headers = const {},
}) => ApiClient(
  baseUrl: Uri.parse(baseUrl),
  httpClient: httpClient,
  headers: headers,
);

Object? jsonDecoder(http.Response response) => readJson(response);

const ping = Operation(
  method: HttpMethod.get,
  path: "/ping",
  decode: jsonDecoder,
);

Future<Object> caught(Future<Object?> future) => future.then(
  (value) => fail("expected an exception, got $value"),
  onError: (Object error) => error,
);

void main() {
  group("url", () {
    test(
      "the operation path is joined onto the base path, not replacing it",
      () async {
        final stub = recording((_) => json(null));

        await apiClient(
          stub.client,
          baseUrl: "https://api.test/v1",
        ).request(ping);

        expect(stub.requests.single.url.toString(), "https://api.test/v1/ping");
      },
    );

    test(
      "a trailing base slash and a missing leading path slash both work",
      () async {
        final stub = recording((_) => json(null));

        await apiClient(stub.client, baseUrl: "https://api.test/v1/").request(
          const Operation(
            method: HttpMethod.get,
            path: "ping",
            decode: jsonDecoder,
          ),
        );

        expect(stub.requests.single.url.toString(), "https://api.test/v1/ping");
      },
    );

    test("an empty path requests the base URL itself", () async {
      final stub = recording((_) => json(null));
      const root = Operation(
        method: HttpMethod.get,
        path: "",
        decode: jsonDecoder,
      );

      await apiClient(
        stub.client,
        baseUrl: "https://api.test/v1/",
      ).request(root);
      await apiClient(stub.client).request(root);

      expect(stub.requests.map((r) => r.url.toString()), [
        "https://api.test/v1",
        "https://api.test/",
      ]);
    });

    test("an escaped slash in a path parameter stays escaped", () async {
      final stub = recording((_) => json(null));

      await apiClient(stub.client).request(
        Operation(
          method: HttpMethod.get,
          path: "/things/${Uri.encodeComponent("a/b c")}",
          decode: jsonDecoder,
        ),
      );

      expect(
        stub.requests.single.url.toString(),
        "https://api.test/things/a%2Fb%20c",
      );
    });

    test(
      "query values are serialised, iterables repeated and nulls dropped",
      () async {
        final stub = recording((_) => json(null));

        await apiClient(stub.client).request(
          const Operation(
            method: HttpMethod.get,
            path: "/search",
            query: {
              "q": "a b&c",
              "page": 2,
              "ratio": 0.5,
              "exact": false,
              "tag": ["x", "y"],
              "none": <String>[],
              "empty": "",
              "missing": null,
            },
            decode: jsonDecoder,
          ),
        );

        final url = stub.requests.single.url;
        expect(url.queryParametersAll, {
          "q": ["a b&c"],
          "page": ["2"],
          "ratio": ["0.5"],
          "exact": ["false"],
          "tag": ["x", "y"],
          "empty": [""],
        });
      },
    );

    test("query parameters on the base URL survive and come first", () async {
      final stub = recording((_) => json(null));

      await apiClient(
        stub.client,
        baseUrl: "https://api.test/v1?key=abc&tag=base",
      ).request(
        const Operation(
          method: HttpMethod.get,
          path: "/ping",
          query: {"tag": "op"},
          decode: jsonDecoder,
        ),
      );

      expect(stub.requests.single.url.queryParametersAll, {
        "key": ["abc"],
        "tag": ["base", "op"],
      });
    });

    test(
      "a base query is left byte for byte when the operation adds none",
      () async {
        final stub = recording((_) => json(null));

        await apiClient(
          stub.client,
          baseUrl: "https://api.test/v1?flag",
        ).request(ping);

        expect(
          stub.requests.single.url.toString(),
          "https://api.test/v1/ping?flag",
        );
      },
    );

    test(
      "a query value that is not a String, num or bool is refused",
      () async {
        final stub = recording((_) => json(null));
        final client = apiClient(stub.client);

        for (final value in [
          DateTime.utc(2026),
          HttpMethod.get,
          ["ok", null],
        ]) {
          await expectLater(
            client.request(
              Operation(
                method: HttpMethod.get,
                path: "/ping",
                query: {"bad": value},
                decode: jsonDecoder,
              ),
            ),
            throwsArgumentError,
          );
        }
        expect(stub.requests, isEmpty);
      },
    );
  });

  group("request", () {
    test(
      "headers layer client, then operation, then call, ignoring case",
      () async {
        final stub = recording((_) => json(null));
        final client = apiClient(
          stub.client,
          headers: {
            "x-client": "client",
            "X-Operation": "client",
            "x-call": "client",
          },
        );

        await client.request(
          const Operation(
            method: HttpMethod.get,
            path: "/ping",
            headers: {"x-operation": "operation", "X-Call": "operation"},
            decode: jsonDecoder,
          ),
          headers: {"X-CALL": "call"},
        );

        final headers = stub.requests.single.headers;
        expect(headers["x-client"], "client");
        expect(headers["x-operation"], "operation");
        expect(headers["x-call"], "call");
      },
    );

    test("every method is sent as its uppercase name", () async {
      final stub = recording((_) => json(null));
      final client = apiClient(stub.client);

      for (final method in HttpMethod.values) {
        await client.request(
          Operation(method: method, path: "/", decode: (_) {}),
        );
      }

      expect(stub.requests.map((r) => r.method), [
        "GET",
        "POST",
        "PUT",
        "PATCH",
        "DELETE",
        "HEAD",
        "OPTIONS",
      ]);
    });

    test(
      "a JSON string body keeps the content-type the operation chose",
      () async {
        final stub = recording((_) => json(null));

        await apiClient(stub.client).request(
          Operation(
            method: HttpMethod.post,
            path: "/things",
            headers: const {"content-type": "application/json"},
            body: jsonEncode({"name": "thing"}),
            decode: jsonDecoder,
          ),
        );

        final request = stub.requests.single;
        expect(request.method, "POST");
        expect(request.headers["content-type"], "application/json");
        expect(request.body, '{"name":"thing"}');
      },
    );

    test("a string body with no content-type is sent as UTF-8 text", () async {
      final stub = recording((_) => json(null));

      await apiClient(stub.client).request(
        const Operation(
          method: HttpMethod.post,
          path: "/notes",
          body: "Åsa",
          decode: jsonDecoder,
        ),
      );

      final request = stub.requests.single;
      expect(request.headers["content-type"], "text/plain; charset=utf-8");
      expect(request.bodyBytes, [0xC3, 0x85, 0x73, 0x61]);
    });

    test("a byte body is sent unchanged", () async {
      final stub = recording((_) => json(null));

      await apiClient(stub.client).request(
        const Operation(
          method: HttpMethod.put,
          path: "/blob",
          headers: {"content-type": "application/octet-stream"},
          body: [0, 1, 255],
          decode: jsonDecoder,
        ),
      );

      expect(stub.requests.single.bodyBytes, [0, 1, 255]);
      expect(
        stub.requests.single.headers["content-type"],
        "application/octet-stream",
      );
    });

    test("a map body is sent as form fields", () async {
      final stub = recording((_) => json(null));

      await apiClient(stub.client).request(
        const Operation(
          method: HttpMethod.post,
          path: "/token",
          body: {"grant_type": "client_credentials", "scope": "a b"},
          decode: jsonDecoder,
        ),
      );

      final request = stub.requests.single;
      expect(
        request.headers["content-type"],
        "application/x-www-form-urlencoded",
      );
      expect(request.body, "grant_type=client_credentials&scope=a+b");
    });

    test(
      "a body of any other type is refused before anything is sent",
      () async {
        final stub = recording((_) => json(null));

        await expectLater(
          apiClient(stub.client).request(
            const Operation(
              method: HttpMethod.post,
              path: "/things",
              body: {"count": 1},
              decode: jsonDecoder,
            ),
          ),
          throwsArgumentError,
        );
        expect(stub.requests, isEmpty);
      },
    );

    test("one request is one call to the http client", () async {
      final stub = recording((_) => http.Response("", 503));

      await caught(apiClient(stub.client).request(ping));

      expect(stub.requests, hasLength(1));
    });
  });

  group("ApiClient", () {
    test("a base URL without a scheme or host is refused at construction", () {
      final stub = recording((_) => json(null));

      for (final base in ["/v1", "api.test/v1", "file:///tmp"]) {
        expect(
          () => apiClient(stub.client, baseUrl: base),
          throwsA(isArgumentError.having((e) => e.name, "name", "baseUrl")),
          reason: base,
        );
      }
    });

    test("constructing a client sends nothing", () {
      final stub = recording((_) => json(null));

      apiClient(stub.client);

      expect(stub.requests, isEmpty);
    });

    test("the http client is never closed", () async {
      final inner = recording((_) => json(null));
      final tracked = _CloseTracking(inner.client);

      await apiClient(tracked).request(ping);

      expect(tracked.closed, isFalse);
    });

    test(
      "the client's headers are copied, so later edits do not leak in",
      () async {
        final stub = recording((_) => json(null));
        final headers = {"x-key": "before"};
        final client = apiClient(stub.client, headers: headers);

        headers["x-key"] = "after";
        await client.request(ping);

        expect(stub.requests.single.headers["x-key"], "before");
      },
    );
  });

  group("decoding", () {
    test("decode receives the response and its result is returned", () async {
      final stub = recording((_) => json({"ok": true}));

      expect(await apiClient(stub.client).request(ping), {"ok": true});
    });

    test(
      "readJson reads UTF-8 whatever charset the content-type implies",
      () async {
        final stub = recording(
          (_) => http.Response.bytes(
            utf8.encode('{"name":"Åsa"}'),
            200,
            headers: {"content-type": "application/vnd.api+json"},
          ),
        );

        expect(await apiClient(stub.client).request(ping), {"name": "Åsa"});
      },
    );

    test("an Operation<void> answered with 204 completes", () async {
      final stub = recording((_) => http.Response("", 204));

      await apiClient(stub.client).request(
        const Operation<void>(
          method: HttpMethod.delete,
          path: "/things/1",
          decode: _ignore,
        ),
      );

      expect(stub.requests.single.method, "DELETE");
    });
  });

  group("exceptions", () {
    test(
      "a non-2xx status becomes an HttpStatusException carrying the response",
      () async {
        final stub = recording(
          (_) => http.Response(
            '{"message":"nope"}',
            422,
            reasonPhrase: "Unprocessable Content",
            headers: {"content-type": "application/json", "x-request-id": "r1"},
          ),
        );

        final error = await caught(apiClient(stub.client).request(ping));

        expect(
          error,
          isA<HttpStatusException>()
              .having((e) => e.statusCode, "statusCode", 422)
              .having(
                (e) => e.reasonPhrase,
                "reasonPhrase",
                "Unprocessable Content",
              )
              .having((e) => e.method, "method", HttpMethod.get)
              .having((e) => e.url, "url", Uri.parse("https://api.test/ping"))
              .having((e) => e.body, "body", '{"message":"nope"}')
              .having((e) => e.headers["x-request-id"], "x-request-id", "r1"),
        );
        expect(
          error.toString(),
          "HttpStatusException: GET https://api.test/ping failed with "
          "HTTP 422 Unprocessable Content",
        );
      },
    );

    test("the status boundaries are 200 and 299 inclusive", () async {
      Future<Object?> statusOf(int status) {
        final stub = recording((_) => http.Response("null", status));
        return apiClient(stub.client)
            .request(ping)
            .then<Object?>(
              (_) => "ok",
              onError: (Object e) => (e as HttpStatusException).statusCode,
            );
      }

      expect(await statusOf(199), 199);
      expect(await statusOf(200), "ok");
      expect(await statusOf(299), "ok");
      expect(await statusOf(300), 300);
      expect(await statusOf(304), 304);
      expect(await statusOf(500), 500);
    });

    test("an empty reason phrase is left out of the message", () async {
      final stub = recording((_) => http.Response("", 500, reasonPhrase: ""));

      final error = await caught(apiClient(stub.client).request(ping));

      expect(
        error.toString(),
        "HttpStatusException: GET https://api.test/ping failed with HTTP 500",
      );
    });

    test("an error body that is not UTF-8 is still reported", () async {
      final stub = recording(
        (_) => http.Response.bytes([0x6E, 0xFF, 0x6F], 500),
      );

      final error = await caught(apiClient(stub.client).request(ping));

      expect((error as HttpStatusException).body, "n\u{FFFD}o");
    });

    test(
      "a throwing http client becomes a TransportException keeping the cause",
      () async {
        final cause = http.ClientException("Connection refused");
        final client = MockClient((_) async => throw cause);

        final error = await caught(apiClient(client).request(ping));

        expect(
          error,
          isA<TransportException>()
              .having((e) => e.cause, "cause", same(cause))
              .having((e) => e.method, "method", HttpMethod.get)
              .having((e) => e.url, "url", Uri.parse("https://api.test/ping")),
        );
        expect(
          error.toString(),
          "TransportException: GET https://api.test/ping failed before a response "
          "was received: ClientException: Connection refused",
        );
      },
    );

    test("the TransportException keeps the stack trace of its cause", () async {
      final original = StackTrace.current;
      final client = MockClient(
        (_) => Future.error(http.ClientException("refused"), original),
      );

      final trace = await apiClient(client)
          .request(ping)
          .then<StackTrace?>(
            (_) => null,
            onError: (Object _, StackTrace stackTrace) => stackTrace,
          );

      expect(trace.toString(), original.toString());
    });

    test("a body cut off mid-stream becomes a TransportException", () async {
      final client = MockClient.streaming((request, _) async {
        Stream<List<int>> body() async* {
          yield [0x7B];
          throw http.ClientException("Connection reset");
        }

        return http.StreamedResponse(body(), 200);
      });

      final error = await caught(apiClient(client).request(ping));

      expect(error, isA<TransportException>());
    });

    test(
      "an Error thrown by the http client is a bug and is not wrapped",
      () async {
        final client = MockClient((_) async => throw StateError("wrapper bug"));

        expect(
          await caught(apiClient(client).request(ping)),
          isA<StateError>(),
        );
      },
    );

    test(
      "a body that is not JSON becomes a DecodeException carrying the body",
      () async {
        final stub = recording(
          (_) => http.Response("<html>gateway</html>", 200),
        );

        final error = await caught(apiClient(stub.client).request(ping));

        expect(
          error,
          isA<DecodeException>()
              .having((e) => e.statusCode, "statusCode", 200)
              .having((e) => e.body, "body", "<html>gateway</html>")
              .having((e) => e.cause, "cause", isA<FormatException>()),
        );
        expect(
          error.toString(),
          startsWith(
            "DecodeException: could not decode the HTTP 200 response to "
            "GET https://api.test/ping: FormatException",
          ),
        );
      },
    );

    test("a failed cast in decode becomes a DecodeException", () async {
      final stub = recording((_) => json(["not", "a", "map"]));

      final error = await caught(
        apiClient(stub.client).request(
          Operation(
            method: HttpMethod.get,
            path: "/ping",
            decode: (r) => readJson(r)! as Map<String, Object?>,
          ),
        ),
      );

      expect(
        error,
        isA<DecodeException>().having(
          (e) => e.cause,
          "cause",
          isA<TypeError>(),
        ),
      );
    });

    test("ApiException is sealed, so a switch over it is exhaustive", () async {
      final stub = recording((_) => http.Response("", 404));

      final error = await caught(apiClient(stub.client).request(ping));

      final described = switch (error as ApiException) {
        TransportException() => "transport",
        HttpStatusException(:final statusCode) => "status $statusCode",
        DecodeException() => "decode",
      };
      expect(described, "status 404");
    });
  });

  group("abort", () {
    test("an abort before the response becomes a TransportException", () async {
      final client = MockClient.streaming((request, _) async {
        final trigger = (request as http.Abortable).abortTrigger!;
        await trigger;
        throw http.RequestAbortedException(request.url);
      });
      final abort = Completer<void>();

      final pending = caught(
        apiClient(client).request(ping, abortTrigger: abort.future),
      );
      abort.complete();

      expect(
        await pending,
        isA<TransportException>().having(
          (e) => e.cause,
          "cause",
          isA<http.RequestAbortedException>(),
        ),
      );
    });

    test("no abort trigger is passed on when the call gives none", () async {
      final client = MockClient.streaming((request, _) async {
        expect((request as http.Abortable).abortTrigger, isNull);
        return http.StreamedResponse(Stream.value(utf8.encode("null")), 200);
      });

      await apiClient(client).request(ping);
    });
  });
}

void _ignore(http.Response _) {}

final class _CloseTracking extends http.BaseClient {
  _CloseTracking(this._inner);

  final http.Client _inner;
  bool closed = false;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      _inner.send(request);

  @override
  void close() => closed = true;
}
