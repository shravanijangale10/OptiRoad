"""allow landslides without ghat section

Revision ID: 48b0920be7ab
Revises: 11d3c84e3a03
Create Date: 2026-12-24 22:38:31.383859

"""

from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


# revision identifiers, used by Alembic.
revision: str = '48b0920be7ab'
down_revision: Union[str, Sequence[str], None] = '11d3c84e3a03'
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    # Remove the existing foreign key.
    op.drop_constraint(
        'landslide_records_ghat_section_id_fkey',
        'landslide_records',
        type_='foreignkey'
    )

    # Allow landslide records without a Ghat association.
    op.alter_column(
        'landslide_records',
        'ghat_section_id',
        existing_type=sa.UUID(),
        nullable=True
    )

    # Recreate the foreign key with SET NULL.
    op.create_foreign_key(
        'landslide_records_ghat_section_id_fkey',
        'landslide_records',
        'ghat_sections',
        ['ghat_section_id'],
        ['id'],
        ondelete='SET NULL'
    )


def downgrade() -> None:
    # Remove the updated foreign key.
    op.drop_constraint(
        'landslide_records_ghat_section_id_fkey',
        'landslide_records',
        type_='foreignkey'
    )

    # Restore the original NOT NULL constraint.
    op.alter_column(
        'landslide_records',
        'ghat_section_id',
        existing_type=sa.UUID(),
        nullable=False
    )

    # Restore the original CASCADE foreign key.
    op.create_foreign_key(
        'landslide_records_ghat_section_id_fkey',
        'landslide_records',
        'ghat_sections',
        ['ghat_section_id'],
        ['id'],
        ondelete='CASCADE'
    )