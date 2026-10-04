import "dart:convert";

import "package:http/http.dart" as http;

import "errors.dart";
import "operation.dart";
import "url.dart";

/// Turns an [Operation] into a request, sends it through an [http.Client],
/// and decodes the response.
///
/// Constructing one opens no connection, reads no environment and schedules
/// no work. The [http.Client] belongs to the caller: this class never closes
/// it, so one client can be shared by several wrappers and closed once.
final class ApiClient {
  /// Sends requests to [baseUrl] through `httpClient`, with [headers] on every
  /// request.
  ///
  /// [baseUrl] is the root every operation path is joined onto, including any
  /// version prefix. It must be absolute; a relative one throws
  /// [ArgumentError] here rather than a confusing failure on the first call.
  ///
  /// `httpClient` is where the behaviour this package leaves out goes
  /// (retries, caching, rate limiting, logging, token refresh): pass an
  /// [http.BaseClient] subclass that wraps another client. It is called once
  /// per [request], so a wrapper sees every attempt and owns every retry.
  ///
  /// [headers] are sent with every request, such as an API key, an `accept`
  /// or a user agent. An operation's headers and a call's headers override
  /// them key by key.
  ApiClient({
    required Uri baseUrl,
    required this._httpClient,
    Map<String, String> headers = const {},
  }) : _baseUrl = baseUrl,
       _headers = Map.unmodifiable(headers) {
    if (!baseUrl.hasScheme || baseUrl.host.isEmpty) {
      throw ArgumentError.value(
        baseUrl,
        "baseUrl",
        "must be an absolute URL with a host",
      );
    }
  }

  final Uri _baseUrl;
  final http.Client _httpClient;
  final Map<String, String> _headers;

  /// Performs [operation] once and completes with its result.
  ///
  /// One operation is one call to the [http.Client]. A failure is reported to
  /// the caller, which is where the decision to retry, wait or give up
  /// belongs.
  ///
  /// [headers] apply to this call only and override both the client's and the
  /// operation's. When [abortTrigger] completes, the request is cancelled and
  /// this throws a [TransportException]; pass `Future.delayed(duration)` for a
  /// timeout that releases the connection, which `Future.timeout` does not.
  ///
  /// Throws [TransportException] if no complete response arrived,
  /// [HttpStatusException] for a status outside 200 to 299, and
  /// [DecodeException] if [Operation.decode] threw.
  Future<T> request<T>(
    Operation<T> operation, {
    Map<String, String> headers = const {},
    Future<void>? abortTrigger,
  }) async {
    final url = buildUrl(_baseUrl, operation.path, operation.query);
    final request =
        http.AbortableRequest(
            operation.method.name.toUpperCase(),
            url,
            abortTrigger: abortTrigger,
          )
          ..headers.addAll(_headers)
          ..headers.addAll(operation.headers)
          ..headers.addAll(headers);

    // Set after the headers: package:http derives the content-type from the
    // body only when the headers did not already choose one.
    switch (operation.body) {
      case null:
        break;
      case String text:
        request.body = text;
      case List<int> bytes:
        request.bodyBytes = bytes;
      case Map<String, String> fields:
        request.bodyFields = fields;
      case final other:
        throw ArgumentError.value(
          other,
          "body",
          "must be a String, a List<int> or a Map<String, String>",
        );
    }

    final http.Response response;
    try {
      response = await http.Response.fromStream(
        await _httpClient.send(request),
      );
    } on Exception catch (cause, stackTrace) {
      // Errors (a bug in a client wrapper, say) are not caught: only an
      // Exception describes the network.
      Error.throwWithStackTrace(
        TransportException(method: operation.method, url: url, cause: cause),
        stackTrace,
      );
    }

    if (response.statusCode < 200 || response.statusCode > 299) {
      throw HttpStatusException(
        method: operation.method,
        url: url,
        statusCode: response.statusCode,
        reasonPhrase: response.reasonPhrase,
        headers: response.headers,
        body: _text(response),
      );
    }

    try {
      return operation.decode(response);
    } catch (cause, stackTrace) {
      // Errors are caught here on purpose: a cast that fails on an unexpected
      // payload throws TypeError, and that is a decoding failure.
      Error.throwWithStackTrace(
        DecodeException(
          method: operation.method,
          url: url,
          statusCode: response.statusCode,
          body: _text(response),
          cause: cause,
        ),
        stackTrace,
      );
    }
  }
}

String _text(http.Response response) =>
    utf8.decode(response.bodyBytes, allowMalformed: true);
