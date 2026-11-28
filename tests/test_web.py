import io

from inquiry.db import Enquiry

from .conftest import STAFF

VALID = {
    "name": "Sam Lee",
    "email": "sam@example.com",
    "subject": "Tent pole snapped",
    "message": "One of the poles on my tent snapped on the first night. Can I get a repair?",
}


def test_health_probe_names_the_instance(client):
    response = client.get("/healthz")
    assert response.status_code == 200
    assert response.get_json() == {"status": "ok", "instance": "test-vm"}
    assert response.headers["X-Served-By"] == "test-vm"


def test_submit_stores_enquiry_and_queues_it(client, services):
    response = client.post("/enquiries", data=VALID)
    assert response.status_code == 303
    with services.sessions() as session:
        enquiry = session.get(Enquiry, 1)
    assert enquiry.subject == "Tent pole snapped" and enquiry.status == "new"
    assert services.storage.messages == [{"id": 1, "count": 0}]


def test_attachment_goes_to_storage(client, services):
    data = dict(VALID, attachment=(io.BytesIO(b"photo"), "pole.png", "image/png"))
    client.post("/enquiries", data=data, content_type="multipart/form-data")
    with services.sessions() as session:
        blob = session.get(Enquiry, 1).attachment_blob
    assert services.storage.blobs[blob] == (b"photo", "image/png")


def test_invalid_form_is_rejected_and_nothing_is_queued(client, services):
    response = client.post("/enquiries", data=dict(VALID, email="not-an-email", message="short"))
    assert response.status_code == 400
    assert b"valid email" in response.data
    assert services.storage.messages == []


def test_disallowed_attachment_type(client):
    data = dict(VALID, attachment=(io.BytesIO(b"MZ"), "run.exe", "application/x-msdownload"))
    response = client.post("/enquiries", data=data, content_type="multipart/form-data")
    assert response.status_code == 400


def test_staff_pages_need_the_password(client):
    assert client.get("/staff").status_code == 401
    bad = {"Authorization": "Basic c3RhZmY6d3Jvbmc="}  # staff:wrong
    assert client.get("/staff", headers=bad).status_code == 401
    assert client.get("/staff", headers=STAFF).status_code == 200


def test_resolve(client, services):
    client.post("/enquiries", data=VALID)
    assert client.post("/staff/1/resolve", headers=STAFF).status_code == 303
    with services.sessions() as session:
        assert session.get(Enquiry, 1).status == "resolved"
