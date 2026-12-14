import argparse
import hashlib
import json
import math
import os
import shutil
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]

import numpy as np
import soundfile as sf
from scipy import signal


TARGET_SR = 44100
TARGET_RMS_DB = -21.5
SOLO_DN_TARGET_RMS_DB = -23.0
PEAK_CEILING_DB = -2.0
HIGHPASS_HZ = 30.0
MAX_SEG_S = 220.0
TARGET_SEG_S = 200.0
MIN_SEG_S = 55.0

NOTE_NAMES = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
MAJOR_PROFILE = np.array([6.35, 2.23, 3.48, 2.33, 4.38, 4.09, 2.52, 5.19, 2.39, 3.66, 2.29, 2.88], dtype=np.float64)
MINOR_PROFILE = np.array([6.33, 2.68, 3.52, 5.38, 2.60, 3.53, 2.54, 4.75, 3.98, 2.69, 3.34, 3.17], dtype=np.float64)

P1_SPECS = [
    {
        "id_prefix": "p1_sr_001",
        "group": "solo_rare",
        "src_dir": "Nhom VI Nha nhac cung dinh Hue",
        "filename": "Kèn Bóp.wav",
        "ts": "2",
        "bpm_range": (82, 128),
        "caption": "hue_heritage_solo_instrument, solo_ken_bop, dieu_ken_bop_dai_nhac, Solo Vietnamese Ken Bop double-reed court shawm leading Hue Dai Nhac melody, piercing reed vibrato and rapid ornaments over war drums, gong, cymbals and clapper, purely instrumental.",
    },
    {
        "id_prefix": "p1_sr_002",
        "group": "solo_rare",
        "src_dir": "Nhom II Dieu Nam Xuan",
        "filename": "074 - Độc tấu Đàn Tỳ Bà： Cổ bản dựng - Đinh Trần Yến Vy ｜ BKKV - TTTT 24.wav",
        "ts": "4",
        "bpm_range": (58, 92),
        "caption": "hue_heritage_solo_instrument, solo_dan_ty_ba, dieu_co_ban_dung, Solo Vietnamese Dan Ty Ba four-string pear-shaped lute performing classical Hue Co Ban Dung, poised solemn tempo, crisp tremolo rolls and nuanced pentatonic bends with subtle clapper pulse, purely instrumental.",
    },
    {
        "id_prefix": "p1_sr_003",
        "group": "solo_rare",
        "src_dir": "Nhom II Dieu Nam Xuan",
        "filename": "Văn Thiên Tường - Hoàng Cơ Thụy (Đờn Tranh).wav",
        "ts": "4",
        "bpm_range": (56, 88),
        "caption": "hue_heritage_solo_instrument, solo_dan_tranh, dieu_van_thien_tuong, Solo Vietnamese Dan Tranh 16-string zither with Song Loan clapper performing classical Van Thien Tuong, contemplative serene tempo, cascading pentatonic arpeggios and delicate microtonal string bends, purely instrumental.",
    },
    {
        "id_prefix": "p1_sr_004",
        "group": "solo_rare",
        "src_dir": "Nhom VI Nha nhac cung dinh Hue",
        "filename": "Phụng vũ.wav",
        "ts": "2",
        "bpm_range": (78, 122),
        "caption": "hue_heritage_solo_instrument, solo_sao_truc, dieu_phung_vu, Solo Vietnamese Sao Truc bamboo flute with Hue court percussion performing Phung Vu phoenix dance, airy soaring trills and fluttering ornaments over wooden clapper, Sanh Tien and ceremonial drum, purely instrumental.",
    },
    {
        "id_prefix": "p1_dn_001",
        "group": "solo_dan_nguyet",
        "src_dir": "Nhom VI Nha nhac cung dinh Hue",
        "filename": "Kim Tiền (Đàn Nguyệt Nhã Nhạc).wav",
        "ts": "2",
        "bpm_range": (78, 118),
        "caption": "hue_heritage_solo_instrument, solo_dan_nguyet, dieu_kim_tien, Solo Vietnamese Dan Nguyet two-string moon lute performing lively Kim Tien, crisp acoustic plucking transients, rapid tremolo and bright pentatonic bends, natural wooden resonance, purely instrumental.",
    },
    {
        "id_prefix": "p1_dn_002",
        "group": "solo_dan_nguyet",
        "src_dir": "Nhom VI Nha nhac cung dinh Hue",
        "filename": "Long Hổ (Đàn Nguyệt Nhã Nhạc).wav",
        "ts": "4",
        "bpm_range": (68, 108),
        "caption": "hue_heritage_solo_instrument, solo_dan_nguyet, dieu_long_ho, Solo Vietnamese Dan Nguyet two-string moon lute performing stately Long Ho, bold resonant plucks alternating serene phrases and vigorous tremolo runs, natural wooden resonance, purely instrumental.",
    },
    {
        "id_prefix": "p1_dn_003",
        "group": "solo_dan_nguyet",
        "src_dir": "Nhom VI Nha nhac cung dinh Hue",
        "filename": "Lưu Thủy (Đàn Nguyệt Nhã Nhạc).wav",
        "ts": "2",
        "bpm_range": (72, 112),
        "caption": "hue_heritage_solo_instrument, solo_dan_nguyet, dieu_luu_thuy, Solo Vietnamese Dan Nguyet two-string moon lute performing flowing Luu Thuy, clear singing tone, expressive pitch bends and graceful pentatonic phrasing, natural wooden resonance, purely instrumental.",
    },
    {
        "id_prefix": "p1_dn_004",
        "group": "solo_dan_nguyet",
        "src_dir": "Nhom VI Nha nhac cung dinh Hue",
        "filename": "Đăng Đàn Cung (Đàn Nguyệt Nhã Nhạc).wav",
        "ts": "4",
        "bpm_range": (58, 92),
        "caption": "hue_heritage_solo_instrument, solo_dan_nguyet, dieu_dang_dan_cung, Solo Vietnamese Dan Nguyet two-string moon lute performing solemn royal Dang Dan Cung, unhurried dignified cadence, warm wooden tone and refined vibrato, purely instrumental.",
    },
    {
        "id_prefix": "p1_dai_001",
        "group": "nhanhac_dai_nhac",
        "src_dir": "Nhom VI Nha nhac cung dinh Hue",
        "filename": "5 Bài Kèn.wav",
        "ts": "2",
        "bpm_range": (74, 120),
        "caption": "hue_heritage_nha_nhac, dai_nhac_le_nhac, dieu_nam_bai_ken, Vietnamese Hue Royal Court Dai Nhac ensemble led by piercing Ken Bau shawms with war drums, grand drum, bronze gongs and cymbals, energetic ceremonial pentatonic suite, purely instrumental.",
    },
    {
        "id_prefix": "p1_dai_002",
        "group": "nhanhac_dai_nhac",
        "src_dir": "Nhom VI Nha nhac cung dinh Hue",
        "filename": "Bông, mã, vũ, mang.wav",
        "ts": "2",
        "bpm_range": (76, 124),
        "caption": "hue_heritage_nha_nhac, dai_nhac_le_nhac, dieu_bong_ma_vu_mang, Vietnamese Hue Royal Court Dai Nhac suite Bong Ma Vu Mang, resonant Ken Bau shawm melody over ceremonial drums, clappers and bronze cymbals shifting from stately to festive cadence, purely instrumental.",
    },
    {
        "id_prefix": "p1_dai_003",
        "group": "nhanhac_dai_nhac",
        "src_dir": "Nhom VI Nha nhac cung dinh Hue",
        "filename": "Du xuân.wav",
        "ts": "2",
        "bpm_range": (82, 128),
        "caption": "hue_heritage_nha_nhac, dai_nhac_le_nhac, dieu_du_xuan, Vietnamese Hue Royal Court Dai Nhac piece Du Xuan, agile bright Ken Bau shawm trills over spirited war drum rolls, Sanh Tien clappers and cymbals in joyful spring festival atmosphere, purely instrumental.",
    },
    {
        "id_prefix": "p1_dai_004",
        "group": "nhanhac_dai_nhac",
        "src_dir": "Nhom VI Nha nhac cung dinh Hue",
        "filename": "Mã vũ Du xuân Tẩu mã.wav",
        "ts": "2",
        "bpm_range": (84, 130),
        "caption": "hue_heritage_nha_nhac, dai_nhac_le_nhac, dieu_ma_vu_du_xuan_tau_ma, Vietnamese Hue Royal Court Dai Nhac martial festival medley Ma Vu Du Xuan Tau Ma, commanding war drums, soaring Ken Bau shawm and resounding bronze gongs and cymbals, purely instrumental.",
    },
    {
        "id_prefix": "p1_dai_005",
        "group": "nhanhac_dai_nhac",
        "src_dir": "Nhom VI Nha nhac cung dinh Hue",
        "filename": "NHÃ NHẠC CUNG ĐÌNH HUẾ - LONG ĐĂNG.wav",
        "ts": "4",
        "bpm_range": (70, 112),
        "caption": "hue_heritage_nha_nhac, dai_nhac_le_nhac, dieu_long_dang, Vietnamese Hue Royal Court Dai Nhac piece Long Dang, bright authoritative Ken Bau shawm lead with steady court drums, bronze gong, cymbals and Sanh Tien in stately festive cadence, purely instrumental.",
    },
    {
        "id_prefix": "p1_dai_006",
        "group": "nhanhac_dai_nhac",
        "src_dir": "Nhom VI Nha nhac cung dinh Hue",
        "filename": "Nhã nhạc Cung đình Huế： Long Đăng - Long Ngâm - Tiểu khúc.wav",
        "ts": "4",
        "bpm_range": (66, 110),
        "caption": "hue_heritage_nha_nhac, dai_nhac_le_nhac, dieu_long_dang_long_ngam, Vietnamese Hue Royal Court Nha Nhac suite Long Dang Long Ngam Tieu Khuc, Ken Bau shawm lead blended with Dan Nhi fiddle, moon lute, Sanh Tien and ceremonial drum, purely instrumental.",
    },
    {
        "id_prefix": "p1_dai_007",
        "group": "nhanhac_dai_nhac",
        "src_dir": "Nhom VI Nha nhac cung dinh Hue",
        "filename": "Nam Ai(1).wav",
        "ts": "4",
        "bpm_range": (54, 86),
        "caption": "hue_heritage_nha_nhac, dai_nhac_le_nhac, dieu_nam_ai, Vietnamese Hue Royal Court ceremonial Nam Ai, deeply mournful expressive Ken Bau shawm with lingering microtonal vibrato over solemn slow war drums, clappers and cymbals, purely instrumental.",
    },
    {
        "id_prefix": "p1_dai_008",
        "group": "nhanhac_dai_nhac",
        "src_dir": "Nhom VI Nha nhac cung dinh Hue",
        "filename": "Nam ai.wav",
        "ts": "4",
        "bpm_range": (54, 86),
        "caption": "hue_heritage_nha_nhac, dai_nhac_le_nhac, dieu_nam_ai, Vietnamese Hue Royal Court Nha Nhac Nam Ai, poignant resonant Ken Bau shawm with deep slow ornaments and solemn ceremonial drum transitions in sorrowful pentatonic mode, purely instrumental.",
    },
    {
        "id_prefix": "p1_dai_009",
        "group": "nhanhac_dai_nhac",
        "src_dir": "Nhom VI Nha nhac cung dinh Hue",
        "filename": "Nam Bằng - Nam Ai - Nam Linh.wav",
        "ts": "4",
        "bpm_range": (56, 92),
        "caption": "hue_heritage_nha_nhac, dai_nhac_le_nhac, dieu_nam_bang_nam_ai, Vietnamese Hue Royal Court Dai Nhac suite Nam Bang Nam Ai Nam Linh, solemn Ken Bau shawm phrasing with grand drums, gongs and cymbals moving from meditative to dramatic climax, purely instrumental.",
    },
    {
        "id_prefix": "p1_dai_010",
        "group": "nhanhac_dai_nhac",
        "src_dir": "Nhom VI Nha nhac cung dinh Hue",
        "filename": "Nam bằng.wav",
        "ts": "4",
        "bpm_range": (58, 90),
        "caption": "hue_heritage_nha_nhac, dai_nhac_le_nhac, dieu_nam_bang, Vietnamese Hue Royal Court Nha Nhac piece Nam Bang, tender contemplative Ken Bau shawm with delicate ornaments over steady gentle ceremonial drum, clapper and small cymbals, purely instrumental.",
    },
    {
        "id_prefix": "p1_dai_011",
        "group": "nhanhac_dai_nhac",
        "src_dir": "Nhom VI Nha nhac cung dinh Hue",
        "filename": "Song tấu trống kèn.wav",
        "ts": "2",
        "bpm_range": (82, 130),
        "caption": "hue_heritage_nha_nhac, dai_nhac_le_nhac, dieu_song_tau_trong_ken, Vietnamese Hue Royal Court Dai Nhac duet Song Tau Trong Ken, heroic interplay between soaring Ken Bau shawm and virtuosic ceremonial war drum rolls with clappers and cymbals, purely instrumental.",
    },
    {
        "id_prefix": "p1_dai_012",
        "group": "nhanhac_dai_nhac",
        "src_dir": "Nhom VI Nha nhac cung dinh Hue",
        "filename": "Tam Luân Cửu Chuyển.wav",
        "ts": "4",
        "bpm_range": (62, 102),
        "caption": "hue_heritage_nha_nhac, dai_nhac_le_nhac, dieu_tam_luan_cuu_chuyen, Vietnamese Hue Royal Court ritual Dai Nhac suite Tam Luan Cuu Chuyen, grand opening drum rolls followed by sustained solemn Ken Bau shawm, war drums, gongs and bronze cymbals, purely instrumental.",
    },
    {
        "id_prefix": "p1_dai_013",
        "group": "nhanhac_dai_nhac",
        "src_dir": "Nhom VI Nha nhac cung dinh Hue",
        "filename": "Tam luân cửu chuyển(1).wav",
        "ts": "4",
        "bpm_range": (62, 104),
        "caption": "hue_heritage_nha_nhac, dai_nhac_le_nhac, dieu_tam_luan_cuu_chuyen, Vietnamese Hue Royal Court ceremonial Dai Nhac Tam Luan Cuu Chuyen, three solemn drum calls launching high vibrant Ken Bau shawm ensemble with bronze gongs and cymbals, purely instrumental.",
    },
    {
        "id_prefix": "p1_dai_014",
        "group": "nhanhac_dai_nhac",
        "src_dir": "Nhom VI Nha nhac cung dinh Hue",
        "filename": "Thoét.wav",
        "ts": "2",
        "bpm_range": (84, 130),
        "caption": "hue_heritage_nha_nhac, dai_nhac_le_nhac, dieu_thoet, Vietnamese Hue Royal Court Dai Nhac piece Thoet, bright spirited Ken Bau shawm melodic runs driven by brisk energetic war drum rolls, wooden clappers and cymbals, purely instrumental.",
    },
    {
        "id_prefix": "p1_dai_015",
        "group": "nhanhac_dai_nhac",
        "src_dir": "Nhom VI Nha nhac cung dinh Hue",
        "filename": "Đào Thủy.wav",
        "ts": "4",
        "bpm_range": (64, 108),
        "caption": "hue_heritage_nha_nhac, dai_nhac_le_nhac, dieu_dao_thuy, Vietnamese Hue Royal Court Nha Nhac piece Dao Thuy, expressive soaring Ken Bau shawm passages alternating sustained solo vibrato and spirited full court drum, gong and string accompaniment, purely instrumental.",
    },
    {
        "id_prefix": "p1_dai_016",
        "group": "nhanhac_dai_nhac",
        "src_dir": "Nhom VI Nha nhac cung dinh Hue",
        "filename": "Đăng Đàn Cung (Nhã Nhạc).wav",
        "ts": "4",
        "bpm_range": (64, 98),
        "caption": "hue_heritage_nha_nhac, dai_nhac_le_nhac, dieu_dang_dan_cung, Vietnamese Hue Royal Court anthem Dang Dan Cung, majestic imperial processional cadence with solemn opening drum roll, dignified Ken Bau shawm, bronze gong and cymbals, purely instrumental.",
    },
    {
        "id_prefix": "p1_tieu_001",
        "group": "nhanhac_tieu_nhac",
        "src_dir": "Nhom VI Nha nhac cung dinh Hue",
        "filename": "Hoà Tấu Nhạc Tuồng Cung Đình.wav",
        "ts": "2",
        "bpm_range": (78, 128),
        "caption": "hue_heritage_nha_nhac, vu_khuc_tuong_cung_dinh, dieu_nhac_tuong_cung_dinh, Vietnamese Hue Imperial Court Tuong theatre ensemble, thunderous war drum cadences, piercing Ken Bau shawm, Dan Nhi fiddle, moon lute and dramatic theatrical percussion, purely instrumental.",
    },
    {
        "id_prefix": "p1_tieu_002",
        "group": "nhanhac_tieu_nhac",
        "src_dir": "Nhom VI Nha nhac cung dinh Hue",
        "filename": "Hòa tấu Bát âm_ Bản Lưu Thủy.wav",
        "ts": "2",
        "bpm_range": (76, 118),
        "caption": "hue_heritage_nha_nhac, tieu_nhac_bat_am, dieu_luu_thuy, Vietnamese Hue Royal Court Bat Am octet performing Luu Thuy, graceful heterophony of Dan Tranh, Dan Ty Ba, Dan Nguyet, Dan Nhi, Sao Truc flute and Sanh Tien clapper, purely instrumental.",
    },
    {
        "id_prefix": "p1_tieu_003",
        "group": "nhanhac_tieu_nhac",
        "src_dir": "Nhom VI Nha nhac cung dinh Hue",
        "filename": "Hòa tấu_ Long Ngâm - Tùng Quân - Đăng Đàn Cung.wav",
        "ts": "4",
        "bpm_range": (68, 112),
        "manual_end_s": 265.5,
        "caption": "hue_heritage_nha_nhac, tieu_nhac_bat_am, dieu_long_ngam_tung_quan_dang_dan_cung, Vietnamese Hue court suite Long Ngam Tung Quan Dang Dan Cung, resonant drum opening into full traditional ensemble of Dan Tranh, Dan Nguyet, Dan Ty Ba, Dan Nhi, bamboo flute and shawm, purely instrumental.",
    },
    {
        "id_prefix": "p1_tieu_004",
        "group": "nhanhac_tieu_nhac",
        "src_dir": "Nhom VI Nha nhac cung dinh Hue",
        "filename": "Lưu Thủy, Kim Tiền, Xuân Phong, Long Hổ.wav",
        "ts": "2",
        "bpm_range": (76, 120),
        "caption": "hue_heritage_nha_nhac, tieu_nhac_bat_am, dieu_tu_ban_luu_thuy_long_ho, Vietnamese Hue Royal Court Tieu Nhac four-piece suite Luu Thuy Kim Tien Xuan Phong Long Ho, vibrant ensemble of plucked strings, fiddle, flute and Sanh Tien percussion, purely instrumental.",
    },
    {
        "id_prefix": "p1_tieu_005",
        "group": "nhanhac_tieu_nhac",
        "src_dir": "Nhom VI Nha nhac cung dinh Hue",
        "filename": "Ngũ đối thượng - Ngũ đối hạ.wav",
        "ts": "4",
        "bpm_range": (68, 108),
        "caption": "hue_heritage_nha_nhac, tieu_nhac_bat_am, dieu_ngu_doi, Vietnamese Hue Royal Court Tieu Nhac Bat Am suite Ngu Doi Thuong and Ngu Doi Ha, refined heterophonic Dan Nguyet, Dan Ty Ba, Dan Tranh, Dan Nhi, Sao Truc and crisp clapper pulse, purely instrumental.",
    },
    {
        "id_prefix": "p1_tieu_006",
        "group": "nhanhac_tieu_nhac",
        "src_dir": "Nhom VI Nha nhac cung dinh Hue",
        "filename": "Phú lục địch.wav",
        "ts": "2",
        "bpm_range": (82, 126),
        "caption": "hue_heritage_nha_nhac, tieu_nhac_bat_am, dieu_phu_luc_dich, Vietnamese Hue Royal Court Tieu Nhac Phu Luc Dich led by bright agile Sao Truc bamboo flute with Dan Nhi, moon lute, pipa, Sanh Tien and lively drum rhythm, purely instrumental.",
    },
    {
        "id_prefix": "p1_tieu_007",
        "group": "nhanhac_tieu_nhac",
        "src_dir": "Nhom VI Nha nhac cung dinh Hue",
        "filename": "Thập thủ liên hoàn ｜ Tiểu nhạc ｜ Nhã nhạc cung đình Huế.wav",
        "ts": "2",
        "bpm_range": (72, 118),
        "manual_end_s": 496.5,
        "caption": "hue_heritage_nha_nhac, tieu_nhac_bat_am, dieu_thap_thu_lien_hoan, Vietnamese Hue Royal Court Tieu Nhac ten-piece suite Thap Thu Lien Hoan, shawm and flute lead woven with pipa, moon lute, Dan Nhi, Dan Tam, Sanh Tien and court drum, purely instrumental.",
    },
    {
        "id_prefix": "p1_tieu_008",
        "group": "nhanhac_tieu_nhac",
        "src_dir": "Nhom VI Nha nhac cung dinh Hue",
        "filename": "Thập thủ liên hoàn.wav",
        "ts": "2",
        "bpm_range": (72, 118),
        "caption": "hue_heritage_nha_nhac, tieu_nhac_bat_am, dieu_thap_thu_lien_hoan, Vietnamese Hue Royal Court Tieu Nhac suite Thap Thu Lien Hoan, classical ensemble of reed, bamboo flute, Dan Ty Ba, Dan Nguyet, Dan Nhi, Sanh Tien and steady drum cadence, purely instrumental.",
    },
    {
        "id_prefix": "p1_tieu_009",
        "group": "nhanhac_tieu_nhac",
        "src_dir": "Nhom VI Nha nhac cung dinh Hue",
        "filename": "Xuân nữ(1).wav",
        "ts": "4",
        "bpm_range": (62, 98),
        "manual_start_s": 6.0,
        "caption": "hue_heritage_nha_nhac, tieu_nhac_bat_am, dieu_xuan_nu, Vietnamese Hue Royal Court Tieu Nhac Bat Am piece Xuan Nu, lyrical poised interplay of Dan Nguyet, Dan Ty Ba, Dan Nhi, Sao Truc flute, Ken Bau and gentle court percussion, purely instrumental.",
    },
    {
        "id_prefix": "p1_ht_001",
        "group": "hoa_tau_ca_hue",
        "src_dir": "Nhom I Dieu Bac",
        "filename": "Ca Huế - Hòa tấu nhạc cụ dân tộc： Lưu thủy, Kim tiền, Xuân phong, Long hổ.wav",
        "ts": "2",
        "bpm_range": (76, 118),
        "caption": "hue_heritage_nha_nhac, hoa_tau_ngu_tuyet, dieu_tu_ban_luu_thuy_long_ho, Traditional Hue chamber Ngu Tuyet instrumental medley Luu Thuy Kim Tien Xuan Phong Long Ho, bright Bac pentatonic mode on Dan Tranh, Dan Nguyet, Dan Ty Ba, Dan Nhi and flute, purely instrumental.",
    },
    {
        "id_prefix": "p1_ht_002",
        "group": "hoa_tau_ca_hue",
        "src_dir": "Nhom I Dieu Bac",
        "filename": "Hòa Tấu Long Ngâm - Dàn Nhạc Dân Tộc.wav",
        "ts": "4",
        "bpm_range": (58, 92),
        "caption": "hue_heritage_nha_nhac, hoa_tau_ngu_tuyet, dieu_long_ngam, Traditional Hue chamber ensemble performing solemn Bac mode Long Ngam, stately drum opening into Dan Tranh, Dan Bau monochord, Dan Nguyet, Dan Nhi and Sao Truc bamboo flute, purely instrumental.",
    },
    {
        "id_prefix": "p1_ht_003",
        "group": "hoa_tau_ca_hue",
        "src_dir": "Nhom I Dieu Bac",
        "filename": "Hòa tấu Ca Huế thính phòng tại Phủ đệ với Lưu thủy, Kim tiền, Xuân phong, Long hỗ, Tẩu mã.wav",
        "ts": "2",
        "bpm_range": (76, 124),
        "caption": "hue_heritage_nha_nhac, hoa_tau_ngu_tuyet, dieu_ngu_ban_phu_de, Intimate Hue chamber Phu De quintet performing Luu Thuy Kim Tien Xuan Phong Long Ho Tau Ma on Dan Tranh, Dan Ty Ba, Dan Nguyet, Dan Nhi, bamboo flute and Sanh Tien, purely instrumental.",
    },
    {
        "id_prefix": "p1_ht_004",
        "group": "hoa_tau_ca_hue",
        "src_dir": "Nhom I Dieu Bac",
        "filename": "Hòa tấu liên hoàn： Long Ngâm Bình Bán Tây Mai Kim Tiền Xuân Phong và Long Hổ.wav",
        "ts": "2",
        "bpm_range": (74, 122),
        "caption": "hue_heritage_nha_nhac, hoa_tau_ngu_tuyet, dieu_lien_hoan_sau_ban, Rustic Hue chamber suite of six Bac mode tunes Long Ngam Binh Ban Tay Mai Kim Tien Xuan Phong Long Ho with crisp Dan Nhi, Dan Nguyet and vibrant Sanh Tien clapper, purely instrumental.",
    },
    {
        "id_prefix": "p1_ht_005",
        "group": "hoa_tau_ca_hue",
        "src_dir": "Nhom I Dieu Bac",
        "filename": "Lưu Thủy - Đàn Nhị ｜ Cổ Nhạc Huê.wav",
        "ts": "2",
        "bpm_range": (74, 114),
        "caption": "hue_heritage_nha_nhac, hoa_tau_ngu_tuyet, dieu_luu_thuy, Traditional Hue chamber ensemble performing Luu Thuy led by expressive singing Dan Nhi two-string fiddle accompanied by Dan Tranh, Dan Nguyet, bamboo flute and clapper, purely instrumental.",
    },
    {
        "id_prefix": "p1_ht_006",
        "group": "hoa_tau_ca_hue",
        "src_dir": "Nhom II Dieu Nam Xuan",
        "filename": "Đảo ngũ cung , trích 12 câu , diễn tấu & lòng bản . Nguồn video NS kiều Tấn.wav",
        "ts": "4",
        "bpm_range": (60, 96),
        "caption": "hue_heritage_nha_nhac, hoa_tau_ngu_tuyet, dieu_dao_ngu_cung, Traditional Hue chamber instrumental Dao Ngu Cung twelve phrases performed by Dan Tranh, Dan Nguyet, Dan Nhi and clear Song Loan wooden clapper in poised classical cadence, purely instrumental.",
    },
]

HOLDOUT_SPECS = [
    {
        "id_prefix": "ho_p1_001",
        "group": "holdout",
        "src_dir": "Nhom VI Nha nhac cung dinh Hue",
        "filename": "Xuân Phong (Đàn Nguyệt Nhã Nhạc).wav",
        "ts": "2",
        "bpm_range": (74, 114),
        "caption": "hue_heritage_solo_instrument, solo_dan_nguyet, dieu_xuan_phong, Solo Vietnamese Dan Nguyet two-string moon lute performing graceful Xuan Phong, crisp acoustic plucks and pentatonic bends, purely instrumental.",
    },
    {
        "id_prefix": "ho_p1_002",
        "group": "holdout",
        "src_dir": "Nhom VI Nha nhac cung dinh Hue",
        "filename": "Xuân nữ.wav",
        "ts": "4",
        "bpm_range": (62, 98),
        "caption": "hue_heritage_nha_nhac, tieu_nhac_bat_am, dieu_xuan_nu, Vietnamese Hue Royal Court Tieu Nhac Bat Am piece Xuan Nu, lyrical traditional court ensemble, purely instrumental.",
    },
    {
        "id_prefix": "ho_p1_003",
        "group": "holdout",
        "src_dir": "Nhom VI Nha nhac cung dinh Hue",
        "filename": "Lưu Thủy - Kim Tiền.wav",
        "ts": "2",
        "bpm_range": (76, 118),
        "caption": "hue_heritage_nha_nhac, tieu_nhac_bat_am, dieu_luu_thuy_kim_tien, Vietnamese Hue Royal Court Tieu Nhac ensemble performing Luu Thuy and Kim Tien, bright heterophonic strings and flute, purely instrumental.",
    },
    {
        "id_prefix": "ho_p1_004",
        "group": "holdout",
        "src_dir": "Nhom VI Nha nhac cung dinh Hue",
        "filename": "Đăng đàn cung.wav",
        "ts": "4",
        "bpm_range": (62, 98),
        "caption": "hue_heritage_nha_nhac, dai_nhac_le_nhac, dieu_dang_dan_cung, Vietnamese Hue Royal Court Dai Nhac ceremonial anthem Dang Dan Cung, Ken Bau shawm and ceremonial drums, purely instrumental.",
    },
]


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def highpass_and_dc(audio: np.ndarray, sr: int) -> np.ndarray:
    x = audio.astype(np.float64, copy=True)
    x -= np.mean(x, axis=0, keepdims=True)
    sos = signal.butter(4, HIGHPASS_HZ, btype="highpass", fs=sr, output="sos")
    x = signal.sosfiltfilt(sos, x, axis=0)
    return x


def ensure_stereo_44k(audio: np.ndarray, sr: int) -> np.ndarray:
    if audio.ndim == 1:
        audio = np.stack([audio, audio], axis=1)
    elif audio.shape[1] == 1:
        audio = np.repeat(audio, 2, axis=1)
    elif audio.shape[1] > 2:
        audio = audio[:, :2]
    if sr == TARGET_SR:
        return audio.astype(np.float64, copy=False)
    g = math.gcd(TARGET_SR, sr)
    up = TARGET_SR // g
    down = sr // g
    return signal.resample_poly(audio, up, down, axis=0).astype(np.float64, copy=False)


def trim_silence(audio: np.ndarray, sr: int, top_db: float = 45.0, pad_ms: float = 50.0) -> tuple[np.ndarray, float, float]:
    peak = float(np.max(np.abs(audio)))
    if peak < 1e-8:
        return audio, 0.0, len(audio) / sr
    thresh = peak * (10.0 ** (-top_db / 20.0))
    mono_abs = np.max(np.abs(audio), axis=1)
    win = max(1, int(sr * 0.05))
    nwin = len(mono_abs) // win
    if nwin == 0:
        return audio, 0.0, len(audio) / sr
    wmax = mono_abs[: nwin * win].reshape(nwin, win).max(axis=1)
    active = np.where(wmax > thresh)[0]
    if len(active) == 0:
        return audio, 0.0, len(audio) / sr
    pad = int(sr * pad_ms / 1000.0)
    start = max(0, int(active[0]) * win - pad)
    end = min(len(audio), int(active[-1] + 1) * win + pad)
    return audio[start:end], start / sr, end / sr


def apply_cosine_fades(audio: np.ndarray, sr: int, fade_in_ms: float = 30.0, fade_out_ms: float = 50.0) -> np.ndarray:
    out = audio.copy()
    fi = min(int(sr * fade_in_ms / 1000.0), len(out) // 4)
    fo = min(int(sr * fade_out_ms / 1000.0), len(out) // 4)
    if fi > 1:
        ramp = 0.5 * (1.0 - np.cos(np.linspace(0.0, np.pi, fi)))
        out[:fi] *= ramp[:, None]
    if fo > 1:
        ramp = 0.5 * (1.0 + np.cos(np.linspace(0.0, np.pi, fo)))
        out[-fo:] *= ramp[:, None]
    return out


def segment_at_valleys(audio: np.ndarray, sr: int, base_offset_s: float) -> list[tuple[np.ndarray, float, float]]:
    dur = len(audio) / sr
    if dur <= MAX_SEG_S:
        return [(audio, base_offset_s, base_offset_s + dur)]
    nseg = math.ceil(dur / TARGET_SEG_S)
    mono = np.mean(audio, axis=1)
    sec_len = len(mono) // sr
    if sec_len < 10:
        return [(audio, base_offset_s, base_offset_s + dur)]
    rms1 = np.sqrt(np.mean(mono[: sec_len * sr].reshape(sec_len, sr) ** 2, axis=1))
    cuts = [0.0]
    for k in range(1, nseg):
        ideal = k * (dur / nseg)
        lo = max(int(round(ideal)) - 22, int(round(cuts[-1])) + int(MIN_SEG_S))
        hi = min(int(round(ideal)) + 22, int(dur) - int(MIN_SEG_S), len(rms1) - 1)
        if hi > lo:
            best = lo + int(np.argmin(rms1[lo : hi + 1]))
        else:
            best = int(round(ideal))
        cuts.append(float(best))
    cuts.append(dur)
    for k in range(len(cuts) - 1):
        if cuts[k + 1] - cuts[k] > MAX_SEG_S:
            nseg += 1
            step = dur / nseg
            cuts = [k2 * step for k2 in range(nseg)] + [dur]
            break
    segs = []
    for k in range(len(cuts) - 1):
        s_idx = int(round(cuts[k] * sr))
        e_idx = min(len(audio), int(round(cuts[k + 1] * sr)))
        chunk = apply_cosine_fades(audio[s_idx:e_idx], sr, 30.0, 50.0)
        segs.append((chunk, base_offset_s + cuts[k], base_offset_s + cuts[k + 1]))
    return segs


def normalize_linear(audio: np.ndarray, target_rms_db: float, peak_ceiling_db: float = PEAK_CEILING_DB) -> tuple[np.ndarray, dict]:
    rms = float(np.sqrt(np.mean(audio ** 2)))
    peak = float(np.max(np.abs(audio)))
    if rms < 1e-9 or peak < 1e-9:
        return audio, {"rms_db": -99.0, "peak_db": -99.0, "crest_db": 0.0, "clips": 0}
    target_rms = 10.0 ** (target_rms_db / 20.0)
    peak_ceil = 10.0 ** (peak_ceiling_db / 20.0)
    gain_rms = target_rms / rms
    gain_peak = peak_ceil / peak
    gain = min(gain_rms, gain_peak)
    out = audio * gain
    out_peak = float(np.max(np.abs(out)))
    if out_peak >= 0.998:
        out = out * (peak_ceil / out_peak)
    out_rms = float(np.sqrt(np.mean(out ** 2)))
    out_peak = float(np.max(np.abs(out)))
    rms_db = 20.0 * math.log10(max(out_rms, 1e-9))
    peak_db = 20.0 * math.log10(max(out_peak, 1e-9))
    clips = int(np.sum(np.abs(out) >= 0.999))
    return out, {
        "rms_db": round(rms_db, 2),
        "peak_db": round(peak_db, 2),
        "crest_db": round(peak_db - rms_db, 2),
        "clips": clips,
    }


def estimate_bpm(audio: np.ndarray, sr: int, bpm_range: tuple[int, int]) -> int:
    mono = np.mean(audio, axis=1)
    decim = 2
    y = mono[::decim]
    sr_d = sr / decim
    nperseg = 1024
    hop = 256
    _, _, Z = signal.stft(y, fs=sr_d, nperseg=nperseg, noverlap=nperseg - hop)
    mag = np.log1p(10.0 * np.abs(Z))
    flux = np.maximum(0.0, np.diff(mag, axis=1)).mean(axis=0)
    flux -= np.mean(flux)
    if np.std(flux) < 1e-8 or len(flux) < 64:
        return int(round(sum(bpm_range) / 2.0))
    frame_rate = sr_d / hop
    ac = signal.correlate(flux, flux, mode="full")[len(flux) - 1 :]
    lo_bpm, hi_bpm = bpm_range
    min_lag = max(1, int(round(frame_rate * 60.0 / hi_bpm)))
    max_lag = min(len(ac) - 1, int(round(frame_rate * 60.0 / lo_bpm)))
    if max_lag <= min_lag:
        return int(round(sum(bpm_range) / 2.0))
    window = ac[min_lag : max_lag + 1].copy()
    lags = np.arange(min_lag, max_lag + 1, dtype=np.float64)
    bpms = 60.0 * frame_rate / lags
    mid = 0.5 * (lo_bpm + hi_bpm)
    sigma = max(12.0, 0.35 * (hi_bpm - lo_bpm))
    prior = np.exp(-0.5 * ((bpms - mid) / sigma) ** 2)
    scored = window * (0.65 + 0.35 * prior)
    best_lag = min_lag + int(np.argmax(scored))
    bpm = int(round(60.0 * frame_rate / best_lag))
    return max(lo_bpm, min(hi_bpm, bpm))


def estimate_keyscale(audio: np.ndarray, sr: int) -> str:
    mono = np.mean(audio, axis=1)
    y = mono[::2]
    sr_d = sr / 2.0
    nperseg = 4096
    _, _, Z = signal.stft(y, fs=sr_d, nperseg=nperseg, noverlap=2048)
    power = np.mean(np.abs(Z) ** 2, axis=1)
    freqs = np.fft.rfftfreq(nperseg, d=1.0 / sr_d)
    mask = (freqs >= 65.0) & (freqs <= 2400.0)
    freqs = freqs[mask]
    power = power[mask]
    chroma = np.zeros(12, dtype=np.float64)
    midi = 69.0 + 12.0 * np.log2(freqs / 440.0)
    pcs = np.mod(np.round(midi).astype(int), 12)
    for pc, pval in zip(pcs, power):
        chroma[pc] += pval
    norm = np.linalg.norm(chroma)
    if norm < 1e-12:
        return "C major"
    chroma /= norm
    best_score = -1e9
    best_label = "C major"
    for shift in range(12):
        for mode_name, prof in (("major", MAJOR_PROFILE), ("minor", MINOR_PROFILE)):
            p_rot = np.roll(prof, shift)
            p_rot = p_rot / np.linalg.norm(p_rot)
            sc = float(np.dot(chroma, p_rot))
            if sc > best_score:
                best_score = sc
                best_label = f"{NOTE_NAMES[shift]} {mode_name}"
    return best_label


def estimate_hpr_db(audio: np.ndarray, sr: int) -> float:
    mono = np.mean(audio, axis=1)
    mid = len(mono) // 2
    half = min(len(mono) // 2, sr * 20)
    seg = mono[max(0, mid - half) : min(len(mono), mid + half)][::2]
    _, _, Z = signal.stft(seg, fs=sr / 2.0, nperseg=1024, noverlap=768)
    S = np.abs(Z)
    H = signal.medfilt(S, kernel_size=(1, 17))
    P = signal.medfilt(S, kernel_size=(17, 1))
    e_h = float(np.sum(H ** 2))
    e_p = float(np.sum(P ** 2))
    return round(10.0 * math.log10((e_h + 1e-12) / (e_p + 1e-12)), 2)


def process_specs(specs: list[dict], ghm1_root: Path, out_root: Path, docx_src: Path | None, copy_docx_dir: Path | None) -> list[dict]:
    records = []
    if copy_docx_dir is not None:
        copy_docx_dir.mkdir(parents=True, exist_ok=True)
    docx_by_stem = {}
    if docx_src is not None and (docx_src / "list.json").is_file():
        items = json.loads((docx_src / "list.json").read_text(encoding="utf-8"))
        for idx, it in enumerate(items, 1):
            p = docx_src / f"{idx:02d}__{it['id']}.docx"
            if p.is_file():
                docx_by_stem[Path(it["name"]).stem] = (p, it["name"])

    for spec in specs:
        src_path = ghm1_root / spec["src_dir"] / spec["filename"]
        if not src_path.is_file():
            raise FileNotFoundError(f"Missing WAV: {src_path}")
        if copy_docx_dir is not None and src_path.stem in docx_by_stem:
            dp, dname = docx_by_stem[src_path.stem]
            shutil.copy2(dp, copy_docx_dir / dname)

        src_sha = sha256_file(src_path)
        data, sr = sf.read(str(src_path), dtype="float64", always_2d=True)
        m_start = float(spec.get("manual_start_s", 0.0))
        m_end = float(spec.get("manual_end_s", len(data) / sr))
        s0 = max(0, int(round(m_start * sr)))
        s1 = min(len(data), int(round(m_end * sr)))
        data = data[s0:s1]

        data = highpass_and_dc(data, sr)
        data = ensure_stereo_44k(data, sr)
        data, trim_s0, _ = trim_silence(data, TARGET_SR, top_db=45.0, pad_ms=50.0)
        base_offset = m_start + trim_s0
        segments = segment_at_valleys(data, TARGET_SR, base_offset)

        grp_dir = out_root / spec["group"]
        grp_dir.mkdir(parents=True, exist_ok=True)
        tgt_rms = SOLO_DN_TARGET_RMS_DB if spec["group"] == "solo_dan_nguyet" else TARGET_RMS_DB

        for idx, (seg_audio, seg_t0, seg_t1) in enumerate(segments, 1):
            seg_id = spec["id_prefix"] if len(segments) == 1 else f"{spec['id_prefix']}_p{idx:02d}"
            norm_audio, dsp = normalize_linear(seg_audio, tgt_rms, PEAK_CEILING_DB)
            dur_s = round(len(norm_audio) / TARGET_SR, 2)
            bpm = estimate_bpm(norm_audio, TARGET_SR, spec["bpm_range"])
            keyscale = estimate_keyscale(norm_audio, TARGET_SR)
            hpr_db = estimate_hpr_db(norm_audio, TARGET_SR)

            wav_out = grp_dir / f"{seg_id}.wav"
            sf.write(str(wav_out), norm_audio, TARGET_SR, subtype="PCM_16")

            custom_tag = "hue_heritage_solo_instrument" if spec["caption"].startswith("hue_heritage_solo_instrument") else "hue_heritage_nha_nhac"
            json_meta = {
                "caption": spec["caption"],
                "bpm": int(bpm),
                "keyscale": keyscale,
                "timesignature": str(spec["ts"]),
                "language": "unknown",
                "is_instrumental": True,
                "custom_tag": custom_tag,
            }
            (grp_dir / f"{seg_id}.json").write_text(json.dumps(json_meta, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
            (grp_dir / f"{seg_id}.lyrics.txt").write_text("[Instrumental]\n", encoding="utf-8")

            records.append(
                {
                    "id": seg_id,
                    "group": spec["group"],
                    "source_dir": spec["src_dir"],
                    "source_file": spec["filename"],
                    "source_sha256": src_sha,
                    "segment_range_sec": [round(seg_t0, 2), round(seg_t1, 2)],
                    "duration_s": dur_s,
                    "bpm": int(bpm),
                    "keyscale": keyscale,
                    "timesignature": str(spec["ts"]),
                    "rms_db": dsp["rms_db"],
                    "peak_db": dsp["peak_db"],
                    "crest_db": dsp["crest_db"],
                    "clips": dsp["clips"],
                    "hpr_db": hpr_db,
                    "caption": spec["caption"],
                }
            )
    return records


def verify_group_rms_spread(records: list[dict]) -> dict:
    summary = {}
    by_g = {}
    for r in records:
        by_g.setdefault(r["group"], []).append(r)
    for g, items in sorted(by_g.items()):
        rmss = [x["rms_db"] for x in items]
        peaks = [x["peak_db"] for x in items]
        durs = [x["duration_s"] for x in items]
        clips = sum(x["clips"] for x in items)
        summary[g] = {
            "count": len(items),
            "total_duration_min": round(sum(durs) / 60.0, 2),
            "min_dur_s": round(min(durs), 2),
            "max_dur_s": round(max(durs), 2),
            "rms_min_db": round(min(rmss), 2),
            "rms_max_db": round(max(rmss), 2),
            "rms_spread_db": round(max(rmss) - min(rmss), 2),
            "peak_max_db": round(max(peaks), 2),
            "total_clips": clips,
        }
    return summary


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--ghm1-dir", default=os.environ.get("GHM1_RAW_DIR", str(Path.home() / "Downloads" / "GHM 1")))
    ap.add_argument("--out-dir", default=str(REPO_ROOT / "training" / "GHM V1" / "P1"))
    ap.add_argument("--holdout-dir", default=str(REPO_ROOT / "training" / "GHM V1" / "holdout"))
    ap.add_argument("--docx-scratch", default="")
    args = ap.parse_args()

    ghm1_root = Path(args.ghm1_dir)
    out_root = Path(args.out_dir)
    holdout_root = Path(args.holdout_dir)
    out_root.mkdir(parents=True, exist_ok=True)
    holdout_root.mkdir(parents=True, exist_ok=True)
    (out_root.parent / ".gitkeep").write_text("", encoding="utf-8")

    docx_src = Path(args.docx_scratch) if args.docx_scratch else None
    p1_records = process_specs(P1_SPECS, ghm1_root, out_root, docx_src, out_root / "source_docx")
    ho_records = process_specs(HOLDOUT_SPECS, ghm1_root, holdout_root, None, None)

    p1_summary = verify_group_rms_spread(p1_records)
    ho_summary = verify_group_rms_spread(ho_records)

    report = {
        "project": "GHM V1",
        "stage": "P1",
        "source_tracks_train": len(P1_SPECS),
        "source_tracks_holdout": len(HOLDOUT_SPECS),
        "total_train_segments": len(p1_records),
        "total_holdout_segments": len(ho_records),
        "group_summary": p1_summary,
        "holdout_summary": ho_summary,
        "segments": p1_records,
        "holdout_segments": ho_records,
    }
    (out_root / "dataset_norm_report.json").write_text(
        json.dumps(report, indent=2, ensure_ascii=False) + "\n", encoding="utf-8"
    )
    print(json.dumps({"total_train_segments": len(p1_records), "group_summary": p1_summary, "holdout_summary": ho_summary}, indent=2, ensure_ascii=False))


if __name__ == "__main__":
    main()
