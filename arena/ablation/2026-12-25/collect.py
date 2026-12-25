#!/usr/bin/env python3
"""Copy each finished subagent transcript to its run as stream-json, for score.py (which is frozen).
Usage: collect.py ROOT WORKFLOW_DIR...   Adds one `result` event: turns = assistant messages, time = first to last stamp."""
import glob, json, re, sys
from datetime import datetime
ts = lambda s: datetime.fromisoformat(s.replace("Z", "+00:00"))
for d in sys.argv[2:]:
    done = {json.loads(l).get("agentId") for l in open(d + "/journal.jsonl") if '"result"' in l}
    for f in sorted(glob.glob(d + "/agent-*.jsonl")):
        aid = re.search(r"agent-(\w+)\.jsonl", f).group(1)
        ev = [json.loads(l) for l in open(f)]
        rid = next(m.group(1) for e in ev if e["type"] == "user" for m in [re.search(r"/srv/ab/runs/(\w{12})/instructions", json.dumps(e["message"]))] if m)
        if aid not in done:
            print("running ", rid, aid); continue
        msgs = [e for e in ev if e["type"] in ("assistant", "user")]
        mids = {e["message"].get("id"): e["message"].get("usage", {}) for e in msgs if e["type"] == "assistant"}
        secs = (ts(msgs[-1]["timestamp"]) - ts(msgs[0]["timestamp"])).total_seconds()
        with open("%s/runs/%s/transcript.jsonl" % (sys.argv[1], rid), "w") as o:
            for e in msgs:
                o.write(json.dumps({"type": e["type"], "message": e["message"]}) + "\n")
            o.write(json.dumps({"type": "result", "subtype": "success", "num_turns": len(mids), "duration_ms": secs * 1000,
                                "usage": {"output_tokens": sum(u.get("output_tokens", 0) for u in mids.values())}}) + "\n")
        print("copied  ", rid, aid, "turns", len(mids), "secs", int(secs))
