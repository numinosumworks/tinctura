#!/usr/bin/env python3
"""Makes, checks or pulls many small images, for the tests that kill Tinctura during cleanup and that
pull while it checks its data.

many-images.py make DIR COUNT   writes COUNT cached images, one kept and one pushed image
many-images.py check DIR        fails when an image is not whole, and prints how many cached images are left
many-images.py unused DIR       prints how many files belong to no image
many-images.py pull DIR PORT N  pulls all cached images N times and prints how many milliseconds it took
"""
import hashlib
import http.client
import json
import os
import sys
import time

CACHED = "docker.io/library/app"
command, root = sys.argv[1], sys.argv[2]


def write(path, data):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb") as f:
        f.write(data)
    old = time.time() - 7200
    os.utime(path, (old, old))


def blob(data):
    name = hashlib.sha256(data).hexdigest()
    write(f"{root}/blobs/sha256/{name[:2]}/{name}", data)
    return {"digest": f"sha256:{name}", "size": len(data)}


def add_image(name, tag, layers):
    config = blob(json.dumps({"image": f"{name}:{tag}"}).encode())
    manifest = {"schemaVersion": 2, "config": config, "layers": [blob(layer) for layer in layers]}
    digest = blob(json.dumps(manifest).encode())["digest"]
    write(f"{root}/tags/{name}/_tags/{tag}", f"{digest}\n".encode())
    write(f"{root}/images/{name}/_images/{digest[7:]}", b"")


def images():
    """Every image that has a tag or a record, by name, with its checksum."""
    found = set()
    for folder, _, files in os.walk(root):
        for file in files:
            if folder.endswith("/_tags"):
                with open(f"{folder}/{file}") as f:
                    found.add((folder[len(f"{root}/tags/"):-len("/_tags")], f.read().strip()[7:]))
            if folder.endswith("/_images"):
                found.add((folder[len(f"{root}/images/"):-len("/_images")], file))
    return found


def read(name):
    with open(f"{root}/blobs/sha256/{name[:2]}/{name}", "rb") as f:
        data = f.read()
    if hashlib.sha256(data).hexdigest() != name:
        sys.exit(f"{name} is damaged")
    return data


def needed():
    """All files that images need. Fails when one is missing or damaged."""
    names = set()
    for _, image in images():
        manifest = json.loads(read(image))
        names.add(image)
        for part in [manifest["config"], *manifest["layers"]]:
            read(part["digest"][7:])
            names.add(part["digest"][7:])
    return names


if command == "make":
    # Every image shares one layer with all others, also with the pushed image.
    shared = b"shared" * 1000
    add_image("own/app", "1", [shared, b"pushed"])
    add_image(CACHED, "kept", [shared, b"kept"])
    for i in range(int(sys.argv[3])):
        add_image(CACHED, f"v{i}", [shared, f"layer {i}".encode() * 1000])
    write(f"{root}/keep.json", json.dumps({"limit": 100_000, "images": [f"{CACHED}:kept"]}).encode())
elif command == "check":
    needed()
    for name, tag in [("own/app", "1"), (CACHED, "kept")]:
        with open(f"{root}/tags/{name}/_tags/{tag}") as f:
            read(f.read().strip()[7:])
    print(sum(name == CACHED for name, _ in images()) - 1)
elif command == "unused":
    stored = {file for _, _, files in os.walk(f"{root}/blobs") for file in files}
    print(len(stored - needed()))
elif command == "pull":
    paths = []
    for name, image in sorted(images()):
        if name == CACHED:
            manifest = json.loads(read(image))
            paths.append((f"manifests/sha256:{image}", image))
            paths += [(f"blobs/{part['digest']}", part["digest"][7:]) for part in [manifest["config"], *manifest["layers"]]]
    start = time.monotonic()
    connection = http.client.HTTPConnection("127.0.0.1", int(sys.argv[3]), timeout=30)
    for _ in range(int(sys.argv[4])):
        for path, name in paths:
            connection.request("GET", f"/v2/library/app/{path}")
            answer = connection.getresponse()
            if answer.status != 200 or hashlib.sha256(answer.read()).hexdigest() != name:
                sys.exit(f"{path} is not whole")
    print(round((time.monotonic() - start) * 1000))
else:
    sys.exit(__doc__)
