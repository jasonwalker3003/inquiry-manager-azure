import os
import sys
from dataclasses import replace

import pytest

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "app"))

from inquiry import create_app  # noqa: E402
from inquiry.config import load_settings  # noqa: E402
from inquiry.mailer import ConsoleMailer  # noqa: E402
from inquiry.services import build_services  # noqa: E402
from inquiry.storage import MemoryStorage  # noqa: E402


@pytest.fixture
def services():
    settings = replace(
        load_settings(),
        database_url="sqlite://",
        storage_mode="memory",
        openai_endpoint=None,
        staff_email="staff@example.com",
        instance_name="test-vm",
    )
    return build_services(settings, storage=MemoryStorage(), mailer=ConsoleMailer())


@pytest.fixture
def client(services):
    app = create_app(services, password="test-password")
    app.config["TESTING"] = True
    return app.test_client()


STAFF = {"Authorization": "Basic c3RhZmY6dGVzdC1wYXNzd29yZA=="}  # staff:test-password
