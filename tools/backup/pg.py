"""psql helper shared by the backup and the restore. Never prints rows, addresses or passwords: errors are SQLSTATE codes only."""
import json
import os
import re
import shutil
import subprocess
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
MARK = "@@done@@"


class PgError(Exception):
    pass


def tool(name):
    d = os.environ.get("PGBIN")
    if d:
        p = os.path.join(d, name + (".exe" if os.name == "nt" else ""))
        if os.path.exists(p):
            return p
    p = shutil.which(name)
    if not p:
        raise PgError(f"{name} is not installed")
    return p


def reason(text):
    """A safe reason out of a psql / pg_dump error text."""
    m = re.search(r"(?:ERROR|FATAL):\s+([0-9A-Z]{5})\b", text)
    if m:
        return f"SQLSTATE {m.group(1)}"
    for word, say in (("password authentication", "wrong password"), ("SASL", "wrong password"), ("enant or user not found", "wrong host or user"),
                      ("ENOTFOUND", "wrong host or user"), ("translate host name", "wrong host"), ("timeout", "timeout"), ("timed out", "timeout"),
                      ("server version mismatch", "pg_dump is older than the server"), ("permission denied", "permission denied"),
                      ("max clients", "too many connections"), ("connection", "connection lost or refused")):
        if word in text:
            return say
    return "unknown reason"


class Session:
    """One psql process = one connection = one transaction snapshot."""

    def __init__(self, env):
        self.err = tempfile.TemporaryFile()
        e = {**os.environ, "PGCLIENTENCODING": "UTF8", "PGCONNECT_TIMEOUT": "30", **env}
        self.p = subprocess.Popen([tool("psql"), "-X", "-q", "-A", "-t", "-v", "ON_ERROR_STOP=1", "-v", "VERBOSITY=sqlstate"],
                                  stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=self.err, env=e)
        self.read = 0

    def run(self, sql):
        """Runs SQL (or one \\copy line) and gives the output lines."""
        out = []
        try:
            self.p.stdin.write((sql.rstrip() + f"\n\\echo {MARK}\n").encode("utf-8"))
            self.p.stdin.flush()
        except OSError:
            self._fail()
        while True:
            line = self.p.stdout.readline()
            if not line:
                self._fail()
            self.read += len(line)
            s = line.decode("utf-8").rstrip("\r\n")
            if s == MARK:
                return out
            if s:
                out.append(s)

    def json(self, select):
        return [json.loads(x) for x in self.run(f"{select};")]

    def _fail(self):
        self.p.wait()
        self.err.seek(0)
        raise PgError(f"psql: {reason(self.err.read().decode('utf-8', 'replace'))}")

    def close(self):
        try:
            self.p.stdin.close()
            self.p.wait(30)
        except (OSError, subprocess.TimeoutExpired):
            self.p.kill()
        self.p.stdout.close()
        self.err.close()


SETTINGS = ("set timezone = 'UTC'; set datestyle = 'ISO, MDY'; set intervalstyle = 'postgres'; set bytea_output = 'hex'; "
            "set extra_float_digits = 1; set statement_timeout = '15min'; set search_path = pg_catalog; set row_security = off;")


def ident(s):
    return '"' + s.replace('"', '""') + '"'


def full(t):
    s, n = t.split(".", 1)
    return f"{ident(s)}.{ident(n)}"


def lit(s):
    return "'" + s.replace("'", "''") + "'"


def parts_sql(table, rule):
    """(from clause, part key expression) of a table: whole ('*'), by UTC day, or by module."""
    src = f"from only {full(table)} t"
    if not rule:
        return src, "'*'::text"
    if rule["by"] == "day":
        c = f"t.{ident(rule['col'])}"
        return src, (f"coalesce({c}::text, 'none')" if rule.get("is_date") else f"coalesce(({c} at time zone 'UTC')::date::text, 'none')")
    return f"{src} {rule.get('join', '')}", f"coalesce(({rule['key']})::text, 'none')"


def sums_sql(table, rule):
    """Per part: rows, checksum of all rows (any order), bytes. Computed by the server: only one short line per part travels."""
    src, key = parts_sql(table, rule)
    return (f"select jsonb_build_array(k, count(*), md5(string_agg(h, '' order by h)), sum(b)) from "
            f"(select {key} as k, md5(t::text) as h, octet_length(t::text) as b {src}) z group by k order by k")


def config():
    with open(os.path.join(HERE, "tables.json"), encoding="utf-8") as f:
        return json.load(f)
