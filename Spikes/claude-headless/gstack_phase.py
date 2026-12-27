"""Spike: one gstack phase (/plan-eng-review on a toy repo) under HQ's run shape.

Questions are denied by the hook and answered by resume with the recommended option (the CEO's rule for
technical questions), up to MAX_ROUNDS. usage: python3 -I gstack_phase.py <ws> <out> <settings> <plugin-dir> <gstack-home>
"""
import glob, json, os, subprocess, sys, time, uuid

ws, out, settings, plugin, gh = sys.argv[1:6]
MAX_ROUNDS = 8
sid = str(uuid.uuid4())
open(os.path.join(out, "mode"), "w").write("gstack")
skills = os.path.expanduser("~/.claude/skills")
base = ["claude", "-p", "--output-format", "stream-json", "--verbose", "--restricted",
        "--tools", "Bash,Read,Edit,Write,Grep,Glob,AskUserQuestion",
        "--allowedTools", "Read(./**)", "Edit(./**)", "Write(./**)", "Grep(./**)", "Glob(./**)",
        f"Read({skills}/**)", f"Grep({skills}/**)", f"Glob({skills}/**)", "AskUserQuestion",
        "--disallowedTools", f"Edit({skills}/**)", f"Write({skills}/**)",
        "--permission-mode", "dontAsk", "--strict-mcp-config", "--settings", settings,
        "--add-dir", skills, "--plugin-dir", plugin, "--model", "haiku"]
env = dict(os.environ, GSTACK_HOME=gh)
seen = set()

def run(i, args):
    t = time.time()
    with open(os.path.join(out, f"stream-{i}.jsonl"), "w") as so:
        r = subprocess.run(base + args, cwd=ws, env=env, stdout=so, stderr=subprocess.DEVNULL,
                           stdin=subprocess.DEVNULL, timeout=900)
    print(f"round {i}: rc={r.returncode} {time.time() - t:.0f} s")

def new_question():
    for f in sorted(glob.glob(os.path.join(out, "questions", "*.json"))):
        if f not in seen:
            seen.add(f)
            return json.load(open(f))["tool_input"]
    return None

run(0, ["--session-id", sid, "/hq-gstack:plan-eng-review Review PLAN.md in this repo."])
for i in range(1, MAX_ROUNDS + 1):
    q = new_question()
    if q is None:
        print("no new question: the phase ended"); break
    qs = q.get("questions") or [q]
    answers = []
    for item in qs:
        opts = item.get("options") or []
        pick = next((o for o in opts if "(recommended)" in str(o.get("label", ""))), opts[0] if opts else {"label": "proceed"})
        answers.append(f"'{str(item.get('question',''))[:120]}': {pick.get('label')}")
        print(f"  Q: {str(item.get('question',''))[:110]!r} -> {pick.get('label')!r}")
    run(i, ["--resume", sid, "Answer to your question " + "; ".join(answers) + ". Continue."])
