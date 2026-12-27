# Discovery note: NDR rescue pilot for Dellivery

*Sources: client brief, kick-off call, 2,000 failed-delivery events (12 to 17 Dec) and 300 sample chats from the pilot pack.*

## The problem in one paragraph

About 18% of cash-on-delivery parcels fail on the first try. A 40-person desk phones customers from a spreadsheet and reaches about 35% of them, usually after the parcel is already marked for return. Each return costs the brand ₹150 to ₹200, and brands are leaving over it. The parcel is mostly not unwanted: in the pilot data only 13% of failures are refusals. The other 87% are a missed courier, a bad address, no cash or "come later", and one short chat can fix those.

| Why the delivery failed | Share of 2,000 events | What usually fixes it |
|---|---|---|
| Customer not reachable | 38% | a new day and time |
| Address issue | 23% | house number, landmark, pincode |
| Asked for a later date | 14% | a new day and time |
| Refused, or "not ordered" | 13% | a return, without an argument |
| Cash not ready | 12% | prepaid, or a new day |

## Who uses it

- **Customers.** They write Hinglish in the north, Tamil in Tamil Nadu, Hindi script in UP and Bihar. The TMS has no language for 31% of them, so the agent must notice it from their reply.
- **NDR desk (Fatima's team).** They need every chat on one screen and the power to step in.
- **Head of operations (Ritu).** She wants to see how many parcels were rescued and what one rescue costs.
- **TMS team (Karan).** Their system is limited to 30 calls a minute and fails at times. We must not break it.

## Today and with the agent

| Today | With the agent |
|---|---|
| Spreadsheet, phone calls, 35% reached | Every failure gets a chat, in the customer's language |
| Reached after the return is already marked | Target: first message within 30 minutes |
| A person types the outcome | The agent reads it back, gets a "yes", writes it to the TMS once |
| Nobody sees the whole picture | One console: list, chats, timeline, numbers |

## How we measure success (4 weeks)

| Metric | Now | Target | How we count it |
|---|---|---|---|
| RTO rate, pilot brands | 31% | below 24% | returned / shipped, from the TMS |
| Re-attempt success | not given | above 70% | delivered / re-attempts we booked |
| Median time to resolve | not given | under 2 hours | first message to written outcome |
| Cost per rescued parcel | not given | below ₹10 | AI plus message fees / rescued |

The console shows "rescued" (booked, address fixed or prepaid) from day one. **A booked re-attempt is not yet a delivery.** RTO rate and re-attempt success need the TMS delivery result some days later, so we should agree on that feed in week 1.

## In scope

Polling and webhook, a web chat in four languages, new slot, corrected address with pincode check, prepaid, return, opt-out, one reminder, write-back, timeline, console with human takeover, simple settings per brand.

**A later day than the TMS allows.** The TMS takes a re-attempt for today up to 3 days ahead. But who is away until Friday wants Saturday, and a flat "no" loses that customer. So we keep the slot, up to 7 days ahead, say honestly that it is kept and not booked, and book it on the first day that the TMS takes it. For a full day or a Sunday we offer the closest free slot.

**Extra, on sample data: ask before the trip.** A message the day before, a reminder on the day, a call an hour before the driver leaves. Nobody answers: move the parcel to Saturday, or the latest allowed day, with a limit per slot. The TMS lists only failed parcels, so these deliveries are made up. The call runs in the browser, no phone rings.

## Not in scope for the pilot

- **Real phone calls and WhatsApp itself.** Chat and call are web pages. WhatsApp needs a business account and approved templates, phone calls need a provider and a registered number.
- **Refunds, discounts, complaints about the product.** Nobody may promise them, so a person gets these chats.
- **Moving a re-attempt that is already booked.** The desk does that, because a double booking gets the courier penalised.

## Phase two ideas

- **Delivery score:** past deliveries decide if a silent customer is visited. Needs a history that we don't have.
- **Nearby stops:** still visit a silent customer with a middling score, if a stop within 500 m to 1 km has confirmed or has a good score. Needs the drivers' routes.

## Risks and what we do

| Risk | What we do |
|---|---|
| The same parcel is booked twice (it happened last quarter) | One key per change, sent again on every retry. A second booking for the same attempt is blocked |
| The TMS is slow or down | Save the change first, retry, and tell the customer honestly that it is not saved yet |
| Phone numbers or addresses reach an AI provider | Addresses are read on our server. The AI gets `[ADDRESS]` and `[PHONE]` |
| A promise of a discount (it cost a brand money last year) | Read-backs, bookings and refusals are fixed sentences. If the AI words an answer (a switch), the code throws away any text with a promise. The desk is blocked from it too |
| We keep a slot and the TMS refuses it later | The customer heard "kept, not booked yet". We say sorry, and the desk gets the chat |
| A customer who said STOP is messaged again | The number is blocked on our side first, then in the TMS |
| The AI misreads a message | Nothing is written without a "yes" to a full read-back |

## Questions for Ritu and Karan

1. Half of the events are between 9 PM and 9 AM. Do we message at night, or wait for the morning? The 30-minute goal and "we don't spam" pull in different directions.
2. What hours do morning, afternoon and evening mean for the courier? We assumed that a slot today closes at 10 AM, 2 PM and 6 PM.
3. After an address fix, does the courier go out again by himself, or must we book the re-attempt too? Today we save the address and then offer a day.
4. May we write before a delivery, and move one? We would need the list of planned deliveries. And how many fit into one slot? We used 20 per city as a placeholder.
5. May a parcel wait up to 7 days in the depot, or does the return start by itself?
6. Does STOP cover one parcel or every parcel of that number? We took the safe reading: every parcel.
