import "dart:convert";

import "package:http/http.dart" as http;

/// Parses a response body as JSON.
///
/// Use this in an `Operation.decode` in place of `jsonDecode(response.body)`.
/// `response.body` picks a charset from the `content-type` header and falls
/// back to Latin-1 for anything but `application/json`, which garbles every
/// non-ASCII character an API sends as `application/vnd.api+json` or
/// `text/plain`. JSON is UTF-8 (RFC 8259, section 8.1), so this reads
/// [http.Response.bodyBytes] as UTF-8 whatever the header says.
///
/// Throws [FormatException] if the body is not UTF-8 or not JSON, which the
/// client reports as a `DecodeException` carrying the raw body.
Object? readJson(http.Response response) =>
    jsonDecode(utf8.decode(response.bodyBytes));
