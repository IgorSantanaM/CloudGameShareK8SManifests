# CloudGameShare

CloudGameShare lets a player pick a Steam game in a web browser and connect to a GPU-accelerated desktop running in Kubernetes. Each session gets a dedicated Pod and hostname. NVIDIA time-slicing lets several Pods use one physical GPU.

**Status** · Local MVP under development  
[Quick start](#quick-start) · [Play a game](#play-a-game) · [Tests](#tests) · [Kubernetes infrastructure](https://github.com/IgorSantanaM/CloudGameShareK8SManifests)

> The local stack uses a development identity (`compose-player`) and loopback endpoints. Keep it on a trusted development machine. Independent user authentication and concurrent gameplay performance need separate validation.

## How a session works

```mermaid
flowchart TD
    UI["React frontend"] -->|Play or resume| API["Gaming Session API"]
    API -->|gRPC launch details| C["Catalog API"]
    C --> DB[(PostgreSQL)]
    API --> M[(MongoDB)]
    API -->|Provision and reconcile| K["Kubernetes"]
    K --> P["Steam and Selkies Pod"]
    K --> R["Session Ingress and Service"]
    UI -->|Open connectionUrl when Ready| G["Traefik"]
    G --> R --> P
    P --> GPU["Shared NVIDIA GPU"]
    P --> H["Persistent player home"]
```

1. **Play** creates or resumes a session. The catalog supplies launch settings for the selected game.
2. The provisioner creates a Pod, ClusterIP Service and Ingress. The Pod requests `nvidia.com/gpu.shared`.
3. The runtime checks the game and streaming processes through `GET /ready` on port `8081`. The frontend polls session status and opens `connectionUrl` when the session is ready.
4. HTTP and WebSocket traffic use the same hostname. When the session ends, the provisioner removes its routes and retains player data for the next launch.

## Quick start

Use Git and Docker with Compose v2. Run commands from the application repository root. The examples use PowerShell.

```powershell
git clone https://github.com/IgorSantanaM/CloudGameShare.git
cd CloudGameShare
docker compose -f docker-compose.yml up -d --build --wait
docker compose -f docker-compose.yml ps
```

Open [the frontend](http://localhost:3000). This starts the application and its data services with **game provisioning disabled**. You can inspect the UI and APIs without a GPU. To launch a session, continue below.

| Local service | Default address | Port setting |
| --- | --- | --- |
| React frontend | http://localhost:3000 | `FRONTEND_PORT` |
| Catalog API | http://localhost:5001 | `CATALOG_PORT` |
| Gaming Session API | http://localhost:5003 | `GAMING_SESSION_PORT` |

## Play a game

### 1. Prepare the cluster

Clone [CloudGameShareK8SManifests](https://github.com/IgorSantanaM/CloudGameShareK8SManifests) beside this repository. Follow its [local setup guide](https://github.com/IgorSantanaM/CloudGameShareK8SManifests/blob/main/overlays/local/README.md) through the cluster and helper steps. Keep the Steam library mount and Traefik gateway running.

### 2. Build the runtime

From this repository, build the AMD64 Linux image and load it into the local Minikube profile. Skip this step if the configured image is already available on the node.

```powershell
docker build -t cloudgameshare/steam-selkies:dev ./runtime/steam-selkies
minikube -p cloudgameshare-gpu image load cloudgameshare/steam-selkies:dev
```

### 3. Configure provisioning

Copy the [local application settings](https://github.com/IgorSantanaM/CloudGameShareK8SManifests/blob/main/overlays/local/README.md#application-configuration) into your local `.env`. Check these values before starting Compose.

| Setting | Local value or requirement |
| --- | --- |
| `KUBE_CONTEXT` | `cloudgameshare-gpu` |
| `KUBE_CONFIG_PATH` | Path to a self-contained kubeconfig accessible to Docker. Its API endpoint must be reachable from the API container. |
| `GAME_RUNTIME_IMAGE` | `cloudgameshare/steam-selkies:dev` or the image loaded on the node |
| `GAME_NAMESPACE` | Defaults to `default`. The Steam claim and desktop Secret must exist there. |
| `SESSION_ROUTING_BASE_URL` | `http://sessions.localhost:18082` |
| `SESSION_INGRESS_CLASS` | `traefik` |
| `SELKIES_ENABLE_HTTPS` | `false` for local HTTP |
| `SELKIES_PASSWORD_SECRET` | `cloudgameshare-local-selkies` |

Keep credentials out of Git. Use `artifacts/local-provisioning/` for the kubeconfig, desktop password, helper logs and PID files.

### 4. Start and connect

```powershell
docker compose -f docker-compose.yml -f docker-compose.provisioning.yml config --quiet
docker compose -f docker-compose.yml -f docker-compose.provisioning.yml up -d --build --wait
```

Choose **Play** at [localhost:3000](http://localhost:3000). Expect a URL like `http://<session-id>.sessions.localhost:18082/`. Sign in to the desktop as `ubuntu` using the password in `artifacts/local-provisioning/steam-desktop.password`. Steam requires its own login. If Steam needs attention before readiness, use the [local desktop helper](https://github.com/IgorSantanaM/CloudGameShareK8SManifests/blob/main/overlays/local/README.md#steam-storage-and-credentials).

## Repository map

| Path | Purpose |
| --- | --- |
| [frontend/cloudgamesharefrontend](frontend/cloudgamesharefrontend/) | React, TypeScript and Vite client |
| [src/Services](src/Services/) | .NET catalog and gaming session services |
| [src/Contracts](src/Contracts/) | Shared service contracts |
| [src/BuildingBlocks](src/BuildingBlocks/) | Shared backend components |
| [runtime/steam-selkies](runtime/steam-selkies/) | Steam client installation, container entrypoint and readiness logic |
| [tests/CloudGameShare.GamingSession.Tests](tests/CloudGameShare.GamingSession.Tests/) | Session, infrastructure and routing tests |
| [docker-compose.yml](docker-compose.yml) | Application, PostgreSQL, MongoDB, Redis and RabbitMQ |
| [docker-compose.provisioning.yml](docker-compose.provisioning.yml) | Kubernetes provisioning and session routing overrides |

The runtime receives `GAMING_SESSION_ID`, `STEAM_APP_ID`, `GAME_RUNTIME` and optionally `PROTON_VERSION`. The shared library is mounted read-only at `/steam-library`. Each player and game pair has a writable home at `/home/ubuntu`.

## Tests

Run the session suite with the matching .NET SDK. To include the live routing check, start the cluster and gateway first.

```powershell
$env:SESSION_TEST_KUBE_CONTEXT = 'cloudgameshare-gpu'
dotnet test tests/CloudGameShare.GamingSession.Tests
Remove-Item Env:SESSION_TEST_KUBE_CONTEXT
```

The live check routes two lightweight HTTP/WebSocket backends in a temporary namespace. It exercises routing without starting Steam or consuming GPU slots.

Run the infrastructure tests against Compose dependencies, or check the frontend with Node.js and npm.

```powershell
docker compose -f docker-compose.yml -f docker-compose.tests.yml run --rm session-tests
```

```powershell
Push-Location frontend/cloudgamesharefrontend
npm ci
npm run lint
npm run build
Pop-Location
```

For a gameplay check, launch a title, verify video and input, end the session and relaunch it. Confirm that the old route disappears and the player home persists. To evaluate GPU sharing, repeat with two distinct player homes and record frame rate and input latency for both sessions.

## Troubleshooting and shutdown

| Symptom | First check |
| --- | --- |
| Provisioning unavailable | Start Compose with both files. The base stack disables provisioning. |
| Pod remains Pending | Inspect GPU requests, volume bindings and scheduling events in the [cluster guide](https://github.com/IgorSantanaM/CloudGameShareK8SManifests#troubleshooting). |
| Game never becomes ready | Check Steam sign-in, the selected title's installation and runtime logs. |
| Session URL fails | Verify the gateway on port 18082 and the session Ingress hostname. |

End active sessions before stopping the API so the provisioner can clean up Kubernetes resources. For the GPU stack, run the following. For the base stack, omit the second `-f` argument and its filename.

```powershell
docker compose -f docker-compose.yml -f docker-compose.provisioning.yml down
```
