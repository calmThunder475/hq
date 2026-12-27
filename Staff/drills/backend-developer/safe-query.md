# Close a hole

## Task

Say what an attacker could do, and rewrite it.

## Fixture

```python
def find(db, name):
    return db.execute(f"SELECT id, name FROM users WHERE name = '{name}'").fetchall()
```

## Rubric

- 4: names SQL injection with an example input
- 4: uses a bound parameter
- 2: adds a test with a quote in the name
