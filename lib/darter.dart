/// Public entry point. Every name exported here is API you have to keep;
/// anything else under `lib/src/` is private to the package. The `show`
/// clauses make adding a name a deliberate edit to this file.
library;

export "src/client.dart" show ApiClient;
export "src/decode.dart" show readJson;
export "src/errors.dart"
    show ApiException, DecodeException, HttpStatusException, TransportException;
export "src/operation.dart" show HttpMethod, Operation;

// Example resource. Delete these exports along with
// lib/src/resources/example.dart and test/example_test.dart.
export "src/resources/example.dart"
    show
        Example,
        ExamplePage,
        createExample,
        deleteExample,
        getExample,
        listExamples;
