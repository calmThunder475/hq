# Design a small schema

## Task

Write the tables for this and the one constraint that prevents the worst mistake.

## Fixture

A library: books with several copies, members, loans. A copy can only be lent once at a time.

## Rubric

- 4: copies are apart from books, and loans point at copies
- 4: a unique index on open loans per copy
- 2: names and types are plain and consistent
