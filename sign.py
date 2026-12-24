#!/usr/bin/python3
"""Sign local Tog builds with one persistent identity. Never change system trust."""

import fcntl
import os
import re
import secrets
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path.home() / "Library/Application Support/Tog/Signing"
CHAIN = ROOT / "Tog.keychain-db"
ITEM = ["-s", "com.fiersity.Tog.local-signing", "-a", "signing"]
SECURITY = "/usr/bin/security"
OPENSSL = "/usr/bin/openssl"
CONFIG = """[req]
distinguished_name=dn
x509_extensions=ext
[dn]
[ext]
basicConstraints=critical,CA:false
keyUsage=critical,digitalSignature
extendedKeyUsage=critical,codeSigning
"""


def secret_command(*args):
    # security's interactive mode keeps generated passwords out of process arguments.
    if any(re.search(r'["\\\r\n]', arg) for arg in args):
        raise SystemExit("Unsupported characters in signing path")
    line = " ".join('"' + arg + '"' for arg in args)
    result = subprocess.run([SECURITY, "-i"], input=line + "\n", text=True, capture_output=True)
    if result.returncode:
        raise SystemExit(f"Keychain operation failed: {args[0]} ({result.returncode})")


def password():
    result = subprocess.run([SECURITY, "find-generic-password", *ITEM, "-w"], capture_output=True)
    if result.returncode == 44:
        return None
    result.check_returncode()
    value = result.stdout.decode().strip()
    if not re.fullmatch("[0-9a-f]{64}", value):
        raise SystemExit("Unexpected local keychain credential")
    return value


def initialize():
    if CHAIN.exists() or password() is not None:
        raise SystemExit("Signing data already exists. Refusing to replace an identity.")
    with tempfile.TemporaryDirectory(dir=ROOT) as tmp:
        folder = Path(tmp)
        (folder / "config").write_text(CONFIG)
        transport = secrets.token_hex(32)
        subprocess.run([OPENSSL, "req", "-new", "-x509", "-newkey", "rsa:3072", "-sha256",
                        "-keyout", "key", "-out", "cert", "-days", "3650",
                        "-subj", "/CN=Tog Local Code Signing/", "-config", "config",
                        "-passout", "stdin"], cwd=tmp, input=transport + "\n", text=True, check=True)
        subprocess.run([OPENSSL, "pkcs12", "-export", "-in", "cert", "-inkey", "key",
                        "-out", "identity.p12", "-passin", "stdin", "-passout", "stdin"],
                       cwd=tmp, input=(transport + "\n") * 2, text=True, check=True)
        unlock = secrets.token_hex(32)
        secret_command("create-keychain", "-p", unlock, str(CHAIN))
        try:
            secret_command("unlock-keychain", "-p", unlock, str(CHAIN))
            secret_command("import", str(folder / "identity.p12"), "-k", str(CHAIN),
                           "-f", "pkcs12", "-x", "-P", transport, "-T", "/usr/bin/codesign")
            secret_command("set-key-partition-list", "-S", "apple-tool:,apple:", "-s",
                           "-k", unlock, str(CHAIN))
            secret_command("add-generic-password", *ITEM, "-w", unlock)
        except BaseException:
            subprocess.run([SECURITY, "delete-keychain", str(CHAIN)], check=True)
            raise
        subprocess.run([SECURITY, "lock-keychain", str(CHAIN)], check=True)
    print("Created a local signing identity. No certificate trust settings changed.")


def sign(app):
    unlock = password()
    if not CHAIN.is_file() or not unlock:
        raise SystemExit("Missing signing identity. For initial setup use sign.py --init.")
    secret_command("unlock-keychain", "-p", unlock, str(CHAIN))
    try:
        result = subprocess.check_output([SECURITY, "find-identity", "-p", "codesigning",
                                          str(CHAIN)], text=True)
        matches = re.findall(r'([A-F0-9]{40}) "Tog Local Code Signing"', result)
        if len(matches) != 1 or "CSSMERR_TP_CERT_EXPIRED" in result:
            raise SystemExit("No unique usable Tog local identity")
        subprocess.run(["/usr/bin/codesign", "--force", "--deep", "--timestamp=none",
                        "--keychain", str(CHAIN), "--sign", matches[0], app], check=True)
    finally:
        subprocess.run([SECURITY, "lock-keychain", str(CHAIN)], check=True)


if __name__ == "__main__":
    os.umask(0o077)
    ROOT.mkdir(parents=True, exist_ok=True)
    with (ROOT / "sign.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        if sys.argv[1:] == ["--init"]:
            initialize()
        elif len(sys.argv) == 2 and Path(sys.argv[1]).name == "Tog.app":
            sign(sys.argv[1])
        else:
            raise SystemExit("Usage: sign.py --init | /path/to/Tog.app")
