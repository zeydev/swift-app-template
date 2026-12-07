"""Minimal App Store Connect API client.

Examples:
  python3 tools/asc.py GET /v1/apps/{{ASC_APP_ID}}
  python3 tools/asc.py PATCH /v1/appInfoLocalizations/ID < payload.json

Config: JSON file at $ASC_CONFIG (default ~/.asc/config.json) with
  {"key_id": "...", "issuer_id": "...", "private_key_path": "~/.asc/AuthKey_XXXX.p8"}
Env vars ASC_KEY_ID, ASC_ISSUER_ID and ASC_PRIVATE_KEY_PATH override the file.
Keep the config and .p8 outside the repository.

Requires the `cryptography` package. Only run writes you are authorized to make,
and GET each changed resource afterward to verify the stored values.
"""

import argparse
import base64
import json
import os
from pathlib import Path
import sys
import time
from urllib.error import HTTPError, URLError
from urllib.request import Request, urlopen

from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec
from cryptography.hazmat.primitives.asymmetric.utils import decode_dss_signature


def b64(value):
    return base64.urlsafe_b64encode(value).rstrip(b'=').decode('ascii')


def load_config():
    path = Path(os.environ.get('ASC_CONFIG', '~/.asc/config.json')).expanduser()
    config = json.loads(path.read_text(encoding='utf-8-sig')) if path.exists() else {}
    key_id = os.environ.get('ASC_KEY_ID') or config.get('key_id')
    issuer = os.environ.get('ASC_ISSUER_ID') or config.get('issuer_id')
    key_path = os.environ.get('ASC_PRIVATE_KEY_PATH') or config.get('private_key_path')
    if not all((key_id, issuer, key_path)):
        raise ValueError(f'Missing key_id, issuer_id or private_key_path (config: {path})')
    key = serialization.load_pem_private_key(Path(key_path).expanduser().read_bytes(), password=None)
    if not isinstance(key, ec.EllipticCurvePrivateKey) or not isinstance(key.curve, ec.SECP256R1):
        raise ValueError('ASC key must be an EC P-256 private key')
    return key_id, issuer, key


def make_token(key_id, issuer, key):
    now = int(time.time())
    header = b64(json.dumps({'alg': 'ES256', 'kid': key_id, 'typ': 'JWT'}, separators=(',', ':')).encode())
    # Apple allows at most 20 minutes; 10 leaves room for clock skew.
    payload = b64(json.dumps({'iss': issuer, 'iat': now, 'exp': now + 600, 'aud': 'appstoreconnect-v1'},
                             separators=(',', ':')).encode())
    message = f'{header}.{payload}'.encode('ascii')
    # ES256 JWTs need the raw r||s signature, not DER.
    r, s = decode_dss_signature(key.sign(message, ec.ECDSA(hashes.SHA256())))
    return message.decode('ascii') + '.' + b64(r.to_bytes(32, 'big') + s.to_bytes(32, 'big'))


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('method', choices=('GET', 'POST', 'PATCH', 'DELETE'))
    parser.add_argument('path', help='API path beginning with /v1/ or /v2/')
    args = parser.parse_args()
    if not args.path.startswith(('/v1/', '/v2/')) or '\n' in args.path or '\r' in args.path:
        parser.error('path must begin with /v1/ or /v2/')

    try:
        token = make_token(*load_config())
    except (OSError, ValueError, json.JSONDecodeError) as exc:
        print(f'Configuration error: {exc}', file=sys.stderr)
        return 2

    body = None
    if args.method in ('POST', 'PATCH'):
        try:
            body = json.dumps(json.load(sys.stdin), ensure_ascii=False).encode('utf-8')
        except (ValueError, OSError) as exc:
            print(f'Invalid JSON on stdin: {exc}', file=sys.stderr)
            return 2

    request = Request('https://api.appstoreconnect.apple.com' + args.path, data=body, method=args.method,
                      headers={'Authorization': 'Bearer ' + token, 'Content-Type': 'application/json'})
    try:
        with urlopen(request, timeout=30) as response:
            print(f'HTTP {response.status}')
            result = response.read().decode('utf-8')
    except HTTPError as exc:
        print(f'HTTP {exc.code}', file=sys.stderr)
        print(exc.read().decode('utf-8', errors='replace'), file=sys.stderr)
        return 1
    except URLError as exc:
        print(f'Connection error: {exc.reason}', file=sys.stderr)
        return 1
    if result:
        print(result)
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
