import hashlib
import secrets
from typing import Tuple


def hash_password(password: str) -> str:
    """
    Hashes a password securely using PBKDF2-HMAC-SHA256 with 100,000 iterations
    and a cryptographically random 16-byte salt (standard library, zero extra deps).
    Format returned: salt_hex$hash_hex
    """
    salt = secrets.token_bytes(16)
    pw_hash = hashlib.pbkdf2_hmac("sha256", password.encode("utf-8"), salt, 100_000)
    return f"{salt.hex()}${pw_hash.hex()}"


def verify_password(plain_password: str, hashed_password: str) -> bool:
    """
    Verifies a plain password against the stored salt$hash using constant-time comparison.
    """
    try:
        parts = hashed_password.split("$")
        if len(parts) != 2:
            return False
        salt = bytes.fromhex(parts[0])
        expected_hash = parts[1]
        actual_hash = hashlib.pbkdf2_hmac("sha256", plain_password.encode("utf-8"), salt, 100_000).hex()
        return secrets.compare_digest(actual_hash, expected_hash)
    except Exception:
        return False


def generate_session_token() -> str:
    """
    Generates a cryptographically strong random token for user sessions.
    """
    return secrets.token_urlsafe(32)
