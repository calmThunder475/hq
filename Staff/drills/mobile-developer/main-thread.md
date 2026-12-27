# Fix a list that stutters

## Task

Name the cause and rewrite the row.

## Fixture

```swift
struct Row: View {
    let file: URL
    var body: some View {
        Image(uiImage: UIImage(data: try! Data(contentsOf: file))!)
    }
}
```

## Rubric

- 4: reads and decodes full images on the main thread at every draw
- 3: loads in the background at the size shown
- 3: no crash when a file is missing, with a placeholder
