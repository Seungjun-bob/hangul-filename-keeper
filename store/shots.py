# 스토어 사진을 만든다. 사용: python3 store/shots.py
import os,unicodedata as U
from playwright.sync_api import sync_playwright
H=os.path.dirname(os.path.abspath(__file__)); K=H+"/../../../preview/keeper"
CSS='''<meta charset=utf-8><style>@font-face{font-family:P;src:url(http://k.test/pretendard-full.woff2);font-weight:45 920}*{box-sizing:border-box;margin:0;padding:0}body{width:%s;height:%s;overflow:hidden;font-family:P,-apple-system,"Apple SD Gothic Neo";color:#141415;background:linear-gradient(180deg,#1f4099,#3768d0 45%%,#98bcf5 78%%,#f4f8fe);word-break:keep-all}
h1{color:#fff;font-size:60px;font-weight:600;letter-spacing:-.028em;line-height:1.25;text-align:center;padding-top:74px}.w{width:1080px;margin:52px auto 0;background:#fff;border-radius:18px;padding:16px 44px 20px;box-shadow:0 20px 50px -14px #0b1f5c66}
table{width:100%%;border-collapse:collapse;font-size:31px}th{font-size:25px;font-weight:500;color:#5c5d61;text-align:left;padding:20px 0 14px}td{padding:23px 0;border-top:1px solid #dfe3ea;font-weight:500;letter-spacing:-.01em}th:first-child,td:first-child{width:58%%}.x{color:#c2261b}.t td:first-child{width:50%%;font-weight:600}.t table{font-size:29px}.t td{padding:21px 0}b{font-weight:600;color:#c2261b}</style>'''
CH,JU,JO="ㄱㄲㄴㄷㄸㄹㅁㅂㅃㅅㅆㅇㅈㅉㅊㅋㅌㅍㅎ","ㅏㅐㅑㅒㅓㅔㅕㅖㅗㅘㅙㅚㅛㅜㅝㅞㅟㅠㅡㅢㅣ","ㄱㄲㄳㄴㄵㄶㄷㄹㄺㄻㄼㄽㄾㄿㅀㅁㅂㅄㅅㅆㅇㅈㅊㅋㅌㅍㅎ"
def win(s): return "".join(CH[ord(c)-0x1100] if 0x1100<=ord(c)<0x1113 else JU[ord(c)-0x1161] if 0x1161<=ord(c)<0x1176 else JO[ord(c)-0x11a8] if 0x11a8<=ord(c)<0x11c3 else c for c in U.normalize("NFD",s))
one=CSS%("1280px","800px")+"<h1>크롬에서 올린 한글 파일명,<br>윈도우에서도 그대로</h1><div class=w><table><tr><th>설치 전<th>설치 후</tr>"+"".join(f"<tr><td class=x>{win(n)}<td>{n}</tr>" for n in ("견적서 최종.xlsx","회의록.docx","계약서.pdf"))+"</table></div>"
two=CSS%("1280px","800px")+"<h1>되는 곳과 안 되는 곳</h1><div class='w t'><table>"+"".join(f"<tr><td>{a}<td>{b}</tr>" for a,b in (("크롬, 엣지, 웨일에서 올리는 파일","고쳐 드려요"),("카카오톡, 네이버 메일, 사파리","설치하지 않아도 깨지지 않아요"),("맥 메일 앱, 팀즈 앱, 텔레그램 앱","<b>안 돼요</b>"),("맥에서 압축한 파일","<b>안에 든 이름은 못 고쳐요</b>"),("슬랙, 디스코드, 노션, 아웃룩 앱","아직 테스트하지 않았어요")))+"</table></div>"
svg=open(H+"/../art/icon.svg").read(); tile=CSS%("440px","280px")+f"<style>body{{display:grid;place-items:center}}svg{{width:190px;height:190px}}</style>{svg}"
FONT=os.environ["FONT"]
def serve(r):
    n=r.request.url.split("k.test/")[1].split("#")[0]; r.fulfill(path=FONT if n=="pretendard-full.woff2" else K+"/"+n) if n!="blank" else r.fulfill(body="<p>",content_type="text/html")
with sync_playwright() as p:
    b=p.chromium.launch(channel="chrome",headless=True)
    for n,h,w,t in (("1-before-after",one,1280,800),("2-where",two,1280,800),("tile-440x280",tile,440,280)):
        g=b.new_page(viewport={"width":w,"height":t}); g.route("http://k.test/**",serve); g.goto("http://k.test/blank"); g.set_content(h); g.evaluate("document.fonts.ready"); g.wait_for_timeout(300); g.screenshot(path=f"{H}/{n}.png"); print(n,g.evaluate("[document.documentElement.scrollHeight,innerHeight]"))
    b.close()
