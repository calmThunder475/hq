# Schemas

## plan.schema.json

The CEO's plan for one goal. `HQModel.PlanValidator` is authoritative; this schema mirrors its structural rules
and the corpus test (`Tests/Fixtures/plans/corpus.json`) checks that both report the same JSON paths for
structural problems. The CEO prompt includes the schema and `plan.example.json`.

Annotated example (`plan.example.json`), an M goal with no UI:

- `size` — `M`, so every phase must appear except Design (because `ui` is `false`).
- `t1` think — the Product manager runs `office-hours`; done when the design doc file exists.
- `t2` plan — the Tech lead runs `plan-eng-review`; a reviewer check is a valid `done_when`.
- `t3`, `t4` build — both depend on `t2`. Their `touches` don't overlap (`Sources/Export/**` and `README.md`),
  so they can run at the same time.
- `t5` review — empty `touches` means "unknown", which serialises it against other tasks; here it already runs
  after `t3` and `t4`, so nothing changes.
- `t6` test, `t7` ship (never pushes), `t8` reflect.

Errors come back to the CEO as one line each: `<json path>: <bad value>: <rule>; <valid example>`, for example
`tasks[3].depends_on[0]: "t9": unknown task; valid ids: t1, t2, t3`.
