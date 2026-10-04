/// @docImport "client.dart";
library;

import "operation.dart";

/// Base type of every exception [ApiClient.request] throws.
///
/// The type is sealed, so a `switch` over the three subtypes is exhaustive:
/// "no response arrived" ([TransportException]), "the API answered with a
/// non-2xx status" ([HttpStatusException]) and "a 2xx response could not be
/// read as the declared type" ([DecodeException]).
///
/// These are [Exception]s: they describe the outside world and are meant to be
/// caught. A malformed operation (an unsupported body or query value) is a bug
/// in the wrapper and surfaces as an [ArgumentError] instead.
sealed class ApiException implements Exception {
  const ApiException({required this.method, required this.url});

  /// Method of the request that failed.
  final HttpMethod method;

  /// Absolute URL the request was sent to.
  final Uri url;

  String get _request => "${method.name.toUpperCase()} $url";
}

/// The client failed before a complete response arrived: a DNS failure, a
/// refused or reset connection, a TLS error, a body cut off mid-stream, or an
/// aborted request.
///
/// The original exception is on [cause]; its stack trace is the stack trace
/// this was thrown with. An abort arrives here with a
/// `RequestAbortedException` as its cause.
final class TransportException extends ApiException {
  /// Wraps [cause], raised while sending [method] to [url].
  const TransportException({
    required super.method,
    required super.url,
    required this.cause,
  });

  /// What the `http.Client` threw.
  final Object cause;

  @override
  String toString() =>
      "TransportException: $_request failed before a response was received: "
      "$cause";
}

/// The API answered with a status outside 200 to 299.
///
/// The body is kept as text so the caller can parse the API's own error shape.
/// A 3xx status lands here too, when the client did not follow the redirect.
final class HttpStatusException extends ApiException {
  /// Describes a [statusCode] response to [method] at [url].
  const HttpStatusException({
    required super.method,
    required super.url,
    required this.statusCode,
    required this.reasonPhrase,
    required this.headers,
    required this.body,
  });

  /// HTTP status code.
  final int statusCode;

  /// HTTP reason phrase, which HTTP/2 does not send and many servers leave
  /// empty.
  final String? reasonPhrase;

  /// Response headers, with lowercase names, including anything the API uses
  /// to explain the failure (`retry-after`, a request id).
  final Map<String, String> headers;

  /// Response body decoded as UTF-8, with malformed bytes replaced by U+FFFD.
  final String body;

  @override
  String toString() {
    final reason = reasonPhrase;
    final status = reason == null || reason.isEmpty
        ? "HTTP $statusCode"
        : "HTTP $statusCode $reason";
    return "HttpStatusException: $_request failed with $status";
  }
}

/// A 2xx response arrived but [Operation.decode] threw: malformed JSON, an
/// empty body where one was expected, or a payload of the wrong shape.
///
/// The original exception or error is on [cause]; its stack trace is the stack
/// trace this was thrown with.
final class DecodeException extends ApiException {
  /// Wraps [cause], raised while decoding the [statusCode] response from
  /// [url].
  const DecodeException({
    required super.method,
    required super.url,
    required this.statusCode,
    required this.body,
    required this.cause,
  });

  /// Status of the response that could not be decoded.
  final int statusCode;

  /// Response body decoded as UTF-8, with malformed bytes replaced by U+FFFD.
  /// An HTML page here usually means a proxy answered instead of the API.
  final String body;

  /// What `decode` threw.
  final Object cause;

  @override
  String toString() =>
      "DecodeException: could not decode the HTTP $statusCode response to "
      "$_request: $cause";
}
