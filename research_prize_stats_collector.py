"""
research_prize_stats_collector.py — 회차별 판매액·등수별 당첨자 수 독립 수집기 (2026-10-09 수집 승인)

* 기존 크롤러(lotto_verca_*.py)·GitHub Actions 와 무관한 독립 스크립트. 기존 테이블은 건드리지 않는다.
* 출처: 동행복권 공개 당첨결과 JSON  GET /lt645/selectPstLt645InfoNew.do?srchDir=center|older&srchLtEpsd|srchCursorLtEpsd
  (10회차/페이지). 요청 간격 1초, 식별 가능한 User-Agent, 재시도 3회.
* 저장: --out JSON 파일(항상) + SUPABASE_URL/SUPABASE_KEY 환경변수가 있으면 research_prize_stats 테이블 upsert.

사용:  python research_prize_stats_collector.py --from 1 --to 1244 --out research_prize_stats.json
       python research_prize_stats_collector.py --latest 20        # 최신 20회차만
       python research_prize_stats_collector.py --upload-only research_prize_stats.json
"""
import argparse, json, os, sys, time
from datetime import datetime, timezone

import requests
import urllib3

urllib3.disable_warnings()
BASE = "https://www.dhlottery.co.kr"
API = BASE + "/lt645/selectPstLt645InfoNew.do"
UA = "LuckyLottoFinder-Research/1.0 (prize-stats collector; contact: app admin)"
HEADERS = {"User-Agent": UA, "Accept": "application/json, text/javascript, */*; q=0.01",
           "X-Requested-With": "XMLHttpRequest", "Accept-Language": "ko-KR,ko;q=0.9",
           "Referer": BASE + "/lt645/result"}
SLEEP = 1.0


def session_with_warmup():
    s = requests.Session()
    try:
        s.get(BASE + "/common.do", params={"method": "main"}, headers={"User-Agent": UA}, timeout=15, verify=False)
        time.sleep(SLEEP)
        s.get(BASE + "/lt645/result", headers={"User-Agent": UA}, timeout=15, verify=False)
        time.sleep(SLEEP)
    except Exception as e:
        print(f"[warn] warm-up failed (continuing): {e}", file=sys.stderr)
    return s


def fetch_page(s, params):
    for attempt in range(3):
        try:
            r = s.get(API, params=params, headers=HEADERS, timeout=40, verify=False)
            txt = r.text.strip()
            if r.status_code == 200 and txt.startswith("{"):
                data = r.json().get("data") or {}
                return data.get("list") or []
            print(f"[warn] non-JSON response (status {r.status_code}) attempt {attempt+1}", file=sys.stderr)
        except Exception as e:
            print(f"[warn] request error attempt {attempt+1}: {e}", file=sys.stderr)
        time.sleep(SLEEP * 10 * (attempt + 1))  # 차단·타임아웃 시 길게 대기 후 재시도
    return []


def to_int(v):
    try:
        return int(v) if v is not None else None
    except (TypeError, ValueError):
        return None


def normalize(item):
    ymd = str(item.get("ltRflYmd") or "")
    draw_date = f"{ymd[0:4]}-{ymd[4:6]}-{ymd[6:8]}" if len(ymd) == 8 else None
    row = {
        "round": to_int(item.get("ltEpsd")), "draw_date": draw_date,
        "num1": to_int(item.get("tm1WnNo")), "num2": to_int(item.get("tm2WnNo")), "num3": to_int(item.get("tm3WnNo")),
        "num4": to_int(item.get("tm4WnNo")), "num5": to_int(item.get("tm5WnNo")), "num6": to_int(item.get("tm6WnNo")),
        "bonus": to_int(item.get("bnsWnNo")),
        "total_sales_amount": to_int(item.get("wholEpsdSumNtslAmt")),
        "prize_pool_amount": to_int(item.get("rlvtEpsdSumNtslAmt")),
        "auto_winners": to_int(item.get("winType1")), "manual_winners": to_int(item.get("winType2")),
        "semi_auto_winners": to_int(item.get("winType3")),
        "raw": item,
    }
    for k in range(1, 6):
        row[f"rank{k}_winners"] = to_int(item.get(f"rnk{k}WnNope"))
        row[f"rank{k}_amount"] = to_int(item.get(f"rnk{k}WnAmt"))
        row[f"rank{k}_total"] = to_int(item.get(f"rnk{k}SumWnAmt"))
    return row


# 2026-10-11 사용자 지시: PC(로컬)에서 동행복권 접속 금지. GitHub Actions(서버)에서만 수집 허용.
# 로컬에서는 --upload-only(기존 JSON → DB)만 가능.
DHLOTTERY_ACCESS_FORBIDDEN = os.getenv("GITHUB_ACTIONS") != "true"


def collect(from_round, to_round, keep_newer=False):
    if DHLOTTERY_ACCESS_FORBIDDEN:
        raise SystemExit("PC에서 동행복권 접속이 금지되어 있습니다 (2026-10-11). 수집은 GitHub Actions 에서만 실행됩니다. 로컬은 --upload-only 만 가능합니다.")
    s = session_with_warmup()
    rows = {}
    cursor = to_round
    # center 페이지로 시작 → older 커서로 과거 방향 진행
    page = fetch_page(s, {"srchDir": "center", "srchLtEpsd": str(to_round)})
    while True:
        if not page:
            print(f"[info] empty page at cursor {cursor}; stop", file=sys.stderr)
            break
        for it in page:
            r = normalize(it)
            # keep_newer: '최신 회차' 조회가 옛 회차(예: 1248)를 돌려줘도 같은 페이지에 실린 더 새 회차(1249·1250)를 버리지 않음
            if r["round"] and from_round <= r["round"] and (keep_newer or r["round"] <= to_round):
                rows[r["round"]] = r
        min_round = min(to_int(it.get("ltEpsd")) or 10**9 for it in page)
        print(f"[fetch] {min_round}~{max(to_int(it.get('ltEpsd')) or 0 for it in page)} ({len(rows)} collected)", file=sys.stderr)
        if min_round <= from_round or min_round <= 1:
            break
        cursor = min_round
        time.sleep(SLEEP)
        page = fetch_page(s, {"srchDir": "older", "srchCursorLtEpsd": str(cursor)})
    return [rows[k] for k in sorted(rows)]


def db_latest_round():
    """우리 DB 의 최신 추첨 회차 (lotto_winning_numbers, 읽기만) — 없거나 실패면 None"""
    url, key = os.getenv("SUPABASE_URL"), os.getenv("SUPABASE_KEY")
    if not url or not key:
        return None
    try:
        from supabase import create_client
        r = create_client(url, key).table("lotto_winning_numbers").select("round").order("round", desc=True).limit(1).execute()
        return int(r.data[0]["round"]) if r.data else None
    except Exception as e:
        print(f"[warn] DB 최신 회차 조회 실패: {e}", file=sys.stderr)
        return None


def upload(rows):
    url, key = os.getenv("SUPABASE_URL"), os.getenv("SUPABASE_KEY")
    if not url or not key:
        print("[info] SUPABASE_URL/SUPABASE_KEY not set → upload skipped", file=sys.stderr)
        return 0
    from supabase import create_client
    client = create_client(url, key)
    done = 0
    for i in range(0, len(rows), 200):
        chunk = [{k: v for k, v in r.items()} for r in rows[i:i + 200]]
        for r in chunk:
            r["collected_at"] = datetime.now(timezone.utc).isoformat()
        client.table("research_prize_stats").upsert(chunk, on_conflict="round").execute()
        done += len(chunk)
        print(f"[upload] {done}/{len(rows)}", file=sys.stderr)
    return done


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--from", dest="from_round", type=int, default=1)
    ap.add_argument("--to", dest="to_round", type=int, default=None)
    ap.add_argument("--latest", type=int, default=None, help="최신 N회차만")
    ap.add_argument("--out", default="research_prize_stats.json")
    ap.add_argument("--upload-only", default=None, help="기존 JSON 을 업로드만")
    ap.add_argument("--sleep", type=float, default=1.0, help="요청 간격(초)")
    a = ap.parse_args()
    global SLEEP
    SLEEP = a.sleep

    if a.upload_only:
        rows = json.load(open(a.upload_only, encoding="utf-8"))["rows"]
        n = upload(rows)
        print(json.dumps({"uploaded": n, "rows": len(rows)}))
        return

    if DHLOTTERY_ACCESS_FORBIDDEN:
        raise SystemExit("PC에서 동행복권 접속이 금지되어 있습니다 (2026-10-11). 수집은 GitHub Actions 에서만 실행됩니다. 로컬은 --upload-only 만 가능합니다.")
    to_round = a.to_round
    if to_round is None:
        s = session_with_warmup()
        # '최신' 조회(srchDir=latest)가 빈 목록을 돌려주면 예전엔 1244회 근처(center)로 떨어져 1252회에서 멈췄다
        # (2026-12-07 — 1253회가 3주째 안 들어옴). 우리 DB 의 최신 추첨 회차를 함께 써서 그 회차 주변을 가져온다.
        dbl = db_latest_round()
        latest = fetch_page(s, {"srchDir": "latest", "srchCursorLtEpsd": "9999"})             or fetch_page(s, {"srchDir": "center", "srchLtEpsd": str(dbl or 1244)})
        site = max(to_int(it.get("ltEpsd")) or 0 for it in latest) if latest else 0
        to_round = max(site, dbl or 0) or 1244
        print(f"[latest] 사이트 {site or '-'} · DB {dbl or '-'} → {to_round}회까지", file=sys.stderr)
    from_round = a.from_round if a.latest is None else max(1, to_round - a.latest + 1)

    rows = collect(from_round, to_round, keep_newer=a.to_round is None)
    to_round = max([to_round] + [x["round"] for x in rows])
    json.dump({"source": API, "collected_at": datetime.now(timezone.utc).isoformat(),
               "from": from_round, "to": to_round, "count": len(rows), "rows": rows},
              open(a.out, "w", encoding="utf-8"), ensure_ascii=False, indent=1)
    n = upload(rows)
    missing = [r for r in range(from_round, to_round + 1) if r not in {x["round"] for x in rows}]
    print(json.dumps({"from": from_round, "to": to_round, "collected": len(rows), "missing": missing[:20],
                      "missing_count": len(missing), "uploaded": n, "out": a.out}))


if __name__ == "__main__":
    main()
