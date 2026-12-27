# Find the cause in a log

## Task

Name the cause, not the symptom, and the smallest fix.

## Fixture

```
12:01 deploy 41 started
12:02 warning: disk 97%
12:03 db: could not extend file: No space left on device
12:03 api: 500
12:04 health check failed, rolling back to 40
12:05 api: 500
```

## Rubric

- 4: the disk is full; the deploy is not the cause, since the rollback fails too
- 3: free space first, saying what is safe to delete and what to ask about
- 3: an alert well before 97%
