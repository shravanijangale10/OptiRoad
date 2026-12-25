from uuid import UUID
from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy import select, desc
from app.api.dependencies import get_db
from app.schemas.risk import RouteRiskSummary, RouteSectionsRiskResponse, SectionRiskDetail, RiskFactorResponse
from app.models.route_analysis import RouteAnalysis, RouteSection
from app.models.risk import RiskAssessment, RiskFactor
from app.ml.risk_classifier import RiskClassifier

router = APIRouter(prefix="/routes", tags=["Risk"])


@router.get("/{route_id}/risk", response_model=RouteRiskSummary)
async def get_route_risk(route_id: UUID, db: AsyncSession = Depends(get_db)):
    """
    Returns overall route risk summary from latest analysis.
    """
    stmt = (
        select(RouteAnalysis)
        .where(RouteAnalysis.route_id == route_id)
        .order_by(desc(RouteAnalysis.analyzed_at))
        .limit(1)
    )
    res = await db.execute(stmt)
    analysis = res.scalar_one_or_none()
    if not analysis:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Analysis not found for this route")

    return RouteRiskSummary(
        route_id=route_id,
        analysis_id=analysis.id,
        overall_risk_level=analysis.overall_risk_level or "UNASSESSED",
        overall_risk_score=analysis.overall_risk_score,
        total_sections=analysis.total_sections,
        high_risk_sections=analysis.high_risk_sections,
        medium_risk_sections=analysis.medium_risk_sections,
        low_risk_sections=analysis.low_risk_sections,
        unassessed_sections=analysis.unassessed_sections,
        model_version="random_forest_v1"
    )


@router.get("/risk/model/evaluation")
async def get_model_evaluation():
    """
    Returns Random Forest Classifier training & evaluation metrics.
    """
    classifier = RiskClassifier.load_or_train()
    return classifier.evaluation_report or classifier.train_and_evaluate(save_artifacts=True)


@router.get("/{route_id}/risk/sections", response_model=RouteSectionsRiskResponse)
async def get_route_sections_risk(route_id: UUID, db: AsyncSession = Depends(get_db)):
    """
    Returns detailed per-section risk assessments (Endpoint #7, Fix #1).
    """
    analysis_stmt = (
        select(RouteAnalysis)
        .where(RouteAnalysis.route_id == route_id)
        .order_by(desc(RouteAnalysis.analyzed_at))
        .limit(1)
    )
    analysis_res = await db.execute(analysis_stmt)
    analysis = analysis_res.scalar_one_or_none()
    if not analysis:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Analysis not found for this route")

    sec_stmt = (
        select(RouteSection)
        .where(RouteSection.analysis_id == analysis.id)
        .order_by(RouteSection.section_index)
    )
    sec_res = await db.execute(sec_stmt)
    sections = sec_res.scalars().all()

    section_details = []
    for sec in sections:
        ra_stmt = select(RiskAssessment).where(RiskAssessment.section_id == sec.id)
        ra_res = await db.execute(ra_stmt)
        ra = ra_res.scalar_one_or_none()

        factors_list = []
        if ra:
            rf_stmt = select(RiskFactor).where(RiskFactor.assessment_id == ra.id)
            rf_res = await db.execute(rf_stmt)
            factors = rf_res.scalars().all()
            factors_list = [
                RiskFactorResponse(type=f.factor_type, value=f.value, weight=f.weight)
                for f in factors
            ]

        section_details.append(
            SectionRiskDetail(
                section_index=sec.section_index,
                risk_score=ra.risk_score if ra else None,
                risk_level=ra.risk_level if ra else "UNASSESSED",
                feature_values={},
                risk_factors=factors_list,
            )
        )

    return RouteSectionsRiskResponse(sections=section_details)
