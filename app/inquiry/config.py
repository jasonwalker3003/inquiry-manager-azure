"""Settings come from environment variables, so the same image runs locally and in Azure."""

import os
import urllib.parse
from dataclasses import dataclass


def _env(name: str, default: str | None = None) -> str | None:
    value = os.environ.get(name, "")
    return value if value else default


@dataclass(frozen=True)
class Settings:
    # Identity: the client ID of the user-assigned managed identity (Azure only)
    client_id: str | None
    # Database: Azure SQL when SQL_SERVER is set, otherwise DATABASE_URL (SQLite locally)
    sql_server: str | None
    sql_database: str
    database_url: str
    # Storage: a connection string locally (Azurite), account URLs in Azure
    storage_mode: str  # "azure" or "memory" (tests)
    storage_connection_string: str | None
    blob_account_url: str | None
    queue_account_url: str | None
    attachments_container: str
    queue_name: str
    # AI: Azure OpenAI and Azure AI Search; empty means rule-based fallback, no drafts
    openai_endpoint: str | None
    openai_chat_deployment: str
    openai_embed_deployment: str
    search_endpoint: str | None
    search_index: str
    # Email: Azure Communication Services; empty means print emails to the log
    acs_endpoint: str | None
    email_sender: str | None
    staff_email: str | None
    # Staff page password: from Key Vault in Azure, from STAFF_PASSWORD locally
    key_vault_url: str | None
    staff_password: str | None
    instance_name: str

    @property
    def sqlalchemy_url(self) -> str:
        if not self.sql_server:
            return self.database_url
        odbc = (
            "Driver={ODBC Driver 18 for SQL Server};"
            f"Server=tcp:{self.sql_server},1433;Database={self.sql_database};"
            "Encrypt=yes;TrustServerCertificate=no;Connection Timeout=90;"
            # Sign in as the VM's managed identity: no password exists anywhere
            f"Authentication=ActiveDirectoryMsi;UID={self.client_id}"
        )
        return "mssql+pyodbc:///?odbc_connect=" + urllib.parse.quote_plus(odbc)

    @property
    def ai_enabled(self) -> bool:
        return bool(self.openai_endpoint)


def load_settings() -> Settings:
    return Settings(
        client_id=_env("AZURE_CLIENT_ID"),
        sql_server=_env("SQL_SERVER"),
        sql_database=_env("SQL_DATABASE", "inquiries"),
        database_url=_env("DATABASE_URL", "sqlite:////data/inquiries.db"),
        storage_mode=_env("STORAGE_MODE", "azure"),
        storage_connection_string=_env("AZURE_STORAGE_CONNECTION_STRING"),
        blob_account_url=_env("BLOB_ACCOUNT_URL"),
        queue_account_url=_env("QUEUE_ACCOUNT_URL"),
        attachments_container=_env("ATTACHMENTS_CONTAINER", "attachments"),
        queue_name=_env("QUEUE_NAME", "enquiries"),
        openai_endpoint=_env("OPENAI_ENDPOINT"),
        openai_chat_deployment=_env("OPENAI_CHAT_DEPLOYMENT", "chat"),
        openai_embed_deployment=_env("OPENAI_EMBED_DEPLOYMENT", "embed"),
        search_endpoint=_env("SEARCH_ENDPOINT"),
        search_index=_env("SEARCH_INDEX", "faq"),
        acs_endpoint=_env("ACS_ENDPOINT"),
        email_sender=_env("EMAIL_SENDER"),
        staff_email=_env("STAFF_EMAIL"),
        key_vault_url=_env("KEY_VAULT_URL"),
        staff_password=_env("STAFF_PASSWORD"),
        instance_name=_env("INSTANCE_NAME", os.uname().nodename),
    )
