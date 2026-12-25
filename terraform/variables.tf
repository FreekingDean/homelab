variable "talos_version" {
  description = "Talos Linux version for nodes and generated machine configs."
  type        = string
  # renovate: datasource=github-releases depName=siderolabs/talos
  default = "v1.15.0"
}

variable "kubernetes_version" {
  description = "Kubernetes version to deploy via Talos."
  type        = string
  # renovate: datasource=github-releases depName=kubernetes/kubernetes
  default = "v1.38.0"
}
