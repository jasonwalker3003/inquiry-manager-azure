# Requirements: Customer inquiry manager

**Project:** inquiry-manager-azure · **Author:** Jason Walker · **Status:** Agreed before build

## 1. The business problem

Ridgeline Outdoor, an online outdoor-gear shop, handles customer messages through a shared inbox. Messages get lost, sales enquiries are buried under spam, and its old contact system ran on one server that went down during a sale.

The shop wants every enquiry stored, categorised and prioritised; urgent ones sent to staff straight away and the rest in a daily summary; draft replies to common support questions based on its own policies; and a system that survives a server or zone failure while keeping customer data private.

## 2. Scope

**In scope:** a public contact form, a staff page, AI triage, RAG reply drafts, email alerts and a daily summary, running on a load-balanced scale set across availability zones inside the Project 3 network, built with Terraform and deployed by GitHub Actions.

**Out of scope (for now):** sending replies to customers automatically (staff send them), staff sign-in with Entra ID, a custom email domain, Kubernetes (Project 5) and the AWS version.

## 3. Functional requirements

| ID | Requirement |
| --- | --- |
| FR-1 | Customers submit an enquiry (name, email, subject, message, optional attachment up to 5 MB) and get a reference number. |
| FR-2 | Every enquiry is stored; attachments are stored separately from the database. |
| FR-3 | Each enquiry is categorised (sales, support, billing, general) and prioritised (urgent, normal, low). |
| FR-4 | Urgent enquiries are emailed to staff as soon as they're triaged. |
| FR-5 | Staff get one daily summary: the last 24 hours, plus anything unresolved for more than 2 days. |
| FR-6 | Support enquiries get a drafted reply based only on the shop's policy documents, citing which document it used. If the documents don't cover the question, the draft says so instead of guessing. |
| FR-7 | Staff can view enquiries, drafts and attachments, and mark enquiries resolved, behind a password. |

## 4. Non-functional requirements

| Requirement | Target | How it's met |
| --- | --- | --- |
| Availability | Survives the loss of one VM or one availability zone | Load balancer + scale set across zones 1-3; zone-redundant storage and public IP |
| Responsiveness | The customer never waits for the AI | Form saves and queues; a background worker does the AI work (ADR 0001) |
| Scalability | Handles traffic spikes, costs less when quiet | Autoscale 2-4 VMs on CPU |
| Privacy | Customer data never reachable from the internet | SQL and Storage with public access disabled, private endpoints only |
| No secrets in code | No passwords or keys in the repo or on the VMs | Managed identity for SQL, Storage, OpenAI, Search and Email; one generated staff password in Key Vault |
| Reliability | A failed AI call doesn't lose an enquiry | Queue retries; rule-based fallback; repeated failures marked "failed" for staff |
| Cost | Close to zero when not in use | Free SQL offer, free Search tier; hourly parts behind a switch |

## 5. Acceptance criteria

| Requirement | Test | Expected result |
| --- | --- | --- |
| Availability | List VM zones; send 20 requests through the load balancer | VMs in different zones; both VMs answer |
| Availability | Delete one VM while requesting the site every second | Site keeps answering; autoscale replaces the VM |
| Scalability | Load test for 5 minutes | Scale set grows beyond 2 VMs, then shrinks back |
| FR-3, FR-4 | Submit an urgent billing enquiry | Categorised billing/urgent; staff email arrives |
| FR-6 | Submit a returns question and a gift-wrapping question | Returns draft cites `returns-policy.md`; gift-wrap draft says it can't answer |
| FR-5 | Start the daily job on every VM at once | Exactly one summary email |
| Privacy | Connect to SQL and Storage from a laptop and from a VM | Laptop refused; VM reaches private IPs |
| No secrets | List the VM's settings and the repo | Names and endpoints only; no passwords or keys |
