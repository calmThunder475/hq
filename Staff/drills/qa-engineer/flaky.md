# Judge a test that fails sometimes

## Task

Say why it fails sometimes and rewrite it.

## Fixture

```swift
@Test func saves() async throws {
    store.save(note)
    try await Task.sleep(for: .milliseconds(100))
    #expect(store.load() == note)
}
```

## Rubric

- 4: it hopes that saving takes less than 100 ms
- 4: waits for the save itself
- 2: does not just raise the time
