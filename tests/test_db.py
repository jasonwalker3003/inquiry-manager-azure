import struct
from dataclasses import replace

from inquiry.config import load_settings
from inquiry.db import SQL_COPT_SS_ACCESS_TOKEN, token_attrs


def test_azure_sql_url_has_no_driver_sign_in_or_password():
    settings = replace(load_settings(), sql_server="sql-x.database.windows.net", client_id="abc")
    url = settings.sqlalchemy_url
    assert url.startswith("mssql+pyodbc:///?odbc_connect=")
    assert "Authentication" not in url and "PWD" not in url


def test_token_is_packed_for_the_odbc_driver():
    packed = token_attrs("eyJ0")[SQL_COPT_SS_ACCESS_TOKEN]
    length = struct.unpack("<I", packed[:4])[0]
    assert length == len("eyJ0".encode("utf-16-le"))
    assert packed[4:].decode("utf-16-le") == "eyJ0"
