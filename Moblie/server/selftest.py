#!/usr/bin/env python3
"""LuckyStar 服务器接口自检：在临时目录、临时端口启动一个独立实例，走一遍完整流程，不碰正式数据。

用法：python3 server/selftest.py            （自己起临时实例）
      python3 server/selftest.py http://192.168.x.x:8787   （测已运行的服务器，会创建测试用户）
"""
import json
import socket
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request
from pathlib import Path

HERE = Path(__file__).resolve().parent
passed = 0


def call(base, method, path, body=None, token=None, raw=None, ctype="application/json", expect=200):
    data = raw if raw is not None else (json.dumps(body).encode() if body is not None else None)
    req = urllib.request.Request(base + path, data=data, method=method)
    if data is not None:
        req.add_header("Content-Type", ctype)
    if token:
        req.add_header("Authorization", "Bearer " + token)
    try:
        with urllib.request.urlopen(req, timeout=5) as r:
            status, payload = r.status, r.read()
    except urllib.error.HTTPError as e:
        status, payload = e.code, e.read()
    if status != expect:
        raise AssertionError(f"{method} {path} 期望 {expect} 实际 {status}：{payload[:200]!r}")
    try:
        return json.loads(payload)
    except ValueError:
        return payload


def check(cond, msg):
    global passed
    if not cond:
        raise AssertionError(msg)
    passed += 1
    print("  ✓", msg)


def run(base):
    h = call(base, "GET", "/api/health")
    check(h["ok"] and h["name"] == "LuckyStar", "健康检查")

    a = call(base, "POST", "/api/register", {"name": "自检-阿星", "body_weight_kg": 72.5, "height_cm": 178})
    b = call(base, "POST", "/api/register", {"name": "自检-小李"})
    c = call(base, "POST", "/api/register", {"name": "自检-路人"})
    ta, tb, tc = a["token"], b["token"], c["token"]
    check(len(a["user"]["friend_code"]) == 6 and a["user"]["body_weight_kg"] == 72.5, "注册并返回好友码、体重")
    call(base, "GET", "/api/me", expect=401)
    check(call(base, "GET", "/api/me", token=ta)["name"] == "自检-阿星", "Token 登录")
    me = call(base, "PATCH", "/api/me", {"body_weight_kg": 73, "bio": "练胸"}, token=ta)
    check(me["body_weight_kg"] == 73 and me["bio"] == "练胸", "修改资料")
    call(base, "PATCH", "/api/me", {"body_weight_kg": "abc"}, token=ta, expect=400)

    presets = call(base, "GET", "/api/presets")
    check(any(p["name"] == "杠铃卧推" for p in presets), f"内置动作库 {len(presets)} 个")

    ex = call(base, "POST", "/api/exercises", {"name": "杠铃卧推", "equipment": "杠铃", "muscle": "胸", "default_kg": 60, "default_reps": 8, "default_sets": 4}, token=ta)
    check(ex["default_kg"] == 60 and ex["best_kg"] is None, "新建器械动作（60 kg × 8 × 4）")
    call(base, "POST", f"/api/exercises/{ex['id']}/logs", {"kg": 62.5, "reps": 8, "sets": 4}, token=ta)
    call(base, "POST", f"/api/exercises/{ex['id']}/logs", {"kg": 65, "reps": 6, "sets": 3}, token=ta)
    exs = call(base, "GET", "/api/exercises", token=ta)
    check(exs[0]["best_kg"] == 65 and exs[0]["default_kg"] == 65 and exs[0]["last_log"]["reps"] == 6, "记录训练：最佳重量 / 常用重量更新")
    check(len(call(base, "GET", f"/api/exercises/{ex['id']}/logs", token=ta)) == 2, "训练记录列表")
    call(base, "GET", f"/api/exercises/{ex['id']}/logs", token=tb, expect=404)
    check(True, "别人看不到我的训练记录")

    traj = [[0, 0, i * 0.01] for i in range(80)]
    st = call(base, "POST", "/api/standards", {"name": "卧推标准动作", "exercise_id": ex["id"], "kg": 60,
                                                "data": {"trajectory": traj, "axis": [0, 0, 1], "rom": 0.42, "peak_velocity": 0.8}}, token=ta)
    check(len(st["trajectory"]) == 80 and st["metrics"]["rom"] == 0.42, "保存标准动作（80 点三维轨迹）")
    check(call(base, "GET", f"/api/standards?exercise_id={ex['id']}", token=ta)[0]["id"] == st["id"], "按动作查标准动作")
    check(call(base, "GET", "/api/exercises", token=ta)[0]["standard_count"] == 1, "动作上显示标准动作数量")
    call(base, "GET", f"/api/standards/{st['id']}", token=tb, expect=404)
    check(True, "非好友看不到标准动作")

    jpeg = b"\xff\xd8\xff\xe0" + b"0" * 1000
    m = call(base, "POST", "/api/media", raw=jpeg, ctype="image/jpeg", token=ta)
    check(m["url"].startswith("/media/") and m["url"].endswith(".jpg"), "上传图片")
    with urllib.request.urlopen(base + m["url"], timeout=5) as r:
        check(r.read() == jpeg, "读取图片")
    call(base, "POST", "/api/media", raw=b"not an image", ctype="image/jpeg", token=ta, expect=400)

    post = call(base, "POST", "/api/posts", {"text": "今天卧推 65 kg！", "images": [m["url"]], "standard_id": st["id"],
                                             "workout": {"title": "力量训练", "duration": 1800, "sets": 4, "reps": 26}}, token=ta)
    check(post["standard"]["id"] == st["id"] and post["workout"]["reps"] == 26, "发布朋友圈（文字 + 图片 + 训练摘要 + 标准动作）")
    check(len(call(base, "GET", "/api/feed", token=tb)) == 0, "加好友前看不到动态")
    call(base, "POST", f"/api/posts/{post['id']}/like", token=tb, expect=404)

    f = call(base, "POST", "/api/friends", {"code": a["user"]["friend_code"].lower()}, token=tb)
    check(f["id"] == a["user"]["id"], "好友码加好友（不区分大小写）")
    call(base, "POST", "/api/friends", {"code": b["user"]["friend_code"]}, token=tb, expect=400)
    check([x["id"] for x in call(base, "GET", "/api/friends", token=ta)] == [b["user"]["id"]], "双方互为好友")
    feed_b = call(base, "GET", "/api/feed", token=tb)
    check(len(feed_b) == 1 and feed_b[0]["author"]["name"] == "自检-阿星", "好友能看到动态")
    check(call(base, "GET", f"/api/standards/{st['id']}", token=tb)["name"] == "卧推标准动作", "好友能看分享的标准动作轨迹")
    check(len(call(base, "GET", "/api/feed", token=tc)) == 0, "非好友看不到动态")

    p = call(base, "POST", f"/api/posts/{post['id']}/like", token=tb)
    check(p["likes"][0]["name"] == "自检-小李" and p["liked"], "点赞")
    p = call(base, "POST", f"/api/posts/{post['id']}/comments", {"text": "太强了"}, token=tb)
    check(p["comments"][0]["text"] == "太强了", "评论")
    p = call(base, "POST", f"/api/posts/{post['id']}/like", token=tb)
    check(len(p["likes"]) == 0, "取消点赞")
    call(base, "DELETE", f"/api/posts/{post['id']}", token=tb, expect=404)
    check(True, "不能删除别人的动态")

    u = call(base, "GET", f"/api/users/{a['user']['id']}", token=tb)
    check(u["is_friend"] and u["exercises"][0]["name"] == "杠铃卧推", "查看好友主页（器械动作）")
    check("exercises" not in call(base, "GET", f"/api/users/{a['user']['id']}", token=tc), "非好友主页只显示基础信息")

    call(base, "DELETE", f"/api/friends/{a['user']['id']}", token=tb)
    check(len(call(base, "GET", "/api/feed", token=tb)) == 0, "删除好友后看不到动态")
    call(base, "DELETE", f"/api/posts/{post['id']}", token=ta)
    call(base, "DELETE", f"/api/exercises/{ex['id']}", token=ta)
    check(len(call(base, "GET", "/api/exercises", token=ta)) == 0, "删除动作")


def free_port():
    s = socket.socket()
    s.bind(("127.0.0.1", 0))
    p = s.getsockname()[1]
    s.close()
    return p


def main():
    if len(sys.argv) > 1:
        run(sys.argv[1].rstrip("/"))
    else:
        with tempfile.TemporaryDirectory() as tmp:
            port = free_port()
            proc = subprocess.Popen([sys.executable, "-u", str(HERE / "luckystar_server.py"), "--host", "127.0.0.1",
                                     "--port", str(port), "--data", tmp], stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
            try:
                base = f"http://127.0.0.1:{port}"
                for _ in range(50):
                    try:
                        urllib.request.urlopen(base + "/api/health", timeout=1)
                        break
                    except OSError:
                        time.sleep(0.1)
                run(base)
            except AssertionError as e:
                proc.terminate()
                print("\n✗ 失败：", e)
                print((proc.stdout.read() or b"").decode()[-3000:])
                sys.exit(1)
            finally:
                proc.terminate()
                proc.wait()
    print(f"\n全部通过：{passed} 项")


if __name__ == "__main__":
    main()
