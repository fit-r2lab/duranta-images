# Duranta Images

R2Lab images built from the weekly tags of [Duranta](https://github.com/duranta-project/openairinterface5g) that the
official images (`oaisoftwarealliance/*`) do not provide:

| Image | Content | Visibility |
| --- | --- | --- |
| `oai-gnb-csi` | gNB/DU/CU (USRP, RF simulator) with the CSI logger | public |
| `oai-gnb-fhi72-csi` | gNB/DU for O-RAN 7.2 RUs (Benetel) with the CSI logger | public |
| `oai-gnb-aw2s` | gNB for the AW2S RRUs | private (holds the proprietary `libori.so`) |
| `oai-gnb-aw2s-csi` | gNB for the AW2S RRUs with the CSI logger | private (holds the proprietary `libori.so`) |

The other images (`oai-gnb`, `oai-gnb-fhi72`, `oai-nr-cuup`, `oai-nr-ue`) are the official ones.

## Recipe

This repository holds only what changes the OAI build; it clones Duranta at the requested tag:

| Path | Content |
| --- | --- |
| `recipe.env` | OAI repository, CSI logger repository and its pinned commit (`CSI_REF`) |
| `patches/oai/` | OAI source patches |
| `patches/docker/` | Changes to the OAI Ubuntu Dockerfiles (`docker/Dockerfile.*.ubuntu`) |
| `build.sh` | Clones, patches and builds the four images |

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
