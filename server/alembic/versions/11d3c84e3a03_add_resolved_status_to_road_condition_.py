"""add resolved status to road condition reports

Revision ID: 11d3c84e3a03
Revises: fe4321fa5184
"""

from typing import Sequence, Union
from alembic import op
import sqlalchemy as sa


revision: str = '11d3c84e3a03'
down_revision: Union[str, Sequence[str], None] = 'fe4321fa5184'
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    op.add_column(
        'road_condition_reports',
        sa.Column('resolved_at', sa.DateTime(timezone=True), nullable=True)
    )


def downgrade() -> None:
    op.drop_column('road_condition_reports', 'resolved_at')