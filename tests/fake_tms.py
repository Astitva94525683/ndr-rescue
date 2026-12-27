"""
A small copy of Dellivery's TMS for tests, on our own machine.
Its answers were compared with the practice TMS on 26 December. It can misbehave on purpose:
  fail_rate   answers 500 before doing anything
  lose_rate   does the write, then answers 500 (the "lost reply")
Without an Idempotency-Key a repeated write is done twice, like the real one.
"""
import random
from datetime import date, timedelta

from fastapi import FastAPI, Header, Request
from fastapi.responses import JSONResponse

server = FastAPI()


class State:
    def reset(self, fail_rate=0.0, lose_rate=0.0, seed=1):
        self.ndrs, self.writes, self.seen_keys, self.calls = {}, [], {}, []
        self.fail_rate, self.lose_rate, self.random = fail_rate, lose_rate, random.Random(seed)
        self.today, self.not_served, self.limit_hits = date.today(), {"999999"}, 0


state = State()
state.reset()


def error(status, code, message, headers=None):
    return JSONResponse({"error": {"code": code, "message": message}}, status, headers)


@server.middleware("http")
async def misbehave(request: Request, call_next):
    state.calls.append((request.method, request.url.path))
    if state.limit_hits > 0:
        state.limit_hits -= 1
        return error(429, "RATE_LIMITED", "Too many requests", {"Retry-After": "0"})
    if state.random.random() < state.fail_rate:
        return error(500, "INTERNAL", "Unexpected error")
    answer = await call_next(request)
    if request.method == "POST" and answer.status_code < 400 and state.random.random() < state.lose_rate:
        return error(500, "INTERNAL", "Unexpected error")
    return answer


@server.get("/v1/ndr")
def ndr(awb: str = "", page: int = 1, per_page: int = 50, status: str = "open"):
    found = [n for n in state.ndrs.values() if not awb or n["awb"] == awb]
    part = found[(page - 1) * per_page: page * per_page]
    return {"data": part, "page": page, "next_page": page + 1 if page * per_page < len(found) else None}


@server.get("/v1/shipments/{awb}")
def shipment(awb: str):
    return {"awb": awb, "timeline": [w for w in state.writes if w["awb"] == awb]}


@server.get("/v1/pincodes/{pincode}")
def pincode(pincode: str):
    valid = len(pincode) == 6
    return {"pincode": pincode, "valid": valid, "serviceable": valid and pincode not in state.not_served}


SANDBOX_PINS = {"Bengaluru": "560021", "Chennai": "600021", "Coimbatore": "641021", "Delhi": "110021", "Hyderabad": "500021", "Jaipur": "302021",
                "Lucknow": "226021", "Mumbai": "400021", "Patna": "800021", "Pune": "411021"}


@server.post("/v1/sandbox/ndr")
async def sandbox(request: Request):
    """Like the practice TMS on 27 December: every test parcel has the same order and street. A city that it doesn't know becomes Mumbai 400013."""
    body, awb = await request.json(), f"DLVS{len(state.ndrs):08X}"
    known = body.get("city") in SANDBOX_PINS
    state.ndrs[awb] = {
        "awb": awb, "ndr_id": "NDRS" + awb[4:], "brand": "Wakefit", "reason_code": body["reason_code"], "courier_remark": "Phone switched off, no answer at door", "attempt_no": 2,
        "attempted_at": f"{state.today}T02:00:00Z", "payment_mode": "COD", "cod_amount": 399,
        "customer": {"name": body["customer_name"], "phone": "9000000000", "preferred_language": body["language"]},
        "address": {"line1": "108, Civil Lines", "city": body["city"] if known else "Mumbai", "pincode": SANDBOX_PINS[body["city"]] if known else "400013"},
        "items": [{"sku": "SKU8413", "name": "Kurta", "qty": 1}]}
    return JSONResponse(state.ndrs[awb], 201)


@server.post("/v1/shipments/{awb}/{action}")
async def write(awb: str, action: str, request: Request, idempotency_key: str = Header(default="")):
    if awb not in state.ndrs:
        return error(404, "NOT_FOUND", "No such shipment")
    if idempotency_key and idempotency_key in state.seen_keys:
        return state.seen_keys[idempotency_key]
    body = await request.json()
    if action == "reattempt":
        day = date.fromisoformat(body["date"])
        if day.weekday() == 6:
            return error(422, "SUNDAY", "No deliveries on Sunday")
        if not state.today <= day <= state.today + timedelta(days=3):
            return error(422, "BAD_DATE", f"date must be between {state.today} and {state.today + timedelta(days=3)}")
    if action == "address" and body["pincode"] in state.not_served:
        return error(422, "NOT_SERVICEABLE", "We do not deliver to this pincode")
    state.writes.append({"awb": awb, "action": action, **body})
    state.seen_keys[idempotency_key] = {"ok": True}
    return {"ok": True}
