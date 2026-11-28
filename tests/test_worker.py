from inquiry.ai import rule_based_triage
from inquiry.db import Enquiry
from inquiry.worker import MAX_ATTEMPTS, run_once


def add(services, subject, message):
    with services.sessions() as session:
        e = Enquiry(name="A", email="a@example.com", subject=subject, message=message)
        session.add(e)
        session.commit()
        services.storage.enqueue(e.id)
        return e.id


def test_rules_triage():
    assert rule_based_triage("Charged twice", "My card was charged twice for one order").priority == "urgent"
    assert rule_based_triage("Refund", "When will my refund arrive?").category == "billing"
    assert rule_based_triage("Bulk order", "Can you quote for 40 jackets?").category == "sales"


def test_urgent_enquiry_alerts_staff_once(services):
    enquiry_id = add(services, "Order not arrived", "My order is missing and I need it for Saturday, urgent")
    assert run_once(services) == 1
    with services.sessions() as session:
        e = session.get(Enquiry, enquiry_id)
    assert (e.status, e.priority, e.alerted) == ("processed", "urgent", True)
    assert len(services.mailer.sent) == 1
    assert services.storage.messages == []

    # The queue may deliver the same message again: no second email
    services.storage.enqueue(enquiry_id)
    run_once(services)
    assert len(services.mailer.sent) == 1


def test_normal_enquiry_sends_no_email(services):
    add(services, "Sizing question", "Does the Summit jacket come in extra small?")
    run_once(services)
    assert services.mailer.sent == []


class BrokenAI:
    def triage(self, subject, message):
        raise RuntimeError("model unavailable")


def test_poison_message_is_marked_failed(services):
    services.ai = BrokenAI()
    enquiry_id = add(services, "Hello", "A perfectly normal message")
    for _ in range(MAX_ATTEMPTS):
        run_once(services)
    with services.sessions() as session:
        assert session.get(Enquiry, enquiry_id).status == "failed"
    assert services.storage.messages == []
