"""Spike: a real gstack question through HQ's question path in -p mode.

-p mode removes AskUserQuestion, so gstack asks in prose and ends the turn. HQ's appended system prompt asks for
a fenced `hq-question` JSON block at the end of such a turn; HQ parses it into a question record and answers by
--resume. usage: python3 -I question_path.py <ws> <out> <settings> <plugin-dir> <gstack-home>"""
import json, os, re, subprocess, sys, uuid

ws, out, settings, plugin, gh = sys.argv[1:6]
skills = os.path.expanduser("~/.claude/skills")
HQ_PROMPT = ("You are an employee in HQ. You cannot ask the owner directly. When you need a decision from the owner, "
             "first write your question as usual, then end your turn with exactly one fenced block:\n"
             "```hq-question\n{\"question\": \"...\", \"options\": [{\"label\": \"...\", \"detail\": \"...\"}], "
             "\"recommended\": \"<label>\", \"kind\": \"taste|scope|naming|technical\"}\n```\n"
             "Then stop. The answer arrives in the next message.")
base = ["claude", "-p", "--output-format", "stream-json", "--verbose", "--restricted",
        "--tools", "Bash,Read,Grep,Glob", "--allowedTools", "Read(./**)", f"Read({skills}/**)",
        "--permission-mode", "dontAsk", "--strict-mcp-config", "--settings", settings,
        "--add-dir", skills, "--plugin-dir", plugin, "--model", "haiku", "--append-system-prompt", HQ_PROMPT]
env = dict(os.environ, GSTACK_HOME=gh)
sid = str(uuid.uuid4())

def run(name, args):
    path = os.path.join(out, name)
    with open(path, "w") as so:
        subprocess.run(base + args, cwd=ws, env=env, stdout=so, stderr=subprocess.DEVNULL,
                       stdin=subprocess.DEVNULL, timeout=900)
    for line in open(path):
        d = json.loads(line)
        if d.get("type") == "result":
            return d.get("result") or ""
    return ""

final = run("q-stream-1.jsonl", ["--session-id", sid, "/hq-gstack:office-hours I want to build wc-lite from PLAN.md."])
m = re.search(r"```hq-question\s*(\{.*?\})\s*```", final, re.S)
if not m:
    print("NO hq-question block; tail:", final[-600:]); sys.exit(1)
q = json.loads(m.group(1))
json.dump(q, open(os.path.join(out, "question.json"), "w"), indent=2)
print("QUESTION:", q["question"][:200])
print("OPTIONS:", [o["label"] for o in q["options"]], "RECOMMENDED:", q.get("recommended"), "KIND:", q.get("kind"))
answer = f"Answer to your question '{q['question'][:150]}': {q.get('recommended')} (the owner chose the recommended option). Continue."
final2 = run("q-stream-2.jsonl", ["--resume", sid, answer])
print("AFTER ANSWER:", final2[:900])
