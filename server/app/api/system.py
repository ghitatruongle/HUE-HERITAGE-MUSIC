from fastapi import APIRouter, Depends, HTTPException, Request, Response
from sqlalchemy.orm import Session

from .. import rate_limit
from ..client_ip import request_client_ip
from ..database import crud
from ..database.session import acquire_write_slot, get_db
from ..services import feature_flags, visits

router = APIRouter(prefix="/system", tags=["system"])


@router.post("/visit", status_code=204)
def record_visit(request: Request, db: Session = Depends(get_db), _slot: None = Depends(acquire_write_slot)):
    if not rate_limit.hit_and_allow(f"visit:{request_client_ip(request)}", 60):
        raise HTTPException(status_code=429, detail=rate_limit.RATE_LIMIT_DETAIL, headers=rate_limit.RATE_LIMIT_HEADERS)
    visits.record(db)
    return Response(status_code=204)


@router.get("/features")
def system_features(db: Session = Depends(get_db)):
    return {
        **feature_flags.get_features(db),
        "holiday_theme": crud.get_system_setting(db, "holiday_theme", "default"),
    }
