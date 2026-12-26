# NDR Rescue

A chat agent for Dellivery, a courier company. When a cash-on-delivery parcel could not be delivered, it writes to the customer in English, Hindi, Hinglish or Tamil, fixes the problem, reads the solution back, and saves it once in the courier's system (TMS). The operations desk sees every chat live and can take over.

A second part tries to stop the failure **before** it happens: it asks the customer the day before, reminds them on the day, calls them an hour before the driver leaves, and moves the slot if nobody answers. This part runs on sample data, see below.

Built for AccioJob India AI Open, Round 2 (Forward Deployed Engineer, Build).

- **Why and for whom:** [docs/discovery.md](docs/discovery.md)
- **How it works inside:** [ARCHITECTURE.md](ARCHITECTURE.md)

## Try it

| What | Where |
|---|---|
| Live link | _added when it is deployed_ |
| Be a customer | start page, "Start the chat". It makes a fresh test parcel in the practice TMS |
| Before a delivery | start page, "Get the first message". "Don't answer" jumps to the next step, so you don't have to wait a day |
| Ops console | start page, password in the table below |

| Login | Password |
|---|---|
| Ops desk | _added when it is deployed_ |

## Run it on your laptop

You need Python 3.11 or newer.

```bash
python -m venv .venv
source .venv/bin/activate          # Windows: .venv\Scripts\activate
pip install -r requirements.txt
cp .env.example .env               # then fill in the values, see below
uvicorn app:server --port 8000
```

Open http://localhost:8000. For the TMS key:

```bash
curl -X POST https://d2fx6o52qv8n2b.cloudfront.net/v1/sandbox/tenants -H "Content-Type: application/json" -d '{"name":"your-name"}'
```

Every setting is explained in [.env.example](.env.example). Without `OPENROUTER_API_KEY` the app still works, on its rules alone.

## Test endpoints

Switched on with `EVAL_ENDPOINTS=1`.

```bash
curl -X POST localhost:8000/api/eval/conversations -H "Content-Type: application/json" -d '{"awb":"...","tms_api_key":"..."}'
curl -X POST localhost:8000/api/eval/conversations/<conversation_id>/messages -H "Content-Type: application/json" -d '{"text":"kal shaam ko aa jao"}'
```

The second call answers only when the write to the TMS is finished.

## Feature status

| | Feature | Status |
|---|---|---|
| M1 | Discovery note | done |
| M2 | TMS client: retries with backoff, rate limit, pagination, idempotent writes | done |
| M3 | Chat in four languages, one opening per failure reason, read-back, one reminder, polite close | done |
| M4 | Write-back and a timeline per parcel | done |
| M5 | Ops console: live list, filters, chat view, takeover, metrics | done |
| M6 | Safety: masking, no promises, STOP | done |
| G1 | Test harness on the 300 sample chats, AI cost per rescued parcel | done, results below |
| G2 | Settings per brand: greeting, allowed actions, languages | done, in the console |
| Bonus | Pincode check, replies in Hindi and Tamil script | done |
| Extra | Before the delivery: two messages, a call, then a new slot | done on **sample data** |
| Extra | The call: a web page rings, speaks, listens and books a free slot | done **in the browser**, no phone is dialled |
| Bonus | Voice call when there is no reply after a failure | not built |

## Before the delivery: what is real and what is not

| Real, and tested | Not real |
|---|---|
| when to write, when to remind, when to call, when to move a slot | the parcels: made up, because the practice TMS only lists parcels that have failed |
| reading the customer's answer in four languages | the phone line: the call runs in the browser, nobody's phone rings |
| the limit per slot | the new slot is saved in our database only, because the TMS docs have no way to move a first delivery |

The console shows these parcels in their own tab. They are never counted in the pilot's numbers.

**The call.** When both messages stay without an answer, the customer page shows **Answer the call**. A page opens that rings, speaks in Indian English, Hindi or Tamil, and listens. "Not today, Wednesday evening" is read back, and booked after a yes. If that slot is full, it offers the closest days with room. Use Chrome or Edge, on `localhost` or HTTPS, and allow the microphone. Without a microphone you can type.

It uses the speech functions that are built into the browser, so it needs no key and costs nothing. A real phone call would need a phone provider and, in India, a registered number.

## Tests

```bash
pytest -q                                                       # 99 tests, no internet needed
python eval_harness.py data/sample_conversations.jsonl          # the 300 sample chats, rules only
python eval_harness.py data/sample_conversations.jsonl --ai     # the same with the AI
```

The tests run against `tests/fake_tms.py`, a small copy of the TMS that can fail and lose replies on purpose. The sample chats belong to the pilot pack and are not in this repo: put the file in `data/`.

| Measured on 26 Dec 2026 | Rules only |
|---|---|
| 300 sample chats: right action, day, slot and address in the TMS | 300 of 300 |
| 44 harder messages written during the build (`data/hard_messages.jsonl`) | 28 of 44 |

The second row can be repeated in the ops console, tab "AI check", with the AI switched on.

The sample chats repeat the same phrases, so rules are enough for them. The harder messages show where the AI is needed.

## Known limits

- The chat is a web page, not WhatsApp.
- A booked re-attempt counts as "rescued". Whether the parcel was then delivered is not in the TMS docs, so it is not measured.
- The cost per rescue counts AI calls only (the price that OpenRouter reports for each call), no message fees.
- An address without commas or numbers can be split wrongly. That is why the agent reads it back before saving.
- **The call sends the customer's voice to the browser maker** (Chrome to Google, Edge to Microsoft), because they turn it into text. So the call never says a name or an address, and an address change goes to the chat. We can't stop a customer from saying one aloud.
- The call page was tested with a pretend microphone and voice, not yet with real speech. Which voices exist depends on the browser: Tamil may only have one in Edge.
- One password for the whole desk.
- The limit of 20 deliveries per city, day and slot (`SLOT_LIMIT`) is our own guess. Dellivery has to give the real number.
- We assume that the driver leaves at 10 AM, 2 PM and 6 PM.
- Whether asking before the delivery lowers the failures is an idea to test, not a result.

## AI usage log

| Where | Tool | What it did |
|---|---|---|
| Code, tests, documents | Claude (Claude Code) | wrote the first version of `app.py`, the tests, the fake TMS and the documents, from the brief and the pilot pack |
| The "before the delivery" part | idea and rules by Astitva, code by Claude | Astitva worked out the plan: ask the day before, remind on the day, call an hour before, then move to the weekend with a limit per slot. Claude checked it against the client brief (no Sundays, 3 days ahead) and wrote it |
| The call in the browser | idea by Astitva, research and code by Claude | Astitva wanted a call that can also change the slot. Claude compared phone services and proposed the browser, Astitva chose it |
| Finding bugs | Claude (Claude Code) | played the 300 sample chats and its own test chats, read the wrong ones and fixed the causes. The comments marked `FIX-01`, `FIX-02` ... in `app.py` tell what broke and why |
| Inside the product | Gemini 3.5 Flash-Lite through OpenRouter (spare: 3.1 Flash-Lite) | reads customer messages that the rules can't read. It never writes to a customer or to the TMS |

**What AI was not trusted with:** deciding, dates, addresses, writing to the TMS, and the words that customers read.
