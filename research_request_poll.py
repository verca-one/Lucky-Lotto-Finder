"""
수동 추천 요청 처리 (research-request-poll.yml, 10분마다) — 서버 전용

앱 [수동 추천] → research_engine_requests 에 (목표 회차) 요청 1행
이 스크립트: 요청이 있고 그 회차 엔진이 아직 성공하지 않았으면 research-engine.yml 을 바로 실행시킨다 (GITHUB_TOKEN).
  pending    → 실행 요청 후 dispatched
  dispatched → 45분 지나도 성공 기록이 없으면 다시 실행 요청 (데이터 준비 대기 등)
  성공 기록이 생기면 done
앱 [토요일 최종본 지금 반영] → research_weekly_requests → research-weekly.yml 을 바로 실행 (토요일 점검 기록이 생기면 done)
앱 연구소 [AI 부서 새로고침] → research_ai_requests → research-strategy.yml 을 바로 실행 (7183 · 브리핑전담부서 · 전략기획부 · 연금 · 스피또)
  pending → 실행 요청 후 dispatched(run_url) → 그 실행이 끝나면 done(conclusion) · 90분 넘게 안 끝나면 done(timeout)
최신 회차 + 1 이 아닌 요청은 무시한다. 외부 사이트 접속 없음 (DB · GitHub API 만).
"""

import os
import sys
from datetime import datetime, timedelta, timezone

import requests

PIPELINE_VERSION = "sp-1.0"
REDISPATCH_MIN = 45
AI_WORKFLOW = "research-strategy.yml"
AI_TIMEOUT_MIN = 90


def ai_requests(get, patch, token, repo, now):
    """연구소 [AI 부서 새로고침] 요청 처리 — 회차와 상관없이 요청마다 research-strategy 를 한 번 돌린다"""
    try:
        reqs = get("research_ai_requests", {"select": "*", "status": "neq.done", "order": "id"})
    except requests.HTTPError as e:
        print(f"research_ai_requests 없음 또는 조회 실패 — 건너뜀 ({e.response.status_code})")
        return
    if not reqs:
        print("AI 부서 새로고침 요청 없음")
        return
    if not token or not repo:
        print("GH_TOKEN / GITHUB_REPOSITORY 없음 — 실행 요청 불가")
        return
    gh = {"Authorization": f"Bearer {token}", "Accept": "application/vnd.github+json"}
    api = f"https://api.github.com/repos/{repo}/actions/workflows/{AI_WORKFLOW}"

    def ts(v):
        return datetime.fromisoformat(v.replace("Z", "+00:00"))

    # 대기 중 요청은 한 번의 실행으로 묶는다 — 단계별 [재시도]를 여러 개 눌러도 실행은 하나 (같은 워크플로는 대기 줄이 하나뿐이라)
    pend = [r for r in reqs if r["status"] == "pending"]
    if pend:
        order = ["auto", "a7183", "review", "direction", "pension", "speetto"]
        parts = sorted({(r.get("parts") or "auto") for r in pend if (r.get("parts") or "auto") in order}, key=order.index)
        ids = {"id": f"in.({','.join(str(r['id']) for r in pend)})"}
        res = requests.post(api + "/dispatches", headers=gh, json={"ref": "main", "inputs": {"parts": ",".join(parts)}}, timeout=30)
        if res.status_code != 204:
            print(f"{AI_WORKFLOW} 실행 요청 실패 {res.status_code} {res.text[:200]}")
            patch("research_ai_requests", ids, {"status": "done", "done_at": now.isoformat(), "conclusion": "dispatch_failed"})
        else:
            patch("research_ai_requests", ids, {"status": "dispatched", "dispatched_at": now.isoformat()})
            print(f"AI 부서 요청 {len(pend)}건 — {AI_WORKFLOW} 실행 요청 (몫: {','.join(parts)})")
    for r in reqs:
        rid = {"id": f"eq.{r['id']}"}
        if r["status"] == "pending":
            continue
        # dispatched — 요청 뒤에 생긴 수동 실행을 찾아 끝났는지 본다
        since = ts(r["dispatched_at"]) - timedelta(minutes=2)
        runs = requests.get(api + "/runs", headers=gh, params={"event": "workflow_dispatch", "per_page": 10}, timeout=30).json()
        mine = [x for x in runs.get("workflow_runs", []) if ts(x["created_at"]) >= since]
        run = min(mine, key=lambda x: x["created_at"]) if mine else None
        started = run and (run.get("run_started_at") or run["created_at"])
        if run and (not r.get("run_url") or not r.get("run_started_at")):
            patch("research_ai_requests", rid, {"run_url": run["html_url"], "run_started_at": started})
        if run and run["status"] == "completed":
            patch("research_ai_requests", rid, {"status": "done", "done_at": now.isoformat(), "conclusion": run["conclusion"] or "unknown",
                                                "run_started_at": started, "run_ended_at": run["updated_at"]})
            print(f"AI 부서 새로고침 #{r['id']} 끝 — {run['conclusion']}")
        elif now - ts(r["dispatched_at"]) > timedelta(minutes=AI_TIMEOUT_MIN):
            patch("research_ai_requests", rid, {"status": "done", "done_at": now.isoformat(), "conclusion": "timeout"})
            print(f"AI 부서 새로고침 #{r['id']} — {AI_TIMEOUT_MIN}분 넘어 끝난 것으로 처리")
        else:
            print(f"AI 부서 새로고침 #{r['id']} 실행 중 ({run['status'] if run else '시작 대기'})")


# 앱 '수집 현황' [수동 실행] (2026-12-14 사용자 지시 — 크롤링 보호 규칙의 예외): 기존 수집 워크플로를 그대로 한 번 실행 요청만 한다
CRAWL_WF = {"lotto_numbers": "collect-lotto-numbers.yml", "lotto_stores": "crawl-lotto.yml",
            "pension_numbers": "collect-pension-numbers.yml", "pension_stores": "crawl-pension.yml"}
CRAWL_GAP_MIN = 60   # 같은 종류는 이 시간에 한 번만


def crawl_plan(reqs, recent, now):
    """대기 요청 → [(요청 id 들, 종류, 실행할지)] (순수 함수). recent = 종류별 마지막 실행 요청 시각"""
    out = []
    for kind in CRAWL_WF:
        ids = [r["id"] for r in reqs if r["kind"] == kind]
        if ids:
            last = recent.get(kind)
            out.append((ids, kind, last is None or now - last > timedelta(minutes=CRAWL_GAP_MIN)))
    return out


def crawl_requests(get, patch, token, repo, now):
    try:
        reqs = get("crawl_run_requests", {"select": "id,kind", "status": "eq.pending", "order": "id"})
        done = get("crawl_run_requests", {"select": "kind,dispatched_at", "status": "eq.dispatched", "order": "dispatched_at.desc", "limit": "20"})
    except requests.HTTPError as e:
        print(f"crawl_run_requests 없음 또는 조회 실패 — 건너뜀 ({e.response.status_code})")
        return
    recent = {}
    for r in done:
        recent.setdefault(r["kind"], datetime.fromisoformat(r["dispatched_at"].replace("Z", "+00:00")))
    for ids, kind, go in crawl_plan(reqs, recent, now):
        f = {"id": f"in.({','.join(map(str, ids))})"}
        if not go:
            patch("crawl_run_requests", f, {"status": "skipped"})
            print(f"수집 수동 실행 {kind} — {CRAWL_GAP_MIN}분 안에 이미 실행해 건너뜀")
            continue
        res = requests.post(f"https://api.github.com/repos/{repo}/actions/workflows/{CRAWL_WF[kind]}/dispatches",
                            headers={"Authorization": f"Bearer {token}", "Accept": "application/vnd.github+json"},
                            json={"ref": "main"}, timeout=30)
        ok = res.status_code == 204
        patch("crawl_run_requests", f, {"status": "dispatched" if ok else "failed", "dispatched_at": now.isoformat()})
        print(f"수집 수동 실행 {kind} → {CRAWL_WF[kind]} {'요청함' if ok else f'실패 {res.status_code}'}")


def main():
    url, key = os.environ.get("SUPABASE_URL", ""), os.environ.get("SUPABASE_KEY", "")
    token, repo = os.environ.get("GH_TOKEN", ""), os.environ.get("GITHUB_REPOSITORY", "")
    if not url or not key:
        sys.exit("SUPABASE_URL / SUPABASE_KEY 환경변수 필요")
    base = url.rstrip("/") + "/rest/v1/"
    h = {"apikey": key, "Content-Type": "application/json"}
    if not key.startswith("sb_"):
        h["Authorization"] = f"Bearer {key}"

    def get(t, p):
        r = requests.get(base + t, params=p, headers=h, timeout=60)
        r.raise_for_status()
        return r.json()

    def patch(t, p, row):
        r = requests.patch(base + t, params=p, headers=dict(h, Prefer="return=minimal"), json=row, timeout=60)
        r.raise_for_status()

    latest = get("lotto_winning_numbers", {"select": "round", "order": "round.desc", "limit": "1"})[0]["round"]
    now = datetime.now(timezone.utc)

    def engine_done(t):
        return bool(get("research_pipeline_runs", {"select": "id", "pipeline_version": f"eq.{PIPELINE_VERSION}",
                                                   "target_round": f"eq.{t}", "status": "eq.success", "limit": "1"}))

    def weekly_done(t):
        rows = get("research_results", {"select": "payload->sat", "research_type": "eq.weekly_digest", "model_version": "eq.wd-1.0",
                                        "target_round": f"eq.{t}", "limit": "1"})
        return bool(rows and rows[0].get("sat"))

    # (요청 테이블, 실행할 워크플로, 완료 판단, 이름)
    for table, wf, is_done, name in [("research_engine_requests", "research-engine.yml", engine_done, "수동 추천 → Research Engine"),
                                     ("research_weekly_requests", "research-weekly.yml", weekly_done, "토요일 최종본 지금 반영 → Research Weekly Check")]:
        try:
            reqs = get(table, {"select": "*", "status": "neq.done", "order": "target_round.desc"})
        except requests.HTTPError as e:
            print(f"{table} 없음 또는 조회 실패 — 건너뜀 ({e.response.status_code})")
            continue
        if not reqs:
            print(f"{name} 요청 없음")
            continue
        for r in reqs:
            t = r["target_round"]
            if t != latest + 1:
                print(f"{t}회 요청 — 현재 목표({latest + 1}회)가 아니므로 무시")
                continue
            if is_done(t):
                patch(table, {"target_round": f"eq.{t}"}, {"status": "done", "done_at": now.isoformat()})
                print(f"{t}회 {name} 이미 완료 — 요청 완료 처리")
                continue
            last = r.get("dispatched_at")
            if r["status"] == "dispatched" and last:
                age = now - datetime.fromisoformat(last.replace("Z", "+00:00"))
                if age < timedelta(minutes=REDISPATCH_MIN):
                    print(f"{t}회 실행 요청 후 {int(age.total_seconds() // 60)}분 — 대기")
                    continue
            if not token or not repo:
                print("GH_TOKEN / GITHUB_REPOSITORY 없음 — 실행 요청 불가")
                continue
            res = requests.post(f"https://api.github.com/repos/{repo}/actions/workflows/{wf}/dispatches",
                                headers={"Authorization": f"Bearer {token}", "Accept": "application/vnd.github+json"},
                                json={"ref": "main"}, timeout=30)
            if res.status_code != 204:
                print(f"{wf} 실행 요청 실패 {res.status_code} {res.text[:200]}")
                continue
            patch(table, {"target_round": f"eq.{t}"}, {"status": "dispatched", "dispatched_at": now.isoformat()})
            print(f"{t}회 {name} 실행 요청")

    ai_requests(get, patch, token, repo, now)
    crawl_requests(get, patch, token, repo, now)


if __name__ == "__main__":
    main()
