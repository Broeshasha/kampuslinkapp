"""Packing: gzip, then GnuPG AES-256 with the passphrase (standard tools: `gpg -d file | gunzip` opens a file without this code)."""
import gzip
import os
import shutil
import subprocess
import tempfile


class BoxError(Exception):
    pass


class Box:
    def __init__(self, passphrase):
        if len(passphrase or "") < 20:
            raise BoxError("BACKUP_PASSPHRASE is missing or shorter than 20 characters")
        self.pw = passphrase.encode("utf-8") + b"\n"
        self.gpg = shutil.which("gpg")
        if not self.gpg:
            raise BoxError("gpg is not installed")
        self.dir = tempfile.mkdtemp(prefix="klb")
        os.chmod(self.dir, 0o700)

    def _run(self, args, data):
        # passphrase on stdin (never in the command line); the data goes through a file inside our own folder
        src, dst = os.path.join(self.dir, "in"), os.path.join(self.dir, "out")
        with open(src, "wb") as f:
            f.write(data)
        if os.path.exists(dst):
            os.remove(dst)
        r = subprocess.run([self.gpg, "--homedir", ".", "--batch", "--yes", "--quiet", "--no-tty", "--pinentry-mode", "loopback",
                            "--passphrase-fd", "0", "-o", "out", *args, "in"], input=self.pw, capture_output=True, cwd=self.dir)
        os.remove(src)
        if r.returncode or not os.path.exists(dst):
            raise BoxError("gpg could not open or make a file (wrong passphrase or damaged file)")
        with open(dst, "rb") as f:
            out = f.read()
        os.remove(dst)
        return out

    def seal(self, data):
        return self._run(["--symmetric", "--cipher-algo", "AES256", "--s2k-digest-algo", "SHA512", "--compress-algo", "none"],
                         gzip.compress(data, 9, mtime=0))

    def open(self, data):
        return gzip.decompress(self._run(["--decrypt"], data))

    def close(self):
        subprocess.run([shutil.which("gpgconf") or "gpgconf", "--homedir", ".", "--kill", "all"], cwd=self.dir, capture_output=True) \
            if shutil.which("gpgconf") else None
        shutil.rmtree(self.dir, ignore_errors=True)
