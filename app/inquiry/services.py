"""Builds the shared pieces (database, storage, AI, email) once, from settings."""

import logging
from dataclasses import dataclass

from .config import Settings, load_settings
from .db import make_session_factory
from .mailer import make_mailer
from .storage import make_storage

log = logging.getLogger(__name__)


@dataclass
class Services:
    settings: Settings
    sessions: object
    storage: object
    mailer: object
    ai: object | None
    search: object | None


def credential_for(settings: Settings):
    if not settings.client_id and not settings.ai_enabled and not settings.blob_account_url:
        return None
    from azure.identity import DefaultAzureCredential

    # On the VMs this uses the user-assigned managed identity named by AZURE_CLIENT_ID
    return DefaultAzureCredential(managed_identity_client_id=settings.client_id)


def sql_token(settings: Settings, credential):
    """A function returning a fresh Entra ID token for Azure SQL, or None for SQLite."""
    if not settings.sql_server:
        return None
    # The credential caches the token and refreshes it before it expires
    return lambda: credential.get_token("https://database.windows.net/.default").token


def build_services(settings: Settings | None = None, **overrides) -> Services:
    settings = settings or load_settings()
    credential = overrides.get("credential") or credential_for(settings)
    storage = overrides.get("storage") or make_storage(settings, credential)
    storage.ensure()

    ai = overrides.get("ai")
    search = overrides.get("search")
    if ai is None and settings.ai_enabled:
        from .ai import AIClient, FaqSearch

        ai = AIClient(settings, credential)
        if settings.search_endpoint:
            search = FaqSearch(settings, credential, ai)

    return Services(
        settings=settings,
        sessions=overrides.get("sessions")
        or make_session_factory(settings.sqlalchemy_url, sql_token(settings, credential)),
        storage=storage,
        mailer=overrides.get("mailer") or make_mailer(settings, credential),
        ai=ai,
        search=search,
    )


def staff_password(settings: Settings, credential=None) -> str | None:
    if settings.key_vault_url:
        from azure.keyvault.secrets import SecretClient

        client = SecretClient(settings.key_vault_url, credential or credential_for(settings))
        return client.get_secret("staff-password").value
    return settings.staff_password
