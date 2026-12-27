import os
import io
import uuid
import logging
from typing import Optional, Tuple

from fastapi import UploadFile, HTTPException, status
from PIL import Image, UnidentifiedImageError
from supabase import create_client, Client

from app.core.config import settings

logger = logging.getLogger(__name__)

JPEG_MAGIC = b"\xff\xd8\xff"
PNG_MAGIC = b"\x89PNG\r\n\x1a\n"

Image.MAX_IMAGE_PIXELS = 10_000_000
MAX_IMAGE_DIMENSION = 4096

SUPABASE_MARKER = "supabase:"


class SecureUploadService:

    def __init__(
        self,
        upload_dir: str = settings.UPLOAD_DIR,
        max_bytes: int = settings.MAX_UPLOAD_SIZE_BYTES
    ):
        self.upload_dir = upload_dir
        self.hazards_dir = os.path.join(upload_dir, "hazards")
        self.max_bytes = max_bytes
        self._supabase_client = None

        self._ensure_directories()

    def _ensure_directories(self):
        os.makedirs(self.hazards_dir, exist_ok=True)

    def _get_supabase_client(self) -> Optional[Client]:
        url = settings.SUPABASE_URL.strip()
        key = settings.SUPABASE_SECRET_KEY.strip()

        if not url and not key:
            return None

        if not url or not key:
            raise RuntimeError(
                "Both SUPABASE_URL and SUPABASE_SECRET_KEY must be configured."
            )

        if self._supabase_client is None:
            self._supabase_client = create_client(url, key)

        return self._supabase_client

    async def validate_and_save_hazard_photo(
        self,
        photo: UploadFile
    ) -> Tuple[str, Optional[str]]:

        if not photo or not photo.filename:
            raise HTTPException(
                status_code=400,
                detail="Empty or missing photo payload."
            )

        try:
            content = await photo.read(self.max_bytes + 1)
        except Exception:
            logger.exception("Failed to read uploaded photo")
            raise HTTPException(
                status_code=400,
                detail="Could not read uploaded photo payload."
            )

        if not content:
            raise HTTPException(
                status_code=400,
                detail="Uploaded image file is empty."
            )

        if len(content) > self.max_bytes:
            raise HTTPException(
                status_code=400,
                detail=f"Uploaded photo exceeds maximum allowed size of {self.max_bytes // (1024 * 1024)} MB."
            )

        if content.startswith(JPEG_MAGIC):
            ext = ".jpg"
            content_type = "image/jpeg"
        elif content.startswith(PNG_MAGIC):
            ext = ".png"
            content_type = "image/png"
        else:
            raise HTTPException(
                status_code=400,
                detail="Only authentic JPEG and PNG images are accepted."
            )

        try:
            with Image.open(io.BytesIO(content)) as img_verify:
                img_verify.verify()

            with Image.open(io.BytesIO(content)) as img:
                width, height = img.size

                if width > MAX_IMAGE_DIMENSION or height > MAX_IMAGE_DIMENSION:
                    raise HTTPException(
                        status_code=400,
                        detail="Image dimensions exceed the allowed limit."
                    )

                out_buffer = io.BytesIO()

                if ext == ".jpg":
                    if img.mode in ("RGBA", "P", "LA"):
                        img = img.convert("RGB")

                    img.save(
                        out_buffer,
                        format="JPEG",
                        quality=85,
                        optimize=True
                    )
                else:
                    img.save(
                        out_buffer,
                        format="PNG",
                        optimize=True
                    )

                sanitized_bytes = out_buffer.getvalue()

        except HTTPException:
            raise
        except (UnidentifiedImageError, OSError, SyntaxError):
            raise HTTPException(
                status_code=400,
                detail="Malformed or unreadable image."
            )
        except Exception:
            logger.exception("Image processing failed")
            raise HTTPException(
                status_code=400,
                detail="Failed to process uploaded image."
            )

        safe_filename = f"{uuid.uuid4().hex}{ext}"

        # Supabase Storage (production)
        try:
            client = self._get_supabase_client()

            if client:
                storage_path = f"hazards/{safe_filename}"

                client.storage.from_(
                    settings.SUPABASE_STORAGE_BUCKET
                ).upload(
                    storage_path,
                    sanitized_bytes,
                    file_options={
                        "content-type": content_type,
                        "upsert": "false"
                    }
                )

                public_url = client.storage.from_(
                    settings.SUPABASE_STORAGE_BUCKET
                ).get_public_url(storage_path)

                return public_url, f"{SUPABASE_MARKER}{storage_path}"

        except Exception:
            logger.exception("Supabase photo upload failed")
            raise HTTPException(
                status_code=500,
                detail="Unable to store photo in permanent storage."
            )

        # Local storage fallback (development only)
        abs_path = os.path.join(self.hazards_dir, safe_filename)
        rel_url = f"/uploads/hazards/{safe_filename}"

        try:
            with open(abs_path, "wb") as f:
                f.write(sanitized_bytes)
        except OSError:
            logger.exception("Local photo storage failed")
            raise HTTPException(
                status_code=500,
                detail="Unable to store uploaded photo."
            )

        return rel_url, abs_path

    def remove_file(self, storage_reference: Optional[str]):

        if not storage_reference:
            return

        # Remove Supabase object if database insertion fails
        if storage_reference.startswith(SUPABASE_MARKER):
            storage_path = storage_reference[len(SUPABASE_MARKER):]

            try:
                client = self._get_supabase_client()

                if client:
                    client.storage.from_(
                        settings.SUPABASE_STORAGE_BUCKET
                    ).remove([storage_path])

            except Exception:
                logger.exception("Failed to remove Supabase photo")

            return

        # Remove local file
        if os.path.exists(storage_reference):
            try:
                os.remove(storage_reference)
            except OSError:
                logger.exception("Failed to remove local photo")


upload_service = SecureUploadService()