#!/usr/bin/env python3
"""DEV (dev/online-capture, never on main): screenshot a network flight.

Starts a headless host on loopback, joins it with one terminal pilot who steers and fires, then
joins with the game itself, which saves a screenshot after some seconds of flight
(OPENRELIANT_DEV_JOIN). Run one at a time.

    online-capture.py <openreliant> <game folder> <out.png> <arena name | mission number> [seconds]
"""
import asyncio, os, socket, sys, tempfile
from pathlib import Path

binary, game, out = str(Path(sys.argv[1]).resolve()), Path(sys.argv[2]).resolve(), str(Path(sys.argv[3]).resolve())
what = sys.argv[4]
seconds = sys.argv[5] if len(sys.argv) > 5 else "8"
quiet = dict(os.environ, SDL_AUDIO_DRIVER="dummy", ALSOFT_DRIVERS="null")


async def log(name, stream, lines):
    async for raw in stream:
        line = raw.decode(errors="replace").rstrip()
        lines.append(line)
        if not line.startswith("view ") and "radio" not in line:
            print(f"{name}: {line[:160]}", file=sys.stderr, flush=True)


async def main():
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:
        s.bind(("127.0.0.1", 0))
        port = s.getsockname()[1]
    folder = tempfile.mkdtemp()
    rules = f"Mission={what}\nPlayers=2\n" if what.isdigit() else f"Arena={what}\nPlayers=8\nMinPlayers=2\nRoundSeconds=600\nRepeatRounds=0\n"
    (Path(folder) / "server.ini").write_text(
        f"[Server]\nPort={port}\nBindAddress=127.0.0.1\nGameDirectory={game}\n{rules}StartDelaySeconds=0\nLanDiscovery=0\nCheckUpdates=0\n")
    pipes = dict(stdout=asyncio.subprocess.DEVNULL, stderr=asyncio.subprocess.PIPE)
    host = await asyncio.create_subprocess_exec(binary, "--headless", "server.ini", cwd=folder, env=quiet, **pipes)
    host_lines, bot_lines = [], []
    tasks = [asyncio.create_task(log("host", host.stderr, host_lines))]
    await asyncio.sleep(3)
    bot = await asyncio.create_subprocess_exec(binary, "session", "join", f"127.0.0.1:{port}", "keyboard", cwd=folder, env=quiet,
                                               stdin=asyncio.subprocess.PIPE, **pipes)
    tasks.append(asyncio.create_task(log("bot", bot.stderr, bot_lines)))
    await asyncio.sleep(2)
    env = dict(quiet, OPENRELIANT_DEV_JOIN=f"127.0.0.1:{port}", OPENRELIANT_DEV_JOIN_SECONDS=seconds)
    client = await asyncio.create_subprocess_exec(binary, str(game), "--no-sound", "--screenshot", out, cwd=folder, env=env, **pipes)
    tasks.append(asyncio.create_task(log("client", client.stderr, [])))
    # The bot fires and circles once it flies.
    for _ in range(60):
        if any(line.startswith("view ") for line in bot_lines):
            break
        await asyncio.sleep(1)
    for key in (b"f\n", b"a\n"):
        bot.stdin.write(key)
        await bot.stdin.drain()
    try:
        code = await asyncio.wait_for(client.wait(), 120)
    except asyncio.TimeoutError:
        code = "timeout"
        client.kill()
    print(f"client exit {code}, bot flew {any(l.startswith('view ') for l in bot_lines)}", file=sys.stderr)
    for process in (bot, host):
        if process.returncode is None:
            process.kill()
    await asyncio.sleep(1)
    for task in tasks:
        task.cancel()


asyncio.run(main())
