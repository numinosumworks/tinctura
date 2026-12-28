#!/usr/bin/env python3
"""Makes, checks or pulls many small images, for the tests that kill Tinctura while it works and that
pull while it checks its data.

many-images.py make DIR COUNT     writes COUNT cached images, one kept and one pushed image
many-images.py check DIR          fails when an image is not whole, and prints how many cached images are left
many-images.py unused DIR         prints how many files belong to no image
many-images.py pull DIR PORT N    pulls all cached images N times and prints how many milliseconds it took
many-images.py add DIR NAME N     writes the image NAME:1 with N layers that no other image has, and prints
                                  the names of the files that only this image needs
many-images.py index DIR NAME N   writes the image NAME with the tags 1 to 3 and N images inside it, such as
                                  those for each processor, and prints its checksum
many-images.py damage DIR NAME N  damages these N layers, and prints their names
many-images.py list DIR           prints all tags and images, and which images are not whole
many-images.py stored DIR         prints the names of all files with image data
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
    add_manifest(name, [tag], {"schemaVersion": 2, "config": config, "layers": [blob(layer) for layer in layers]})


def add_manifest(name, tags, manifest):
    saved = blob(json.dumps(manifest).encode())
    for tag in tags:
        write(f"{root}/tags/{name}/_tags/{tag}", f"{saved['digest']}\n".encode())
    write(f"{root}/images/{name}/_images/{saved['digest'][7:]}", b"")
    return saved


def own_layers(name, count):
    return [f"{name} layer {i}".encode() * 100 for i in range(count)]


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


def is_whole(image):
    try:
        manifest = json.loads(read(image))
        # The images inside an index have their own records.
        for part in [manifest["config"], *manifest["layers"]] if "config" in manifest else []:
            read(part["digest"][7:])
    except (OSError, SystemExit):
        return False
    return True


def stored():
    return {file for _, _, files in os.walk(f"{root}/blobs") for file in files}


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
    print(len(stored() - needed()))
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
elif command == "add":
    shared = b"shared" * 1000
    blob(shared)
    before = stored()
    add_image(sys.argv[3], "1", [shared, *own_layers(sys.argv[3], int(sys.argv[4]))])
    print("\n".join(sorted(stored() - before)))
elif command == "index":
    parts = []
    for layer in own_layers(sys.argv[3], int(sys.argv[4])):
        saved = blob(layer)
        parts.append(add_manifest(sys.argv[3], [], {"schemaVersion": 2, "config": saved, "layers": [saved]}))
    print(add_manifest(sys.argv[3], ["1", "2", "3"], {"schemaVersion": 2, "manifests": parts})["digest"])
elif command == "damage":
    for layer in own_layers(sys.argv[3], int(sys.argv[4])):
        name = hashlib.sha256(layer).hexdigest()
        write(f"{root}/blobs/sha256/{name[:2]}/{name}", b"damaged")
        print(name)
elif command == "list":
    lines = [f"{'' if is_whole(image) else 'not whole: '}{name}@sha256:{image}" for name, image in images()]
    for folder, _, files in os.walk(f"{root}/tags"):
        for file in files:
            with open(f"{folder}/{file}") as f:
                lines.append(f"{folder[len(f'{root}/tags/'):-len('/_tags')]}:{file} is {f.read().strip()}")
    print("\n".join(sorted(lines)))
elif command == "stored":
    print("\n".join(sorted(stored())))
else:
    sys.exit(__doc__)
