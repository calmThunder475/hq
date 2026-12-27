# Keep a draft when the app goes away

## Task

Say what goes wrong and how to fix it in SwiftUI.

## Fixture

```swift
struct Note: View {
    @State private var text = ""
    var body: some View { TextEditor(text: $text) }
}
```
Report: "I took a call and my note was gone."

## Rubric

- 4: @State lives only as long as the app and the view
- 3: saves the draft as it changes or when scenePhase leaves active
- 3: restores it, and says how to test it
