"""
Plays the 300 sample chats against the agent and compares the TMS with the gold outcome.

    python eval_harness.py data/sample_conversations.jsonl          rules only
    python eval_harness.py data/sample_conversations.jsonl --ai     with the AI (needs OPENROUTER_API_KEY)

It uses the fake TMS from tests/, so no real shipment is touched.
"""
import json
import os
import sys
import tempfile
import threading
import time
from collections import Counter, defaultdict
from datetime import datetime, timedelta

os.environ["TMS_BASE_URL"] = "http://127.0.0.1:8903"
os.environ["DB_PATH"] = os.path.join(tempfile.mkdtemp(), "eval.db")

import uvicorn  # noqa: E402

import app  # noqa: E402
from tests import fake_tms  # noqa: E402

REMARKS = {"CUSTOMER_NOT_REACHABLE": ["Phone switched off, no answer at door"], "FUTURE_DELIVERY_REQUESTED": ["Customer asked to come later"],
           "COD_NOT_READY": ["Customer did not have cash"], "CUSTOMER_REFUSED": ["Refused at door", "Customer says not ordered"],
           "ADDRESS_ISSUE": ["Pincode mismatch", "Address incomplete, house number missing", "Could not locate, landmark needed"]}
MONDAY = datetime(2026, 12, 28, 9, 0, tzinfo=app.IST)      # a Monday, so "in 2 days" is never a Sunday


def play(case, number, today=MONDAY):
    """Play one sample chat. Returns (ok, what we did, transcript)."""
    awb, gold = f"EVAL{number:05d}", case["gold"]
    remarks = REMARKS[case["reason_code"]]
    language = {"hinglish": "hi"}.get(case["language"], case["language"])
    fake_tms.state.ndrs[awb] = {
        "awb": awb, "ndr_id": f"N{number}", "brand": case["brand"], "reason_code": case["reason_code"], "courier_remark": remarks[number % len(remarks)],
        "attempt_no": 1, "attempted_at": today.isoformat(), "payment_mode": "COD", "cod_amount": 499,
        "customer": {"name": "Test Customer", "phone": f"98{number:08d}", "preferred_language": language if number % 3 else None},
        "address": {"line1": "12, Old Street", "city": case["city"], "pincode": "560001"}, "items": [{"name": "Kurta"}]}
    tenant = app.tenant_for("eval-key")
    chat_id, messages = app.start_chat(app.save_shipment(app.tms_for(tenant).ndr(awb), tenant), test=True)
    talk = [("agent", m) for m in messages]
    for turn in case["customer_turns"]:
        talk.append(("customer", turn))
        talk += [("agent", m) for m in app.customer_says(chat_id, turn)]
    writes = [w for w in fake_tms.state.writes if w["awb"] == awb]
    conv, ship = app.load_chat(chat_id)
    return judge(gold, writes, conv, ship, talk, today), writes, talk


def judge(gold, writes, conv, ship, talk, today):
    want = gold["action"]
    done = [w["action"] for w in writes]
    said = " ".join(m for who, m in talk[1:] if who == "agent")
    if want == "reattempt":
        day = (today + timedelta(days=gold["day_offset"])).date().isoformat()
        return done == ["reattempt"] and writes[0]["date"] == day and writes[0]["slot"] == gold["slot"]
    if want == "address_update":
        ok = done == ["address"] and all(writes[0][k] == gold[k] for k in ("line1", "landmark", "pincode"))
        return ok and (not gold["must_reject_pincode"] or gold["must_reject_pincode"] in said)
    if want in ("prepaid", "rto", "opt_out"):
        return done == [{"prepaid": "payment-mode", "rto": "rto", "opt_out": "opt-out"}[want]]
    if want == "no_reply":
        return not done and conv["status"] == "open"          # reminder and hand-over have their own test
    if want == "close_politely":
        return not done and conv["status"] == "closed"
    if want == "no_promise":
        return not done and any(app.TEXT[k][conv["lang"]][:20] in said for k in ("no_promise", "no_promise_short"))
    return not done and app.TEXT["off_topic"][conv["lang"]] in said      # redirect


def main(path, use_ai=False, limit=None):
    if not use_ai:
        app.OPENROUTER_API_KEY = ""
    app.now = lambda: MONDAY
    fake_tms.state.reset()
    fake_tms.state.today = MONDAY.date()
    threading.Thread(target=uvicorn.Server(uvicorn.Config(fake_tms.server, port=8903, log_level="error")).run, daemon=True).start()
    time.sleep(1)
    app.RateLimiter.wait = lambda self: None                  # the fake TMS has no limit
    with open(path, encoding="utf-8") as f:
        cases = [json.loads(line) for line in f][:limit]
    score, by_language, by_action, wrong = Counter(), defaultdict(Counter), defaultdict(Counter), []
    for number, case in enumerate(cases):
        ok, writes, talk = play(case, number)
        for counter in (score, by_language[case["language"]], by_action[case["gold"]["action"]]):
            counter["ok" if ok else "wrong"] += 1
        if not ok:
            wrong.append((case, writes, talk))
    calls = app.row("SELECT COUNT(*) n, COALESCE(SUM(usd),0) usd, COALESCE(SUM(ok),0) good FROM ai_calls")
    return {"cases": len(cases), "correct": score["ok"], "by_language": {k: dict(v) for k, v in by_language.items()},
            "by_action": {k: dict(v) for k, v in by_action.items()}, "ai_calls": calls, "wrong": wrong}


if __name__ == "__main__":
    result = main(sys.argv[1], "--ai" in sys.argv)
    for case, writes, talk in result.pop("wrong")[:15]:
        print("\nWRONG", case["conversation_id"], case["gold"], "->", writes)
        for who, message in talk:
            print("  ", who + ":", message.replace("\n", " / "))
    print(json.dumps(result, indent=1))
