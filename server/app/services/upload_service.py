import os
import io
import uuid
import logging
from typing import Optional, Tuple
from fastapi import UploadFile, HTTPException, status
from PIL import Image, UnidentifiedImageError
from app.core.config import settings

logger = logging.getLogger(__name__)

# Magic byte signatures
JPEG_MAGIC = b"\xff\xd8\xff"
PNG_MAGIC = b"\x89PNG\r\n\x1a\n"

# Safeguards against decompression bombs (10 megapixels max, 4096px dimension max)
Image.MAX_IMAGE_PIXELS = 10_000_000
MAX_IMAGE_DIMENSION = 4096


class SecureUploadService:
    def __init__(self, upload_dir: str = settings.UPLOAD_DIR, max_bytes: int = settings.MAX_UPLOAD_SIZE_BYTES):
        self.upload_dir = upload_dir
        self.hazards_dir = os.path.join(upload_dir, "hazards")
        self.max_bytes = max_bytes
        self._ensure_directories()

    def _ensure_directories(self) -> None:
        """Ensures that upload and hazards subdirectories exist with proper permissions."""
        os.makedirs(self.hazards_dir, exist_ok=True)

    async def validate_and_save_hazard_photo(self, photo: UploadFile) -> Tuple[str, str]:
        """
        Validates, decodes, sanitizes, and re-encodes an uploaded photo:
        1. Checks size limit (<= 5 MB) based on actual bytes read.
        2. Inspects magic bytes (JPEG or PNG only; ignores client MIME and extension).
        3. Decodes and verifies entire image payload using Pillow (rejects corrupt/malformed files).
        4. Enforces dimension limits against decompression bombs (<= 4096x4096).
        5. Re-encodes image into clean byte stream, stripping EXIF and malicious metadata.
        6. Generates server-controlled UUID filename (prevents path traversal).
        7. Writes securely to disk with error handling.
        
        Returns:
            Tuple of (relative_url, absolute_disk_path)
        """
        if not photo or not photo.filename:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Empty or missing photo payload."
            )

        # 1. Read content into memory up to max_bytes + 1 to detect oversize without buffering infinite data
        try:
            content = await photo.read(self.max_bytes + 1)
        except Exception as e:
            logger.error("Failed to read uploaded photo: %s", str(e))
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Could not read uploaded photo payload."
            )

        if len(content) == 0:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Uploaded image file is empty (0 bytes)."
            )

        if len(content) > self.max_bytes:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail=f"Uploaded photo exceeds maximum allowed size of {self.max_bytes // (1024 * 1024)} MB."
            )

        # 2. Inspect magic bytes signature
        ext = None
        if content.startswith(JPEG_MAGIC):
            ext = ".jpg"
        elif content.startswith(PNG_MAGIC):
            ext = ".png"
        else:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Invalid image format. Only authentic JPEG and PNG files are accepted."
            )

        # 3. Decode, verify, and re-encode image via Pillow to sanitize metadata
        try:
            # First pass: verify integrity
            with Image.open(io.BytesIO(content)) as img_verify:
                img_verify.verify()

            # Second pass: load, check dimensions, and re-encode
            with Image.open(io.BytesIO(content)) as img:
                width, height = img.size
                if width > MAX_IMAGE_DIMENSION or height > MAX_IMAGE_DIMENSION:
                    raise HTTPException(
                        status_code=status.HTTP_400_BAD_REQUEST,
                        detail=f"Image dimensions ({width}x{height}) exceed maximum allowed limit of {MAX_IMAGE_DIMENSION}x{MAX_IMAGE_DIMENSION}."
                    )

                out_buffer = io.BytesIO()
                if ext == ".jpg":
                    if img.mode in ("RGBA", "P", "LA"):
                        img = img.convert("RGB")
                    img.save(out_buffer, format="JPEG", quality=85, optimize=True)
                else:
                    img.save(out_buffer, format="PNG", optimize=True)

                sanitized_bytes = out_buffer.getvalue()

        except HTTPException:
            raise
        except (UnidentifiedImageError, OSError, SyntaxError) as e:
            logger.warning("Rejected invalid image payload: %s", str(e))
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Malformed or unreadable image payload. The file could not be decoded as a valid image."
            )
        except Exception as e:
            logger.error("Unexpected image processing error: %s", str(e))
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Failed to decode and sanitize image payload."
            )

        # 4. Generate strictly server-controlled UUID filename (prevents path traversal)
        safe_filename = f"{uuid.uuid4().hex}{ext}"
        self._ensure_directories()
        abs_path = os.path.join(self.hazards_dir, safe_filename)
        rel_url = f"/uploads/hazards/{safe_filename}"

        # 5. Write sanitized bytes to disk
        try:
            with open(abs_path, "wb") as f:
                f.write(sanitized_bytes)
        except OSError as e:
            logger.error("Filesystem write failure while saving photo: %s", str(e))
            raise HTTPException(
                status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
                detail="Unable to store photo on server due to a storage write error."
            )

        return rel_url, abs_path

    def remove_file(self, absolute_path: Optional[str]) -> None:
        """Removes a file from disk (e.g. for rollback on failed database insertion)."""
        if absolute_path and os.path.exists(absolute_path):
            try:
                os.remove(absolute_path)
            except OSError as e:
                logger.warning("Failed to remove orphaned file at %s: %s", absolute_path, str(e))


upload_service = SecureUploadService()
