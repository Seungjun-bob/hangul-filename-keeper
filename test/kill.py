#!/usr/bin/env python3
"""고치는 도중에 앱을 강제로 꺼도 파일이 없어지거나 망가지지 않는지 본다(30초쯤). 가짜 폴더에서만. 사용: test/kill.py"""
import os, random, shutil, signal, subprocess as sp, tempfile, threading, time, unicodedata as U, zipfile
os.chdir(os.path.dirname(os.path.abspath(__file__)) + "/.."); N = lambda s: U.normalize("NFD", s); B = "dist/HangulKeeper.app/Contents/MacOS/HangulKeeper"
bad = []; hit = 0; T = os.path.realpath(tempfile.mkdtemp())
def go(r):
    global hit
    d = f"{T}/{r}"; os.makedirs(d); p = sp.Popen([B, "--watch", d], stdout=sp.PIPE, text=True); p.stdout.readline(); time.sleep(.4)
    def save():
        for i in range(6):
            with zipfile.ZipFile(f"{d}/z{i}.zip", "w") as z: z.writestr(N("한글.bin"), bytes([i]) * 30_000_000)
        for i in range(400): open(f"{d}/{N('파일 ' + str(i))}.txt", "w").write(f"내용 {i}"); time.sleep(.004)
    w = threading.Thread(target=save); w.start(); time.sleep(random.uniform(.6, 2.6)); p.send_signal(signal.SIGKILL); p.wait(); w.join() # 압축을 고치는 중이나 이름을 고치는 중에 꺼지게
    l = [x.decode() for x in os.listdir(d.encode())]; done = sum(x == U.normalize("NFC", x) for x in l if x.endswith(".txt")); left = [x for x in l if x.endswith(".jaso.tmp")]; hit += bool(left)
    if sum(x.endswith(".txt") for x in l) != 400 or any(open(f"{d}/파일 {i}.txt").read() != f"내용 {i}" for i in range(400)): bad.append(f"{r}번 파일")
    for i in range(6):
        try:
            z = zipfile.ZipFile(f"{d}/z{i}.zip"); assert z.testzip() is None and len(z.read(z.infolist()[0])) == 30_000_000
        except Exception as e: bad.append(f"{r}번 압축 {i} {e}")
    shutil.rmtree(d); return done, len(left)
from concurrent.futures import ThreadPoolExecutor
try:
    with ThreadPoolExecutor(3) as e: R = list(e.map(go, range(12)))
    print("통과" if not bad else "실패", "고치다가 강제로 꺼도 파일과 압축이 온전함 (12번)", bad); print("참고 만들다 만 임시 파일이 남은 횟수", hit, "| 꺼질 때까지 고친 수", [a for a, _ in R])
finally: shutil.rmtree(T)
