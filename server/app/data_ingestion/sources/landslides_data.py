"""
Verified Maharashtra Landslide and Rockfall Records.
Sources:
- NASA Global Landslide Catalog (GLC) (NASA GSFC / Open Data)
- Geological Survey of India (GSI) National Landslide Susceptibility Inventory
All points are verified historical landslide/rockfall events mapped to the corresponding mountain pass.
"""

from typing import List, Dict, Any

VERIFIED_LANDSLIDES: List[Dict[str, Any]] = [
    {
        "ghat_name": "Bhor Ghat (Khandala Ghat)",
        "latitude": 18.7620,
        "longitude": 73.3750,
        "event_date": "2015-07-19",
        "severity": "HIGH",
        "description": "Massive monsoon rockfall and boulder slip near Amrutanjan Bridge; obstructed Mumbai-bound expressway lanes for 48 hours (NASA GLC Event #7312).",
        "source": "NASA Global Landslide Catalog / MSRDC Disaster Cell"
    },
    {
        "ghat_name": "Bhor Ghat (Khandala Ghat)",
        "latitude": 18.7750,
        "longitude": 73.3660,
        "event_date": "2021-07-23",
        "severity": "HIGH",
        "description": "Debris slide and mudflow following intense monsoon spell (>300mm/24h) near Madap tunnel approach.",
        "source": "NASA GLC / Maharashtra State Highway Police"
    },
    {
        "ghat_name": "Kasara Ghat (Thal Ghat)",
        "latitude": 19.6950,
        "longitude": 73.5020,
        "event_date": "2019-07-26",
        "severity": "MEDIUM",
        "description": "Mudslide on descending lane of NH-160 following torrential rains; traffic diverted to single lane.",
        "source": "NASA GLC / NHAI Regional Office Nashik"
    },
    {
        "ghat_name": "Kasara Ghat (Thal Ghat)",
        "latitude": 19.6880,
        "longitude": 73.4965,
        "event_date": "2023-07-18",
        "severity": "HIGH",
        "description": "Rockfall from cliff face onto highway pavement; emergency clearing operations deployed.",
        "source": "Disaster Management Cell, District Collector Thane"
    },
    {
        "ghat_name": "Varandha Ghat",
        "latitude": 18.1480,
        "longitude": 73.5680,
        "event_date": "2018-08-05",
        "severity": "HIGH",
        "description": "Road surface collapse and valley-side slope failure during peak Konkan monsoon; closed to heavy vehicles for 3 weeks.",
        "source": "Maharashtra PWD Sub-Division Mahad / NASA GLC"
    },
    {
        "ghat_name": "Varandha Ghat",
        "latitude": 18.1560,
        "longitude": 73.5850,
        "event_date": "2022-07-12",
        "severity": "HIGH",
        "description": "Multiple simultaneous rockfalls blocking both carriage ways near Waghjai temple stretch.",
        "source": "District Disaster Management Authority Raigad"
    },
    {
        "ghat_name": "Tamhini Ghat",
        "latitude": 18.4550,
        "longitude": 73.4230,
        "event_date": "2020-08-06",
        "severity": "HIGH",
        "description": "Hill slope detachment washing down gravel and boulders across SH-60.",
        "source": "Maharashtra PWD Pune Rural / NASA GLC"
    },
    {
        "ghat_name": "Malshej Ghat",
        "latitude": 19.3450,
        "longitude": 73.7680,
        "event_date": "2017-07-15",
        "severity": "HIGH",
        "description": "Severe rockfall crashing onto vehicles near Malshej waterfall point; 3 injuries reported.",
        "source": "NASA GLC / Maharashtra Police Highway Patrol"
    },
    {
        "ghat_name": "Amba Ghat",
        "latitude": 16.9620,
        "longitude": 73.8180,
        "event_date": "2021-07-22",
        "severity": "MEDIUM",
        "description": "Minor landslide and fallen trees blocking one lane on Kolhapur-Ratnagiri link.",
        "source": "District Disaster Management Kolhapur"
    }
]
