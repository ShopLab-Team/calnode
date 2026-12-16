# syntax=docker/dockerfile:1

# Base images are pinned by digest (the multi-arch index, so every platform
# resolves). The tag stays beside it for readers and for Dependabot, whose
# docker entry bumps the digest when the tag moves.
ARG GO_IMAGE=golang:1.27.5-alpine@sha256:5f45016684b61f62471a0fb44e9f5db16a4583df2cd2897c8e601123415c124d

# ── Frontend build stage ───────────────────────────────────────────────────────
# Built for the BUILD platform, not the target: the output is static JS/CSS that is
# identical for every architecture. Without this pin a multi-arch build (buildx:
# linux/amd64,linux/arm64) runs pnpm install and pnpm build a second time under QEMU
# for arm64, which is slow and occasionally hangs for hours.
FROM --platform=$BUILDPLATFORM node:26-alpine@sha256:8996bb5821d62a8fd9bb27c1cb07462f3fdce6e47d640c6a881ead0b064ce216 AS frontend-builder

# Pin pnpm to the version in package.json's `packageManager` field (not @latest)
# so CI builds are reproducible and match the committed lockfile.
#
# Installed with npm, not corepack: Node 25+ no longer bundles corepack, so
# `corepack enable` fails on node:26-alpine with "corepack: not found". Installing
# the pinned version directly keeps the same guarantee without that dependency.
RUN npm install -g pnpm@10.32.1

WORKDIR /app

COPY frontend/package.json frontend/pnpm-lock.yaml ./
RUN pnpm install --frozen-lockfile

COPY frontend/ .
RUN pnpm build

# ── Go build stage ─────────────────────────────────────────────────────────────
# Also the BUILD platform. CGO is disabled, so Go cross-compiles natively to the
# target arch; there is no reason for this stage to run under QEMU. Running it
# emulated is what made a multi-arch build stall: the arm64 leg spent its time
# interpreting the compiler instead of compiling.
FROM --platform=$BUILDPLATFORM ${GO_IMAGE} AS builder

WORKDIR /build

COPY go.mod go.sum ./
RUN go mod download

COPY . .
COPY --from=frontend-builder /app/build ./frontend/build

# Build for the TARGET architecture from this (build-platform) stage. buildx
# populates TARGETARCH; with no CGO this is a native cross-compile, not emulation.
# A plain `docker build` on an arm64 host still works: TARGETARCH then matches the
# host, so the binary executes there as before.
ARG TARGETARCH
# VERSION is passed by docker-publish.yml from the resolved image tag (semver on a
# release, "edge"/branch on a plain main push); defaults to "dev" for local builds
# so `go build` without --build-arg still works as documented in CLAUDE.md.
ARG VERSION=dev
# COMMIT is stamped explicitly because this image is built from a copied source tree
# with no .git, so the Go toolchain has no VCS metadata to embed and /version would
# otherwise report commit "unknown" on every container. That matters now that branch
# images are deployable: they report version "dev", leaving nothing else to identify
# the build by.
ARG COMMIT=""
RUN CGO_ENABLED=0 GOOS=linux GOARCH=${TARGETARCH} go build \
    -ldflags="-s -w -X github.com/calnode/calnode/internal/buildinfo.Version=${VERSION} -X github.com/calnode/calnode/internal/buildinfo.Commit=${COMMIT}" \
    -o calnode ./cmd/calnode

# Export the same executable as the container, including its embedded frontend.
FROM scratch AS standalone
COPY --from=builder /build/calnode /calnode
COPY LICENSE /LICENSE

# Keep the 0.3 replica format, but rebuild with patched Go dependencies instead
# of shipping the old release binary. go-sqlite3 needs a target-platform C compiler.
FROM ${GO_IMAGE} AS litestream-builder
RUN apk add --no-cache gcc musl-dev
WORKDIR /build
COPY packaging/litestream/go.mod packaging/litestream/go.sum ./
# Retain Go symbols so govulncheck can distinguish linked code from unused SDK packages.
RUN go mod download && CGO_ENABLED=1 go build -mod=readonly \
    -tags osusergo,netgo,sqlite_omit_load_extension \
    -ldflags="-w -X main.Version=$(go list -m -f '{{.Version}}' github.com/benbjohnson/litestream) -extldflags=-static" \
    -o /usr/local/bin/litestream github.com/benbjohnson/litestream/cmd/litestream

# ── Runtime stage ─────────────────────────────────────────────────────────────
# Alpine supplies the shell entrypoint and the wget health check.
FROM alpine:3.24@sha256:f59abe656b692d901e184be3445e084786602108599d2a51d229c0f5a48c71bf

# The pinned image predates these security updates. BusyBox also upgrades
# busybox-binsh and ssl_client to the matching revision.
RUN apk add --no-cache --upgrade ca-certificates tzdata \
    'busybox>=1.37.0-r32' 'libcrypto3>=3.5.10-r0' 'libssl3>=3.5.10-r0' 'zlib>=1.4-r0'

COPY --from=litestream-builder /usr/local/bin/litestream /usr/local/bin/litestream
COPY --from=builder /build/calnode /calnode
COPY litestream.yml /etc/litestream.yml
COPY entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh

# Note: no `VOLUME` directive — persistent storage is provided by the platform's
# managed volume mounted at /data (Railway rejects the Docker VOLUME instruction;
# Fly mounts via fly.toml). The dir is created at runtime by entrypoint.sh.
EXPOSE 3000

ENV PORT=3000 \
    DATABASE_URL=sqlite:///data/calnode.db

ENTRYPOINT ["/entrypoint.sh"]
