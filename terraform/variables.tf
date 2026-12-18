variable "talos_version" {
  description = "Talos Linux version for nodes and generated machine configs."
  # Rolled out in-cluster by system-upgrade-controller; keep in sync with TALOS_VERSION in cluster-settings.
  type        = string
  # renovate: datasource=github-releases depName=siderolabs/talos
  default = "v1.14.8"
}

variable "kubernetes_version" {
  description = "Kubernetes version to deploy via Talos."
  # Rolled out in-cluster by system-upgrade-controller; keep in sync with KUBERNETES_VERSION in cluster-settings.
  type        = string
  # renovate: datasource=github-releases depName=kubernetes/kubernetes
  default = "v1.38.0"
}
