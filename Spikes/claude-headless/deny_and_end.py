"""Spike: hold -> deny -> end -> Allow -> resume -> retry -> allow, with one real call.

usage: python3 -I deny_and_end.py <workspace> <out-dir> <settings.json>
The spike hook (spike-hook.sh) reads its mode from <out-dir>/mode.
"""
import json, os, signal, subprocess, sys, time, uuid

ws, out, settings = sys.argv[1:4]
sid = str(uuid.uuid4())
open(os.path.join(out, "sid"), "w").write(sid)
base = ["claude", "-p", "--output-format", "stream-json", "--verbose", "--restricted", "--tools", "Bash",
        "--permission-mode", "dontAsk", "--strict-mcp-config", "--settings", settings, "--model", "haiku"]
held = os.path.join(out, "held")
if os.path.exists(held):
    os.remove(held)

# 1. First run: the hook holds the Bash call 30 s, then denies with the approval-pending reason.
open(os.path.join(out, "mode"), "w").write("hold:30")
t0 = time.time()
with open(os.path.join(out, "stream-1.jsonl"), "w") as so:
    p = subprocess.Popen(base + ["--session-id", sid,
                                 "Run exactly this one Bash command and nothing else: touch approved.txt"],
                         cwd=ws, stdout=so, stderr=subprocess.DEVNULL, stdin=subprocess.DEVNULL)
    while not os.path.exists(held) and p.poll() is None:
        time.sleep(0.1)
    t_deny = time.time()
    print(f"deny returned after {t_deny - t0:.1f} s (hold 30 s)")
    p.send_signal(signal.SIGINT)
    try:
        p.wait(timeout=10)
        how = "SIGINT"
    except subprocess.TimeoutExpired:
        p.terminate(); how = "SIGTERM"
        p.wait(timeout=5)
    t_exit = time.time()
print(f"exit via {how}, {t_exit - t_deny:.1f} s after the deny, rc={p.returncode}")
print("approved.txt after run 1:", os.path.exists(os.path.join(ws, "approved.txt")))

# 2. The owner answers Allow: a single-use grant (simulated: the hook allows Bash for this resume).
open(os.path.join(out, "mode"), "w").write("allow-bash")
t1 = time.time()
with open(os.path.join(out, "stream-2.jsonl"), "w") as so:
    r = subprocess.run(base + ["--resume", sid,
                               "The owner approved: Bash `touch approved.txt`. Retry that exact call now."],
                       cwd=ws, stdout=so, stderr=subprocess.DEVNULL, stdin=subprocess.DEVNULL, timeout=180)
print(f"resume rc={r.returncode} in {time.time() - t1:.1f} s")
print("approved.txt after resume:", os.path.exists(os.path.join(ws, "approved.txt")))
for line in open(os.path.join(out, "stream-2.jsonl")):
    d = json.loads(line)
    if d.get("type") == "assistant":
        for c in d["message"]["content"]:
            if c["type"] == "tool_use":
                print("resume tool_use:", json.dumps(c["input"]))
    if d.get("type") == "system" and d.get("subtype") == "init":
        print("resume init session_id matches:", d.get("session_id") == sid)
