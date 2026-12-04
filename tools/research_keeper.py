"""
연구 지킴이 (research-keeper.yml) — GitHub 예약 실행이 밀려도 연구 워크플로가 제때 돌게 (2026-12-01 사용자 지시: PC 없이 앱 · GitHub 만으로 자동화)

  GitHub 이 이 저장소의 cron 을 6~9시간씩 늦추거나 건너뛴다 — 11/30 월요일 17:05 연구 전략은 아예 안 돌았고,
  '10분마다' 요청 확인도 실제로는 6~9시간에 한 번. 그래서 Actions 안에서 지킴이가 10분마다 '이 시각이면 이미 돌았어야
  하는데 안 돈' 연구 워크플로만 workflow_dispatch 로 실행시킨다. 지킴이는 한 번에 약 5시간 40분 돌고, 끝날 때 다음 지킴이를
  스스로 띄운다(GITHUB_TOKEN 의 workflow_dispatch 는 새 실행을 만든다). 사슬이 끊기면 3시간마다의 예비 cron 이 다시 잇는다.
  공개 저장소라 Actions 시간은 무료. GitHub cron 은 그대로 둔다 — 겹쳐 돌아도 각 단계가 이미 된 것은 건너뛴다.

  · 연구 워크플로만 다룬다. 크롤링(crawl-*) · 당첨번호 수집(collect-*)은 건드리지 않는다.
  · 토큰: Actions 에서는 GH_TOKEN(GITHUB_TOKEN), PC 에서는 git 에 저장된 로그인 정보. 화면 · 파일에 남기지 않음.
  · 동행복권 접속 없음 — api.github.com 만 부른다.

사용: python tools/research_keeper.py --loop 340   (Actions: 340분 동안 10분마다, 끝나면 다음 지킴이 실행)
      python tools/research_keeper.py --dry-run     (무엇을 실행할지 보기만)
      python tools/research_keeper.py --selfcheck
"""

import argparse
import os
import sys
import time
from datetime import datetime, timedelta, timezone

import requests

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from run_workflow import REPO, git_token  # noqa: E402

KST = timezone(timedelta(hours=9))
TICK = 600          # 10분마다


def rules(now):
    """지금(KST) 돌았어야 하는 것 → [(워크플로, 이 시각 이후에 시작된 실행이 있어야 함, 입력)] (순수 함수 — selfcheck 대상)"""
    k = now.astimezone(KST)
    day17 = k.replace(hour=17, minute=0, second=0, microsecond=0)
    out = [("research-request-poll.yml", k - timedelta(minutes=10), {}),     # 앱 요청 (AI 부서 재시도 · 엔진 바로 시작)
           ("research-engine.yml", k - timedelta(hours=2), {})]             # 2시간마다 gate (준비 안 됐으면 바로 끝남)
    # 연구 전략 — 매일 17:05 전체 실행 (17시 전이면 어제 17시 이후에 돌았어야 함)
    full_since = day17 if k >= day17 + timedelta(minutes=5) else day17 - timedelta(days=1)
    out.append(("research-strategy.yml", full_since, {"slot": "full"}))
    # 제미나이 재시도 — 화~금 창(17:05 ~ 다음 날 05:05), 2시간마다 (금 = 연금, 2026-12-05)
    wd = (k - timedelta(hours=6, minutes=30)).weekday()
    in_window = 1 <= wd <= 4 and not (6 <= k.hour < 19)
    if in_window:
        out.append(("research-strategy.yml", k - timedelta(hours=2), {"slot": "retry"}))
    # 7183 — 매일 17:10 뒤 한 번 · 토 추첨 뒤 ~ 월 16시는 4시간마다 (월요일 공개 뒤 첫 실행에서 번호 등록)
    out.append(("research-7183.yml", day17 if k >= day17 + timedelta(minutes=10) else day17 - timedelta(days=1), {}))
    sat_draw = (k - timedelta(days=(k.weekday() - 5) % 7)).replace(hour=21, minute=0, second=0, microsecond=0)
    if sat_draw <= k < sat_draw + timedelta(hours=43):     # 토 21시 ~ 월 16시
        out.append(("research-7183.yml", k - timedelta(hours=4), {}))
    # 연금 최종본(목 08:00) · 토요일 복기(토 08:00) — 그날 안에 한 번
    for wf, wday in (("research-pension-final.yml", 3), ("research-weekly.yml", 5)):
        if k.weekday() == wday and 8 <= k.hour < 20:
            out.append((wf, k.replace(hour=8, minute=0, second=0, microsecond=0), {}))
    return out


def plan(now, last):
    """last: 워크플로 → 가장 최근 실행 시작 시각(UTC). 같은 워크플로는 한 번만 실행 (순수 함수)"""
    todo = {}
    for wf, since, inputs in rules(now):
        if wf in todo:
            continue
        t = last.get(wf)
        if t is None or t < since:
            todo[wf] = inputs
    return todo


def selfcheck():
    mon1707 = datetime(2026, 11, 30, 8, 7, tzinfo=timezone.utc)   # 월 17:07 KST
    old = datetime(2026, 11, 29, 0, 0, tzinfo=timezone.utc)
    p = plan(mon1707, {w: old for w in ("research-request-poll.yml", "research-engine.yml", "research-strategy.yml", "research-7183.yml")})
    assert p["research-strategy.yml"] == {"slot": "full"}, p
    fresh = {w: mon1707 for w in ("research-request-poll.yml", "research-engine.yml", "research-strategy.yml", "research-7183.yml")}
    assert plan(mon1707 + timedelta(minutes=5), fresh) == {}                         # 다 돌았으면 아무것도 안 함
    tue0107 = mon1707 + timedelta(hours=8)                                            # 화 01:07 KST = 월요일 창 → 재시도 없음
    assert "research-strategy.yml" not in plan(tue0107, fresh)
    wed0107 = tue0107 + timedelta(days=1)                                             # 수 01:07 = 화요일 창 재시도
    assert plan(wed0107, {**fresh, "research-strategy.yml": mon1707 + timedelta(days=1)})["research-strategy.yml"] == {"slot": "retry"}
    tue1000 = mon1707 + timedelta(hours=17)                                           # 화 10:07 — 창 밖, 17시 전 → 어제 17시 이후 돌았으면 됨
    assert "research-strategy.yml" not in plan(tue1000, fresh)
    sat0107 = mon1707 + timedelta(days=4, hours=8)                                    # 토 01:07 = 금요일(연금) 창 재시도
    assert plan(sat0107, {**fresh, "research-strategy.yml": mon1707 + timedelta(days=4)})["research-strategy.yml"] == {"slot": "retry"}
    sun = datetime(2026, 11, 29, 3, 7, tzinfo=timezone.utc)                           # 일 12:07 KST — 7183 4시간마다
    assert "research-7183.yml" in plan(sun, {"research-7183.yml": sun - timedelta(hours=5)})
    assert "research-7183.yml" not in plan(sun, {"research-7183.yml": sun - timedelta(hours=1)})
    thu = datetime(2026, 12, 3, 0, 7, tzinfo=timezone.utc)                            # 목 09:07 KST — 연금 최종본
    assert "research-pension-final.yml" in plan(thu, {})
    print("selfcheck ok")


def kick(h, api, dry=False):
    now = datetime.now(timezone.utc)
    wanted = {wf for wf, _, _ in rules(now)}
    last = {}
    for wf in wanted:
        r = requests.get(f"{api}/{wf}/runs", headers=h, params={"per_page": 1}, timeout=30)
        r.raise_for_status()
        runs = r.json().get("workflow_runs") or []
        if runs:
            last[wf] = datetime.fromisoformat(runs[0]["created_at"].replace("Z", "+00:00"))
    lines = []
    for wf, inputs in plan(now, last).items():
        if dry:
            lines.append(f"(보기만) {wf} {inputs}")
            continue
        r = requests.post(f"{api}/{wf}/dispatches", headers=h, json={"ref": "main", **({"inputs": inputs} if inputs else {})}, timeout=30)
        lines.append(f"{wf} {inputs} → {'실행 요청' if r.status_code == 204 else f'실패 HTTP {r.status_code}'}")
    print(f"{now.astimezone(KST):%Y-%m-%d %H:%M} " + (" | ".join(lines) if lines else "모두 제때 돎"), flush=True)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--dry-run", action="store_true")
    ap.add_argument("--selfcheck", action="store_true")
    ap.add_argument("--loop", type=int, default=0, help="이 분(分) 동안 10분마다 확인하고, 끝나면 다음 지킴이(research-keeper.yml)를 띄움")
    a = ap.parse_args()
    if a.selfcheck:
        return selfcheck()
    tok = os.environ.get("GH_TOKEN") or git_token()
    h = {"Authorization": f"Bearer {tok}", "Accept": "application/vnd.github+json", "X-GitHub-Api-Version": "2022-11-28"}
    api = f"https://api.github.com/repos/{REPO}/actions/workflows"
    end = time.time() + a.loop * 60
    while True:
        try:
            kick(h, api, a.dry_run)
        except Exception as e:  # 한 번 실패해도 다음 차례에 다시
            print(f"확인 실패: {str(e)[:200]}", flush=True)
        if time.time() + TICK > end:
            break
        time.sleep(TICK)
    if a.loop and not a.dry_run:
        r = requests.post(f"{api}/research-keeper.yml/dispatches", headers=h, json={"ref": "main"}, timeout=30)
        print(f"다음 지킴이 {'실행 요청' if r.status_code == 204 else f'실패 HTTP {r.status_code} — 예비 cron 이 다시 이음'}")


if __name__ == "__main__":
    main()
