from fastapi import APIRouter, Depends
from sqlalchemy.orm import Session

from ..database.session import get_db
from ..services import feature_flags

router = APIRouter(prefix="/system", tags=["system"])


@router.get("/features")
def system_features(db: Session = Depends(get_db)):
    return feature_flags.get_features(db)
