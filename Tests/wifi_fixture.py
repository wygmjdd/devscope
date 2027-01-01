"""Test two launches with an isolated WebKit profile and a local mock page."""
from http.server import BaseHTTPRequestHandler, HTTPServer
import os
import subprocess
import tempfile
import threading
import uuid

LOGIN = """<title>first</title>
    <div>电池电量：99%</div>
    <form><input type="password"></form>"""

# Synthetic numbers and markup, using the labels on the MF20's visible status cards.
NAV = """<nav><a href="#"><i aria-hidden="true"></i>面板接口区</a> <a href="#">因特网</a> <a href="#">退出</a></nav>"""
MF20 = """<title>panel</title>""" + NAV + """
    <form><section>网络连接　信号强度: 37 asu <b>-103 dbm</b> 网络数据连接: 启用</section>
    <a href="#">因特网连接<br>网络运营商:<br>中国联通<br>网络模式:<br>LTE<br>Band:<br>3</a>
    <a href="#"><h3>网关状态信息</h3><dl>
        <dt>设备的运行时间</dt><dd>2 天 3 小时 07 分 12 秒</dd>
        <dt>设备的电池充电状态</dt><dd>未充电</dd>
        <dt>设备的电池电量</dt><dd><span id="level">62</span>%</dd>
    </dl></a>
    <a href="#">连接设备 <em>3</em></a>
    <div hidden>设备的电池电量 11%</div>
    <div style="opacity:0">信号强度: 11 asu -129 dbm</div>
    <input value="连接设备 15"><textarea>设备的电池电量 1%</textarea>
    <button>网络数据连接: 禁用</button>
    </form>"""

STATUS = """<title>returning</title>
    <dl><dt>电池电量</dt><dd>76%</dd></dl>
    <span>蜂窝信号：-94 dBm</span>
    <div>运营商：<span>中国移动</span></div>
    <div><strong>网络类型</strong><span>TD-LTE</span></div>
    <p>联网状态：已连接</p>
    <span>本月已用流量：1.6 GB</span>
    <span>剩余流量：8.4 GB</span>
    <div>下载速度：<span id="speed">128 KB/s</span></div>
    <div>上传速度 24 KB/s</div>
    <span>已连接设备：2 / 10</span>
    <span>未读短信（1）</span>
    <input type="password" hidden>
    <div style="opacity:0"><span>电池电量：13%</span></div>
    <span>电池电量</span><span><b style="opacity:0">15%</b></span>
    <div hidden>运营商：中国电信</div>
    <form><span>已用流量：7 GB</span></form>
    <div contenteditable>网络类型：5G</div>
    <div>电量：123%</div><div>下载速度：200GB</div>
    <div>未读短信：无关文本</div>"""

CLIENTS = """<title>devices</title>
    <table><caption>历史连接</caption>
    <tr><th>设备名称</th><th>IP 地址</th></tr>
    <tr><td>Old</td><td>192.168.0.7</td></tr>
    </table>
    <table><caption>联网设备</caption>
    <tr><th>设备名称</th><th>IP 地址</th><th>状态</th></tr>
    <tr><td>测试电脑</td><td>192.168.0.2</td><td>已连接</td></tr>
    <tr><td>Phone</td><td>192.168.0.3</td><td>在线</td></tr>
    <tr hidden><td>Hidden</td><td>192.168.0.4</td><td>在线</td></tr>
    <tr><td>Offline</td><td>192.168.0.5</td><td>离线</td></tr>
    <tr><td>Invalid</td><td>192.168.0.999</td><td>在线</td></tr>
    </table>"""


class Panel(BaseHTTPRequestHandler):
    def do_GET(self):
        seen = "visit=1" in self.headers.get("Cookie", "")
        pages = {"/": STATUS if seen else LOGIN, "/devices": CLIENTS, "/login": LOGIN,
                 "/panel": MF20,
                 "/settings": NAV + "<form>工作网络模式 <select><option>仅4G</option></select>Band: 13</form>",
                 "/summary": STATUS + CLIENTS.removeprefix("<title>devices</title>"),
                 "/empty": "<title>empty</title><p>已用流量：未知</p>"}
        if self.path not in pages:
            self.send_error(404)
            return
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Set-Cookie", "visit=1; Max-Age=600; Path=/; HttpOnly; SameSite=Lax")
        self.end_headers()
        self.wfile.write(pages[self.path].encode())

    def log_message(self, *_):
        pass


with tempfile.TemporaryDirectory() as home, HTTPServer(("127.0.0.1", 0), Panel) as server:
    threading.Thread(target=server.serve_forever, daemon=True).start()
    profile = str(uuid.uuid4())
    env = dict(os.environ, HOME=home, CFFIXED_USER_HOME=home)
    for expected in ("first", "returning"):
        subprocess.run([".build/tests", "--wifi-fixture", str(server.server_port), profile, expected],
                       env=env, check=True, timeout=30)
    server.shutdown()
