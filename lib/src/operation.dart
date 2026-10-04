/// @docImport "client.dart";
/// @docImport "decode.dart";
library;

import "package:http/http.dart" as http;

/// HTTP methods an [Operation] can use, with the properties RFC 9110 section
/// 9.2 gives them. A client wrapper that retries should only retry an
/// idempotent method on its own judgement.
enum HttpMethod {
  /// `GET`: safe and idempotent.
  get,

  /// `POST`: neither safe nor idempotent.
  post,

  /// `PUT`: idempotent.
  put,

  /// `PATCH`: neither safe nor idempotent (RFC 5789).
  patch,

  /// `DELETE`: idempotent.
  delete,

  /// `HEAD`: safe and idempotent. The response has no body.
  head,

  /// `OPTIONS`: safe and idempotent.
  options,
}

/// A description of one endpoint call.
///
/// An operation is a plain value: building one performs no I/O, which keeps
/// the request side testable without a network. Write one function per
/// endpoint that returns an `Operation`, then hand it to [ApiClient.request].
final class Operation<T> {
  /// Describes a call to [path] with [method], read back by [decode].
  const Operation({
    required this.method,
    required this.path,
    required this.decode,
    this.query = const {},
    this.headers = const {},
    this.body,
  });

  /// HTTP method for this endpoint.
  final HttpMethod method;

  /// Path relative to the client's base URL, with path parameters already
  /// interpolated and escaped with [Uri.encodeComponent]. A leading slash is
  /// optional and never replaces the base path. Query strings do not belong
  /// here; use [query].
  final String path;

  /// Query parameters, keyed by the name the API expects on the wire.
  ///
  /// A `null` value is dropped and an [Iterable] becomes one repeated key per
  /// item. Every other value must be a [String], [num] or [bool]; anything
  /// else throws [ArgumentError] when the request is built, because
  /// `toString()` on a [DateTime] or an enum would send something the API
  /// never documented.
  final Map<String, Object?> query;

  /// Headers for this endpoint, overriding the client's key by key. Names are
  /// compared without regard to case.
  final Map<String, String> headers;

  /// Request body, with the meaning `package:http` gives it:
  ///
  /// | Type | Sent as | Default `content-type` |
  /// | --- | --- | --- |
  /// | [String] | its UTF-8 bytes | `text/plain; charset=utf-8` |
  /// | `List<int>` | the bytes unchanged | none |
  /// | `Map<String, String>` | form fields | `application/x-www-form-urlencoded` |
  ///
  /// A JSON body is a [String] from `jsonEncode` with an explicit
  /// `content-type: application/json` in [headers], which is sent as given.
  /// Any other type throws [ArgumentError] when the request is built.
  final Object? body;

  /// Turns a 2xx response into `T`.
  ///
  /// Dart has no unchecked cast from JSON to a class, so every operation
  /// supplies one: usually [readJson] and a `fromJson` factory. Anything this
  /// throws, including the `TypeError` of a failed cast, reaches the caller
  /// as a `DecodeException`. For an endpoint that answers with no body, use
  /// `Operation<void>` and `decode: (_) {}`.
  final T Function(http.Response response) decode;
}
