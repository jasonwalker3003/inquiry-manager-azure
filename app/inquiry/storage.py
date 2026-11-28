"""Attachments in Blob storage and work items on a Storage queue."""

import json
import logging
import re
import uuid
from dataclasses import dataclass

log = logging.getLogger(__name__)


@dataclass
class QueueItem:
    enquiry_id: int
    dequeue_count: int
    raw: object  # the SDK message, needed to delete it


def safe_filename(name: str) -> str:
    cleaned = re.sub(r"[^A-Za-z0-9._-]", "_", name)[-100:]
    return cleaned or "attachment"


class AzureStorage:
    def __init__(self, settings, credential=None):
        from azure.storage.blob import BlobServiceClient
        from azure.storage.queue import QueueClient

        if settings.storage_connection_string:  # local: Azurite
            self.blobs = BlobServiceClient.from_connection_string(settings.storage_connection_string)
            self.queue = QueueClient.from_connection_string(settings.storage_connection_string, settings.queue_name)
        else:  # Azure: managed identity, no account keys
            self.blobs = BlobServiceClient(settings.blob_account_url, credential=credential)
            self.queue = QueueClient(settings.queue_account_url, settings.queue_name, credential=credential)
        self.container = self.blobs.get_container_client(settings.attachments_container)

    def ensure(self) -> None:
        from azure.core.exceptions import ResourceExistsError

        for create in (self.container.create_container, self.queue.create_queue):
            try:
                create()
            except ResourceExistsError:
                pass

    def save_attachment(self, enquiry_id: int, filename: str, data: bytes, content_type: str) -> str:
        from azure.storage.blob import ContentSettings

        blob_name = f"{enquiry_id}/{uuid.uuid4().hex[:8]}-{safe_filename(filename)}"
        self.container.upload_blob(blob_name, data, content_settings=ContentSettings(content_type=content_type))
        return blob_name

    def read_attachment(self, blob_name: str) -> tuple[bytes, str]:
        blob = self.container.get_blob_client(blob_name)
        props = blob.get_blob_properties()
        return blob.download_blob().readall(), props.content_settings.content_type or "application/octet-stream"

    def enqueue(self, enquiry_id: int) -> None:
        self.queue.send_message(json.dumps({"id": enquiry_id}))

    def receive(self, max_messages: int = 5, visibility_timeout: int = 120) -> list[QueueItem]:
        items = []
        for msg in self.queue.receive_messages(max_messages=max_messages, visibility_timeout=visibility_timeout):
            items.append(QueueItem(json.loads(msg.content)["id"], msg.dequeue_count, msg))
            if len(items) >= max_messages:
                break
        return items

    def delete(self, item: QueueItem) -> None:
        self.queue.delete_message(item.raw)


class MemoryStorage:
    """Used by the tests: same interface, everything kept in memory."""

    def __init__(self):
        self.blobs: dict[str, tuple[bytes, str]] = {}
        self.messages: list[dict] = []

    def ensure(self) -> None:
        pass

    def save_attachment(self, enquiry_id, filename, data, content_type):
        name = f"{enquiry_id}/{safe_filename(filename)}"
        self.blobs[name] = (data, content_type)
        return name

    def read_attachment(self, blob_name):
        return self.blobs[blob_name]

    def enqueue(self, enquiry_id):
        self.messages.append({"id": enquiry_id, "count": 0})

    def receive(self, max_messages=5, visibility_timeout=120):
        batch = self.messages[:max_messages]
        for m in batch:
            m["count"] += 1
        return [QueueItem(m["id"], m["count"], m) for m in batch]

    def delete(self, item):
        self.messages.remove(item.raw)


def make_storage(settings, credential=None):
    if settings.storage_mode == "memory":
        return MemoryStorage()
    return AzureStorage(settings, credential)
