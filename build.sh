#!/bin/bash
# Build the R2Lab Duranta images that the official ones (oaisoftwarealliance/*) do not provide:
#   oai-gnb-csi, oai-gnb-fhi72-csi        CSI logger (oai-csi-logging)
#   oai-gnb-fhi72                         7.2 gNB/DU without CSI logger, same build as oai-gnb-fhi72-csi (NADOR gives
#                                         it to the 7.2 radios that do not log CSI)
#   oai-gnb-aw2s, oai-gnb-aw2s-csi        AW2S RRUs (proprietary libori.so, never in this repository)
#   oai-gnb, oai-nr-cuup                  gNB/CU-CP and CU-UP without CSI logger, from the same build: the split RAN
#                                         of the test of the build (r2lab-experiments notebooks/ci-oai)
#
# Usage: build.sh RAN_TAG IMAGE_PREFIX IMAGE_TAG
#   RAN_TAG       Duranta tag to build, e.g. 2026.w48
#   IMAGE_PREFIX  prefix of the final image names, e.g. ghcr.io/ifran-project
#   IMAGE_TAG     tag of the final images, e.g. 2026.w48-sha-<commit of this repository>
# Environment:
#   LIBORI_SO     path of libori.so (default: /opt/duranta-images/libori.so)
#   WORK          work directory, emptied first (default: ./work)
#
# The intermediate images keep the names used in the Dockerfiles (ran-base:latest, ran-build:latest, ...): do not run
# two builds at the same time in the same Docker daemon.
set -eo pipefail

[ $# -eq 3 ] || { echo "Usage: $0 RAN_TAG IMAGE_PREFIX IMAGE_TAG" >&2; exit 2; }
RAN_TAG=$1 IMAGE_PREFIX=$2 IMAGE_TAG=$3
RECIPE_DIR=$(cd "$(dirname "$0")" && pwd)
LIBORI_SO=${LIBORI_SO:-/opt/duranta-images/libori.so}
WORK=${WORK:-$PWD/work}

# shellcheck source=recipe.env
source "$RECIPE_DIR/recipe.env"
[[ "$CSI_REF" =~ ^[0-9a-f]{40}$ ]] && [ "$CSI_REF" != "0000000000000000000000000000000000000000" ] || {
  echo "[ERROR] CSI_REF in recipe.env must be the full commit of oai-csi-logging to build" >&2; exit 1; }
[ -s "$LIBORI_SO" ] || { echo "[ERROR] libori.so not found at $LIBORI_SO (set LIBORI_SO)" >&2; exit 1; }

# Apply a patch, accept it when already in the sources, stop when it no longer applies (upstream changed)
apply_patch() {
  if git apply --check "$1" 2>/dev/null; then
    git apply "$1" && echo "[INFO] Applied $(basename "$1")"
  elif git apply -R --check "$1" 2>/dev/null; then
    echo "[INFO] $(basename "$1") already present in $RAN_TAG, skipped"
  else
    echo "[ERROR] $(basename "$1") does not apply on $RAN_TAG: upstream code changed, review needed"
    exit 1
  fi
}

rm -rf "$WORK"; mkdir -p "$WORK"; cd "$WORK"
git clone --depth 1 -b "$RAN_TAG" "$OAI_REPO" openairinterface5g
git init -q oai-csi-logging
git -C oai-csi-logging fetch -q --depth 1 "$CSI_REPO" "$CSI_REF"
git -C oai-csi-logging checkout -q FETCH_HEAD
CSI="$WORK/oai-csi-logging"
cd openairinterface5g

# OAI source patches, then changes to the OAI Ubuntu Dockerfiles
for p in "$RECIPE_DIR"/patches/oai/*.patch; do apply_patch "$p"; done
for p in "$RECIPE_DIR"/patches/docker/*.patch; do apply_patch "$p"; done
git diff --stat

# CSI logger: build Dockerfiles, sources and patch scripts, at the root of the build context
cp "$CSI/docker/Dockerfile.build.csi.v3.ubuntu" docker/Dockerfile.build.csi.ubuntu
cp "$CSI/docker/Dockerfile.build.fhi72.csi.v3.ubuntu" docker/Dockerfile.build.fhi72.csi.ubuntu
# Final CSI images: generated from the OAI Dockerfiles of RAN_TAG (after the Docker patches above), so that they follow
# their runtime packages and library versions
make_csi() { python3 "$CSI/docker/make_csi_dockerfile.py" "docker/$1" "docker/$2" --build-image "$3" --target "$4"; }
make_csi Dockerfile.gNB.ubuntu Dockerfile.gNB.csi.ubuntu ran-build-csi oai-gnb-csi
make_csi Dockerfile.gNB.aw2s.ubuntu Dockerfile.gNB.aw2s.csi.ubuntu ran-build-csi oai-gnb-aw2s-csi
make_csi Dockerfile.gNB.fhi72.ubuntu Dockerfile.gNB.fhi72.csi.ubuntu ran-build-fhi72-csi oai-gnb-fhi72-csi
cp -r "$CSI/v3-flexible" .
cp v3-flexible/patch_srs_ul_v3.sh v3-flexible/apply_csi_v3_cmake.sh v3-flexible/patch_csi_init_main_v3.sh .

# AW2S library, removed from the build context at exit
cp "$LIBORI_SO" libori.so
trap 'rm -f "$WORK/openairinterface5g/libori.so"' EXIT

# Labels of the final images: where they come from
LABELS=(
  --label "org.opencontainers.image.source=${RECIPE_SOURCE:-https://github.com/ifran-project/duranta-images}"
  --label "org.opencontainers.image.revision=$(git -C "$RECIPE_DIR" rev-parse --verify -q HEAD || echo unknown)"
  --label "org.opencontainers.image.version=$RAN_TAG"
  --label "fr.inria.r2lab.csi-ref=$CSI_REF"
)
build() {
  local target=$1 tag=$2 dockerfile=$3; shift 3
  echo "[INFO] Building $tag ($target, $dockerfile)"
  time docker build "$@" --target "$target" --tag "$tag" --file "docker/$dockerfile" .
}
final() {
  local image=$1 target=$2 dockerfile=$3; shift 3
  build "$target" "$IMAGE_PREFIX/$image:$IMAGE_TAG" "$dockerfile" "${LABELS[@]}" "$@"
}

for i in ran-base ran-build ran-build-csi ran-build-fhi72 ran-build-fhi72-csi; do docker rmi --force "$i:latest" || true; done
build ran-base ran-base:latest Dockerfile.base.ubuntu --no-cache
# ran-build: for oai-gnb, oai-nr-cuup and oai-gnb-aw2s (the AW2S transport is built on top of it)
build ran-build ran-build:latest Dockerfile.build.ubuntu --no-cache
final oai-gnb oai-gnb Dockerfile.gNB.ubuntu
final oai-nr-cuup oai-nr-cuup Dockerfile.nr-cuup.ubuntu
build ran-build-csi ran-build-csi:latest Dockerfile.build.csi.ubuntu --no-cache
final oai-gnb-csi oai-gnb-csi Dockerfile.gNB.csi.ubuntu --no-cache
final oai-gnb-aw2s oai-gnb-aw2s Dockerfile.gNB.aw2s.ubuntu
final oai-gnb-aw2s-csi oai-gnb-aw2s-csi Dockerfile.gNB.aw2s.csi.ubuntu
build ran-build-fhi72 ran-build-fhi72:latest Dockerfile.build.fhi72.ubuntu --no-cache
# The final stage of the OAI Dockerfile.gNB.fhi72.ubuntu is named oai-gnb
final oai-gnb-fhi72 oai-gnb Dockerfile.gNB.fhi72.ubuntu --no-cache
build ran-build-fhi72-csi ran-build-fhi72-csi:latest Dockerfile.build.fhi72.csi.ubuntu --no-cache
final oai-gnb-fhi72-csi oai-gnb-fhi72-csi Dockerfile.gNB.fhi72.csi.ubuntu --no-cache
echo "[INFO] Build complete: $IMAGE_PREFIX/{oai-gnb,oai-nr-cuup,oai-gnb-csi,oai-gnb-aw2s,oai-gnb-aw2s-csi,oai-gnb-fhi72,oai-gnb-fhi72-csi}:$IMAGE_TAG"
