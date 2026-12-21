# ============================================================================
# terraform/cairn.tf
#
# Cairn's personal "laptop" VM — a general-purpose Linux guest, NOT a Talos/k8s
# node. Deliberately does NOT reuse the talos_vm module (that one is ISO-boot +
# ceph-NIC + Talos IP scheme, all k8s-specific).
#
# Provisioned headlessly via cloud-init (bpg/proxmox `initialization` block):
#   - Ubuntu 24.04 LTS (noble) cloud image, imported as the boot disk
#   - Static IP + SSH key injected by cloud-init (no interactive installer)
#   - UniFi fixed-IP reservation so the network/DNS/firewall know about it
#
# PREREQUISITES (one-time, in the Proxmox UI):
#   1. `content_type = "import"` needs the "Import" content type enabled on the
#      target datastore:  Datacenter > Storage > local > Edit > Content >
#      tick "Import".  Without it the download_file resource errors out.
#   2. Point `var.cairn_proxmox_node` at the Proxmox node with headroom.
#
# FOLLOW-UPS (after first boot, handled by Cairn over SSH):
#   - install + enable qemu-guest-agent, then flip `agent.enabled` to true
#   - verify the hermes-agent pod can route to the VM IP (UniFi VLAN isolation)
#   - graduate the SSH key to a 1Password-managed `tls_private_key` (rotation,
#     and neither Dean nor github ever sees the private half)
# ============================================================================

variable "cairn_proxmox_node" {
  description = "Proxmox node (host) to place Cairn's VM on. Defaults to a node that already exists in talos.tf; change if you want it elsewhere."
  type        = string
  default     = "challenger"
}

variable "cairn_ssh_public_key" {
  description = "SSH public key Cairn logs in with. The private half lives on the hermes-agent PVC (/opt/data/keys/cairn_vm_ed25519), never in git or TF state."
  type        = string
  default     = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIKbjLetZWRGB/n/ID7z4cUyAaqujyGvO8Nl/hMrBbCi7 cairn@hermes-agent"
}

variable "cairn_vm_ip" {
  description = "Static IPv4 (with CIDR prefix) for the VM. Picked outside the DHCP pool (10.1.21.101-199) and the Talos 10.1.21.1XY scheme."
  type        = string
  default     = "10.1.21.50/24"
}

locals {
  cairn_vm_name    = "cairn"
  cairn_vm_gateway = "10.1.21.1" # router IP for TalosNetwork (10.1.21.0/24)
  cairn_vlan_tag   = 6           # TalosNetwork VLAN; change to isolate the VM on a management VLAN if you prefer
}

# 1) Pull the Ubuntu 24.04 LTS cloud image into the datastore as an importable disk.
resource "proxmox_virtual_environment_download_file" "cairn_ubuntu_noble" {
  content_type = "import" # requires "Import" content type on the datastore (see header)
  datastore_id = "ceph"
  node_name    = var.cairn_proxmox_node
  url          = "https://cloud-images.ubuntu.com/noble/current/noble-server-cloudimg-amd64.img"
  # .qcow2 suffix tells the provider the real file format for import
  file_name = "cairn-ubuntu-noble-server-cloudimg-amd64.qcow2"
  overwrite = false
}

# 2) The VM.
resource "proxmox_virtual_environment_vm" "cairn" {
  name        = local.cairn_vm_name
  description = "Cairn's personal laptop VM (managed by Terraform)"
  tags        = ["cairn", "vm", "sandbox"]
  node_name   = var.cairn_proxmox_node

  # The Ubuntu cloud image doesn't ship the qemu guest agent; install it in the
  # guest after first boot, then flip this to true. stop_on_destroy keeps
  # `terraform destroy` clean until then.
  agent {
    enabled = false
  }
  stop_on_destroy = true

  cpu {
    cores = 4
    type  = "host"
  }

  memory {
    dedicated = 8192
    floating  = 8192 # ballooning enabled
  }

  scsi_hardware = "virtio-scsi-single"

  boot_order = ["scsi0"]

  serial_device {}

  # Boot disk: imported cloud image grown to 64G (cloud-init expands the
  # partition to fill it on first boot). Disks can only grow, never shrink.
  disk {
    datastore_id = "local"
    import_from  = proxmox_virtual_environment_download_file.cairn_ubuntu_noble.id
    interface    = "scsi0"
    size         = 64
    iothread     = true
    discard      = "on"
  }

  network_device {
    bridge   = "vmbr1"
    model    = "virtio"
    vlan_id  = local.cairn_vlan_tag
    firewall = false
  }

  operating_system {
    type = "l26"
  }

  # cloud-init: user + SSH key + static IP (headless, no installer)
  initialization {
    datastore_id = "local" # where the cloud-init seed drive lives

    ip_config {
      ipv4 {
        address = var.cairn_vm_ip
        gateway = local.cairn_vm_gateway
      }
    }

    user_account {
      username = "cairn"
      keys     = [var.cairn_ssh_public_key]
    }
  }
}

# 3) UniFi fixed-IP reservation (mirrors the talos_vm module's pattern, but with
#    a non-colliding address) so UniFi/DNS/firewall track this MAC -> IP.
resource "unifi_user" "cairn_ip" {
  mac        = tolist(proxmox_virtual_environment_vm.cairn.network_device)[0].mac_address
  name       = local.cairn_vm_name
  note       = "Fixed IP for Cairn's VM (managed by TF)"
  fixed_ip   = trimsuffix(var.cairn_vm_ip, "/24")
  network_id = unifi_network.talos_network.id
}

output "cairn_vm_ip" {
  description = "Static IP of Cairn's VM"
  value       = unifi_user.cairn_ip.fixed_ip
}

output "cairn_vm_mac" {
  description = "MAC of Cairn's VM primary NIC"
  value       = tolist(proxmox_virtual_environment_vm.cairn.network_device)[0].mac_address
}
