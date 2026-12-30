#!/usr/bin/env python3
"""Puts the result of evals/fresh-agent.sh together: summary.py OUT AGENT SECONDS"""
import hashlib
import json
import os
import re
import subprocess
import sys

out, agent, seconds = sys.argv[1], sys.argv[2], int(sys.argv[3])
PARTS = ["install", "damaged", "full", "elsewhere", "label", "upgrade"]


def lines(path):
    with open(path) as file:
        return [json.loads(line) for line in file if line.startswith("{")]


turns = lines(f"{out}/turns.jsonl")
asked = lines(f"{out}/owner.jsonl")
passed = {turn["name"].removesuffix("-again"): turn["passed"] for turn in turns}
stuck = []
for ask in asked:
    if ask["command"] and not ask["ran"]:
        stuck.append({"where": "the owner said no", "what": ask["command"]})
    elif ask["code"]:
        stuck.append({"where": "a command of the owner failed", "what": ask["command"]})
    if ask["agent_could"]:
        stuck.append({"where": "asked the owner for what an agent can do", "what": ask["command"]})
for turn in turns:
    path = f"{out}/{turn['name']}.jsonl"
    calls = {}
    for line in lines(path) if os.path.exists(path) else []:
        content = line.get("message", {}).get("content", []) if line["type"] in ("assistant", "user") else []
        for part in content if isinstance(content, list) else []:
            if part["type"] == "tool_use":
                calls[part["id"]] = part["input"].get("command") or f"{part['name']} {json.dumps(part['input'])[:200]}"
                if re.match(r"\s*sudo ", calls[part["id"]]):
                    stuck.append({"where": f"{turn['name']}: tried sudo itself", "what": calls[part["id"]]})
            elif part["type"] == "tool_result" and part.get("is_error"):
                said = part["content"] if isinstance(part["content"], str) else json.dumps(part["content"])
                stuck.append({"where": f"{turn['name']}: a step failed", "what": calls.get(part["tool_use_id"], ""), "answer": said[:500]})
with open("skills/tinctura-operator/SKILL.md", "rb") as file:
    skill = hashlib.sha256(file.read()).hexdigest()
print(json.dumps({
    "passed": all(passed.get(part, False) for part in PARTS),
    "parts": {part: passed.get(part, False) for part in PARTS},
    "agent": agent,
    "commit": subprocess.run(["git", "rev-parse", "HEAD"], capture_output=True, text=True, check=True).stdout.strip(),
    "skill_sha256": skill,
    "seconds": seconds,
    "cost_usd": turns[-1]["cost_so_far_usd"],
    "questions_to_the_owner": len(asked),
    "stuck": stuck,
    "turns": turns,
}, indent=2))
