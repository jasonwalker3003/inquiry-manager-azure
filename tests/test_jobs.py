from inquiry.db import Enquiry
from inquiry.jobs import daily_summary


def test_only_one_instance_sends_the_daily_summary(services):
    with services.sessions() as session:
        session.add(Enquiry(name="A", email="a@example.com", subject="Hi", message="Hello there"))
        session.commit()
    assert daily_summary(services) is True
    assert daily_summary(services) is False  # a second VM running the same timer
    assert len(services.mailer.sent) == 1
    assert "Enquiries in the last 24 hours: 1" in services.mailer.sent[0][2]
