# CloudGameShareK8SManifests

Kubernetes infrastructure and local cluster scripts for [CloudGameShare](../CloudGameShare). Application code, game runtime images, Dockerfiles, and Docker Compose files stay in the application repository.

## Layout

- `platform/`: cluster services and policy configuration, including NVIDIA time slicing, Argo CD, Gatekeeper, Istio, and External Secrets.
- `components/`: application resources. `gaming-session/` defines the provisioner's service account, Role, and RoleBinding; `istio/` contains the frontend VirtualService.
- `overlays/local/`: the local Minikube configuration, retained Steam storage, two-slot GPU override, cluster helper scripts, and an opt-in GPU smoke check.
- `kustomize/`: the existing placeholder for deployment overlays. The current Argo CD Application references `kustomize/overlays/dev`; that deployment overlay has not been defined yet.

Use the [local setup guide](overlays/local/README.md) for the running Windows/WSL environment. Local resources are intentionally separate from the platform GitOps entry point.

`platform/nvidia` keeps the existing four-slot shared configuration. `overlays/local/nvidia` overrides it to two slots for local testing. NVIDIA addon patches are applied explicitly because the addon owns its DaemonSet.

Per-session Pods, ClusterIP Services, and Ingresses are created and reconciled by the application's Kubernetes provisioner. They are dynamic resources and are not checked into this repository.

Kubeconfigs, passwords, Steam login state, helper PID files, and logs are not source manifests. Local helpers keep their artifacts in the application repository's ignored `artifacts/local-provisioning` directory. Do not commit secrets or player data here.
