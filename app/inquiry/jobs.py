"""Scheduled jobs. Every VM runs the timer, but a database row acts as a lock so only one sends.

Run with: python -m inquiry.jobs daily-summary
"""

import logging
import sys
from collections import Counter
from datetime import timedelta

from sqlalchemy import select
from sqlalchemy.exc import IntegrityError

from .db import Enquiry, JobRun, utcnow

log = logging.getLogger(__name__)


def claim(services, job: str) -> bool:
    """Insert today's row for this job. Only the first instance succeeds."""
    with services.sessions() as session:
        session.add(JobRun(job=job, run_date=utcnow().date(), instance=services.settings.instance_name))
        try:
            session.commit()
            return True
        except IntegrityError:
            session.rollback()
            return False


def build_summary(session, now) -> tuple[str, int]:
    since = now - timedelta(days=1)
    recent = session.scalars(select(Enquiry).where(Enquiry.created_at >= since)).all()
    stale = session.scalars(
        select(Enquiry)
        .where(Enquiry.status.in_(["new", "processed", "failed"]), Enquiry.created_at < now - timedelta(days=2))
        .order_by(Enquiry.created_at)
    ).all()

    counts = Counter(e.category or "not triaged" for e in recent)
    lines = [f"Enquiries in the last 24 hours: {len(recent)}"]
    lines += [f"  {category}: {count}" for category, count in sorted(counts.items())]
    lines.append("")
    lines.append("New in the last 24 hours (urgent ones were emailed when they arrived):")
    for e in recent:
        lines.append(f"  #{e.id} [{e.priority or '-'}] {e.category or '-'}: {e.subject} ({e.email})")
    lines.append("")
    lines.append(f"Unresolved for more than 2 days: {len(stale)}")
    for e in stale:
        lines.append(f"  #{e.id} from {e.created_at:%d %b} [{e.status}]: {e.subject}")
    return "\n".join(lines), len(recent) + len(stale)


def daily_summary(services) -> bool:
    if not services.settings.staff_email:
        log.info("No STAFF_EMAIL set; nothing to do")
        return False
    if not claim(services, "daily-summary"):
        log.info("Daily summary already sent today by another instance")
        return False
    now = utcnow()
    with services.sessions() as session:
        body, _ = build_summary(session, now)
    services.mailer.send(services.settings.staff_email, f"Daily enquiry summary, {now:%d %b %Y}", body)
    return True


def main() -> None:
    from . import setup_logging
    from .services import build_services

    setup_logging()
    if len(sys.argv) < 2 or sys.argv[1] != "daily-summary":
        sys.exit("Usage: python -m inquiry.jobs daily-summary")
    sent = daily_summary(build_services())
    log.info("Daily summary %s", "sent" if sent else "skipped")


if __name__ == "__main__":
    main()
