"""Web routes: the public contact form, the health probe and the staff pages."""

import base64
import hmac
import logging
import re
from functools import wraps

from flask import Flask, Response, abort, jsonify, redirect, render_template, request, url_for
from sqlalchemy import select

from .db import Enquiry, utcnow

log = logging.getLogger(__name__)

EMAIL_RE = re.compile(r"^[^@\s]+@[^@\s]+\.[^@\s]+$")
ALLOWED_TYPES = {"application/pdf", "image/png", "image/jpeg", "text/plain"}
MAX_ATTACHMENT = 5 * 1024 * 1024


def validate(form) -> dict:
    errors = {}
    if not 1 <= len(form.get("name", "").strip()) <= 100:
        errors["name"] = "Please enter your name (up to 100 characters)."
    if not EMAIL_RE.match(form.get("email", "").strip()) or len(form.get("email", "")) > 254:
        errors["email"] = "Please enter a valid email address."
    if not 1 <= len(form.get("subject", "").strip()) <= 200:
        errors["subject"] = "Please enter a subject (up to 200 characters)."
    if not 10 <= len(form.get("message", "").strip()) <= 5000:
        errors["message"] = "Please write between 10 and 5,000 characters."
    return errors


def build_app(services, staff_password: str | None) -> Flask:
    app = Flask(__name__)
    app.config["MAX_CONTENT_LENGTH"] = MAX_ATTACHMENT + 100_000
    settings = services.settings

    def staff_only(view):
        @wraps(view)
        def wrapper(*args, **kwargs):
            auth = request.headers.get("Authorization", "")
            ok = False
            if staff_password and auth.startswith("Basic "):
                try:
                    user, _, pwd = base64.b64decode(auth[6:]).decode().partition(":")
                    ok = user == "staff" and hmac.compare_digest(pwd, staff_password)
                except ValueError:
                    ok = False
            if not ok:
                return Response("Staff sign-in required", 401, {"WWW-Authenticate": 'Basic realm="staff"'})
            return view(*args, **kwargs)

        return wrapper

    @app.after_request
    def add_headers(response):
        response.headers["X-Served-By"] = settings.instance_name
        response.headers["X-Content-Type-Options"] = "nosniff"
        return response

    @app.get("/healthz")
    def healthz():
        # Liveness only: doesn't touch the database, so a paused database doesn't pull every VM
        # out of the load balancer at once.
        return jsonify(status="ok", instance=settings.instance_name)

    @app.get("/")
    def form():
        return render_template("form.html", errors={}, values={})

    @app.post("/enquiries")
    def submit():
        values = {k: request.form.get(k, "") for k in ("name", "email", "subject", "message")}
        errors = validate(values)
        upload = request.files.get("attachment")
        data = b""
        if upload and upload.filename:
            data = upload.read()
            if upload.mimetype not in ALLOWED_TYPES:
                errors["attachment"] = "Attachments must be PDF, PNG, JPEG or plain text."
            elif len(data) > MAX_ATTACHMENT:
                errors["attachment"] = "Attachments must be 5 MB or smaller."
        if errors:
            return render_template("form.html", errors=errors, values=values), 400

        with services.sessions() as session:
            enquiry = Enquiry(**{k: v.strip() for k, v in values.items()})
            session.add(enquiry)
            session.commit()
            if data:
                enquiry.attachment_blob = services.storage.save_attachment(
                    enquiry.id, upload.filename, data, upload.mimetype
                )
                session.commit()
            enquiry_id = enquiry.id
        # Hand the slow AI work to the worker, so the customer isn't kept waiting
        services.storage.enqueue(enquiry_id)
        log.info("Enquiry %s received", enquiry_id)
        return redirect(url_for("thanks", enquiry_id=enquiry_id), 303)

    @app.get("/thanks/<int:enquiry_id>")
    def thanks(enquiry_id):
        return render_template("thanks.html", enquiry_id=enquiry_id)

    @app.get("/staff")
    @staff_only
    def staff_list():
        status = request.args.get("status", "open")
        with services.sessions() as session:
            query = select(Enquiry).order_by(Enquiry.created_at.desc()).limit(100)
            if status == "open":
                query = query.where(Enquiry.status != "resolved")
            enquiries = session.scalars(query).all()
        return render_template("staff_list.html", enquiries=enquiries, status=status)

    @app.get("/staff/<int:enquiry_id>")
    @staff_only
    def staff_detail(enquiry_id):
        with services.sessions() as session:
            enquiry = session.get(Enquiry, enquiry_id) or abort(404)
        return render_template("staff_detail.html", e=enquiry)

    @app.get("/staff/<int:enquiry_id>/attachment")
    @staff_only
    def staff_attachment(enquiry_id):
        with services.sessions() as session:
            enquiry = session.get(Enquiry, enquiry_id) or abort(404)
        if not enquiry.attachment_blob:
            abort(404)
        data, content_type = services.storage.read_attachment(enquiry.attachment_blob)
        filename = enquiry.attachment_blob.rsplit("/", 1)[-1]
        return Response(
            data, mimetype=content_type, headers={"Content-Disposition": f'attachment; filename="{filename}"'}
        )

    @app.post("/staff/<int:enquiry_id>/resolve")
    @staff_only
    def staff_resolve(enquiry_id):
        with services.sessions() as session:
            enquiry = session.get(Enquiry, enquiry_id) or abort(404)
            enquiry.status = "resolved"
            enquiry.resolved_at = utcnow()
            session.commit()
        return redirect(url_for("staff_list"), 303)

    return app
