# Check a page against the code

## Task

List every place where the page is wrong.

## Fixture

Page: "Run `sync --all` to copy everything. It asks before deleting. The default folder is ~/Sync."
Code:
```
usage: sync [--everything] [--yes]
DEFAULT = "~/Documents/Sync"
if not args.yes: confirm("Delete?")
```

## Rubric

- 3: --all is --everything
- 3: the folder is ~/Documents/Sync
- 4: asking first is right, except with --yes, which the page should mention
