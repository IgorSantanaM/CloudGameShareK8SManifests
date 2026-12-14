# NVIDIA device plugin

`time-slicing-config.yaml` is the shared four-slot configuration. Its data key is `config.yaml`; `device-plugin-patch.yaml` configures the NVIDIA addon to read `/etc/nvidia-device-plugin/config.yaml`.

The DaemonSet is installed by the Minikube NVIDIA addon, so the patch files are not standalone Kubernetes resources and are not listed in this Kustomization. Apply them explicitly after installing or reinstalling the addon:

```powershell
kubectl --context cloudgameshare-gpu apply -k platform/nvidia
kubectl --context cloudgameshare-gpu patch daemonset nvidia-device-plugin-daemonset -n kube-system --type strategic --patch-file platform/nvidia/device-plugin-patch.yaml
kubectl --context cloudgameshare-gpu patch daemonset nvidia-device-plugin-daemonset -n kube-system --type strategic --patch-file platform/nvidia/wsl-patch.yaml
kubectl --context cloudgameshare-gpu rollout status daemonset/nvidia-device-plugin-daemonset -n kube-system
```

Use `apply -k overlays/local/nvidia` instead of `apply -k platform/nvidia` for the two-slot local setup. The WSL patch assumes node DXCore is at `/usr/lib/x86_64-linux-gnu/libdxcore.so`; apply it only on that node layout. The application also mounts this library into game pods through `Provisioning:WslDxcoreLibraryPath`.

The [GPU smoke check](../../overlays/local/checks/gpu-smoke-test.yaml) is opt-in and requests both local slots. It verifies CUDA allocation; actual game graphics, encoding, and browser streaming need separate verification.
