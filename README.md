# Duranta Images

R2Lab images built from the weekly tags of [Duranta](https://github.com/duranta-project/openairinterface5g) that the
official images (`oaisoftwarealliance/*`) do not provide:

| Image | Content | Visibility |
| --- | --- | --- |
| `oai-gnb-csi` | gNB/DU/CU (USRP, RF simulator) with the CSI logger | public |
| `oai-gnb-fhi72-csi` | gNB/DU for O-RAN 7.2 RUs (Benetel) with the CSI logger | public |
| `oai-gnb-fhi72` | the same gNB/DU without the CSI logger: OAI patches and DPDK of this recipe | public |
| `oai-gnb-aw2s` | gNB for the AW2S RRUs | R2Lab registry only (holds the proprietary `libori.so`) |
| `oai-gnb-aw2s-csi` | gNB for the AW2S RRUs with the CSI logger | R2Lab registry only (holds the proprietary `libori.so`) |
| `oai-gnb`, `oai-nr-cuup` | gNB/CU-CP and CU-UP without the CSI logger, from the same build (split RAN of the test of the build) | public |

`oai-nr-ue` is the official one. `oai-gnb-fhi72` is published as well,
since the CSI logger always runs in `oai-gnb-fhi72-csi`: NADOR gives a 7.2 radio that does not log CSI the image
without `-csi`, with the same tag, and two DUs of a scenario then run the same build (patches, DPDK).

## Recipe

This repository holds only what changes the OAI build; it clones Duranta at the requested tag:

| Path | Content |
| --- | --- |
| `recipe.env` | OAI repository, CSI logger repository and its pinned commit (`CSI_REF`) |
| `patches/oai/` | OAI source patches |
| `patches/docker/` | Changes to the OAI Ubuntu Dockerfiles (`docker/Dockerfile.*.ubuntu`) |
| `build.sh` | Clones, patches and builds the images |

The CSI Dockerfiles and patch scripts come from [oai-csi-logging](https://github.com/turletti/oai-csi-logging) at
`CSI_REF`. Each patch starts with the reason of its changes. A patch already present in the tag is skipped; a patch
that no longer applies stops the build (review needed). `libori.so` is never in this repository: `build.sh` copies it
from `LIBORI_SO` (default `/opt/duranta-images/libori.so`) into the build context and removes it at exit.

Build by hand, on a host with Docker (BuildKit), git and enough disk:

```bash
./build.sh 2026.w48 ghcr.io/ifran-project 2026.w48-sha-$(git rev-parse HEAD)
```

Do not run two builds at the same time in the same Docker daemon: the intermediate images keep the names used in the
OAI Dockerfiles (`ran-base:latest`, `ran-build:latest`, ...).

## Publication

The workflow [`images.yml`](.github/workflows/images.yml) runs every night, on a push to `main` and on demand (Actions >
Build and publish images > Run workflow, with an optional Duranta tag; empty: the latest weekly tag). It does nothing
when the images of that tag were already published from the same commit, so the nightly run builds each new Duranta
tag once, and a push to `main` rebuilds the latest tag with the new recipe. It builds the images with `build.sh`,
pushes them (public images to `ghcr.io/ifran-project`, AW2S images to `images.theblueprintfactory.org/r2lab/duranta`,
see Package visibility) and saves a publication record (Duranta tag, commit of this repository, `CSI_REF`, digest of
each image) as a workflow artifact.

Each image is tagged `<Duranta tag>-sha-<commit of this repository>`, e.g. `oai-gnb-fhi72-csi:2026.w48-sha-<commit>`:
a tag never moves. Use that tag, or the digest of the record, to select an exact image.

### Runner

The build needs more disk and time than a GitHub-hosted runner gives, so it runs on a self-hosted runner with the
label `duranta-build`, on a testbed host with Docker (BuildKit), git, python3 and skopeo (to delete images, see below). There is no `pull_request` trigger:
no code from a fork runs on this host. The runner is registered on this repository (Settings > Actions > Runners),
so that no other repository of the organization uses it.

The runner user must be in the `docker` group, and `libori.so` must be readable by it at `/opt/duranta-images/libori.so`
(or at the path of the repository variable `LIBORI_SO`). After each build the workflow removes the pushed images and
the build cache older than 7 days from the host.

### Package visibility

The packages that this workflow creates in GHCR are public (linked to this public repository by the
`org.opencontainers.image.source` label), and a public package cannot be made private again. The AW2S images, which
hold the proprietary `libori.so`, therefore go only to the R2Lab registry, under
`images.theblueprintfactory.org/r2lab/duranta`, which answers only inside the Inria and private networks: the testbed
nodes pull them without credentials, e.g. `images.theblueprintfactory.org/r2lab/duranta/oai-gnb-aw2s:2026.w48-sha-<commit>`.
The workflow pushes them with the repository secrets `R2LAB_REGISTRY_USER` and `R2LAB_REGISTRY_PASSWORD` (Settings >
Secrets and variables > Actions).

### Deleting images

Each build adds a tag that never moves, so old builds pile up. The workflow [`prune.yml`](.github/workflows/prune.yml)
deletes the AW2S images of the given tags from the R2Lab registry, with the same secrets (Actions > Delete images of
the R2Lab registry > Run workflow, tags separated by spaces). It is a dry run unless `dry_run` is unchecked; it never
deletes a manifest that a kept tag also points to, and it prints the tags left. The registry frees the disk space only
after its garbage collection, on the server. Keep the tags of `DURANTA_IMAGES_BUILDS` in r2lab-experiments. The GHCR
packages are deleted in their settings (Package settings > Manage versions).
