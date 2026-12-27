import json, sys, os
out = sys.argv[1]
SID = "{{session_id}}"

def hook_started(): return {"type": "system", "subtype": "hook_started", "hook_name": "SessionStart:startup", "hook_event": "SessionStart", "session_id": SID}
def hook_response(): return {"type": "system", "subtype": "hook_response", "hook_name": "SessionStart:startup", "hook_event": "SessionStart", "exit_code": 0, "outcome": "success", "stdout": "{}\n", "stderr": "", "session_id": SID}
def init(tools): return {"type": "system", "subtype": "init", "cwd": "{{cwd}}", "session_id": SID, "tools": tools, "mcp_servers": [], "model": "claude-sonnet-5-5", "permissionMode": "dontAsk", "sandbox_enabled": True}
def thinking(): return {"type": "system", "subtype": "thinking_tokens", "session_id": SID}
def text(t): return {"type": "assistant", "message": {"role": "assistant", "content": [{"type": "text", "text": t}]}, "session_id": SID}
def tool(i, name, inp): return {"type": "assistant", "message": {"role": "assistant", "content": [{"type": "tool_use", "id": i, "name": name, "input": inp}]}, "session_id": SID}
def tool_result(i, content, err=False): return {"type": "user", "message": {"role": "user", "content": [{"type": "tool_result", "tool_use_id": i, "content": content, "is_error": err}]}, "session_id": SID}
def rate(status="allowed", resets=1800018000): return {"type": "rate_limit_event", "rate_limit_info": {"status": status, "resetsAt": resets, "rateLimitType": "five_hour"}, "session_id": SID}
def result(t, sub="success", err=False, turns=3, usage=(1200, 300, 4000, 20000)):
    r = {"type": "result", "subtype": sub, "is_error": err, "num_turns": turns, "session_id": SID,
         "usage": {"input_tokens": usage[0], "output_tokens": usage[1], "cache_creation_input_tokens": usage[2], "cache_read_input_tokens": usage[3]}}
    if t is not None: r["result"] = t
    return r

def steps(*items):
    """items: (gap_ms, kind, value); at_ms accumulates."""
    at, out = 0, []
    for gap, kind, value in items:
        at += gap
        out.append({"at_ms": at, kind: value})
    return out

def opening(tools):
    return [(0, "event", hook_started()), (40, "event", hook_response()), (10, "event", init(tools)), (200, "event", thinking())]

WORK_TOOLS = ["Read", "Grep", "Glob", "Edit", "Write", "Bash"]
READ_TOOLS = ["Read", "Grep", "Glob"]

PLAN = {"size": "S", "ui": False, "tasks": [
    {"id": "t1", "role": "tech-lead", "title": "Lock the plan", "instructions": "Review the goal for architecture and tests.", "depends_on": [], "done_when": [{"review": "plan-eng-review finished with no open questions"}], "size": "S", "phase": "plan", "skill": "plan-eng-review", "touches": ["docs/plan.md"]},
    {"id": "t2", "role": "backend-developer", "title": "Build it", "instructions": "Make the change the goal asks for, with tests.", "depends_on": ["t1"], "done_when": [{"file": "work/t2.txt"}], "size": "S", "phase": "build", "touches": ["work/**"]},
    {"id": "t3", "role": "tech-lead", "title": "Review the goal diff", "instructions": "Review the whole goal branch.", "depends_on": ["t2"], "done_when": [{"review": "no open review comments"}], "size": "S", "phase": "review", "skill": "review", "touches": []},
    {"id": "t4", "role": "qa-engineer", "title": "Test the goal", "instructions": "Check every done_when and run the checks.", "depends_on": ["t3"], "done_when": [{"review": "QA passed"}], "size": "S", "phase": "test", "skill": "build-check", "touches": []},
    {"id": "t5", "role": "ceo", "title": "Ship to the goal branch", "instructions": "Prepare the goal branch and the Report; never push.", "depends_on": ["t4"], "done_when": [{"review": "Report written"}], "size": "S", "phase": "ship", "skill": "gstack-ship", "touches": []},
]}
plan_text = "Here's the plan.\n\n```json\n" + json.dumps(PLAN, indent=2) + "\n```"

def verdict(v, notes): return "```hq-verdict\n" + json.dumps({"verdict": v, "notes": notes}) + "\n```"

def plan_run():
    return {"match": {"purpose": "plan"}, "steps": steps(*opening(READ_TOOLS), (300, "event", text(plan_text)), (20, "event", rate()), (30, "event", result(plan_text, turns=1, usage=(900, 700, 3000, 10000))))}

def work_steps(file_text="done by {{task}}\n", note=""):
    summary = "Wrote work/{{task}}.txt and committed it." + note
    return steps(*opening(WORK_TOOLS),
        (300, "event", tool("toolu_w1", "Write", {"file_path": "{{cwd}}/work/{{task}}.txt", "content": file_text})),
        (100, "write", {"path": "work/{{task}}.txt", "text": file_text}),
        (20, "event", tool_result("toolu_w1", "File created successfully")),
        (20, "event", rate()),
        (200, "event", tool("toolu_w2", "Bash", {"command": "git add -A && git commit -m '{{task}}: done'"})),
        (50, "commit", "{{task}}: done"),
        (20, "event", tool_result("toolu_w2", "[hq/branch] {{task}}: done")),
        (200, "event", text(summary)),
        (30, "event", result(summary)))

def work_run(match=None, **kw): return {"match": match or {"purpose": "work"}, "steps": work_steps(**kw)}

def review_run(match=None, v="pass", notes="The diff does what the task asks and the tests cover it."):
    t = "Reviewed the branch.\n\n" + verdict(v, notes)
    return {"match": match or {"purpose": "review"}, "steps": steps(*opening(READ_TOOLS),
        (200, "event", tool("toolu_r1", "Read", {"file_path": "{{cwd}}/work/{{task}}.txt"})),
        (50, "event", tool_result("toolu_r1", "1\tdone by {{task}}")),
        (200, "event", text(t)), (30, "event", result(t, turns=2, usage=(700, 150, 2000, 9000))))}

def qa_run(match=None, v="pass", notes="Every done_when item passes."):
    t = "Checked the task.\n\n" + verdict(v, notes)
    return {"match": match or {"purpose": "qa"}, "steps": steps(*opening(WORK_TOOLS),
        (200, "event", tool("toolu_q1", "Bash", {"command": "test -f work/{{task}}.txt && cat work/{{task}}.txt"})),
        (80, "event", tool_result("toolu_q1", "done by {{task}}")),
        (200, "event", text(t)), (30, "event", result(t, turns=2, usage=(800, 160, 2000, 9000))))}

COMMON_DERIVED = ["run1-sandbox/stream.jsonl", "run8-gstack-phase/stream.jsonl"]

scenarios = {
  "happy": {"summary": "Plan, work, a passing review and QA on every task.", "derived_from": COMMON_DERIVED,
            "runs": [plan_run(), work_run(), review_run(), qa_run()]},
  "qa-fail-then-pass": {"summary": "QA fails the first try; the owner of the task fixes it; QA passes.", "derived_from": COMMON_DERIVED,
            "runs": [plan_run(),
                     work_run({"purpose": "work", "task": "t2", "attempt": 2}, file_text="fixed by {{task}}\n", note=" Fixed what QA found."),
                     work_run(), review_run(),
                     qa_run({"purpose": "qa", "task": "t2", "attempt": 1}, v="fail", notes="work/{{task}}.txt is missing the fix the goal asks for."),
                     qa_run()]},
}

# needs-approval: the first work run asks for a global install, which holds; the resumed run is allowed.
install = {"command": "npm install -g left-pad"}
approval_first = steps(*opening(WORK_TOOLS),
    (300, "event", tool("toolu_a1", "Bash", install)), (20, "event", rate()), (10, "decide", {"tool": "Bash", "input": install}))
approval_resume = [s for s in steps((0, "event", hook_started()), (40, "event", hook_response()), (10, "event", init(WORK_TOOLS)),
    (200, "event", tool("toolu_a2", "Bash", install)), (10, "decide", {"tool": "Bash", "input": install}),
    (400, "event", tool_result("toolu_a2", "added 1 package")))]
resume_tail = work_steps()
offset = approval_resume[-1]["at_ms"]
approval_resume += [dict(s, at_ms=s["at_ms"] + offset) for s in resume_tail if s.get("event", {}).get("subtype") not in ("hook_started", "hook_response", "init", "thinking_tokens")]
scenarios["needs-approval"] = {"summary": "A global install waits for the owner's Allow, then the resumed run finishes.",
    "derived_from": ["run6-deny-end-resume/stream-1.jsonl", "run6-deny-end-resume/stream-2.jsonl"] + COMMON_DERIVED,
    "runs": [plan_run(), {"match": {"purpose": "work", "task": "t2", "resume": False}, "steps": approval_first},
             {"match": {"purpose": "work", "task": "t2", "resume": True}, "steps": approval_resume},
             work_run(), review_run(), qa_run()]}

# question: the first build run ends with an hq-question block; the resumed run uses the answer.
question = {"question": "Should the output file use plain text or Markdown?", "options": [
    {"label": "A", "detail": "Plain text, one line."}, {"label": "B", "detail": "Markdown with a heading."}], "recommended": "A", "kind": "technical"}
qtext = "I need one decision before I write the file.\n\n```hq-question\n" + json.dumps(question, indent=2) + "\n```\n\nStatus: NEEDS_CONTEXT."
scenarios["question"] = {"summary": "The build task asks the owner a question, then resumes with the answer.",
    "derived_from": ["run10-question-path/q-stream-1.jsonl", "run10-question-path/q-stream-2.jsonl"] + COMMON_DERIVED,
    "runs": [plan_run(),
             {"match": {"purpose": "work", "task": "t2", "resume": False}, "steps": steps(*opening(WORK_TOOLS), (400, "event", text(qtext)), (20, "event", rate()), (30, "event", result(qtext, turns=1)))},
             work_run({"purpose": "work", "task": "t2", "resume": True}, file_text="done by {{task}} ({{note}})\n"),
             work_run(), review_run(), qa_run()]}

# rate-limit: the account is limited mid-run; the resumed run after the reset finishes.
limited = "Claude usage limit reached. Your limit resets later."
scenarios["rate-limit"] = {"summary": "The usage limit is hit during the build task; it sleeps and resumes after the reset.",
    "derived_from": ["run1-sandbox/stream.jsonl", "run6-deny-end-resume/stream-1.jsonl"] + COMMON_DERIVED,
    "runs": [plan_run(),
             {"match": {"purpose": "work", "task": "t2", "resume": False}, "steps": steps(*opening(WORK_TOOLS),
                (300, "event", rate("rejected", 1800018000)), (20, "event", result(limited, sub="error_during_execution", err=True, turns=1)))},
             work_run(), review_run(), qa_run()]}

# crash: the CLI dies with no result; the next attempt finishes.
scenarios["crash"] = {"summary": "The CLI exits with status 1 and no result during the build task; the retry finishes.",
    "derived_from": COMMON_DERIVED,
    "runs": [plan_run(),
             {"match": {"purpose": "work", "task": "t2", "attempt": 1, "resume": False}, "steps": steps(*opening(WORK_TOOLS),
                (300, "event", tool("toolu_c1", "Bash", {"command": "swift build"})), (500, "exit", 1))},
             work_run(), review_run(), qa_run()]}

# demo: the first-launch demo goal. The build task's install waits for the owner's Allow, QA fails its first
# check, the task's owner fixes it, QA passes, and the goal reaches a Report. No claude, no quota.
scenarios["demo"] = {"summary": "The demo goal: plan, work, an approval that really holds, QA fail then pass, Report.",
    "derived_from": ["run6-deny-end-resume/stream-1.jsonl", "run6-deny-end-resume/stream-2.jsonl"] + COMMON_DERIVED,
    "runs": [plan_run(),
             {"match": {"purpose": "work", "task": "t2", "attempt": 1, "resume": False}, "steps": approval_first},
             {"match": {"purpose": "work", "task": "t2", "attempt": 1, "resume": True}, "steps": approval_resume},
             work_run({"purpose": "work", "task": "t2", "attempt": 2}, file_text="fixed by {{task}}\n", note=" Fixed what QA found."),
             work_run(), review_run(),
             qa_run({"purpose": "qa", "task": "t2", "attempt": 1}, v="fail", notes="work/{{task}}.txt is missing the fix the goal asks for."),
             qa_run()]}

os.makedirs(out, exist_ok=True)
for name, body in scenarios.items():
    doc = {"name": name, "summary": body["summary"], "derived_from": body["derived_from"], "runs": body["runs"]}
    with open(os.path.join(out, name + ".json"), "w") as f:
        json.dump(doc, f, indent=2)
        f.write("\n")
print("wrote", sorted(scenarios))
