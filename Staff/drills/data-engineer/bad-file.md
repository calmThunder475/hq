# Load a file that lies

## Task

List the problems and the rule you would apply to each.

## Fixture

```
date,amount,shop
2026-03-01,12.50,A
01/03/2026,"12,50",A
2026-03-02,,B
2026-03-02,99999999,B
```

## Rubric

- 4: mixed dates, decimal comma, a missing and an impossible amount
- 3: bad rows are set aside and counted, never guessed or dropped in silence
- 3: asks about 01/03: January or March
