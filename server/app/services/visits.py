from datetime import datetime, timedelta, timezone

from sqlalchemy import case, func
from sqlalchemy.dialects.sqlite import insert
from sqlalchemy.orm import Session

from ..database.models import DailyVisits


def today():
    return datetime.now(timezone(timedelta(hours=7))).date()


def record(db: Session):
    statement = insert(DailyVisits).values(day=today(), count=1)
    db.execute(statement.on_conflict_do_update(
        index_elements=[DailyVisits.day], set_={"count": DailyVisits.count + 1}
    ))
    db.commit()


def summary(db: Session):
    day = today()
    start = day - timedelta(days=6)
    current, week, total = db.query(
        func.sum(case((DailyVisits.day == day, DailyVisits.count), else_=0)),
        func.sum(case((DailyVisits.day >= start, DailyVisits.count), else_=0)),
        func.sum(DailyVisits.count),
    ).filter(DailyVisits.day <= day).one()
    return {"today": current or 0, "last_7_days": week or 0, "total": total or 0}
