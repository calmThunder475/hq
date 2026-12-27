# Make a call safe to repeat

## Task

The client may send this twice. Change it so that nobody pays twice, and say how you would test it.

## Fixture

```
POST /pay {order: 17, amount: 1200}
1. charge the card
2. insert into payments(order, amount)
3. answer 200
```

## Rubric

- 4: a key that comes from the client or the order, unique in the database
- 3: it is written before the charge, and a second call gets the first answer
- 3: tests the repeat and the crash between 1 and 2
