"""Ridgeline Outdoor customer inquiry manager."""

import logging
import os


def setup_logging() -> None:
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(name)s: %(message)s")
    logging.getLogger("azure").setLevel(logging.WARNING)
    # Send logs, requests and dependency calls to Application Insights when configured
    if os.environ.get("APPLICATIONINSIGHTS_CONNECTION_STRING"):
        from azure.monitor.opentelemetry import configure_azure_monitor

        configure_azure_monitor(logger_name="inquiry")


def create_app(services=None, password=None):
    from .web import build_app

    if services is None:
        from .services import build_services, staff_password

        setup_logging()
        services = build_services()
        password = staff_password(services.settings)
    return build_app(services, password)
