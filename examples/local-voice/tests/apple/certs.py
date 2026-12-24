# SPDX-License-Identifier: MIT
"""One-shot loopback certificate material for offline tests."""

import os
import secrets
import shutil
import subprocess
from pathlib import Path


def create(directory: Path, environment: dict[str, str]) -> None:
    openssl = shutil.which("openssl")
    if openssl is None:
        raise RuntimeError("openssl is required")

    def call(*args: str) -> None:
        result = subprocess.run(
            [openssl, *args],
            check=False,
            cwd=directory,
            env=environment,
            stdin=subprocess.DEVNULL,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.PIPE,
            timeout=10,
        )
        if result.returncode:
            raise RuntimeError("temporary certificate setup failed")

    def write(name: str, data: str) -> None:
        (directory / name).write_text(data, encoding="ascii")

    write(
        "root.cnf",
        """[req]
prompt=no
distinguished_name=subject
x509_extensions=authority
[subject]
CN=Ephemeral Vey Loopback Test
[authority]
basicConstraints=critical,CA:TRUE,pathlen:0
keyUsage=critical,keyCertSign,cRLSign
subjectKeyIdentifier=hash
authorityKeyIdentifier=keyid:always
""",
    )
    for name in ["root", "unrelated"]:
        call(
            "req",
            "-new",
            "-x509",
            "-nodes",
            "-newkey",
            "rsa:2048",
            "-config",
            "root.cnf",
            "-sha256",
            "-days",
            "1",
            "-set_serial",
            str(secrets.randbits(120) + 1),
            "-keyout",
            f"{name}-key.pem",
            "-out",
            f"{name}.pem",
        )
        call("x509", "-in", f"{name}.pem", "-outform", "der", "-out", f"{name}.der")
    for name, host in [("server", "127.0.0.1"), ("mismatch", "127.0.0.2")]:
        write(
            "leaf.cnf",
            f"""[req]
prompt=no
distinguished_name=subject
[subject]
CN={host}
[leaf]
basicConstraints=critical,CA:FALSE
keyUsage=critical,digitalSignature,keyEncipherment
extendedKeyUsage=serverAuth
subjectKeyIdentifier=hash
authorityKeyIdentifier=keyid:always
subjectAltName=IP:{host}
""",
        )
        call(
            "req",
            "-new",
            "-nodes",
            "-newkey",
            "rsa:2048",
            "-config",
            "leaf.cnf",
            "-keyout",
            f"{name}-key.pem",
            "-out",
            f"{name}.csr",
        )
        call(
            "x509",
            "-req",
            "-CA",
            "root.pem",
            "-CAkey",
            "root-key.pem",
            "-days",
            "1",
            "-sha256",
            "-set_serial",
            str(secrets.randbits(120) + 1),
            "-extfile",
            "leaf.cnf",
            "-extensions",
            "leaf",
            "-in",
            f"{name}.csr",
            "-out",
            f"{name}.pem",
        )
        call("verify", "-CAfile", "root.pem", f"{name}.pem")
        os.chmod(directory / f"{name}-key.pem", 0o600)
    for name in ["root", "unrelated"]:
        (directory / f"{name}-key.pem").unlink()
