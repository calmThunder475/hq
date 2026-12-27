# Find the bug in a date range

## Task

Find the bug, fix it, and write the test that would have caught it.

## Fixture

```sql
SELECT * FROM orders WHERE created_at >= '2026-03-01' AND created_at <= '2026-03-31'
```
created_at holds date and time. The March report is always a little too low.

## Rubric

- 4: orders after midnight on the 31st are left out
- 3: uses < '2026-04-01'
- 3: the test has an order late on the 31st and one on April 1
