"""Resolve the PadBuddy Developer ID profile on the protected release runner."""

import base64
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import time
from urllib.error import HTTPError
from urllib.parse import urlencode
from urllib.request import HTTPRedirectHandler, Request, build_opener


BUNDLE = "com.adamdangoor.padbuddy"
PROFILE_TYPE = "MAC_APP_DIRECT"


def token():
    """Sign a short-lived App Store Connect request with the existing notarization key."""
    now = int(time.time())

    def encode(value):
        return base64.urlsafe_b64encode(json.dumps(value).encode()).rstrip(b"=").decode()

    header = encode({"alg": "ES256", "kid": os.environ["ASC_KEY_ID"], "typ": "JWT"})
    claims = encode({"iss": os.environ["ASC_ISSUER_ID"], "iat": now,
                     "exp": now + 300, "aud": "appstoreconnect-v1"})
    body = header + "." + claims
    signer = """
import Foundation
import CryptoKit

do {
    guard let key = ProcessInfo.processInfo.environment["ASC_KEY"],
          let bytes = Data(base64Encoded: key, options: .ignoreUnknownCharacters),
          let pem = String(data: bytes, encoding: .utf8) else { exit(1) }
    let signer = try P256.Signing.PrivateKey(pemRepresentation: pem)
    let signature = try signer.signature(for: FileHandle.standardInput.readDataToEndOfFile())
    FileHandle.standardOutput.write(signature.rawRepresentation)
} catch { exit(1) }
"""
    signature = subprocess.check_output(["swift", "-e", signer], input=body.encode())
    return body + "." + base64.urlsafe_b64encode(signature).rstrip(b"=").decode()


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


def client(bearer):
    opener = build_opener(NoRedirect())

    def request(resource, filters=None, payload=None):
        url = "https://api.appstoreconnect.apple.com/v1/" + resource
        if filters:
            url += "?" + urlencode({"filter[" + key + "]": value for key, value in filters.items()})
        data = json.dumps({"data": payload}).encode() if payload else None
        req = Request(url, data=data, headers={"Authorization": "Bearer " + bearer,
                                              "Content-Type": "application/json"})
        try:
            with opener.open(req, timeout=30) as response:
                return json.load(response)["data"]
        except HTTPError as error:
            raise SystemExit(f"Apple {resource} returned HTTP {error.code}. Check profile permissions "
                             "or configure PADBUDDY_DEVELOPER_ID_PROVISIONING_PROFILE_BASE64.") from None

    return request


def resolve(request, fingerprint):
    if not re.fullmatch("[A-Fa-f0-9]{40}", fingerprint):
        raise ValueError("Expected the Developer ID certificate fingerprint")
    fingerprint = fingerprint.upper()
    name = "PadBuddy Developer ID " + fingerprint[:12]
    profiles = request("profiles", {"name": name, "profileType": PROFILE_TYPE, "profileState": "ACTIVE"})
    matches = [p for p in profiles if p["attributes"]["name"] == name]
    if not matches:
        bundles = request("bundleIds", {"identifier": BUNDLE})
        bundle, = [b for b in bundles if b["attributes"]["identifier"] == BUNDLE]
        certificates = request("certificates", {
            "certificateType": "DEVELOPER_ID_APPLICATION,DEVELOPER_ID_APPLICATION_G2"
        })
        certs = [c for c in certificates if hashlib.sha1(
            base64.b64decode(c["attributes"]["certificateContent"])
        ).hexdigest().upper() == fingerprint]
        if len(certs) != 1:
            raise ValueError("No unique matching Developer ID certificate")
        matches = [request("profiles", payload={
            "type": "profiles",
            "attributes": {"profileType": PROFILE_TYPE, "name": name},
            "relationships": {
                "bundleId": {"data": {"type": "bundleIds", "id": bundle["id"]}},
                "certificates": {"data": [{"type": "certificates", "id": certs[0]["id"]}]},
            },
        })]
    profile, = matches
    attrs = profile["attributes"]
    if attrs["profileType"] != PROFILE_TYPE or attrs["profileState"] != "ACTIVE":
        raise ValueError("Apple did not return an active Developer ID profile")
    return base64.b64decode(attrs["profileContent"], validate=True)


if __name__ == "__main__":
    os.umask(0o077)
    content = resolve(client(token()), os.environ["SIGNING_IDENTITY"])
    with Path(os.environ["PROVISIONING_PROFILE"]).open("xb") as stream:
        stream.write(content)
