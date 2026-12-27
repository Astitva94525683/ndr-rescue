# NDR Rescue

A chat agent for Dellivery, a courier company. When a cash-on-delivery parcel could not be delivered, it writes to the customer in English, Hindi, Hinglish or Tamil, fixes the problem, reads the solution back, and saves it once in the courier's system (TMS). The operations desk sees every chat live and can take over.

A second part tries to stop the failure **before** it happens: it asks the customer the day before, reminds them on the day, calls them an hour before the driver leaves, and moves the slot if nobody answers. This part runs on sample data, see below.

Built for AccioJob India AI Open, Round 2 (Forward Deployed Engineer, Build).

- **Why and for whom:** [docs/discovery.md](docs/discovery.md)
- **How it works inside:** [ARCHITECTURE.md](ARCHITECTURE.md)

## Try it

| What | Where |
|---|---|
| Live link | https://34-14-147-4.sslip.io |
| Log in | user name and password in the table below, once for everything |
| Choose a customer | start page, once for both parts. All 2,000 customers of the pilot list. Type a name, city, language, problem or brand to search |
| After a failed delivery | "Start the chat". It opens the chat for this customer's parcel, and the result is saved in the practice TMS |
| Before a delivery | "Get the first message", for the same customer. "Don't answer" jumps to the next step, so you don't have to wait a day |
| A later day | in any chat, ask for Saturday, "whenever it's free" or a Sunday |
| Ops console | start page, "Open the ops console". No second password |

| User name | Password |
|---|---|
| `demo` | _added on the day of the submission_ |

Each parcel has one chat, because a parcel may be booked only once. For a fresh start choose another customer. A customer's own chat and call links, the webhook and the addresses for the automated tests work without this login.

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
| Extra | A day that is further away than the TMS allows: we keep the slot and book it later | done, see below |
| M4 | Write-back and a timeline per parcel | done |
| M5 | Ops console: live list, filters, chat view, takeover, metrics | done |
| M6 | Safety: masking, no promises, STOP | done |
| G1 | Test harness on the 300 sample chats, AI cost per rescued parcel | done, results below |
| G2 | Settings per brand: greeting, allowed actions, languages | done, in the console |
| Bonus | Pincode check, replies in Hindi and Tamil script | done |
| Extra | Before the delivery: two messages, a call, then a new slot | done on **sample data** |
| Extra | The call: a web page rings, speaks, listens and books a free slot | done **in the browser**, no phone is dialled |
| Extra | The AI answers questions in its own words | built, **off** until the desk switches it on in the console ("AI check"), see below |
| Bonus | Voice call when there is no reply after a failure | done **in the browser**, it rings once, see [the call after a failure](#the-call-after-a-failure) |

## When the customer wants another day

The TMS takes a booking for today up to 3 days ahead, and never for a Sunday. The first version told the customer just that, and the customer was lost. Now the agent checks the wished day against the calendar and the limit per slot:

| The customer says | The agent |
|---|---|
| a day in the next 3 days, with room | reads it back and books it after a "yes" |
| a later day, up to 7 days ahead (`KEEP_DAYS`), with room | **keeps** the slot and says so: "It is not booked yet. I book it on Wednesday 30 Dec and confirm here." |
| "Saturday or Sunday" | takes the one that works |
| "whenever it's free" | offers the first free slot |
| a full slot, or a Sunday | says why, and offers the closest free slot |
| a day that is too far away | offers the last possible day, then a person of the desk |
| "no" to a day | doesn't offer that day again. Who names it later still gets it |
| "Monday is fine, but another time" | keeps the day and offers its other times |

**Why 7 days?** The client brief allows 3 days ahead. We hold a later slot for up to 7 days, so a customer who is away isn't lost, and book it once it's within the 3 days. We don't make it unlimited, because a parcel could then be postponed again and again and never be delivered. The 7 days count from the customer's first later slot, so moving it doesn't add more time.

On the morning when the TMS opens the day, the worker books the kept slot, once, and tells the customer. If the TMS is down it tries again, and after a day the desk gets it too. After a STOP the slot is released, because the TMS takes no booking for that parcel any more. In the console a kept slot is **not** counted as rescued.

The limit counts first deliveries, booked re-attempts and kept slots together, 20 per city, day and slot. The automated test chats (`/api/eval`) are the exception: for the 3 days that the TMS decides itself, our own limit doesn't turn them away, and they take no place away from others.

## Answers in the AI's own words (a switch)

Normally every reply is one of our fixed sentences. With the switch on, the AI may word the **answers to questions**: "will my mother be able to take it?", "which address are you coming to?". Everything else keeps its fixed sentence: read-backs, bookings, STOP, refunds, "I am not a person".

- **The code gives the facts.** The AI writes `[AMOUNT]`, `[DELIVERY]` or `[ADDRESS]`, and the code puts in the real value. It never gets an amount, a day, a name, a number or an address from us.
- **The code reads the text before the customer does.** A number, a day, a link, a promise, a booking that doesn't exist, "I will tell the driver", a yes or no, or a missing fact: then our fixed sentence goes out. The same happens if the AI needs more than 5 seconds (3 in a call).
- **What the code can't check** is a wrong sentence without any of these, for example a wrong tone. That is why it is a switch, and why the console has a button that tries 28 typical questions and shows both answers side by side.
- **Cost:** about 4 paise per answer (estimate from the price list: 700 tokens in, 80 out). It may use 60% of the daily AI limit, so reading messages goes on when it is used up.
- **The test endpoints always get the fixed sentences.** A test needs the same answer every time, and it would use up the AI limit of the live link.

## The call after a failure

A customer who doesn't answer gets one reminder after 30 minutes. 30 minutes later the desk gets the parcel, and at that moment the call rings once. The customer page then shows **Answer the call**.

- **Why at that moment.** On the kick-off call the desk said: "One reminder. Then it comes to my team. We don't spam." The bonus in the brief is a call when there is no reply. Both fit together this way: the team gets the parcel as early as before, and the call does what the desk would do next. There is no second call and no further message.
- **What it can do.** The same as the chat: say why we call, ask the open question, take a day and a time, read it back, and book after a clear yes. Then the parcel leaves the desk's list. Nobody answers, or nothing is settled: it stays with the desk.
- **When it doesn't ring.** After STOP, before 9 AM and after 8 PM, when the desk is on the chat already, for an address problem (an address must not be said aloud), and in the automated tests.
- **To see it quickly,** open a customer from the start page and press **Don't reply (jump to the next step)** twice. `CALL_NO_REPLY=0` switches it off.

It uses the same call page as the part below, so no phone rings.

## Before the delivery: what is real and what is not

| Real, and tested | Not real |
|---|---|
| when to write, when to remind, when to call, when to move a slot | the parcels: made up, because the practice TMS only lists parcels that have failed |
| reading the customer's answer in four languages | the phone line: the call runs in the browser, nobody's phone rings |
| the limit per slot | the new slot is saved in our database only, because the TMS docs have no way to move a first delivery |

The console shows these parcels in their own tab. They are never counted in the pilot's numbers.

**The call.** When both messages stay without an answer, the customer page shows **Answer the call**. A page opens that rings, speaks English, Hindi or Tamil, and listens. "Not today, Wednesday evening" is read back, and booked after a yes. If that slot is full, it offers the closest free one. Use it on `localhost` or HTTPS and allow the microphone. Typing always works.

- **It follows the customer's language.** Who starts in English and goes on in Hindi gets Hindi back, in words and voice. Short words that fit several languages ("ok", "Monday evening") don't switch it.
- **It answers questions about the order** (brand, item, amount, delivery day, last attempt) from the TMS data, then asks its own question again. It also tells the address (the full one only in the chat), the name, the last two digits of the phone number, the free days and how often we tried, says its question again, and changes the language when somebody asks for it. For what we don't know, such as the order date, the exact hour or whether a neighbour may take the parcel, it says so. The chat does the same.

| | With `OPENROUTER_API_KEY` | Without |
|---|---|---|
| Listens | our app records the answer, Gemini 3.5 Flash-Lite writes it down in any of the languages (spare: Whisper) | the browser's own speech recognition, only in the language of the button. It doesn't work in every browser |
| Speaks | Gemini 3.8 Flash-Lite TTS | the browser's own voice, if it has one for the language |
| Cost | about ₹0.70 per call, ₹1.30 from January 2027 (estimate from price lists: 35 seconds of speech, 3 answers) | free |

If one way fails, the page says why and tries the other. A real phone call would need a phone provider and, in India, a registered number.

## Tests

```bash
pytest -q                                                       # 702 tests, no internet needed
python eval_harness.py data/sample_conversations.jsonl          # the 300 sample chats, rules only
python eval_harness.py data/sample_conversations.jsonl --ai     # the same with the AI
TMS_API_KEY=... python eval_real.py data/sample_conversations.jsonl 40    # 40 of them on the real practice TMS, about 6 minutes
```

The tests run against `tests/fake_tms.py`, a small copy of the TMS that can fail and lose replies on purpose. `eval_real.py` makes a fresh test parcel for every chat and then asks the practice TMS what it has saved. The sample chats belong to the pilot pack and are not in this repo: put the file in `data/`.

| Measured on 27 Dec 2026 | Rules only |
|---|---|
| 300 sample chats on our copy of the TMS, once for each day of the week: right action, day, slot and address | 300 of 300, seven times |
| 300 sample chats on the real practice TMS (`eval_real.py`, Sunday 27 Dec) | 300 of 300 |
| 44 harder messages written during the build (`data/hard_messages.jsonl`) | 28 of 44 |

On the practice TMS we sent 1,222 requests and 43 of them were answered with a 500. Each was tried again with the same key, and no change was written twice. On a Friday or Saturday about 50 of the 300 chats ask for a day that is a Sunday. There the right result is: say so, offer the closest day, and book that one after the "yes".

One test plays random customers against a TMS that fails: random words, a random clock. Whatever they write, there must be no crash, no Sunday, no second booking, no message after STOP and no slot over its limit. Before the last version this found five mistakes.

The third row can be repeated in the ops console, tab "AI check", with the AI switched on.

The sample chats repeat the same phrases, so rules are enough for them. The harder messages show where the AI is needed.

## Put it online

One small server on Google Cloud. In Cloud Shell:

```bash
git clone https://github.com/Astitva94525683/ndr-rescue && bash ndr-rescue/deploy/deploy.sh
```

[deploy.sh](deploy/deploy.sh) makes the server and asks for the OpenRouter key, which goes straight to the server. [server.sh](deploy/server.sh) installs the app there, with HTTPS.

**It updates itself.** Every 5 minutes the server looks at the `main` branch of this repo. A new version is first started next to the running one, on an empty database. If it answers, it takes over, and if it then fails with the real settings, the old one comes back. Keys and chats stay, and it waits while a customer is writing. No GitHub key is on the server. `/api/health` shows which version runs. Off: `bash deploy.sh updates off`.

## Known limits

- Each parcel has one chat. If another visitor has already opened or finished it, you see that chat. The start page shows the state of each customer.
- The login is public, so everybody who has it can read every chat and use the console. Nobody should type a real address or phone number on the live link. The start page says so.
- The customers are the 2,000 parcels that the practice TMS gives us. The pilot pack marks them as samples. Still, the list shows no phone number and no street, and the app never calls or messages anybody.
- The chat is a web page, not WhatsApp.
- A booked re-attempt counts as "rescued". Whether the parcel was then delivered is not in the TMS docs, so it is not measured.
- The cost per rescue counts AI calls only (the price that OpenRouter reports for each call), no message fees. For the voice OpenRouter reports no price with the answer, so the app estimates it from the length.
- An address without commas or numbers can be split wrongly. That is why the agent reads it back before saving.
- **The customer's voice leaves our server**, because a service has to turn it into text: with a key it goes through OpenRouter to a provider that doesn't collect it (`data_collection: deny`), without a key to the browser maker (Chrome to Google, Edge to Microsoft). A text can be masked, a voice can't. So the call never says a name or a full address (only the city), asks people not to say theirs, and an address change goes to the chat. We can't stop a customer from saying one aloud.
- On the live link the call speaks English, Hindi and Tamil. The listening was tried there with recordings, not measured with real callers. In the first test it once wrote down an answer that nobody had given, so it now gets stricter instructions (`FIX-15`). In the second test it wrote down the right words in all three languages. Nothing changes without a "yes", and a doubt ("not sure", "maybe", "pata nahi") is never a yes (`FIX-16`).
- A kept slot is a promise from us, not from the courier. If the TMS refuses it later, we say sorry and the desk takes over. Whether a parcel may wait up to 7 days in the depot is a question for Dellivery.
- "Next week" means its Monday until the customer names another day.
- Without a key the call hears only the language of the button.
- One login for the whole demo, no login per person.
- The limit of 20 deliveries per city, day and slot (`SLOT_LIMIT`) is our own guess. Dellivery has to give the real number.
- We assume that the driver leaves at 10 AM, 2 PM and 6 PM.
- Whether asking before the delivery lowers the failures is an idea to test, not a result.

## Phase two: not built yet

The first two are ideas by Astitva for the part before the delivery. Both decide what to do with a customer who doesn't answer.

| Idea | How it would work | What it needs first |
|---|---|---|
| **Delivery score** | Like a credit score, made from past deliveries. Good score: the driver goes even without an answer. Bad score: another slot | the delivery history of each customer. It must not punish anybody for a courier's mistake |
| **Nearby stops** | A silent customer with a middling score is still visited, if a stop within 500 m to 1 km has confirmed or has a good score. The driver is there anyway | the drivers' routes and the position of each address |
| **Sign in with Google** | A login per person instead of one demo login. The console then knows who took over a chat | a list of the people who may come in. Without it anybody with a Google account could log in |

## AI usage log

| Where | Tool | What it did |
|---|---|---|
| Code, tests, documents | Claude (Claude Code) | wrote the first version of `app.py`, the tests, the fake TMS and the documents, from the brief and the pilot pack |
| The "before the delivery" part | idea and rules by Astitva, code by Claude | Astitva worked out the plan: ask the day before, remind on the day, call an hour before, then move to the weekend with a limit per slot. Claude checked it against the client brief (no Sundays, 3 days ahead) and wrote it |
| The call in the browser | idea by Astitva, research and code by Claude | Astitva wanted a call that can also change the slot. Claude compared phone services and proposed the browser, Astitva chose it |
| Making the call work | tested by Astitva, fixed by Claude | Astitva tried it on a real laptop: it didn't hear, Hindi was silent, and "what is today's date" was not understood. Astitva also asked for the language switch and the answers about the order. `FIX-05` to `FIX-08` came from that test |
| Later days | tested and asked for by Astitva, code by Claude | on the live link Astitva asked for "Saturday or Sunday" and got the same refusal twice. Astitva set the rule: check the day against the limit, agree if there is room, else offer the closest slot. Claude found the way to do it although the TMS takes only 3 days: keep the slot and book it later (`FIX-14`) |
| "Not sure" is no yes | found by Astitva, fixed by Claude | on a call on the live link "not sure" confirmed the delivery, because the rules saw "sure". Now a separate check takes the yes away from a doubt or a "not", in the chat and in the call, also when the AI said yes (`FIX-16`). All replies in the 300 sample chats stayed the same |
| A refused day, and "What is the address?" | found by Astitva, fixed by Claude | on a call on the live link Astitva said no to Monday, and Monday was offered again (`FIX-17`). "What is the address?" got "I don't have that detail", although we have it (`FIX-18`). Claude then asked about 40 customer questions in nine situations and four languages, and fixed what sounded wrong |
| 7 days, not more | rule by Astitva, code by Claude | Astitva wanted the reason for the 7 days in this README. Checking it, Claude found that a kept slot could be moved again and again, so now the 7 days count from the first one (`FIX-19`) |
| A question is no yes | found and fixed by Claude | while testing the next change, "Will you come at 5?" before a delivery confirmed the visit (`FIX-20`), and "I will be there" was not understood (`FIX-21`). Short messages like "why?", "nobody called me", "I have no cash" or "hi" got "I didn't understand that" (`FIX-22`). Then whole conversations showed the worst one: "is it confirmed?", "can you confirm?" and "haan boliye" (yes, tell me) booked the delivery, because they contain a yes word (`FIX-23`). All are fixed, and every reply in the 300 sample chats stayed the same |
| Answers in the AI's own words | decided by Astitva, built by Claude | Astitva kept finding questions that the fixed sentences answered badly, and wanted the AI to answer. Claude built it so that the code keeps every fact and reads each text first. Claude had no AI key, so it tested that reading with 115 texts of its own, good and wrong ones, and played 12,000 random talks twice, switch on and off: no booking changed, and in 6 talks the team was called later because the AI could answer |
| The call after a failure | decided by Astitva, built by Claude | Astitva wanted the call also for customers who don't reply after a failed delivery, the bonus in the brief. Claude reused the browser call and placed it so that the desk's rule "one reminder, then it comes to my team" still holds |
| A last check against the brief | asked by Astitva, done by Claude | Astitva wanted the whole build compared with the problem statement once more. Claude played 32 new chats and found gaps: when the webhook lost a failure, the parcel was listed but the customer got no message (`FIX-24`). "ha", "okk" and a thumbs-up were no yes, and "call me instead" was not understood (`FIX-25`). In the address chat a pincode alone got the same question again, and an address in Hindi or Tamil letters was answered in English (`FIX-26`). A second insult and "it was damaged last time" got "I didn't understand" (`FIX-27`). The discovery note was too long and is now two pages |
| One customer for both parts | asked by Astitva, code by Claude | Astitva wanted to choose a customer once and see the same person after a failed delivery and before one, and the name and city beside every tracking number in the console |
| One login, all customers | decided by Astitva, code by Claude | Claude first made 15 made-up customers. Astitva wanted every original customer of the pilot list, behind one demo login, and no second password for the console. Google sign-in was discussed and left for later, because without a list of people anybody could log in |
| Putting it online | Astitva runs it, scripts by Claude | Astitva deployed it and wanted it to update itself from GitHub. Claude wrote `deploy/` and rehearsed it with broken versions |
| The look of the screens | asked by Astitva, designed by Claude | Astitva wanted it more professional before the final test. Colors are in `.streamlit/config.toml`, the rest is `LOOK` in `app.py`. It was checked with drawn pictures of each page |
| Finding bugs | Claude (Claude Code) | played the 300 sample chats and its own test chats, read the wrong ones and fixed the causes. The comments marked `FIX-01`, `FIX-02` ... in `app.py` tell what broke and why |
| Inside the product | Gemini 3.5 Flash-Lite through OpenRouter (spare: 3.1 Flash-Lite) | reads customer messages that the rules can't read, and writes down what a caller says. If the switch is on, it also words answers to questions, and the code checks each text. It never writes to the TMS |
| Inside the product | Gemini 3.8 Flash-Lite TTS through OpenRouter | reads our sentences aloud in the call |

**What AI was not trusted with:** deciding, dates, amounts, addresses, writing to the TMS, and the words of a read-back, a booking or a refusal.
