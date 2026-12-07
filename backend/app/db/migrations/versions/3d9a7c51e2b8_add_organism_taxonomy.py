"""add organism taxonomy

Revision ID: 3d9a7c51e2b8
Revises: 106a10ab62af
Create Date: 2026-12-03 09:00:00.000000

"""
from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa
import sqlmodel


# revision identifiers, used by Alembic.
revision: str = '3d9a7c51e2b8'
down_revision: Union[str, Sequence[str], None] = '106a10ab62af'
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None

TAXONOMY_COLUMNS = ('kingdom', 'phylum', 'tax_class', 'tax_order', 'family', 'genus')


def upgrade() -> None:
    """Upgrade schema."""
    for column in TAXONOMY_COLUMNS:
        op.add_column(
            'organisms',
            sa.Column(column, sqlmodel.sql.sqltypes.AutoString(), nullable=True),
        )


def downgrade() -> None:
    """Downgrade schema."""
    for column in reversed(TAXONOMY_COLUMNS):
        op.drop_column('organisms', column)
