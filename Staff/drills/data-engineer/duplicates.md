# Remove duplicates without losing data

## Task

Write the query or the steps, and say which row you keep and why.

## Fixture

customers(id, mail, name, updated_at). 1,204 mails are there twice, sometimes with a different name. orders.customer_id points at both.

## Rubric

- 4: moves the orders to the kept row before deleting
- 3: keeps the newest and says what happens to the other name
- 3: counts before and after, in one transaction, with a unique index at the end
