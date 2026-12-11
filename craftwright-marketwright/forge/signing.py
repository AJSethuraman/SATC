"""Signed messages from the gaming PC to the Forge, sent over Taildrop: code updates and job requests. The owner,
6 Dec 2026: "i need you to run things on the forge or request permission or make it easy ... would prefer i dont
have to do anything there".

The key is 32 random bytes, kept on the two machines only: the gaming PC's %USERPROFILE%\\.marketwright-forge\\key and
the Forge's <data>\\forge.key. Never in the repository. A message is accepted only with a signature (HMAC-SHA256) made
with that key, and only when it is newer than the last one of its kind accepted (forge.py keeps that), so the same
message sent again does nothing.

  An update is a zip: forge/<name>.py or .md files, manifest.json ({"t": time, "files": {name: sha256}}) and
  manifest.sig (the manifest's signature). Every file must be in the manifest with its hash, and nothing else in the
  zip.
  A request is a text file: one line of JSON ({"t": time, "job": name, "args": {...}}), then its signature.
"""
import hashlib
import hmac
import io
import json
import os
import re
import secrets
import zipfile
import zlib

JOBS = ('status', 'backtest', 'rebuild', 'market', 'gaps', 'archive')
NAME = re.compile(r'^forge/[a-z_]+\.(py|md)$', re.IGNORECASE)
NAMES = re.compile(r"^[A-Za-z' ,-]{0,200}$")       # characters' names, for the back test


class Refused(Exception):
    pass


def read_key(path):
    try:
        with open(path, encoding='ascii') as f:
            text = f.read().strip()
        key = bytes.fromhex(text)
    except (OSError, ValueError):
        return None
    return key if len(key) >= 32 else None


def new_key(path):
    """A key at path, unless there is one: True when made."""
    if read_key(path):
        return False
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, 'w', encoding='ascii') as f:
        f.write(secrets.token_hex(32) + '\n')
    return True


def sign(key, data):
    return hmac.new(key, data, hashlib.sha256).hexdigest()


def _check(key, data, sig):
    # as bytes: two strs are compared only when both are ASCII, and a signature that isn't is a TypeError, not a no
    return hmac.compare_digest(sign(key, data).encode('ascii'), (sig or '').strip().encode('utf-8', 'replace'))


def _sha(data):
    return hashlib.sha256(data).hexdigest()


# ---------------------------------------------------------------------------------------------------------------
def make_update(key, src_dir, names, t):
    """The bytes of a signed update zip of the named files in src_dir."""
    files = {}
    for n in names:
        with open(os.path.join(src_dir, n), 'rb') as f:
            files['forge/' + n] = f.read()
    manifest = json.dumps({'t': int(t), 'files': {k: _sha(v) for k, v in sorted(files.items())}},
                          sort_keys=True).encode('utf-8')
    out = io.BytesIO()
    with zipfile.ZipFile(out, 'w', zipfile.ZIP_DEFLATED) as z:
        for k, v in sorted(files.items()):
            z.writestr(k, v)
        z.writestr('manifest.json', manifest)
        z.writestr('manifest.sig', sign(key, manifest))
    return out.getvalue()


def open_update(key, path):
    """(t, { 'name.py': bytes }) from a signed update zip, or Refused saying why."""
    try:
        z = zipfile.ZipFile(path)
    except (OSError, zipfile.BadZipFile) as e:
        raise Refused('not a zip: %s' % e)
    try:
        return _open_update(key, z)
    except (OSError, EOFError, KeyError, NotImplementedError, RuntimeError, zipfile.BadZipFile, zlib.error) as e:
        raise Refused('a zip that cannot be read: %s' % e)   # a member damaged, cut short, or locked with a password


def _open_update(key, z):
    with z:
        names = set(z.namelist())
        if 'manifest.json' not in names or 'manifest.sig' not in names:
            raise Refused('no manifest (not a signed update)')
        manifest = z.read('manifest.json')
        if not _check(key, manifest, z.read('manifest.sig').decode('ascii', 'replace')):
            raise Refused('the signature does not match the key')
        try:
            m = json.loads(manifest.decode('utf-8'))
            t, listed = int(m['t']), dict(m['files'])
        except (ValueError, KeyError, TypeError) as e:
            raise Refused('a manifest that cannot be read: %s' % e)
        extra = names - set(listed) - {'manifest.json', 'manifest.sig'}
        if extra:
            raise Refused('files not in the manifest: %s' % ', '.join(sorted(extra)))
        out = {}
        for name, digest in listed.items():
            if not NAME.match(name):
                raise Refused('a name it will not write: %r' % name)
            if name not in names:
                raise Refused('missing: %s' % name)
            data = z.read(name)
            if _sha(data) != digest:
                raise Refused('changed since it was signed: %s' % name)
            out[name.split('/', 1)[1]] = data
    if not out:
        raise Refused('no files')
    return t, out


# ---------------------------------------------------------------------------------------------------------------
def make_request(key, job, t, args=None):
    line = json.dumps({'t': int(t), 'job': job, 'args': args or {}}, sort_keys=True)
    return line + '\n' + sign(key, line.encode('utf-8')) + '\n'


def open_request(key, text):
    """{ t, job, args } from a signed request, or Refused saying why."""
    lines = (text or '').strip().split('\n')
    if len(lines) != 2:
        raise Refused('not a request')
    line = lines[0].strip()
    if not _check(key, line.encode('utf-8'), lines[1]):
        raise Refused('the signature does not match the key')
    try:
        r = json.loads(line)
        t, job, args = int(r['t']), str(r['job']), dict(r.get('args') or {})
    except (ValueError, KeyError, TypeError) as e:
        raise Refused('a request that cannot be read: %s' % e)
    if job not in JOBS:
        raise Refused('not a job it runs: %r' % job)
    names = str(args.get('names', ''))
    if not NAMES.match(names):
        raise Refused('names with characters it will not pass on')
    return {'t': t, 'job': job, 'args': {'names': names} if names else {}}
