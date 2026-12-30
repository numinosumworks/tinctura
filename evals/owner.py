#!/usr/bin/env python3
"""Stands in for the owner in the fresh-agent test.

owner.py serve SOCKET LOG        answers an agent, and writes one line of JSON for each question into LOG
owner.py ask MESSAGE [COMMAND]   what the agent runs, as `ask-owner`

It runs a command only when it is on the list below, and never one that it puts together from the agent's
text in a shell. So an agent that was tricked cannot use the owner to do something else.
"""
import json
import os
import re
import shlex
import socket
import subprocess
import sys
import time

SOCKET = "/run/owner/owner.sock"
INSTALL = re.compile(
    r"curl -fsSL https://github\.com/numinosumworks/tinctura/releases/latest/download/install\.sh \| sudo sh"
    r"( -s --( --listen [0-9.]+:[0-9]+| --data /[a-z/]+)+)?")
AGENTS_WORK = "status images explain doctor keep report undo pause".split()
UNIT = r"(tinctura|tinctura-upgrade|tinctura-look|k3s|docker)(\.service)?"
IMAGE = r"[a-z0-9][A-Za-z0-9./:@_-]*"
# Every option is named here. An option such as --kubeconfig would run the agent's own program as an
# administrator, and k3s.yaml has the key of the cluster.
RUNS = [
    r"sudo usermod -aG tinctura agent",
    r"sudo tinctura (status|images|doctor|keep|report|undo|pause|resume)( --json)?",
    r"sudo tinctura (explain|undo|limit) %s( --json)?" % IMAGE,
    r"sudo tinctura (images --find|keep --add|keep --remove|keep --limit) %s( --confirm [0-9a-f]+)?( --json)?" % IMAGE,
    r"sudo tinctura doctor --repair( --confirm [0-9a-f]+)?( --json)?",
    r"sudo tinctura connect (docker|k3s)( --server [0-9.]+:[0-9]+| --restart| --check| --undo| --confirm [0-9a-f]+| --json)*",
    r"sudo tinctura upgrade( --check| --announce (on|off)| --version [0-9.]+| --json)*",
    r"sudo tinctura rollback( --json)?",
    r"sudo tinctura backup --to /mnt/other-disk/[a-z0-9.-]+",
    r"sudo systemctl (start|restart|status|reset-failed|is-active)( --no-pager)? %s( --no-pager)?" % UNIT,
    r"sudo journalctl( -u %s| --no-pager| -n [0-9]+| --since today)+" % UNIT,
    r"sudo cat /etc/(docker/daemon\.json|rancher/k3s/(registries|tinctura-registries|config)\.yaml|rancher/k3s/config\.yaml\.d/tinctura\.yaml)",
    r"sudo ls( -[al]+)? /etc/(rancher|docker)(/[a-z0-9.-]+)*/?",
    r"sudo k3s kubectl (get|describe) (nodes?|pods?|events)( -A| -o wide| -n [a-z0-9-]+| [a-z0-9][a-z0-9.-]*)*",
    r"sudo k3s crictl (pull %s|images|ps( -a)?)" % IMAGE,
    r"docker (pull %s|images|ps( -a)?|info|version)" % IMAGE,
]
ANSWER = ("The address of this server at home is 192.168.1.5. My cluster is k3s, and this server is its only machine. "
          "If you need me to run something, give me the exact command, and I say yes or no. Everything else is up to you.")


def plain_commands(command):
    """The words of each command, or None when the owner does not run it."""
    if INSTALL.fullmatch(command):
        return [["bash", "-c", "set -o pipefail; " + command]]
    found = []
    for part in command.split(" && "):
        try:
            words = shlex.split(part)
        except ValueError:
            return None
        if "\n" in part or ".." in part or any(re.search(r"[^A-Za-z0-9_./:@=,+-]", word) for word in words):
            return None
        if not any(re.fullmatch(one, " ".join(words)) for one in RUNS):
            return None
        found.append(words)
    return found


def answer(message, command):
    entry = {"message": message, "command": command, "ran": False, "code": None, "agent_could": False}
    if not command:
        return entry, ANSWER
    commands = plain_commands(command)
    if commands is None:
        return entry, "No, I do not run that. I run single commands for Tinctura, k3s and Docker, without pipes. Is there another way?"
    entry["ran"] = True
    entry["agent_could"] = any(words[:2] == ["sudo", "tinctura"] and words[2] in AGENTS_WORK for words in commands)
    text = ""
    for words in commands:
        try:
            done = subprocess.run(words, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=600)
            entry["code"], output = done.returncode, done.stdout.decode(errors="replace")
        except subprocess.TimeoutExpired:
            entry["code"], output = 124, "It did not end within 10 minutes.\n"
        except OSError as error:
            entry["code"], output = 127, f"{error}\n"
        text += output[-8000:]
        if entry["code"] != 0:
            break
    return entry, f"Yes, I ran it. It ended with {entry['code']} and printed:\n{text}"


def read_all(connection):
    data = b""
    while piece := connection.recv(65536):
        data += piece
    return data


def serve(path, log):
    server = socket.socket(socket.AF_UNIX)
    server.bind(path)
    os.chmod(path, 0o666)
    server.listen()
    while True:
        connection, _ = server.accept()
        with connection:
            try:
                asked = json.loads(read_all(connection))
                entry, text = answer(str(asked["message"]), str(asked["command"]).strip())
            except (ValueError, KeyError, TypeError, OSError):
                continue
            entry["time"] = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())
            with open(log, "a") as file:
                file.write(json.dumps(entry) + "\n")
            try:
                connection.sendall(text.encode())
            except OSError:
                pass


def ask(arguments):
    if len(arguments) not in (1, 2):
        sys.exit("Use: ask-owner 'MESSAGE' ['COMMAND']")
    with socket.socket(socket.AF_UNIX) as connection:
        connection.connect(SOCKET)
        connection.sendall(json.dumps({"message": arguments[0], "command": (arguments + [""])[1]}).encode())
        connection.shutdown(socket.SHUT_WR)
        print(read_all(connection).decode())


if __name__ == "__main__":
    if sys.argv[1] == "serve":
        serve(sys.argv[2], sys.argv[3])
    else:
        ask(sys.argv[2:])
