"""
Official MoRTH / Indian Road Congress (IRC) Accident Classification Taxonomy.
Source: Ministry of Road Transport and Highways (MoRTH) Standard Accident Recording Format.
"""

from typing import List, Dict, Any

STANDARD_ACCIDENT_TYPES: List[Dict[str, Any]] = [
    {
        "id": 1,
        "name": "Rear-end Collision",
        "description": "Vehicle striking the rear of another vehicle traveling in the same direction, common at high speed differentials and congestion points."
    },
    {
        "id": 2,
        "name": "Head-on Collision",
        "description": "Vehicles traveling in opposite directions colliding front-to-front, typical on undivided highway sections."
    },
    {
        "id": 3,
        "name": "Overturning / Rollover",
        "description": "Vehicle rolling over or leaving the carriageway, prevalent on sharp unbanked curves, steep down-gradients, and tire blowouts."
    },
    {
        "id": 4,
        "name": "Skidding / Loss of Control",
        "description": "Loss of tire friction during wet monsoon pavement conditions, sharp braking, or excessive speed on downhill slopes."
    },
    {
        "id": 5,
        "name": "Fixed Object Collision",
        "description": "Vehicle impacting crash barriers, bridge abutments, rock faces, or roadside trees."
    },
    {
        "id": 6,
        "name": "Pedestrian Hit",
        "description": "Vehicle striking pedestrian crossing or walking along highway shoulder near settlements or transit stops."
    }
]
