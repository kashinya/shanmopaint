"""App Store Connect API で bundle ID からアプリの番号（Apple ID）を調べて標準出力に出す。

    python3 -I scripts/asc-app-id.py <キー ID> <Issuer ID> <.p8 のパス> <bundle ID>
    python3 -I scripts/asc-app-id.py --self-test   … 使い捨ての鍵で、この環境の openssl で JWT を作って確かめるだけ（通信しない）

API キー（.p8・ES256）で JWT を作り、GET /v1/apps?filter[bundleId]=… を呼ぶ。外部のライブラリは使わない
（署名は openssl コマンド）。
終了コード: 0 = 見つけた（番号を出す）か、アプリがない（何も出さない）。3 = 調べられなかった（理由は標準エラー）。
"""
import base64
import http.client
import json
import os
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request


class Failed(Exception):
    """調べられなかった（「アプリがない」とは別）。"""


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


def raw_to_der(raw):
    """der_to_raw の逆（自己テストで openssl に検証させるため）。"""
    def integer(v):
        v = v.lstrip(b"\0") or b"\0"
        if v[0] & 0x80:
            v = b"\0" + v
        return b"\x02" + bytes([len(v)]) + v
    body = integer(raw[:32]) + integer(raw[32:])
    return b"\x30" + bytes([len(body)]) + body


def openssl(args, data=None):
    try:
        return subprocess.run(["openssl"] + args, input=data, capture_output=True, check=True).stdout
    except FileNotFoundError:
        raise Failed("openssl コマンドがない")
    except subprocess.CalledProcessError as e:
        raise Failed("openssl %s が失敗: %s" % (args[0], e.stderr.decode(errors="replace").strip()[:500]))


def make_jwt(key_id, issuer, key_path, now=None):
    now = int(time.time()) if now is None else now
    head = b64(json.dumps({"alg": "ES256", "kid": key_id, "typ": "JWT"}).encode())
    body = b64(json.dumps({"iss": issuer, "iat": now, "exp": now + 600, "aud": "appstoreconnect-v1"}).encode())
    signing_input = (head + "." + body).encode()
    try:
        der = openssl(["dgst", "-sha256", "-sign", key_path], signing_input)
    except Failed as e:
        raise Failed("API キーで JWT に署名できない（ASC_API_KEY が .p8 の中身まるごとか確かめて）。%s" % e)
    return signing_input.decode() + "." + b64(der_to_raw(der))


def find_app_id(token, bundle_id):
    query = urllib.parse.urlencode({"filter[bundleId]": bundle_id, "fields[apps]": "bundleId,name"})
    req = urllib.request.Request("https://api.appstoreconnect.apple.com/v1/apps?" + query,
                                 headers={"Authorization": "Bearer " + token})
    try:
        with urllib.request.urlopen(req, timeout=60) as res:
            data = json.load(res)
    except urllib.error.HTTPError as e:
        detail = e.read().decode(errors="replace")[:500]
        if e.code in (401, 403):
            raise Failed("App Store Connect API がキーを受け付けない（HTTP %d）。ASC_KEY_ID・ASC_ISSUER_ID・ASC_API_KEY と、"
                         "キーのアクセス（App Manager 以上）を確かめて: %s" % (e.code, detail))
        raise Failed("App Store Connect API が HTTP %d を返した（429 や 5xx なら一時的なので、やり直す）: %s" % (e.code, detail))
    except (OSError, http.client.HTTPException, ValueError) as e:
        raise Failed("App Store Connect API に問い合わせられない: %r" % (e,))
    for app in data.get("data", []):
        attrs = app.get("attributes", {})
        if attrs.get("bundleId") == bundle_id:
            sys.stderr.write("アプリ: %s（%s）\n" % (attrs.get("name", ""), app.get("id")))
            return app.get("id")
    sys.stderr.write("App Store Connect API: %s のアプリがない\n" % bundle_id)
    return None


def self_test():
    """使い捨ての P-256 鍵（Apple の .p8 と同じ PKCS#8）で JWT を作り、openssl で署名を検証する。"""
    with tempfile.TemporaryDirectory() as d:
        sec1, key, pub, sig = (os.path.join(d, n) for n in ("ec.pem", "AuthKey_SELFTEST01.p8", "pub.pem", "sig.der"))
        openssl(["ecparam", "-name", "prime256v1", "-genkey", "-noout", "-out", sec1])
        openssl(["pkcs8", "-topk8", "-nocrypt", "-in", sec1, "-out", key])
        openssl(["ec", "-in", key, "-pubout", "-out", pub])
        for i in range(20):
            token = make_jwt("SELFTEST01", "00000000-0000-0000-0000-000000000000", key)
            head, body, s = token.split(".")
            pad = lambda t: t + "=" * (-len(t) % 4)
            assert json.loads(base64.urlsafe_b64decode(pad(head))) == {"alg": "ES256", "kid": "SELFTEST01", "typ": "JWT"}
            claims = json.loads(base64.urlsafe_b64decode(pad(body)))
            assert claims["aud"] == "appstoreconnect-v1" and claims["exp"] - claims["iat"] == 600
            raw = base64.urlsafe_b64decode(pad(s))
            assert len(raw) == 64
            with open(sig, "wb") as f:
                f.write(raw_to_der(raw))
            out = openssl(["dgst", "-sha256", "-verify", pub, "-signature", sig], (head + "." + body).encode())
            assert b"Verified OK" in out, out
    version = openssl(["version"]).decode().strip()
    print("JWT の自己テスト OK（ES256 を 20 回作って検証・%s）" % version)


def main(argv):
    if argv[1:] == ["--self-test"]:
        try:
            self_test()
        except Failed as e:
            sys.stderr.write("JWT の自己テストが通らない: %s\n" % e)
            return 3
        return 0
    if len(argv) != 5:
        sys.stderr.write(__doc__)
        return 2
    key_id, issuer, key_path, bundle_id = argv[1:5]
    try:
        app_id = find_app_id(make_jwt(key_id, issuer, key_path), bundle_id)
    except Failed as e:
        sys.stderr.write("%s\n" % e)
        return 3
    if app_id:
        print(app_id)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
