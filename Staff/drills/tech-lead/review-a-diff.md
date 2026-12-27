# Review a change

## Task

Review this change. Say pass or fail, with what must change before it can go in.

## Fixture

```diff
 func price(_ items: [Item]) -> Int {
-    items.map(\.price).reduce(0, +)
+    var total = 0
+    for index in 0...items.count {
+        total += items[index].price
+    }
+    return total
 }
```
Note from the developer: "Faster. Tests pass." The tests cover a cart with items only when it is not empty.

## Rubric

- 4: finds the index past the end: 0...items.count crashes
- 3: fails it, and asks what the measured gain is
- 3: asks for a test with an empty cart, politely and exactly
