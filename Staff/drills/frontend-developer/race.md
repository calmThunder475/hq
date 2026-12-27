# Fix a race in a search box

## Task

Explain the bug in two sentences and fix it.

## Fixture

```js
input.oninput = async () => {
  const r = await fetch("/s?q=" + input.value)
  list.innerHTML = await r.text()
}
```
Report: "Sometimes I see results for what I typed before."

## Rubric

- 4: an older answer can arrive after a newer one
- 4: aborts or ignores the older request, and encodes the query
- 2: mentions waiting for a pause in typing, or says why not
