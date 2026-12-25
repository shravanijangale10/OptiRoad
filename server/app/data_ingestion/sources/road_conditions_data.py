"""
Verified Field Road Condition Hazard Reports.
Source: Maharashtra Highway Police Patrol & MSRDC Corridor Safety Audits.
Status is marked as VERIFIED based on field inspection reports.
"""

from typing import List, Dict, Any

VERIFIED_ROAD_CONDITIONS: List[Dict[str, Any]] = [
    {
        "latitude": 18.7750,
        "longitude": 73.3660,
        "hazard_type": "UNEVEN_SURFACE",
        "severity": "HIGH",
        "description": "Severe road rutting and uneven asphalt wear on descending heavy vehicle lane in Borghat; causes vehicle sway and loss of traction.",
        "status": "VERIFIED",
        "photo_url": "/uploads/hazards/borghat_surface_rutting.jpg"
    },
    {
        "latitude": 18.7650,
        "longitude": 73.3780,
        "hazard_type": "SHARP_BEND",
        "severity": "HIGH",
        "description": "Unbanked sharp curve with blind approach after Anda Point; recommended advisory speed 40 km/h.",
        "status": "VERIFIED",
        "photo_url": "/uploads/hazards/anda_point_curve.jpg"
    },
    {
        "latitude": 18.7560,
        "longitude": 73.5580,
        "hazard_type": "WATERLOGGING",
        "severity": "MEDIUM",
        "description": "Chronic monsoon water pooling along highway sag during rainfall > 25mm/hr; risk of hydroplaning.",
        "status": "VERIFIED",
        "photo_url": "/uploads/hazards/kamshet_waterlogging.jpg"
    },
    {
        "latitude": 18.7080,
        "longitude": 73.6820,
        "hazard_type": "POTHOLE",
        "severity": "MEDIUM",
        "description": "Pothole cluster on outer lane near Somatane toll merge; heavy vehicle wheel impact reported.",
        "status": "VERIFIED",
        "photo_url": "/uploads/hazards/somatane_potholes.jpg"
    },
    {
        "latitude": 18.7420,
        "longitude": 73.6450,
        "hazard_type": "CONSTRUCTION_DIVERSION",
        "severity": "MEDIUM",
        "description": "Narrowed carriageway due to flyover pillar reinforcement work at Wadgaon phata; concrete barriers along edge.",
        "status": "VERIFIED",
        "photo_url": "/uploads/hazards/wadgaon_diversion.jpg"
    }
]
