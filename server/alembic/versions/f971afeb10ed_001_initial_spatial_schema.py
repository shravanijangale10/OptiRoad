"""001_initial_spatial_schema

Revision ID: f971afeb10ed
Revises: 
Create Date: 2026-10-22 21:16:31.249089

"""
from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa
import geoalchemy2


# revision identifiers, used by Alembic.
revision: str = 'f971afeb10ed'
down_revision: Union[str, Sequence[str], None] = None
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    # 1. Accident Types
    op.create_table(
        'accident_types',
        sa.Column('id', sa.Integer(), autoincrement=True, nullable=False),
        sa.Column('name', sa.String(length=100), nullable=False),
        sa.Column('description', sa.Text(), nullable=True),
        sa.PrimaryKeyConstraint('id'),
        sa.UniqueConstraint('name')
    )

    # 2. Ghat Sections (with PostGIS LineString geometry & automatic GIST index)
    op.create_table(
        'ghat_sections',
        sa.Column('id', sa.UUID(), nullable=False),
        sa.Column('geometry', geoalchemy2.types.Geography(geometry_type='LINESTRING', srid=4326, dimension=2, from_text='ST_GeogFromText', name='geography', nullable=False), nullable=False),
        sa.Column('name', sa.String(length=255), nullable=False),
        sa.Column('region', sa.String(length=100), nullable=True),
        sa.Column('elevation_gain_meters', sa.Float(), nullable=True),
        sa.Column('sharp_turn_count', sa.Integer(), nullable=False),
        sa.Column('poor_visibility_prone', sa.Boolean(), nullable=False),
        sa.Column('source', sa.String(length=100), nullable=True),
        sa.Column('created_at', sa.DateTime(timezone=True), server_default=sa.text('now()'), nullable=False),
        sa.PrimaryKeyConstraint('id')
    )

    # 3. Hotspots (with PostGIS Point geometry & automatic GIST index)
    op.create_table(
        'hotspots',
        sa.Column('id', sa.UUID(), nullable=False),
        sa.Column('center_point', geoalchemy2.types.Geography(geometry_type='POINT', srid=4326, dimension=2, from_text='ST_GeogFromText', name='geography', nullable=False), nullable=False),
        sa.Column('radius_meters', sa.Float(), nullable=False),
        sa.Column('risk_level', sa.String(length=50), nullable=False),
        sa.Column('total_accidents', sa.Integer(), nullable=False),
        sa.Column('identified_at', sa.DateTime(timezone=True), server_default=sa.text('now()'), nullable=False),
        sa.Column('updated_at', sa.DateTime(timezone=True), server_default=sa.text('now()'), nullable=False),
        sa.PrimaryKeyConstraint('id')
    )

    # 4. Road Condition Reports (with PostGIS Point geometry & automatic GIST index)
    op.create_table(
        'road_condition_reports',
        sa.Column('id', sa.UUID(), nullable=False),
        sa.Column('location', geoalchemy2.types.Geography(geometry_type='POINT', srid=4326, dimension=2, from_text='ST_GeogFromText', name='geography', nullable=False), nullable=False),
        sa.Column('hazard_type', sa.String(length=100), nullable=False),
        sa.Column('severity', sa.String(length=50), nullable=False),
        sa.Column('description', sa.Text(), nullable=True),
        sa.Column('photo_url', sa.String(length=500), nullable=True),
        sa.Column('status', sa.String(length=50), nullable=False),
        sa.Column('reporter_id', sa.String(length=100), nullable=True),
        sa.Column('reported_at', sa.DateTime(timezone=True), server_default=sa.text('now()'), nullable=False),
        sa.Column('verified_at', sa.DateTime(timezone=True), nullable=True),
        sa.PrimaryKeyConstraint('id')
    )

    # 5. Routes (with origin/dest points and route LineString geometry & automatic GIST indexes)
    op.create_table(
        'routes',
        sa.Column('id', sa.UUID(), nullable=False),
        sa.Column('origin_point', geoalchemy2.types.Geography(geometry_type='POINT', srid=4326, dimension=2, from_text='ST_GeogFromText', name='geography', nullable=False), nullable=False),
        sa.Column('destination_point', geoalchemy2.types.Geography(geometry_type='POINT', srid=4326, dimension=2, from_text='ST_GeogFromText', name='geography', nullable=False), nullable=False),
        sa.Column('origin_name', sa.String(length=255), nullable=True),
        sa.Column('destination_name', sa.String(length=255), nullable=True),
        sa.Column('route_geometry', geoalchemy2.types.Geography(geometry_type='LINESTRING', srid=4326, dimension=2, from_text='ST_GeogFromText', name='geography', nullable=False), nullable=False),
        sa.Column('distance_meters', sa.Float(), nullable=False),
        sa.Column('duration_seconds', sa.Float(), nullable=False),
        sa.Column('created_at', sa.DateTime(timezone=True), server_default=sa.text('now()'), nullable=False),
        sa.PrimaryKeyConstraint('id')
    )

    # 6. Accident Records
    op.create_table(
        'accident_records',
        sa.Column('id', sa.UUID(), nullable=False),
        sa.Column('location', geoalchemy2.types.Geography(geometry_type='POINT', srid=4326, dimension=2, from_text='ST_GeogFromText', name='geography', nullable=False), nullable=False),
        sa.Column('accident_type_id', sa.Integer(), nullable=True),
        sa.Column('accident_date', sa.Date(), nullable=True),
        sa.Column('severity', sa.String(length=50), nullable=False),
        sa.Column('description', sa.Text(), nullable=True),
        sa.Column('source', sa.String(length=100), nullable=True),
        sa.Column('source_date', sa.Date(), nullable=True),
        sa.Column('created_at', sa.DateTime(timezone=True), server_default=sa.text('now()'), nullable=False),
        sa.ForeignKeyConstraint(['accident_type_id'], ['accident_types.id']),
        sa.PrimaryKeyConstraint('id')
    )
    op.create_index(op.f('ix_accident_records_accident_type_id'), 'accident_records', ['accident_type_id'], unique=False)

    # 7. Hotspot Statistics
    op.create_table(
        'hotspot_statistics',
        sa.Column('id', sa.UUID(), nullable=False),
        sa.Column('hotspot_id', sa.UUID(), nullable=False),
        sa.Column('accident_type_id', sa.Integer(), nullable=True),
        sa.Column('count', sa.Integer(), nullable=False),
        sa.Column('percentage', sa.Float(), nullable=False),
        sa.ForeignKeyConstraint(['accident_type_id'], ['accident_types.id']),
        sa.ForeignKeyConstraint(['hotspot_id'], ['hotspots.id'], ondelete='CASCADE'),
        sa.PrimaryKeyConstraint('id')
    )
    op.create_index(op.f('ix_hotspot_statistics_hotspot_id'), 'hotspot_statistics', ['hotspot_id'], unique=False)

    # 8. Landslide Records
    op.create_table(
        'landslide_records',
        sa.Column('id', sa.UUID(), nullable=False),
        sa.Column('ghat_section_id', sa.UUID(), nullable=False),
        sa.Column('location', geoalchemy2.types.Geography(geometry_type='POINT', srid=4326, dimension=2, from_text='ST_GeogFromText', name='geography', nullable=False), nullable=False),
        sa.Column('event_date', sa.Date(), nullable=True),
        sa.Column('severity', sa.String(length=50), nullable=True),
        sa.Column('description', sa.Text(), nullable=True),
        sa.ForeignKeyConstraint(['ghat_section_id'], ['ghat_sections.id'], ondelete='CASCADE'),
        sa.PrimaryKeyConstraint('id')
    )
    op.create_index(op.f('ix_landslide_records_ghat_section_id'), 'landslide_records', ['ghat_section_id'], unique=False)

    # 9. Route Analyses
    op.create_table(
        'route_analyses',
        sa.Column('id', sa.UUID(), nullable=False),
        sa.Column('route_id', sa.UUID(), nullable=False),
        sa.Column('status', sa.String(length=50), nullable=False),
        sa.Column('overall_risk_level', sa.String(length=50), nullable=True),
        sa.Column('overall_risk_score', sa.Float(), nullable=True),
        sa.Column('total_sections', sa.Integer(), nullable=False),
        sa.Column('high_risk_sections', sa.Integer(), nullable=False),
        sa.Column('medium_risk_sections', sa.Integer(), nullable=False),
        sa.Column('low_risk_sections', sa.Integer(), nullable=False),
        sa.Column('unassessed_sections', sa.Integer(), nullable=False),
        sa.Column('total_alerts', sa.Integer(), nullable=False),
        sa.Column('error_message', sa.Text(), nullable=True),
        sa.Column('analyzed_at', sa.DateTime(timezone=True), server_default=sa.text('now()'), nullable=False),
        sa.Column('expires_at', sa.DateTime(timezone=True), nullable=True),
        sa.ForeignKeyConstraint(['route_id'], ['routes.id'], ondelete='CASCADE'),
        sa.PrimaryKeyConstraint('id')
    )
    op.create_index(op.f('ix_route_analyses_route_id'), 'route_analyses', ['route_id'], unique=False)

    # 10. Route Sections
    op.create_table(
        'route_sections',
        sa.Column('id', sa.UUID(), nullable=False),
        sa.Column('analysis_id', sa.UUID(), nullable=False),
        sa.Column('section_index', sa.Integer(), nullable=False),
        sa.Column('geometry', geoalchemy2.types.Geography(geometry_type='LINESTRING', srid=4326, dimension=2, from_text='ST_GeogFromText', name='geography', nullable=False), nullable=False),
        sa.Column('road_name', sa.String(length=255), nullable=True),
        sa.Column('length_meters', sa.Float(), nullable=False),
        sa.Column('created_at', sa.DateTime(timezone=True), server_default=sa.text('now()'), nullable=False),
        sa.ForeignKeyConstraint(['analysis_id'], ['route_analyses.id'], ondelete='CASCADE'),
        sa.PrimaryKeyConstraint('id'),
        sa.UniqueConstraint('analysis_id', 'section_index', name='uq_analysis_section_index')
    )
    op.create_index(op.f('ix_route_sections_analysis_id'), 'route_sections', ['analysis_id'], unique=False)

    # 11. Weather Records
    op.create_table(
        'weather_records',
        sa.Column('id', sa.UUID(), nullable=False),
        sa.Column('analysis_id', sa.UUID(), nullable=True),
        sa.Column('location', geoalchemy2.types.Geography(geometry_type='POINT', srid=4326, dimension=2, from_text='ST_GeogFromText', name='geography', nullable=False), nullable=False),
        sa.Column('temperature_c', sa.Float(), nullable=True),
        sa.Column('condition', sa.String(length=100), nullable=True),
        sa.Column('visibility_meters', sa.Float(), nullable=True),
        sa.Column('precipitation_mm', sa.Float(), nullable=True),
        sa.Column('wind_speed_kmh', sa.Float(), nullable=True),
        sa.Column('recorded_at', sa.DateTime(timezone=True), server_default=sa.text('now()'), nullable=False),
        sa.ForeignKeyConstraint(['analysis_id'], ['route_analyses.id'], ondelete='CASCADE'),
        sa.PrimaryKeyConstraint('id')
    )
    op.create_index(op.f('ix_weather_records_analysis_id'), 'weather_records', ['analysis_id'], unique=False)

    # 12. Risk Assessments
    op.create_table(
        'risk_assessments',
        sa.Column('id', sa.UUID(), nullable=False),
        sa.Column('section_id', sa.UUID(), nullable=False),
        sa.Column('risk_score', sa.Float(), nullable=True),
        sa.Column('risk_level', sa.String(length=50), nullable=False),
        sa.Column('model_version', sa.String(length=50), nullable=True),
        sa.Column('created_at', sa.DateTime(timezone=True), server_default=sa.text('now()'), nullable=False),
        sa.ForeignKeyConstraint(['section_id'], ['route_sections.id'], ondelete='CASCADE'),
        sa.PrimaryKeyConstraint('id')
    )
    op.create_index(op.f('ix_risk_assessments_section_id'), 'risk_assessments', ['section_id'], unique=True)

    # 13. Safety Alerts
    op.create_table(
        'safety_alerts',
        sa.Column('id', sa.UUID(), nullable=False),
        sa.Column('section_id', sa.UUID(), nullable=True),
        sa.Column('alert_type', sa.String(length=100), nullable=False),
        sa.Column('severity', sa.String(length=50), nullable=False),
        sa.Column('message', sa.Text(), nullable=False),
        sa.Column('location', geoalchemy2.types.Geography(geometry_type='POINT', srid=4326, dimension=2, from_text='ST_GeogFromText', name='geography'), nullable=True),
        sa.Column('created_at', sa.DateTime(timezone=True), server_default=sa.text('now()'), nullable=False),
        sa.ForeignKeyConstraint(['section_id'], ['route_sections.id'], ondelete='CASCADE'),
        sa.PrimaryKeyConstraint('id')
    )
    op.create_index(op.f('ix_safety_alerts_section_id'), 'safety_alerts', ['section_id'], unique=False)

    # 14. Risk Factors
    op.create_table(
        'risk_factors',
        sa.Column('id', sa.UUID(), nullable=False),
        sa.Column('assessment_id', sa.UUID(), nullable=False),
        sa.Column('factor_type', sa.String(length=100), nullable=False),
        sa.Column('value', sa.Float(), nullable=False),
        sa.Column('weight', sa.Float(), nullable=False),
        sa.ForeignKeyConstraint(['assessment_id'], ['risk_assessments.id'], ondelete='CASCADE'),
        sa.PrimaryKeyConstraint('id')
    )
    op.create_index(op.f('ix_risk_factors_assessment_id'), 'risk_factors', ['assessment_id'], unique=False)


def downgrade() -> None:
    op.drop_index(op.f('ix_risk_factors_assessment_id'), table_name='risk_factors')
    op.drop_table('risk_factors')
    op.drop_index(op.f('ix_safety_alerts_section_id'), table_name='safety_alerts')
    op.drop_table('safety_alerts')
    op.drop_index(op.f('ix_risk_assessments_section_id'), table_name='risk_assessments')
    op.drop_table('risk_assessments')
    op.drop_index(op.f('ix_weather_records_analysis_id'), table_name='weather_records')
    op.drop_table('weather_records')
    op.drop_index(op.f('ix_route_sections_analysis_id'), table_name='route_sections')
    op.drop_table('route_sections')
    op.drop_index(op.f('ix_route_analyses_route_id'), table_name='route_analyses')
    op.drop_table('route_analyses')
    op.drop_index(op.f('ix_landslide_records_ghat_section_id'), table_name='landslide_records')
    op.drop_table('landslide_records')
    op.drop_index(op.f('ix_hotspot_statistics_hotspot_id'), table_name='hotspot_statistics')
    op.drop_table('hotspot_statistics')
    op.drop_index(op.f('ix_accident_records_accident_type_id'), table_name='accident_records')
    op.drop_table('accident_records')
    op.drop_table('routes')
    op.drop_table('road_condition_reports')
    op.drop_table('hotspots')
    op.drop_table('ghat_sections')
    op.drop_table('accident_types')
