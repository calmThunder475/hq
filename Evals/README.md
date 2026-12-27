# Evals

20 goals across code, research, writing and mixed work (`goals/*.json`), 5 of them in the smoke subset. They
check the CEO's plans and the role cards on the real Claude CLI, so they use subscription quota and run only on
demand:

```
scripts/eval --smoke                    # prints what it would use, runs nothing
scripts/eval --smoke --confirm-quota    # the 5 smoke goals
scripts/eval --full --confirm-quota     # all 20, when plan quality is the open question
```

`--compare` runs every goal twice, with the model router and with everything on Large, and passes when the router is
at most 5 points behind and uses at least 40% less (weighted by model size). It costs twice as much: about 76 agent
runs for `--smoke --compare`, about 384 for `--full --compare`. Without `--confirm-quota` it only prints that.

Each run uses a fresh HQ root under `~/HQ/scratch/evals/` in eval mode (no goal can use a folder of yours) and
writes `results/<date>-<id>/results.json` and `summary.md`. A goal passes when it reaches a Report with every task
done, every expected path present, and no stop for the owner. The scorer also records plan validity, whether the
size matched, review rounds, unchecked commands and usage.

Any change to the CEO's prompts or the role cards should be followed by the smoke eval before it's committed;
skip it when quota matters more.
