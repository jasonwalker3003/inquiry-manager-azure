# 0001: Triage enquiries asynchronously with a queue and a worker

**Status:** Accepted · **Date:** 2026-11-27

## Context

Each enquiry is categorised, prioritised and (for support questions) given a drafted reply by Azure OpenAI and Azure AI Search. These calls take several seconds, can be slow under load and can fail. The question is whether this happens while the customer waits, or afterwards.

Following the receive → process → store pattern: the **receive** step (the form) must be fast and must never lose a message; the **process** step (AI) is slow and unreliable; the **store** step (database) must record the enquiry whatever happens to the AI.

## Options considered

1. **Synchronous:** the web request calls the AI, then saves and responds. Simple, and the result is immediate. But the customer waits several seconds, an AI timeout or outage turns into an error page (and possibly a lost enquiry), and a traffic spike ties up every web worker waiting on the AI.
2. **Asynchronous:** the web request saves the enquiry, puts its ID on an Azure Storage queue and responds immediately. A worker process takes IDs off the queue and does the AI work.

## Decision

Option 2. The web app saves the enquiry (status `new`) and queues its ID. One worker runs on every VM. Each takes a message, processes the enquiry, then deletes the message.

## Consequences

- The customer gets a reference number in well under a second, whatever the AI is doing.
- If the AI is down, enquiries wait on the queue and are processed when it recovers. If a worker crashes mid-task, the message reappears after its 2-minute visibility timeout and another worker picks it up.
- Messages can be delivered more than once, so processing is idempotent: an enquiry that isn't `new` is skipped, and the `alerted` flag stops a second urgent email.
- A message that fails 5 times is a "poison message": the enquiry is marked `failed` (it still appears for staff) and the message is removed, so it can't block the queue.
- Triage isn't instant: staff see "…" for a few seconds until the worker finishes. Acceptable.
- More VMs means more workers ("competing consumers"), so processing capacity scales with the scale set.
- One more thing to monitor: an alert fires if more than 20 messages are waiting.
