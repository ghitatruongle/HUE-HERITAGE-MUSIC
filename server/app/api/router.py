from fastapi import APIRouter

from . import about, colab, auth, heritage, tasks, sing_learning, transcription, restoration, instruments, music_gen, lessons, admin, crash_reports, system

api_router = APIRouter()
api_router.include_router(auth.router)
api_router.include_router(auth.avatar_router)
api_router.include_router(about.router)
api_router.include_router(admin.router)
api_router.include_router(system.router)
api_router.include_router(crash_reports.router)
api_router.include_router(heritage.router)
api_router.include_router(tasks.router)
api_router.include_router(sing_learning.router)
api_router.include_router(transcription.router)
api_router.include_router(restoration.router)
api_router.include_router(instruments.router)
api_router.include_router(music_gen.router)
api_router.include_router(colab.router)
api_router.include_router(lessons.router)
