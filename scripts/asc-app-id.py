"""App Store Connect API で bundle ID からアプリの番号（Apple ID）を調べて標準出力に出す。

    python3 -I scripts/asc-app-id.py <キー ID> <Issuer ID> <.p8 のパス> <bundle ID>

API キー（.p8・ES256）で JWT を作り、GET /v1/apps?filter[bundleId]=… を呼ぶ。外部のライブラリは使わない
（署名は openssl コマンド）。見つからなければ何も出さない（理由は標準エラーに出す）。
"""
import base64
import json
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request


def b64(data):
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode()


def der_to_raw(der):
    """ECDSA の署名（DER の SEQUENCE { INTEGER r, INTEGER s }）を JWT 用の r||s（各 32 バイト）にする。"""
    if der[0] != 0x30:
        raise ValueError("not a DER sequence")
    i = 2 if der[1] < 0x80 else 2 + (der[1] & 0x7F)
    parts = []
    for _ in range(2):
        if der[i] != 0x02:
            raise ValueError("not a DER integer")
        n = der[i + 1]
        value = der[i + 2:i + 2 + n].lstrip(b"\0")
        if len(value) > 32:
            raise ValueError("integer too long for P-256")
        parts.append(value.rjust(32, b"\0"))
        i += 2 + n
    return parts[0] + parts[1]


def make_jwt(key_id, issuer, key_path, now=None):
    now = int(time.time()) if now is None else now
    head = b64(json.dumps({"alg": "ES256", "kid": key_id, "typ": "JWT"}).encode())
    body = b64(json.dumps({"iss": issuer, "iat": now, "exp": now + 600, "aud": "appstoreconnect-v1"}).encode())
    signing_input = (head + "." + body).encode()
    der = subprocess.run(["openssl", "dgst", "-sha256", "-sign", key_path],
                         input=signing_input, capture_output=True, check=True).stdout
    return signing_input.decode() + "." + b64(der_to_raw(der))


def find_app_id(token, bundle_id):
    query = urllib.parse.urlencode({"filter[bundleId]": bundle_id, "fields[apps]": "bundleId,name"})
    req = urllib.request.Request("https://api.appstoreconnect.apple.com/v1/apps?" + query,
                                 headers={"Authorization": "Bearer " + token})
    try:
        with urllib.request.urlopen(req, timeout=60) as res:
            data = json.load(res)
    except urllib.error.HTTPError as e:
        sys.stderr.write("App Store Connect API: HTTP %d %s\n" % (e.code, e.read().decode(errors="replace")[:500]))
        return None
    for app in data.get("data", []):
        attrs = app.get("attributes", {})
        if attrs.get("bundleId") == bundle_id:
            sys.stderr.write("アプリ: %s（%s）\n" % (attrs.get("name", ""), app.get("id")))
            return app.get("id")
    sys.stderr.write("App Store Connect API: %s のアプリがない\n" % bundle_id)
    return None


def main(argv):
    if len(argv) != 5:
        sys.stderr.write(__doc__)
        return 2
    key_id, issuer, key_path, bundle_id = argv[1:5]
    app_id = find_app_id(make_jwt(key_id, issuer, key_path), bundle_id)
    if app_id:
        print(app_id)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
