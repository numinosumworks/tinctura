#!/usr/bin/env python3
"""Compares Tinctura with two other registries on speed, memory and size.

It downloads those registries, so it only runs on GitHub's throwaway machines.
Every registry gets the same images from the same client (skopeo and curl), an empty data folder
and the whole machine. The order changes every round. The tables show the median, and the lowest and highest.
"""
import hashlib
import json
import os
import platform
import shutil
import signal
import statistics
import subprocess
import sys
import tarfile
import time
import urllib.request

ROUNDS = int(os.environ.get("ROUNDS", "5"))
LARGE = 1_000_000_000
SMALL_IMAGES = 50
REQUESTS = 5000
ADDRESS = "127.0.0.1:5000"
ARM = platform.machine() == "aarch64"
ARCH = "arm64" if ARM else "amd64"
DISTRIBUTION = ("https://github.com/distribution/distribution/releases/download/v3.1.5/registry_3.1.5_linux_%s.tar.gz" % ARCH,
                "05ca795bba490ffa4bd263282f208561432d4476c66282ce33f0e74792f4c8d2" if ARM else "7f3a513972b879e16d3dda6f95699b71504c953f27516894c76c025472c1808b")
ZOT = ("https://github.com/project-zot/zot/releases/download/v2.1.24/zot-linux-%s-minimal" % ARCH,
       "6cc1c498f04738ce36477a766cc10c6ceb91f643a94b8ad72e5723706d2962da" if ARM else "915187d7bb0d122985e5225e06d652d2b6f995b45a18082e3da6f8f6a53fcc3b")
WORK = os.path.join(os.environ.get("RUNNER_TEMP", "/nowhere"), "benchmark")


def download(source, path):
    url, checksum = source
    urllib.request.urlretrieve(url, path)
    with open(path, "rb") as f:
        if hashlib.file_digest(f, "sha256").hexdigest() != checksum:
            sys.exit(f"{url} has another checksum")


def make_image(folder, sizes):
    """An image in skopeo's `dir` format. The layers are random, so nothing can be compressed or shared."""
    os.makedirs(folder)

    def part(data, kind):
        name = hashlib.sha256(data).hexdigest()
        with open(f"{folder}/{name}", "wb") as f:
            f.write(data)
        return {"mediaType": f"application/vnd.oci.image.{kind}", "digest": f"sha256:{name}", "size": len(data)}

    layers = [part(os.urandom(size), "layer.v1.tar+gzip") for size in sizes]
    config = {"architecture": ARCH, "os": "linux", "rootfs": {"type": "layers", "diff_ids": [x["digest"] for x in layers]}}
    manifest = {"schemaVersion": 2, "mediaType": "application/vnd.oci.image.manifest.v1+json",
                "config": part(json.dumps(config).encode(), "config.v1+json"), "layers": layers}
    write_json(f"{folder}/manifest.json", manifest)
    with open(f"{folder}/version", "w") as f:
        f.write("Directory Transport Version: 1.1\n")
    return layers[0]["digest"]


def write_json(path, value):
    with open(path, "w") as f:
        json.dump(value, f)


def tinctura(data):
    return [os.path.abspath("target/tinctura"), "serve", "--data", data, "--listen", ADDRESS]


def distribution(data):
    path = f"{WORK}/distribution.json"
    write_json(path, {"version": "0.1", "log": {"level": "warn", "accesslog": {"disabled": True}},
                      "storage": {"filesystem": {"rootdirectory": data}, "cache": {"blobdescriptor": "inmemory"}},
                      "http": {"addr": ADDRESS}})
    return [f"{WORK}/registry", "serve", path]


def zot(data, commit=False):
    path = f"{WORK}/zot.json"
    write_json(path, {"distSpecVersion": "1.1.1", "storage": {"rootDirectory": data, "commit": commit},
                      "http": {"address": "127.0.0.1", "port": "5000"}, "log": {"level": "warn"}})
    return [f"{WORK}/zot", "serve", path]


def safe_zot(data):
    return zot(data, commit=True)


REGISTRIES = {"Tinctura": tinctura, "Distribution 3.1.5": distribution, "zot 2.1.24 minimal": zot, "zot, `commit` on": safe_zot}


def push(folder, name, memory_folder):
    # skopeo remembers what it pushed before, so it gets a new memory with every data folder.
    subprocess.run(["skopeo", "copy", "-q", "--preserve-digests", "--dest-tls-verify=false", f"dir:{folder}", f"docker://{ADDRESS}/{name}"],
                   check=True, env={**os.environ, "XDG_DATA_HOME": memory_folder})


def fetch(url, expected, *options):
    """Seconds to get this address with curl. Every answer must be 200 and have the expected size."""
    start = time.monotonic()
    done = subprocess.run(["curl", "-s", *options, "-H", "Accept: application/vnd.oci.image.manifest.v1+json", "-o", "/dev/null",
                           "-w", "%{http_code} %{size_download}\n", url], check=True, capture_output=True, text=True)
    seconds = time.monotonic() - start
    answers = done.stdout.split("\n")[:-1]
    if len(answers) != expected[0] or set(answers) != {f"200 {expected[1]}"}:
        sys.exit(f"{url}: {len(answers)} answers, such as {sorted(set(answers))[:3]}")
    return seconds


def memory(pid, key):
    with open(f"/proc/{pid}/status") as f:
        return next(int(line.split()[1]) * 1024 / 1e6 for line in f if line.startswith(f"{key}:"))


def cpu_seconds(pid):
    with open(f"/proc/{pid}/stat") as f:
        fields = f.read().rsplit(")", 1)[1].split()
    return (int(fields[11]) + int(fields[12])) / os.sysconf("SC_CLK_TCK")


def measure(make_command, folder, layer):
    command = make_command(f"{folder}/data")
    os.makedirs(f"{folder}/data")
    os.sync()
    found = {}
    log_path = f"{WORK}/log"
    with open(log_path, "w") as log:
        start = time.monotonic()
        server = subprocess.Popen(command, stdout=log, stderr=log, env={**os.environ, "OTEL_TRACES_EXPORTER": "none"})
    try:
        while subprocess.run(["curl", "-fs", "-o", "/dev/null", f"http://{ADDRESS}/v2/"]).returncode != 0:
            if server.poll() is not None or time.monotonic() - start > 30:
                sys.exit(f"{command[0]} does not start")
            time.sleep(0.005)
        found["Start with an empty store (s)"] = time.monotonic() - start
        time.sleep(3)
        found["Memory when idle (MB)"] = memory(server.pid, "VmRSS")

        start = time.monotonic()
        push(f"{WORK}/large", "own/large:1", f"{folder}/skopeo")
        found["Push one 1 GB layer (s)"] = time.monotonic() - start
        start = time.monotonic()
        for i in range(SMALL_IMAGES):
            push(f"{WORK}/small-{i}", f"own/small-{i}:1", f"{folder}/skopeo")
        found[f"Push {SMALL_IMAGES} small images, one by one (s)"] = time.monotonic() - start
        os.sync()

        blob = f"http://{ADDRESS}/v2/own/large/blobs/{layer}"
        fetch(blob, (1, LARGE))
        found["Pull one 1 GB layer (s)"] = fetch(blob, (1, LARGE))
        # The part after # is not sent. It only makes curl ask again.
        found["Pull it 8 times at once (s)"] = fetch(f"{blob}#[1-8]", (8, LARGE), "-Z", "--parallel-immediate", "--parallel-max", "8")
        size = os.path.getsize(f"{WORK}/small-0/manifest.json")
        manifest = f"http://{ADDRESS}/v2/own/small-0/manifests/1#[1-{REQUESTS}]"
        found["Manifests per second, 16 at once"] = REQUESTS / fetch(manifest, (REQUESTS, size), "-Z", "--parallel-max", "16")

        found["Highest memory use (MB)"] = memory(server.pid, "VmHWM")
        found["Processor time for all of this (s)"] = cpu_seconds(server.pid)
    except BaseException:
        with open(log_path) as f:
            print(f.read()[-3000:], file=sys.stderr)
        raise
    finally:
        server.send_signal(signal.SIGTERM)
        try:
            server.wait(20)
        except subprocess.TimeoutExpired:
            server.kill()
            server.wait()
        shutil.rmtree(folder)
    return found


def show(value):
    return f"{value:.0f}" if value >= 100 else f"{value:.1f}" if value >= 10 else f"{value:.2f}"


def main():
    if os.environ.get("GITHUB_ACTIONS") != "true":
        sys.exit("This only runs on GitHub's machines")
    os.makedirs(WORK)
    download(DISTRIBUTION, f"{WORK}/registry.tgz")
    with tarfile.open(f"{WORK}/registry.tgz") as f:
        f.extract("registry", WORK, filter="data")
    download(ZOT, f"{WORK}/zot")
    os.chmod(f"{WORK}/zot", 0o755)
    layer = make_image(f"{WORK}/large", [LARGE])
    for i in range(SMALL_IMAGES):
        make_image(f"{WORK}/small-{i}", [10_000, 10_000, 10_000])

    names = list(REGISTRIES)
    results = {name: [] for name in names}
    for number in range(ROUNDS):
        turn = number % len(names)
        for name in names[turn:] + names[:turn]:
            found = measure(REGISTRIES[name], f"{WORK}/round", layer)
            results[name].append(found)
            print(number + 1, name, json.dumps({key: round(value, 3) for key, value in found.items()}), flush=True)

    sizes = [show(os.path.getsize(REGISTRIES[name](WORK)[0]) / 1e6) for name in names]
    lines = [f"### {platform.machine()}, {os.cpu_count()} processors, {ROUNDS} rounds", "",
             "| | " + " | ".join(names) + " |", "|---" * (len(names) + 1) + "|", "| Program (MB) | " + " | ".join(sizes) + " |"]
    for key in results[names[0]][0]:
        cells = []
        for name in names:
            values = [found[key] for found in results[name]]
            cells.append(f"**{show(statistics.median(values))}** ({show(min(values))}–{show(max(values))})")
        lines.append(f"| {key} | " + " | ".join(cells) + " |")
    text = "\n".join(lines)
    print(text)
    with open(os.environ["GITHUB_STEP_SUMMARY"], "a") as f:
        f.write(text + "\n")


main()
