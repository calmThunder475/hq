# Find the leak

## Task

Say why the result is too good and how to fix it.

## Fixture

A model predicts whether a customer will cancel, with 99% accuracy. Its inputs: months as customer, number of support calls, date of the last invoice, reason for leaving.

## Rubric

- 5: "reason for leaving" is known only after they left
- 3: the last invoice date may give it away too
- 2: takes the inputs as they were at the time of the prediction
