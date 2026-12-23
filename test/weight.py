#!/usr/bin/env python3
"""앱이 얼마나 무거운지 잰다(1분쯤). 가짜 홈 폴더에 파일 3만 개와 압축 68개를 두고 앱을 실제로 켠다. 사용: test/weight.py"""
import os, re, shutil, zipfile, subprocess as sp, sys, tempfile, time, unicodedata as U, statistics as st
os.chdir(os.path.dirname(os.path.abspath(__file__)) + "/..")
N = lambda s: U.normalize("NFD", s); C = lambda s: U.normalize("NFC", s)
app = sp.run(["test/copy.sh", "weight"], capture_output=True, text=True).stdout.strip()
h = os.path.realpath(tempfile.mkdtemp())
def cpu(p):
    t = sp.run(["ps", "-o", "time=", "-p", str(p)], capture_output=True, text=True).stdout.strip(); m, s = t.rsplit(":", 1); return int(m.split(":")[-1]) * 60 + float(s)
def mem(p):
    o = sp.run(["footprint", str(p)], capture_output=True, text=True).stdout; m = re.search(r"Footprint: ([\d.]+ \w+)", o); return m and m[1]
def start(show): return sp.Popen([app, "-started", "YES", "-paused", "NO", "-show", show], env={**os.environ, "CFFIXED_USER_HOME": h, "HOME": h}, stderr=sp.DEVNULL)
try:
    for d in ("Desktop", "Downloads", "Library/Application Support", "Library/Preferences"): os.makedirs(f"{h}/{d}")
    for i in range(300):
        os.makedirs(f"{h}/Documents/{i // 20}/{i}")
        for j in range(100): open(f"{h}/Documents/{i // 20}/{i}/" + (N(f"옛 보고서 {j}.docx") if j == 0 else C(f"보고서 {j}.docx")), "w").close()
    # 실제로 쓰는 맥처럼 압축도 섞어 둔다(68개, 큰 것은 파일 16,316개). 압축 목록을 읽고 난 메모리가 안 돌아온 적이 있다(0.5.0, 0.5.1)
    for i, k in enumerate([16316, 8645, 3742, 2947, 1898, 1072, 745, 251] + [60] * 60):
        with zipfile.ZipFile(f"{h}/Downloads/" + C(f"묶음 {i}.zip"), "w") as z:
            for j in range(k): z.writestr(C(f"자료 모음/사진과 문서 {j}.docx") if j % 20 == 0 else f"project/node_modules/some-package-{j % 97}/dist/lib/file-{j}.js", "")
    time.sleep(3)
    p = start("NO"); time.sleep(6); a = cpu(p.pid); print(f"켜고 파일 3만 개를 다 훑는 데 쓴 CPU  {a:.2f}초"); print("메모리(창 닫음) ", mem(p.pid))
    time.sleep(20); b = cpu(p.pid); print(f"가만히 둘 때 CPU  20초 동안 {b - a:.2f}초")
    took = []
    for i in range(25):
        n = f"새 문서 {i}.docx"; open(f"{h}/Documents/" + N(n), "w").close(); t = time.time()
        while time.time() - t < 3 and C(n) not in os.listdir(h + "/Documents"): time.sleep(.003)
        took.append(time.time() - t); time.sleep(.12)
    print(f"저장하고 고쳐질 때까지  보통 {st.median(took):.2f}초, 가장 늦은 것 {max(took):.2f}초")
    time.sleep(1); b = cpu(p.pid); t = time.time()
    with open(h + "/Downloads/log.txt", "w") as f:
        for i in range(3000): f.write("x" * 5000); f.flush(); open(f"{h}/Downloads/plain{i}.txt", "w").close(); time.sleep(.002)
    time.sleep(1.5); print(f"다른 프로그램이 파일 3,000개를 쏟아낼 때 CPU  {time.time() - t:.0f}초 동안 {cpu(p.pid) - b:.2f}초"); print("메모리(그 뒤) ", mem(p.pid)); t = time.time(); p.terminate(); p.wait(); print(f"종료하는 데  {time.time() - t:.2f}초")
    p = start("YES"); time.sleep(6); w = int(sp.run(["pgrep", "-P", str(p.pid)], capture_output=True, text=True).stdout); print("메모리(창 열림)  늘 켜 두는 쪽", mem(p.pid), "+ 창", mem(w))
    os.kill(w, 15); time.sleep(4); print("메모리(창 닫은 뒤) ", mem(p.pid)); p.terminate(); p.wait()
finally:
    try: p.kill()
    except Exception: pass
    shutil.rmtree(h, ignore_errors=True)
    shutil.rmtree(".build/test-weight", ignore_errors=True)
    sp.run(["defaults", "delete", "com.seisalab.hangulkeeper.test.weight"], stderr=sp.DEVNULL)
