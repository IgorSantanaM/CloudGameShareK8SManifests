# CloudGameShare Kubernetes infrastructure

This repository prepares Kubernetes to run GPU-backed [CloudGameShare](https://github.com/IgorSantanaM/CloudGameShare) sessions. It contains the NVIDIA sharing configuration, provisioner permissions, storage manifests and local PowerShell helpers.

**Supported local setup** · Windows with WSL, Minikube and Traefik  
[Local setup](#local-setup) · [GPU verification](#gpu-verification) · [Troubleshooting](#troubleshooting) · [Detailed local guide](overlays/local/README.md)

> The local overlay prepares the cluster. Start the frontend and APIs from the [application repository](https://github.com/IgorSantanaM/CloudGameShare#play-a-game). The Argo CD application references `kustomize/overlays/dev`, which is still undefined.

## Resource ownership

```mermaid
flowchart TD
    O["Local Kustomize overlay"] --> N["NVIDIA sharing config"]
    O --> V["Steam library and retained home"]
    O --> A["Provisioner RBAC"]
    S["Gaming Session API"] -->|Creates and reconciles| I["Session Ingress"]
    S --> D["ClusterIP Service"]
    S --> P["Game Pod"]
    G["Traefik gateway"] --> I --> D --> P
    P --> V
    N -->|Device plugin advertises slots| GPU["Shared GPU"]
    P -->|Requests one slot| GPU
```

| Location | Responsibility |
| --- | --- |
| [platform/](platform/) | NVIDIA device plugin configuration, Argo CD, Gatekeeper, Istio and External Secrets |
| [components/gaming-session/](components/gaming-session/) | Namespaced ServiceAccount, Role and RoleBinding |
| [components/istio/](components/istio/) | Frontend VirtualService |
| [overlays/local/](overlays/local/) | Minikube storage, local GPU settings, helper scripts and optional smoke check |
| [kustomize/](kustomize/) | Placeholder for deployment overlays |

The application creates the Pod, Service and Ingress for each session and repairs missing routes. It removes routes on completion or failure. Keep these short-lived resources out of Git. Player storage survives session teardown.

## Local setup

### 1. Check prerequisites

Use PowerShell with Git, Docker, Minikube and kubectl. Start with a GPU-enabled `cloudgameshare-gpu` profile, working NVIDIA support in WSL and the NVIDIA device plugin addon already installed. The commands below target that profile explicitly.

Clone the repositories as siblings. Skip any checkout you already have.

```powershell
git clone https://github.com/IgorSantanaM/CloudGameShare.git
git clone https://github.com/IgorSantanaM/CloudGameShareK8SManifests.git
cd CloudGameShareK8SManifests
minikube -p cloudgameshare-gpu status
kubectl --context cloudgameshare-gpu get nodes
kubectl --context cloudgameshare-gpu -n kube-system get daemonset nvidia-device-plugin-daemonset
```

Confirm that the node is Ready and the DaemonSet exists. The mount helper expects a Steam library at `D:\SteamLibrary`. The application also needs a self-contained kubeconfig, a runtime image available to Minikube and a desktop password Secret. See the [local guide](overlays/local/README.md) for the expected paths and names.

### 2. Configure GPU sharing and ingress

Run from this repository's root. Use the WSL patch only for the documented WSL setup.

```powershell
kubectl --context cloudgameshare-gpu apply -k overlays/local
kubectl --context cloudgameshare-gpu patch daemonset nvidia-device-plugin-daemonset -n kube-system --type strategic --patch-file platform/nvidia/device-plugin-patch.yaml
kubectl --context cloudgameshare-gpu patch daemonset nvidia-device-plugin-daemonset -n kube-system --type strategic --patch-file platform/nvidia/wsl-patch.yaml
kubectl --context cloudgameshare-gpu rollout status daemonset/nvidia-device-plugin-daemonset -n kube-system
kubectl --context cloudgameshare-gpu describe node cloudgameshare-gpu
minikube -p cloudgameshare-gpu addons enable traefik
```

The overlay applies the ConfigMap. The [device plugin patch](platform/nvidia/device-plugin-patch.yaml) connects the addon-managed DaemonSet to that configuration. The [WSL patch](platform/nvidia/wsl-patch.yaml) adapts the workload for WSL. Passing the ConfigMap itself to `kubectl patch daemonset` causes a resource name mismatch.

| Configuration | Advertised slots per physical GPU |
| --- | ---: |
| [Platform default](platform/nvidia/) | 4 |
| [Local override](overlays/local/nvidia/) | 2 |

For a single local GPU, expect `nvidia.com/gpu.shared: 2` under **Allocatable**. Time-slicing allows multiple workloads to request the same physical GPU. A slot carries no fixed VRAM quota, compute percentage or frame-rate guarantee.

### 3. Start storage and routing helpers

```powershell
./overlays/local/scripts/Start-LocalSteamLibraryMount.ps1
./overlays/local/scripts/Start-LocalSessionGateway.ps1
```

- The mount helper exposes the host library read-only at `/mnt/cloudgameshare-steam-library` on the node. Keep it running while games use the library.
- The gateway forwards loopback port `18082` to Traefik. A single forward serves HTTP and WebSocket requests for all session hostnames.
- For a different checkout location, pass `-ApplicationPath 'D:\path\to\CloudGameShare'` to each helper. Logs and PID files go into the application's `artifacts/local-provisioning/` directory.

### 4. Check storage and start the application

```powershell
kubectl --context cloudgameshare-gpu -n default get pvc
kubectl --context cloudgameshare-gpu -n default get secret cloudgameshare-local-selkies
kubectl --context cloudgameshare-gpu get ingressclass
```

Check the library claim, desktop Secret and Traefik class before launching. The Secret must be supplied locally. Keep passwords, kubeconfigs and Steam login data out of version control.

The shared library mounts at `/steam-library`. Each player/game pair has a writable home at `/home/ubuntu`. The retained 20 GiB development claim is tied to `compose-player` and a specific catalog game. See [Steam storage and credentials](overlays/local/README.md#steam-storage-and-credentials) before changing that mapping.

Apply the [local environment settings](overlays/local/README.md#application-configuration) in the application checkout, then follow [Play a game](https://github.com/IgorSantanaM/CloudGameShare#play-a-game). A ready session should open at `http://<session-id>.sessions.localhost:18082/`.

## GPU verification

The optional [smoke test](overlays/local/checks/gpu-smoke-test.yaml) requests **both local slots**. End active GPU sessions first. Run these commands from the manifests repository.

```powershell
kubectl --context cloudgameshare-gpu apply -f overlays/local/checks/gpu-smoke-test.yaml
kubectl --context cloudgameshare-gpu get pod cloudgameshare-gpu-check
kubectl --context cloudgameshare-gpu logs cloudgameshare-gpu-check -c first-slot
kubectl --context cloudgameshare-gpu logs cloudgameshare-gpu-check -c second-slot
kubectl --context cloudgameshare-gpu delete -f overlays/local/checks/gpu-smoke-test.yaml
```

Wait for both containers to start before reading their logs. Check both outputs for GPU visibility and errors before deleting the test Pod. This checks device access. Use the [application tests](https://github.com/IgorSantanaM/CloudGameShare#tests) for routing and a real game session for streaming quality.

## Troubleshooting

Run these checks during a session. Replace `default` if you configured another game namespace.

```powershell
kubectl --context cloudgameshare-gpu -n default get pods,svc,ingress,pvc
kubectl --context cloudgameshare-gpu -n default get events --sort-by=.metadata.creationTimestamp
```

| Symptom | What to inspect |
| --- | --- |
| No shared GPU resource | Check the DaemonSet rollout, ConfigMap key `config.yaml` and node allocatable resources. |
| Session Pod stays Pending | Check scheduling events for exhausted GPU slots, unbound claims or another Pod using the same player home. |
| ImagePullBackOff | Match `GAME_RUNTIME_IMAGE` to the image loaded into the Minikube profile. |
| Steam login blocks readiness | Run `./overlays/local/scripts/Start-LocalSteamDesktop.ps1`. The optional forward exposes the desktop on port 18080 and readiness on 18081. |
| Session hostname fails | Check the gateway helper, Traefik class, Ingress host and Service endpoints. Use the URL returned by the API. |
| API receives Forbidden | Check which kubeconfig identity Compose uses and whether it has permissions in the game namespace. |

## Deployment considerations

Compose mounts a local kubeconfig. For an in-cluster API, assign the `gaming-session-provisioner` ServiceAccount in the game namespace. Review the [Role and binding](components/gaming-session/) for Pod, PVC, Service and Ingress permissions.

Before exposing sessions remotely, configure the public routing base URL, wildcard DNS, matching TLS Secret and ingress class. Review user authentication and session access controls before enabling public traffic. See [deployment routing](overlays/local/README.md#deployment-routing). Keep the Windows mounts and loopback helpers confined to local development.
