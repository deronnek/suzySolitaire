# Makes sure the scripts that call Apple's and Google's APIs do so over TLS with a post-quantum key exchange
# (X25519MLKEM768, which both offer), so recorded traffic can't be decrypted later by a quantum computer.  That needs
# Python built with OpenSSL 3.5 or later; the Python macOS ships with uses LibreSSL, which can't.  Under such a Python,
# the script runs itself again with Homebrew's (brew install python), or PQ_PYTHON if set.  ALLOW_CLASSIC_TLS=1 skips
# the check.

import os, ssl, sys

CANDIDATES = ["/opt/homebrew/bin/python3", "/usr/local/bin/python3"]


def supports_post_quantum(version_info=ssl.OPENSSL_VERSION_INFO, name=ssl.OPENSSL_VERSION):
    return not name.startswith("LibreSSL") and version_info >= (3, 5)


def require_post_quantum():
    if supports_post_quantum() or os.environ.get("ALLOW_CLASSIC_TLS") == "1":
        return
    script = os.path.abspath(sys.argv[0]) if sys.argv and sys.argv[0] else ""
    # Only a script run from a file can be run again; going round again under the same Python would loop
    if os.path.isfile(script) and os.environ.get("PQ_TLS_REEXEC") != "1":
        for python in [os.environ.get("PQ_PYTHON")] + CANDIDATES:
            if python and os.access(python, os.X_OK):
                os.environ["PQ_TLS_REEXEC"] = "1"
                os.execv(python, [python, script] + sys.argv[1:])
    sys.exit(f"This Python's TLS ({ssl.OPENSSL_VERSION}) has no post-quantum key exchange.  Install Python built with "
             "OpenSSL 3.5 or later (brew install python), or set PQ_PYTHON to one, or ALLOW_CLASSIC_TLS=1 to go ahead anyway.")
