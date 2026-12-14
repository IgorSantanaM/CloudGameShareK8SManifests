# Local Minikube infrastructure

Run these commands from the CloudGameShareK8SManifests repository. They target the `cloudgameshare-gpu` Windows/WSL Minikube profile and assume the application repository is its sibling, `../CloudGameShare`.

## Cluster setup

The NVIDIA addon must already be installed. Apply the local configuration and connect the addon to it:

```powershell
kubectl --context cloudgameshare-gpu apply -k overlays/local
kubectl --context cloudgameshare-gpu patch daemonset nvidia-device-plugin-daemonset -n kube-system --type strategic --patch-file platform/nvidia/device-plugin-patch.yaml
kubectl --context cloudgameshare-gpu patch daemonset nvidia-device-plugin-daemonset -n kube-system --type strategic --patch-file platform/nvidia/wsl-patch.yaml
kubectl --context cloudgameshare-gpu rollout status daemonset/nvidia-device-plugin-daemonset -n kube-system
kubectl --context cloudgameshare-gpu describe node cloudgameshare-gpu
minikube -p cloudgameshare-gpu addons enable traefik
```

The node should advertise `nvidia.com/gpu.shared: 2`. The local NVIDIA Kustomization overrides the shared platform configuration's four replicas to two, without changing the platform default. Its ConfigMap data key and device-plugin file path both use `config.yaml`.

This overlay also creates the gaming-session provisioner RBAC, a retained read-only Steam library PV/PVC, the existing local Stardew player-home PV/PVC, and a desktop Service for optional setup/debugging. It does not deploy the application APIs. Keep this local overlay separate from the production platform GitOps configuration.

## Start local helpers

```powershell
./overlays/local/scripts/Start-LocalSteamLibraryMount.ps1
./overlays/local/scripts/Start-LocalSessionGateway.ps1
```

The mount helper shares `D:\SteamLibrary` read-only at node path `/mnt/cloudgameshare-steam-library`. Keep it running while sessions use the game library.

The gateway helper forwards loopback port `18082` to Traefik and reconnects after controller replacement. Each game session receives its own hostname, `http://<session-id>.sessions.localhost:18082/`; no per-game or per-session forwarding configuration is required. Desktop browsers resolve `*.localhost` to this machine. The frontend opens the API's `connectionUrl` once the session is Ready. HTTP and WebSocket requests use the same session hostname.

The helpers default to the sibling application checkout. Pass `-ApplicationPath 'D:\path\to\CloudGameShare'` to any helper for a different checkout. PID files and logs remain under that checkout's `artifacts/local-provisioning`, preserving existing helper state and the application's ignored credential/kubeconfig paths. Already-running helpers from the previous location are reused.

## Application configuration

In the application repository's `.env`, set:

```dotenv
KUBE_CONTEXT=cloudgameshare-gpu
SESSION_ROUTING_BASE_URL=http://sessions.localhost:18082
SESSION_INGRESS_CLASS=traefik
SELKIES_ENABLE_HTTPS=false
WSL_DXCORE_LIBRARY_PATH=/usr/lib/x86_64-linux-gnu/libdxcore.so
GAME_LIBRARY_CLAIM=cloudgameshare-local-steam-library
PLAYER_STORAGE_CLASS=standard
PLAYER_STORAGE_ACCESS_MODE=ReadWriteOnce
PLAYER_STORAGE_GIB=20
SELKIES_PASSWORD_SECRET=cloudgameshare-local-selkies
```

Keep the existing `KUBE_CONFIG_PATH` pointing to the application's ignored self-contained kubeconfig, along with the locally available `GAME_RUNTIME_IMAGE`. Start the application from its repository:

```powershell
Set-Location ../CloudGameShare
docker compose -f docker-compose.yml -f docker-compose.provisioning.yml up -d --build --wait
```

The API in local Compose uses this kubeconfig. When deploying the API in Kubernetes, assign service account `gaming-session-provisioner` from `components/gaming-session` in the same namespace as its game pods. That Role grants management of Pods, persistent claims, Services, and Ingresses.

## Steam storage and credentials

The retained 20 GiB Steam-home PV/PVC is for development owner `compose-player` and catalog game `eb6c573d-3f9c-4600-b25a-4a145c9a3f5a`. Its claim name and ownership annotation use SHA-256 of `ownerId:gameIdWithoutHyphens`, matching the application. Regenerate those values for another owner/game. The application provisions separate claims for other player/game pairs.

The Steam home mounts at `/home/ubuntu`; the game library mounts read-only at `/steam-library`. Local `ReadWriteOnce` mode uses pod anti-affinity so one node cannot open the same player home concurrently. Use `ReadWriteOncePod` with a supporting CSI driver in production.

The original profile was migrated from the existing `cloudgameshare-stardew-home` Docker volume. Steam installation, saved login, runtimes, updates, and saves persist in the player volume. Retain the PVC and Minikube data; deleting the cluster is not a backup strategy.

Desktop authentication uses username `ubuntu` and the password in the application's ignored `artifacts/local-provisioning/steam-desktop.password` file. The existing Kubernetes Secret `cloudgameshare-local-selkies` supplies this value to pods. Credentials and Steam login files are not stored here.

For Steam sign-in or readiness debugging before the game is Ready, the optional legacy Service publishes the current local player home. Start its forwarder with:

```powershell
./overlays/local/scripts/Start-LocalSteamDesktop.ps1
```

It exposes desktop port `18080` and readiness port `18081` on loopback. This Service is not used by the frontend's generic Play routing.

## GPU smoke check

The smoke pod is intentionally excluded from the overlay because it consumes both GPU slots. Run it when those slots are free:

```powershell
kubectl --context cloudgameshare-gpu apply -f overlays/local/checks/gpu-smoke-test.yaml
kubectl --context cloudgameshare-gpu logs cloudgameshare-gpu-check -c first-slot
kubectl --context cloudgameshare-gpu logs cloudgameshare-gpu-check -c second-slot
kubectl --context cloudgameshare-gpu delete -f overlays/local/checks/gpu-smoke-test.yaml
```

## Deployment routing

For deployment, configure `SessionRouting:PublicBaseUrl` (for example `https://sessions.example.com`), wildcard DNS `*.sessions.example.com` pointing at the ingress, and `SessionRouting:TlsSecretName` referencing a matching wildcard certificate Secret in the game namespace. Set the ingress class to the installed controller. TLS terminates at ingress; Selkies uses HTTP upstream.

The provisioner creates each session's Pod, Service, and Ingress, repairs its routes during reconciliation, and deletes routes on session completion or failure. Persistent player data is retained. Static per-game routing is not needed.
