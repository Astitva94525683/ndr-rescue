# Architecture

**AI reads the message. Code decides. Fixed sentences speak.**

One Python process and one SQLite file. Everything is in `app.py`, in fourteen numbered sections that can be read from top to bottom.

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
   A **question** ("where is it from?", "what is today's date?") is answered from our data and changes nothing. What the TMS doesn't tell us, we say that we don't know. Then the open question comes again.
5. **Decide** is plain Python. It asks for the first missing detail, or reads everything back.
6. **Only a "yes" to the read-back writes to the TMS.** The change is saved in our `writes` table, then sent with its key.
7. **Reply** with sentences from the `TEXT` table in the customer's language.

## Before the delivery (section 11, sample data)

The pilot part starts when a delivery has failed. This part tries to save that trip.

```mermaid
flowchart TD
    M1[Day before: message] --> M2[3 hours before: reminder] --> C[1 hour before: call in the browser] --> D{30 minutes before: decide}
    M1 -->|yes| Go[Driver goes]
    M2 -->|yes| Go
    C -->|yes| Go
    M1 -->|another time| New[Customer picks a slot with room]
    D -->|no answer, or no and no new time| Sat{Saturday within 3 days, with room?}
    Sat -->|yes| Move[Move there and ask again]
    Sat -->|no| Late[Latest allowed day with room]
    D -->|already Saturday| Eve[Move to the evening]
    D -->|last slot, or moved twice| Go
    Go -->|fails anyway| Pilot[The after-failure chat takes over]
```

- **It reuses the chat engine.** Reading the message, the read-back and the four languages are the same code. Only what happens after the "yes" is different: our own `visits` table changes, not the TMS.
- **Saturday, not Sunday.** The client brief allows today to 3 days ahead and no Sundays. From Monday or Tuesday, no Saturday is in reach, so the parcel goes to the latest allowed day.
- **A limit per slot** (`SLOT_LIMIT`, 20 per city, day and slot). When Saturday morning is full, the next free slot is used. When everything is full, the driver goes as planned.
- **No endless moving.** After two moves without an answer the driver goes. If we could not try three times, for example because the server was down, nothing is moved.
- **An answer is not silence.** Somebody who writes "who is this?" is reachable, so the driver goes.
- **The driver's hours are an assumption:** 10 AM, 2 PM and 6 PM.

### The call

```mermaid
sequenceDiagram
    participant C as Customer
    participant B as Browser page /call
    participant A as app.py
    A->>B: page rings
    C->>B: Answer
    B->>A: answer
    A->>B: "Your parcel comes on Tuesday, morning. Will you be there?"
    B->>C: speaks
    C->>B: "Not today, Wednesday evening"
    B->>A: the recording
    Note over A: hear(): AI service writes it down
    A->>B: the text
    B->>A: said + the text
    Note over A: call_turn() uses customer_says(),<br/>the same code as the chat
    A->>B: "Wednesday 30 Dec, evening. Is this correct?"
    C->>B: "Yes"
    B->>A: said + "yes"
    A->>B: "Thank you" and the call ends
```

- **Voice is only ears and mouth.** `hear()` turns the recording into text, `make_voice()` turns our sentence into sound, both through OpenRouter. What to say and what to book is decided by the same code as in the chat, with the same slot limit and the same "yes" before anything changes.
- **Two ways for each.** The first version used only the browser's built-in speech. On a real laptop it could not reach its speech service and had no Hindi voice (FIX-05). Now our app does it, and the browser's own speech is the spare: no key, no credit or a failed request switches to it, and the page says why. Typing always works.
- **It follows the customer** (FIX-08). `hear()` isn't told a language, so Hindi after an English start is understood. `language_of_call()` switches when a message is in another script, or has two or more words and one that belongs only to another language. "Yes", "ok" or "Monday evening" fit everywhere and don't switch.
- **Nobody can make it say something else or use up the credit.** The voice address speaks only our own last sentence, listening works only while a call is on, each chat has at most 60 voice requests, and all AI and voice requests together stop at `AI_DAILY_USD` a day. After that the rules and the browser's own voice go on alone.
- **It cannot say more than our fixed sentences.** A voice bot where the AI speaks freely could promise a discount. This one can't.
- **Private details stay out.** Another service hears the customer, and a voice can't be masked. So `aloud()` never lets a name, an address or the tracking number be spoken, the recording goes only to providers that don't collect it, we don't store it, and a new address goes through the chat.
- **Speech is messy.** Speech services write "मंडे इवनिंग" for "Monday evening" and "5 p.m." with dots, so the word lists know these spellings (FIX-03).

**Alternatives:** Bolna can ring a real Indian phone and call our own functions, but its trial rings only verified numbers, and customers' numbers would go to a third party. That is the next step when Dellivery wants real calls. Twilio's trial can only start calls with its own templates.

**Why it doesn't touch booked re-attempts:** the TMS has a call to book a re-attempt, but none to move or cancel one. We tried a second booking on the practice TMS: it takes it and keeps both in the timeline. The docs don't say what the courier then does, and the client warned of penalties, so the desk moves a booked one.

## Data model

| Table | One row is | Why it exists |
|---|---|---|
| `tenants` | one TMS key | tests bring their own key, each key has its own rate limit |
| `shipments` | one failed parcel | our copy of the NDR, plus the outcome |
| `conversations` | one chat | stage, language, and the draft of what we know so far |
| `visits` | one planned first delivery (sample data) | day, slot, how often we tried, how often it was moved |
| `messages` | one chat bubble | from the customer, the agent, the desk or the call |
| `events` | one line of a parcel's timeline | failed, contacted, replied, booked, handed over |
| `writes` | one change for the TMS | the safety net: waiting, sending, done or refused |
| `opt_outs` | one person who said STOP | a hash of company and number, checked before every message. Parcels from `/v1/sandbox/ndr` all carry one number, so there it counts for the parcel (FIX-11) |
| `brands` | one brand's settings | greeting, what the agent may do by itself, languages |
| `ai_calls` | one AI call | tokens and the price OpenRouter charged, for the cost per rescue. Also each voice request of a call |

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
| TMS says "too many requests" | wait as long as its Retry-After header says. We also stay below the limit ourselves (28 a minute). Waiting for our turn doesn't count towards the 40 seconds (FIX-12) |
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
| Streamlit for the screens | one language in the whole project | less control over the look than a JavaScript front end. Chat bubbles, timeline and bars are our own small HTML, and every customer word in it goes through `safe()` |
| The TMS key sits in the database | test keys and the live key work the same way | the database file must be protected like a password |

## Phase two

- **Real planned deliveries.** Section 11 needs a list of tomorrow's deliveries and a way to move one, both from the TMS team.
- **Delivery score.** A score per customer from past deliveries. With a good score the driver goes even without an answer, with a bad one the slot is moved. The pilot data has no history per customer, so it can't be built honestly yet. It must not punish somebody for a courier's mistake.
- **Nearby stops.** A silent customer is still visited if a confirmed stop is 500 m to 1 km away. This needs the drivers' routes and the position of each address.

## With more time

Quiet hours at night, WhatsApp instead of the web chat, delivery results from the TMS to measure re-attempt success, a login per person for the desk.
