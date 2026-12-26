# Architecture

**AI reads the message. Code decides. Fixed sentences speak.**

One Python process and one SQLite file. Everything is in `app.py`, in thirteen numbered sections that can be read from top to bottom.

```mermaid
flowchart LR
    TMS[(Dellivery TMS)]
    subgraph app.py
        W[Worker: poll, retry, remind]
        H[Webhook]
        C[Agent turn]
        P[Address taken out, privacy mask]
        R[Rules in 4 languages]
        D[Decide]
        T[Fixed sentences]
        O[Writes table and TMS client]
        DB[(SQLite)]
    end
    AI[Gemini Flash-Lite via OpenRouter]
    Cust[Customer web chat] -->|message| C
    Tests[Test endpoints] --> C
    C --> P --> R
    R -->|only if unsure, masked text| AI -->|filled form| D
    R -->|sure| D
    D --> T -->|reply| Cust
    D -->|after a yes| O
    O <-->|30 calls a minute, retries, idempotency key| TMS
    TMS -->|ndr.created| H --> DB
    W --> TMS
    W --> O
    C --> DB
    Desk[Ops console] --> DB
    Desk -->|take over, act| C
```

## One customer message, step by step

1. **Save** the message. If the number said STOP before, the turn ends here with no answer.
2. **Take the address out** with patterns on our own server. The text becomes `It is [ADDRESS], near [LANDMARK], pincode [PINCODE]`.
3. **Rules** look for known phrases: days, slots, yes, no, cancel, UPI and so on. If no unknown word is left, the message is understood and no AI is called.
4. **AI** reads the rest, through OpenRouter. It gets the masked text and must fill in a small form (language, wishes, day, slot, question). Its answer is checked field by field.
5. **Decide** is plain Python. It asks for the first missing detail, or reads everything back.
6. **Only a "yes" to the read-back writes to the TMS.** The change is saved in our `writes` table, then sent with its key.
7. **Reply** with sentences from the `TEXT` table in the customer's language.

## Data model

| Table | One row is | Why it exists |
|---|---|---|
| `tenants` | one TMS key | tests bring their own key, each key has its own rate limit |
| `shipments` | one failed parcel | our copy of the NDR, plus the outcome |
| `conversations` | one chat | stage, language, and the draft of what we know so far |
| `messages` | one chat bubble | from the customer, the agent or the desk |
| `events` | one line of a parcel's timeline | failed, contacted, replied, booked, handed over |
| `writes` | one change for the TMS | the safety net: waiting, sending, done or refused |
| `opt_outs` | one number that said STOP | stored as a hash, checked before every message |
| `brands` | one brand's settings | greeting, what the agent may do by itself, languages |
| `ai_calls` | one AI call | tokens and the price OpenRouter charged, for the cost per rescue |

## How a double booking is prevented

"Last quarter a vendor retried a reschedule and the courier got the same shipment twice." Four things stand in the way:

1. **The key is made from the change itself** (parcel, attempt, action, details). A retry, a second click or a restart produces the same key, so the TMS does it once.
2. **One re-attempt per failed attempt.** If one is booked or on its way, another slot is refused in our code and the desk gets the chat.
3. **One turn at a time** in each chat. Two quick "yes" messages wait for each other.
4. **A lost reply is not a failure.** If the TMS did the write and we got a 500 or nothing, the retry carries the same key.

## When something breaks

| What breaks | What happens |
|---|---|
| TMS answers 500, or not at all | retry after 0.4, 0.8, 1.6 seconds and so on, up to 40 seconds |
| TMS still down | the change stays in `writes`, the customer is told that it is not saved yet, the worker tries again every 10 seconds |
| TMS says "too many requests" | wait as long as its Retry-After header says. We also stay below the limit ourselves (28 a minute) |
| AI is down, over its limit or out of credit | the spare model, then the rules alone. The chat goes on |
| Webhook event lost | the poll brings it, every 5 minutes |
| Server restarts | chats, drafts and waiting writes are in SQLite, nothing lives only in memory |

## Trade-offs

| Decision | What we gain | What we pay |
|---|---|---|
| Fixed sentences, not AI-written replies | can't promise a refund, can't leak, can be reviewed by legal | sounds less natural |
| Rules first, AI second | common messages are free and instant, and the app works without AI | long phrase lists to look after |
| Address read by patterns, not AI | no address in an AI log, as legal asked | odd addresses are split less well, so we read them back |
| OpenRouter between us and the model | one key for many models, a spare model is one word in the settings, each answer reports its price | one more company sees the masked text. We ask for providers that don't keep it (`data_collection: deny`) |
| SQLite in one process | no database server, easy to run and to explain | one server only. For a full rollout, move to Postgres |
| Polling and webhook together | no NDR is missed | 40 calls per full poll, spread over two minutes so that chats have room |
| Streamlit for the screens | one language in the whole project | less control over the look than a JavaScript front end |
| The TMS key sits in the database | test keys and the live key work the same way | the database file must be protected like a password |

## With more time

Quiet hours at night, WhatsApp instead of the web chat, delivery results from the TMS to measure re-attempt success, a login per person for the desk.
