"""Read-only App Store Connect checks. Never print tokens or response bodies."""
import base64
import json
import os
import subprocess
import sys
import time
import urllib.error
import urllib.request


def encode(value):
    return base64.urlsafe_b64encode(value).rstrip(b'=')


def part(value):
    return encode(json.dumps(value).encode())


def token(key):
    now = int(time.time())
    header = part(dict(alg='ES256', kid=os.environ['ASC_KEY_ID'], typ='JWT'))
    claims = part(dict(iss=os.environ['ASC_ISSUER_ID'], iat=now, exp=now+300, aud='appstoreconnect-v1'))
    data = header + b'.' + claims
    der = subprocess.check_output(['openssl', 'dgst', '-sha256', '-sign', key], input=data, stderr=subprocess.DEVNULL)
    # OpenSSL returns an ASN.1 sequence. JOSE requires two fixed-width integers.
    offset = 2
    raw = b''
    for _ in range(2):
        if der[offset] != 2:
            raise ValueError()
        length = der[offset+1]
        raw += int.from_bytes(der[offset+2:offset+2+length], 'big').to_bytes(32, 'big')
        offset += length + 2
    return (data + b'.' + encode(raw)).decode()


def check(key):
    auth = {'Authorization': 'Bearer ' + token(key)}
    for resource, field in [('bundleIds', 'identifier'), ('apps', 'bundleId')]:
        url = f'https://api.appstoreconnect.apple.com/v1/{resource}?filter%5B{field}%5D=com.theuncubicle.projectroute'
        req = urllib.request.Request(url, headers=auth)
        try:
            with urllib.request.urlopen(req, timeout=30) as response:
                rows = json.load(response)['data']
        except urllib.error.HTTPError as exc:
            sys.exit(f'::error::Apple API {resource} returned HTTP {exc.code}')
        if len(rows) != 1 or rows[0]['attributes'][field] != 'com.theuncubicle.projectroute':
            sys.exit(f'::error::Apple API cannot see the expected {resource} record')
        if resource == 'bundleIds' and rows[0]['attributes']['seedId'] != os.environ['APPLE_TEAM_ID']:
            sys.exit('::error::APPLE_TEAM_ID differs from the confirmed team prefix for this app')
        print(f'Apple API confirmed {resource}')


if __name__ == '__main__':
    try:
        check(sys.argv[1])
    except Exception:
        sys.exit('::error::Apple API check failed before verification')
