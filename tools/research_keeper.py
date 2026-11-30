"""
GitHub 예약 실행 대신 PC 에서 제때 눌러 주기 (2026-12-01 사용자 지시 "니가 알아서 해줘")

  GitHub 이 이 저장소의 예약 실행(cron)을 6~9시간씩 늦추거나 건너뛴다 — 11/30 월요일 17:05 연구 전략은 아예 안 돌았고,
  '10분마다' 요청 확인도 실제로는 6~9시간에 한 번. 그래서 Windows 작업 스케줄러가 이 스크립트를 30분마다 부르고,
  스크립트는 '이 시각이면 이미 돌았어야 하는데 안 돈' 연구 워크플로만 workflow_dispatch 로 실행시킨다.
  GitHub cron 은 그대로 둔다(PC 가 꺼져 있을 때의 예비) — 겹쳐 돌아도 각 단계가 이미 된 것은 건너뛴다.

  · 연구 워크플로만 다룬다. 크롤링(crawl-*) · 당첨번호 수집(collect-*)은 건드리지 않는다.
  · GitHub 로그인은 git 에 저장된 로그인 정보(tools/run_workflow.py 와 같은 방식, 화면·파일에 남기지 않음).
  · 동행복권 접속 없음 — api.github.com 만 부른다.

사용: python tools/local_kick.py            (작업 스케줄러가 30분마다)
      python tools/local_kick.py --dry-run  (무엇을 실행할지 보기만)
      python tools/local_kick.py --selfcheck
"""

import argparse
import os
import sys
from datetime import datetime, timedelta, timezone

import requests

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from run_workflow import REPO, git_token  # noqa: E402

KST = timezone(timedelta(hours=9))
LOG = os.path.join(os.path.dirname(os.path.abspath(__file__)), "local_kick.log")


def rules(now):
    """지금(KST) 돌았어야 하는 것 → [(워크플로, 이 시각 이후에 시작된 실행이 있어야 함, 입력)] (순수 함수 — selfcheck 대상)"""
    k = now.astimezone(KST)
    day17 = k.replace(hour=17, minute=0, second=0, microsecond=0)
    out = [("research-request-poll.yml", k - timedelta(minutes=30), {}),     # 앱 요청 (AI 부서 재시도 · 엔진 바로 시작)
           ("research-engine.yml", k - timedelta(hours=2), {})]             # 2시간마다 gate (준비 안 됐으면 바로 끝남)
    # 연구 전략 — 매일 17:05 전체 실행 (17시 전이면 어제 17시 이후에 돌았어야 함)
    full_since = day17 if k >= day17 + timedelta(minutes=5) else day17 - timedelta(days=1)
    out.append(("research-strategy.yml", full_since, {"slot": "full"}))
    # 제미나이 재시도 — 월~목 창(17:05 ~ 다음 날 05:05), 2시간마다
    wd = (k - timedelta(hours=6, minutes=30)).weekday()
    in_window = wd <= 3 and not (6 <= k.hour < 19)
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
    assert plan(mon1707 + timedelta(minutes=20), fresh) == {}                         # 다 돌았으면 아무것도 안 함
    tue0107 = mon1707 + timedelta(hours=8)                                            # 화 01:07 KST = 월요일 창 재시도
    assert plan(tue0107, fresh)["research-strategy.yml"] == {"slot": "retry"}
    tue1000 = mon1707 + timedelta(hours=17)                                           # 화 10:07 — 창 밖, 17시 전 → 어제 17시 이후 돌았으면 됨
    assert "research-strategy.yml" not in plan(tue1000, fresh)
    fri0107 = mon1707 + timedelta(days=4, hours=8)                                    # 토 01:07 = 금요일 창 → 재시도 없음
    assert "research-strategy.yml" not in plan(fri0107, {**fresh, "research-strategy.yml": mon1707 + timedelta(days=4)})
    sun = datetime(2026, 11, 29, 3, 7, tzinfo=timezone.utc)                           # 일 12:07 KST — 7183 4시간마다
    assert "research-7183.yml" in plan(sun, {"research-7183.yml": sun - timedelta(hours=5)})
    assert "research-7183.yml" not in plan(sun, {"research-7183.yml": sun - timedelta(hours=1)})
    thu = datetime(2026, 12, 3, 0, 7, tzinfo=timezone.utc)                            # 목 09:07 KST — 연금 최종본
    assert "research-pension-final.yml" in plan(thu, {})
    print("selfcheck ok")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--dry-run", action="store_true")
    ap.add_argument("--selfcheck", action="store_true")
    a = ap.parse_args()
    if a.selfcheck:
        return selfcheck()
    h = {"Authorization": f"Bearer {git_token()}", "Accept": "application/vnd.github+json", "X-GitHub-Api-Version": "2022-11-28"}
    api = f"https://api.github.com/repos/{REPO}/actions/workflows"
    now = datetime.now(timezone.utc)
    wanted = {wf for wf, _, _ in rules(now)}
    last = {}
    for wf in wanted:
        r = requests.get(f"{api}/{wf}/runs", headers=h, params={"per_page": 1}, timeout=30)
        r.raise_for_status()
        runs = r.json().get("workflow_runs") or []
        if runs:
            last[wf] = datetime.fromisoformat(runs[0]["created_at"].replace("Z", "+00:00"))
    todo = plan(now, last)
    lines = []
    for wf, inputs in todo.items():
        if a.dry_run:
            lines.append(f"(보기만) {wf} {inputs}")
            continue
        r = requests.post(f"{api}/{wf}/dispatches", headers=h, json={"ref": "main", **({"inputs": inputs} if inputs else {})}, timeout=30)
        lines.append(f"{wf} {inputs} → {'실행 요청' if r.status_code == 204 else f'실패 HTTP {r.status_code}'}")
    stamp = now.astimezone(KST).strftime("%Y-%m-%d %H:%M")
    msg = f"{stamp} " + (" | ".join(lines) if lines else "모두 제때 돎")
    print(msg)
    if not a.dry_run:
        with open(LOG, "a", encoding="utf-8") as f:
            f.write(msg + "\n")
        # 로그는 최근 500줄만
        with open(LOG, encoding="utf-8") as f:
            ls = f.readlines()
        if len(ls) > 500:
            with open(LOG, "w", encoding="utf-8") as f:
                f.writelines(ls[-500:])


if __name__ == "__main__":
    main()
