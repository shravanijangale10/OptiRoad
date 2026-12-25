"""add location name to road condition reports

Revision ID: fe4321fa5184
Revises: a1b2c3d4e5f6
"""

from typing import Sequence, Union
from alembic import op
import sqlalchemy as sa

revision: str = 'fe4321fa5184'
down_revision: Union[str, Sequence[str], None] = 'a1b2c3d4e5f6'
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    op.add_column(
        'road_condition_reports',
        sa.Column('location_name', sa.String(length=255), nullable=True)
    )


def downgrade() -> None:
    op.drop_column('road_condition_reports', 'location_name')