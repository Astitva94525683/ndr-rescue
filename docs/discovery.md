# Discovery note: NDR rescue pilot for Dellivery

*Sources: client brief, kick-off call, 2,000 failed deliveries and 300 sample chats from the pilot pack.*

**The problem.** About 18% of cash-on-delivery parcels fail on the first try. A 40-person desk phones customers from a spreadsheet and reaches about 35% of them, usually after the parcel is marked for return. Each return costs the brand ₹150 to ₹200, and brands are leaving. Most parcels are still wanted: only 13% of the 2,000 failures are refusals. The rest are a missed courier (38%), a bad address (23%), "come later" (14%) or no cash (12%), and one short chat can fix those.

## Users

- **Customers** write Hinglish, Hindi, Tamil or English. The TMS has no language for 31% of them, so the agent notices it from their reply.
- **NDR desk (Fatima)** needs every chat on one screen and the power to step in.
- **Operations (Ritu)** wants to see how many parcels were rescued and what one rescue costs.
- **TMS team (Karan)** has a system that takes 30 calls a minute and fails at times. We must not break it.

## Process, today and with the agent

| Today | With the agent |
|---|---|
| Spreadsheet and phone calls, 35% reached | Every failure gets a chat in the customer's language |
| Reached after the return is marked | First message within 30 minutes of the failure |
| A person types the outcome | The agent reads it back, gets a "yes", writes it to the TMS once |
| Nobody sees the whole picture | One console: list, chats, timeline, numbers, takeover |

## Success after 4 weeks

| Metric | Now | Target | How we count it |
|---|---|---|---|
| RTO rate, pilot brands | 31% | below 24% | returned / shipped, from the TMS |
| Re-attempt success | not given | above 70% | delivered / re-attempts we booked |
| Median time to resolve | not given | under 2 hours | first message to written outcome |
| Cost per rescued parcel | not given | below ₹10 | AI plus message fees / rescued |

A booked re-attempt is not yet a delivery: the first two need the delivery result from the TMS, a feed to agree on in week 1.

## Scope

**In:** poll and webhook, web chat in four languages, new slot, corrected address with pincode check, prepaid, return, STOP, one reminder, then one call in the browser while the desk gets the parcel, write-back, timeline, console, settings per brand.

**A later day than the TMS allows.** The TMS takes today up to 3 days ahead. Who is away until Friday wants Saturday, so we keep that slot, up to 7 days ahead, say that it is kept and not booked, and book it when the TMS takes it.

**Extra, on made-up plans:** a message, a reminder and a call in the browser before the trip.

**Out:** real phone calls and WhatsApp (they need a provider and approvals), refunds and complaints (a person gets them), moving a booked re-attempt (the desk does it, a double booking costs a penalty).

**Phase two:** a delivery score per customer, and visits to silent customers near a confirmed stop. We lack the data.

## Risks

| Risk | What we do |
|---|---|
| A parcel is booked twice (it happened last quarter) | One key per change, the same on every retry. A second booking for one attempt is blocked |
| The TMS is slow or down | Save the change first, retry, tell the customer that it is not saved yet |
| Phone numbers or addresses reach an AI provider | Our server hides them first, the AI gets `[ADDRESS]` and `[PHONE]` |
| A promise of a discount or refund | Bookings and refusals are fixed sentences. If the AI words an answer (a switch), the code drops any text with a promise |
| STOP is ignored | The number is blocked on our side first, then in the TMS |
| The AI misreads a message | Nothing is written without a "yes" to a full read-back |

## Questions for Ritu and Karan

1. Half of the failures happen between 9 PM and 9 AM. Do we write at night, or wait for the morning?
2. Which hours are morning, afternoon and evening? We closed a slot for today at 10 AM, 2 PM and 6 PM.
3. After an address fix, does the courier go out again, or must we book that too?
4. May a parcel wait 7 days in the depot? How many fit into one slot? We used 20 per city.
5. Does STOP cover one parcel or every parcel of that number? We took every parcel.
