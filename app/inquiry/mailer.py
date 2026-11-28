"""Email through Azure Communication Services, or printed to the log when it isn't configured."""

import logging

log = logging.getLogger(__name__)


class AcsMailer:
    def __init__(self, settings, credential):
        from azure.communication.email import EmailClient

        self.client = EmailClient(settings.acs_endpoint, credential)  # managed identity, no keys
        self.sender = settings.email_sender

    def send(self, to: str, subject: str, body: str) -> None:
        message = {
            "senderAddress": self.sender,
            "recipients": {"to": [{"address": to}]},
            "content": {"subject": subject, "plainText": body},
        }
        result = self.client.begin_send(message).result()
        log.info("Email sent to staff: %s (status %s)", subject, result.get("status"))


class ConsoleMailer:
    def __init__(self):
        self.sent: list[tuple[str, str, str]] = []

    def send(self, to: str, subject: str, body: str) -> None:
        self.sent.append((to, subject, body))
        log.info("EMAIL (not sent, no email service configured)\nTo: %s\nSubject: %s\n\n%s", to, subject, body)


def make_mailer(settings, credential=None):
    if settings.acs_endpoint and settings.email_sender:
        return AcsMailer(settings, credential)
    return ConsoleMailer()
