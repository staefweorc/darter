// One worked resource, kept as the pattern to copy. Delete this file, its test
// and its exports in lib/darter.dart once your own resources exist.
//
// The pattern: a model class per shape the API documents, each with a
// `fromJson` factory, and one top-level function per endpoint that returns an
// Operation without performing I/O.
//
// Request parameters are Dart named parameters, mapped to the API's wire names
// (`perPage` becomes `per_page`). Response fields are renamed to lowerCamelCase
// in the model, because Dart's naming lints require it and `fromJson` is a
// mapping function you are writing anyway.
//
// `fromJson` matches the payload with a map pattern, so a missing field or a
// wrong type falls through to `throw FormatException` instead of a TypeError
// three calls later. The client reports either as a DecodeException.

import "dart:convert";

import "../decode.dart";
import "../operation.dart";

/// An example record.
final class Example {
  /// Creates an example. Records come from the API; this is for tests.
  const Example({
    required this.id,
    required this.name,
    required this.tags,
    required this.createdAt,
  });

  /// Reads an example from the API's JSON.
  ///
  /// Throws [FormatException] if [json] is not an example.
  factory Example.fromJson(Object? json) => switch (json) {
    {
      "id": final String id,
      "name": final String name,
      "tags": final List<Object?> tags,
      "created_at": final String createdAt,
    }
        when tags.every((tag) => tag is String) =>
      Example(
        id: id,
        name: name,
        tags: List.unmodifiable(tags),
        createdAt: DateTime.parse(createdAt),
      ),
    _ => throw FormatException("Not an example", json),
  };

  /// Identifier, unique across examples.
  final String id;

  /// Display name.
  final String name;

  /// Labels, in the order the API returned them.
  final List<String> tags;

  /// When the example was created, as the API's `created_at`.
  final DateTime createdAt;
}

/// One page of examples, with the pagination fields from the API's `meta`.
final class ExamplePage {
  /// Creates a page. Pages come from the API; this is for tests.
  const ExamplePage({
    required this.examples,
    required this.page,
    required this.perPage,
    required this.total,
  });

  /// Reads a page from the API's `{data, meta}` envelope.
  ///
  /// Throws [FormatException] if [json] is not a page.
  factory ExamplePage.fromJson(Object? json) => switch (json) {
    {
      "data": final List<Object?> data,
      "meta": {
        "page": final int page,
        "per_page": final int perPage,
        "total": final int total,
      },
    } =>
      ExamplePage(
        examples: List.unmodifiable(data.map(Example.fromJson)),
        page: page,
        perPage: perPage,
        total: total,
      ),
    _ => throw FormatException("Not a page of examples", json),
  };

  /// The examples on this page.
  final List<Example> examples;

  /// One-based page number.
  final int page;

  /// Page size the API applied, which may differ from the one requested.
  final int perPage;

  /// Number of examples across every page.
  final int total;
}

/// `GET /examples`. One page of examples; `meta` is kept because the caller
/// needs it to ask for the next page.
Operation<ExamplePage> listExamples({
  int? page,
  int? perPage,
  List<String>? tags,
}) => Operation(
  method: HttpMethod.get,
  path: "/examples",
  query: {"page": page, "per_page": perPage, "tag": tags},
  decode: (response) => ExamplePage.fromJson(readJson(response)),
);

/// `GET /examples/{id}`. A single example, unwrapped from its `data`
/// envelope because there is nothing else in it.
Operation<Example> getExample(String id) => Operation(
  method: HttpMethod.get,
  path: "/examples/${Uri.encodeComponent(id)}",
  decode: (response) => Example.fromJson(_data(readJson(response))),
);

/// `POST /examples`. Creates one and returns it as stored.
Operation<Example> createExample({required String name, List<String>? tags}) =>
    Operation(
      method: HttpMethod.post,
      path: "/examples",
      headers: {"content-type": "application/json"},
      body: jsonEncode({"name": name, "tags": ?tags}),
      decode: (response) => Example.fromJson(_data(readJson(response))),
    );

/// `DELETE /examples/{id}`. The API answers 204 with no body, so there is
/// nothing to decode.
Operation<void> deleteExample(String id) => Operation(
  method: HttpMethod.delete,
  path: "/examples/${Uri.encodeComponent(id)}",
  decode: (_) {},
);

Object? _data(Object? json) => switch (json) {
  {"data": final Object? data} => data,
  _ => throw FormatException("Missing the data envelope", json),
};
