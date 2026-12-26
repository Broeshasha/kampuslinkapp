"""Founder helper: puts the backup secrets into GitHub. Run once, on the founder's PC:   python tools\\backup\\setup_secrets.py

Nothing secret is shown, written to a file or put in a command line. Right-click = paste (nothing appears: normal).
Needs `gh` (already logged in). Safe to run again: --only NAME sets one secret again.
"""
import argparse
import base64
import getpass
import hashlib
import hmac
import re
import secrets
import subprocess
import sys

REPO = "Broeshasha/kampuslinkapp"


def scram(password, salt=None, rounds=4096):
    """The scrambled form PostgreSQL stores (RFC 5802): the SQL editor and its history never see the password itself."""
    salt = salt or secrets.token_bytes(16)
    salted = hashlib.pbkdf2_hmac("sha256", password.encode("ascii"), salt, rounds)
    stored = hashlib.sha256(hmac.new(salted, b"Client Key", hashlib.sha256).digest()).digest()
    server = hmac.new(salted, b"Server Key", hashlib.sha256).digest()
    b = lambda x: base64.b64encode(x).decode()  # noqa: E731
    return f"SCRAM-SHA-256${rounds}:{b(salt)}${b(stored)}:{b(server)}"


def put(name, value):
    r = subprocess.run(["gh", "secret", "set", name, "-R", REPO], input=value.encode(), capture_output=True)
    if r.returncode:
        sys.exit(f"STOP: GitHub did not accept {name}. Is `gh auth status` fine?")
    print(f"  {name}: saved in GitHub")


def clip(text):
    subprocess.run(["clip"], input=text.encode("ascii"), check=True)


def ask(text, pattern, hidden=True):
    while True:
        v = (getpass.getpass if hidden else input)(text).strip()
        if re.fullmatch(pattern, v):
            return v
        print("  This does not look right. Copy it again.")


def passphrase():
    print("\n1) BACKUP PASSPHRASE. Without it nobody can open the backups, not even us; GitHub never shows a secret again.")
    p = secrets.token_urlsafe(36)
    clip(p)
    print("  It is in your clipboard now. Paste it in your password manager (or on paper) under the name 'Fhemt backup'.")
    while getpass.getpass("  Now copy it back FROM THERE and right-click here to prove it is stored: ").strip() != p:
        print("  Not the same. Copy it again from your password manager.")
    put("BACKUP_PASSPHRASE", p)
    clip(" ")


def r2_keys():
    print("\n2) CLOUDFLARE KEY for the bucket kl-db-backup (R2 > Manage API tokens).")
    put("BACKUP_R2_ACCESS_KEY_ID", ask("  Access Key ID: ", r"[0-9a-f]{32}"))
    put("BACKUP_R2_SECRET", ask("  Secret Access Key: ", r"[0-9a-f]{64}"))


def database():
    print("\n3) DATABASE. Supabase > Connect > Session pooler. Copy only the host (it ends with .pooler.supabase.com).")
    put("BACKUP_DB_HOST", ask("  Host: ", r"[a-z0-9-]+\.pooler\.supabase\.com", hidden=False))
    p = secrets.token_urlsafe(36)
    put("BACKUP_DB_PASSWORD", p)
    clip(f"alter role kl_backup with login password '{scram(p)}';")
    print("  One line is in your clipboard. Paste it in the Supabase SQL editor and press RUN (SQL 238 must have run before).")
    input("  Press Enter when it says Success: ")
    clip(" ")


if __name__ == "__main__":
    a = argparse.ArgumentParser()
    a.add_argument("--only", choices=["passphrase", "r2", "database"])
    a = a.parse_args()
    steps = {"passphrase": passphrase, "r2": r2_keys, "database": database}
    for k, f in steps.items():
        if a.only in (None, k):
            f()
    print("\nDone. Tell Claude: the backup secrets are in.")
