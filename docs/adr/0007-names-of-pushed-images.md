# 0007. Names of pushed images start with `own/`

- **Status:** Accepted
- **Date:** 2026-12-28

## Context

Docker asks for `/v2/nginx/..` when it wants Docker Hub's `nginx` through Tinctura, and also when it wants an image `nginx` that the owner pushed. The request does not say which one is meant. If a pushed image could take the name of a public one, a machine could start the wrong software without anyone noticing.

## Decision

Pushed images have names that start with `own/`, such as `127.0.0.1:5000/own/myapp:1`. Every other name comes from Docker Hub or GitHub and cannot be pushed.

## Options considered

| Option | Good | Bad |
|---|---|---|
| Names start with `own/` | Always clear which one is meant. Docker Hub cannot give this name to anyone, because its usernames have at least 4 characters | A few more letters to type |
| A pushed image goes before a public one | Shortest names | A push can silently replace a public image on every machine |
| A second port for pushed images | No rule for names | Two addresses to set up on every machine |

## Consequences

- This is hard to change later, because the names are in the owner's files for Docker and k3s.
- An image built for another registry needs a new tag before it can be pushed.
