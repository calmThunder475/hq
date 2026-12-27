"""Spike: classify every Bash command a gstack phase issued against the plan's hook rules
(docs/designs/hq.md, "How the hook decides Bash"). usage: python3 -I classify_bash.py <bash.log>"""
import collections, os, re, shlex, sys

GSTACK_BIN = os.path.expanduser("~/.claude/skills/gstack/bin/")
READ_ONLY = {"ls", "cat", "rg", "grep", "find", "wc", "head", "tail", "echo", "printf", "pwd", "test", "[", "true"}
GIT_OK = {"status", "diff", "add", "commit", "log", "show", "rev-parse", "branch", "symbolic-ref", "remote"}

def classify(cmd):
    if re.search(r"\$\(|`", cmd): return "inbox: command substitution"
    if re.search(r"\beval\b|\bsource\b|(^|[|;&])\s*\.\s", cmd): return "inbox: eval/source"
    if re.search(r"\|\s*(ba|z)?sh\b", cmd): return "inbox: pipe into shell"
    if re.search(r"\bsudo\b|git\s+push|--dangerously", cmd): return "deny"
    try:
        lex = shlex.shlex(cmd, posix=True, punctuation_chars=";&|")
        lex.whitespace_split = True
        words = list(lex)
    except ValueError:
        return "inbox: tokenizer failed"
    segs, cur = [], []
    for w in words:
        if w in {"&&", "||", ";", "|"}: segs.append(cur); cur = []
        else: cur.append(w)
    segs.append(cur)
    for seg in [s for s in segs if s]:
        while seg and re.match(r"^[A-Za-z_][A-Za-z0-9_]*=", seg[0]): seg = seg[1:]
        if not seg: continue
        exe = os.path.expanduser(seg[0])
        if exe.startswith(GSTACK_BIN): continue
        if os.path.basename(exe) in READ_ONLY: continue
        if exe == "git" and len(seg) > 1 and seg[1] in GIT_OK: continue
        return f"inbox: not matched ({os.path.basename(exe)})"
    return "auto-allow"

cmds = [c.strip() for c in open(sys.argv[1]).read().split("\n\0\n") if c.strip()]
counts = collections.Counter()
examples = {}
for c in cmds:
    k = classify(c); counts[k] += 1; examples.setdefault(k, c)
print(f"{len(cmds)} Bash commands")
for k, v in counts.most_common():
    print(f"  {v:3d}  {k}\n        e.g. {examples[k][:150]!r}")
