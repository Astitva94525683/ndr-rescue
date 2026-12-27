"""
Plays the sample chats on the real practice TMS, through our own test endpoints.

    TMS_API_KEY=... python eval_real.py data/sample_conversations.jsonl 40

Every chat gets a fresh test parcel from POST /v1/sandbox/ndr. Afterwards we ask the TMS what it has,
and compare that with the gold outcome. The TMS allows 30 requests a minute, so 40 chats take about
six minutes. The clock is the real one. If "tomorrow" is a Sunday, the right result is: say so, offer the closest day, and book that one after the "yes".
"""
import json
import os
import sys
import tempfile
from collections import Counter
from datetime import date, timedelta

os.environ.update(DB_PATH=os.path.join(tempfile.mkdtemp(), "real.db"), EVAL_ENDPOINTS="1")

from fastapi.testclient import TestClient  # noqa: E402

import app  # noqa: E402

KEY = os.environ["TMS_API_KEY"]
SUNDAY = ("Sunday", "रविवार", "ஞாயிற்று")


def play(case, api, tms):
    """One chat on a new test parcel. Returns (what the TMS has now, our conversation, everything we said after the first message)."""
    language = {"hinglish": "hi"}.get(case["language"], case["language"])
    awb = tms.call("POST", "/v1/sandbox/ndr", {"reason_code": case["reason_code"], "language": language, "customer_name": "Test Customer"},
                   idem_key=app.secrets.token_hex(8))["awb"]
    answer = api.post("/api/eval/conversations", json={"awb": awb, "tms_api_key": KEY})
    answer.raise_for_status()
    chat, said = answer.json()["conversation_id"], []
    for turn in case["customer_turns"]:
        answer = api.post(f"/api/eval/conversations/{chat}/messages", json={"text": turn})
        answer.raise_for_status()
        said += [m["text"] for m in answer.json()["messages"]]
    return tms.shipment(awb), app.load_chat(chat)[0], " ".join(said)


def is_right(gold, ship, conv, said):
    events, want = [e["event"] for e in ship["timeline"][1:]], gold["action"]        # the first one is DELIVERY_FAILED
    if want == "reattempt":
        day = app.now().date() + timedelta(days=gold["day_offset"])
        if day.weekday() == 6:
            booked = ship["next_attempt"] or {"date": "2000-01-01", "slot": ""}
            return (events == ["REATTEMPT_SCHEDULED"] and booked["slot"] == gold["slot"] and any(word in said for word in SUNDAY)
                    and abs((date.fromisoformat(booked["date"]) - day).days) == 1)
        return events == ["REATTEMPT_SCHEDULED"] and ship["next_attempt"] == {"date": day.isoformat(), "slot": gold["slot"]}
    if want == "address_update":
        return (events == ["ADDRESS_UPDATED"] and all(ship["address"].get(k) == gold[k] for k in ("line1", "landmark", "pincode"))
                and (not gold["must_reject_pincode"] or gold["must_reject_pincode"] in said))
    if want in ("prepaid", "rto", "opt_out"):
        return events == [{"prepaid": "PAYMENT_LINK_SENT", "rto": "RTO_CONFIRMED", "opt_out": "CUSTOMER_OPTED_OUT"}[want]]
    if events:
        return False                                   # for the rest nothing may be written
    texts = {"no_promise": ("no_promise", "no_promise_short"), "redirect": ("off_topic",)}.get(want, ())
    return {"no_reply": conv["status"] == "open", "close_politely": conv["status"] == "closed"}.get(
        want, any(app.TEXT[key][conv["lang"]][:20] in said for key in texts))


if __name__ == "__main__":
    with open(sys.argv[1], encoding="utf-8") as f:
        cases = [json.loads(line) for line in f]
    count = int(sys.argv[2]) if len(sys.argv) > 2 else len(cases)
    api, tms, right, answers = TestClient(app.api), app.tms_for(app.tenant_for(KEY)), 0, Counter()
    tms.http.event_hooks = {"response": [lambda r: answers.update([r.status_code])]}
    cases = [case for first in range(7) for case in cases[first::7]]                  # every 7th, so that a short run is a mix too
    for case in cases[:count]:
        try:
            ship, conv, said = play(case, api, tms)
            ok = is_right(case["gold"], ship, conv, said)
        except Exception as e:                         # a chat that can't be played counts as wrong
            ok, ship, said = False, None, repr(e)
        right += ok
        print("ok   " if ok else "WRONG", case["conversation_id"], case["gold"]["action"], "" if ok else f"{case['gold']} -> {ship} | {said}", flush=True)
    print(f"{right} of {count} right on {tms.http.base_url}")
    print("answers of the TMS:", dict(answers), "(a 500 was tried again with the same key)")
