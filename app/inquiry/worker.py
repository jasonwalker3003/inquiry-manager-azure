"""Background worker: takes enquiry IDs off the queue, triages them with AI, drafts replies and alerts staff.

Every VM runs one worker, so more VMs means more workers ("competing consumers").
Run with: python -m inquiry.worker
"""

import logging
import time

from .ai import rule_based_triage
from .db import Enquiry, utcnow

log = logging.getLogger(__name__)
MAX_ATTEMPTS = 5


def process_enquiry(services, enquiry_id: int) -> str:
    """Process one enquiry. Safe to run twice for the same ID (queues can deliver a message more than once)."""
    with services.sessions() as session:
        enquiry = session.get(Enquiry, enquiry_id)
        if enquiry is None:
            return "missing"
        if enquiry.status != "new":
            return "already-done"

        if services.ai:
            triage = services.ai.triage(enquiry.subject, enquiry.message)
        else:
            triage = rule_based_triage(enquiry.subject, enquiry.message)
        enquiry.category, enquiry.priority = triage.category, triage.priority
        enquiry.summary, enquiry.triaged_by = triage.summary, triage.triaged_by

        if enquiry.category == "support" and services.search:
            passages = services.search.retrieve(f"{enquiry.subject}\n{enquiry.message}")
            enquiry.draft_reply, sources = services.ai.draft_reply(enquiry.subject, enquiry.message, passages)
            enquiry.draft_sources = ", ".join(sources)

        enquiry.status = "processed"
        enquiry.processed_at = utcnow()
        session.commit()

        if enquiry.priority == "urgent" and not enquiry.alerted and services.settings.staff_email:
            services.mailer.send(
                services.settings.staff_email,
                f"[URGENT] Enquiry #{enquiry.id}: {enquiry.subject}",
                f"Category: {enquiry.category}\nFrom: {enquiry.name} <{enquiry.email}>\n"
                f"Summary: {enquiry.summary}\n\n{enquiry.message}\n\n"
                f"Open it in the staff page: /staff/{enquiry.id}",
            )
            enquiry.alerted = True
            session.commit()
        return "processed"


def mark_failed(services, enquiry_id: int) -> None:
    with services.sessions() as session:
        enquiry = session.get(Enquiry, enquiry_id)
        if enquiry and enquiry.status == "new":
            enquiry.status = "failed"
            session.commit()


def run_once(services) -> int:
    handled = 0
    for item in services.storage.receive():
        try:
            result = process_enquiry(services, item.enquiry_id)
            services.storage.delete(item)
            log.info("Enquiry %s: %s", item.enquiry_id, result)
            handled += 1
        except Exception:  # noqa: BLE001
            log.exception("Enquiry %s failed (attempt %s)", item.enquiry_id, item.dequeue_count)
            if item.dequeue_count >= MAX_ATTEMPTS:
                # A "poison" message: stop retrying, keep the enquiry visible to staff
                mark_failed(services, item.enquiry_id)
                services.storage.delete(item)
            # Otherwise leave it: it reappears on the queue after the visibility timeout
    return handled


def main() -> None:
    from . import setup_logging
    from .services import build_services

    setup_logging()
    services = build_services()
    log.info("Worker started on %s", services.settings.instance_name)
    while True:
        try:
            if run_once(services) == 0:
                time.sleep(5)
        except Exception:  # noqa: BLE001
            log.exception("Worker loop error; retrying in 30 seconds")
            time.sleep(30)


if __name__ == "__main__":
    main()
